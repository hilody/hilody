import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/loop_store_adapter.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/input/history_turns.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/loop/chat_loop.dart';
import 'package:hilody/src/ai/domain/loop/loop_actions.dart';
import 'package:hilody/src/ai/domain/loop/loop_driver.dart';
import 'package:hilody/src/ai/domain/loop/loop_ports.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/plugins/domain/package/chat_spec.dart';

import 'loop_fixtures.dart';

/// Counts store reads and transitions to assert bounded pump progress.
class _ProgressSpyStore extends LoopStoreAdapter {
  _ProgressSpyStore(super.store);

  int latestTurnReads = 0;
  int transitionCalls = 0;
  int openCardsReads = 0;
  int beginRoundCalls = 0;

  bool failPendingExpire = false;
  bool noopStartCall = false;
  int loseBeginRoundCount = 0;

  /// Optional hook invoked before [latestTurn] returns (only while armed).
  Future<void> Function(int readIndex)? onBeforeLatestTurn;

  @override
  Future<List<HistoryRow>> latestTurn(int conversationId) async {
    final idx = ++latestTurnReads;
    if (noopStartCall && idx > 10) {
      throw StateError('pump spun without progress ($idx reads)');
    }
    await onBeforeLatestTurn?.call(idx);
    return super.latestTurn(conversationId);
  }

  @override
  Future<List<AiMessage>> openCards(int conversationId) {
    openCardsReads++;
    return super.openCards(conversationId);
  }

  @override
  Future<bool> transition(
    int messageId, {
    required AiMessageState from,
    required AiMessageState to,
    List<AiPart>? parts,
    LoopError? error,
  }) {
    transitionCalls++;
    if (failPendingExpire &&
        from == AiMessageState.pending &&
        to == AiMessageState.skipped) {
      throw StateError('simulated expire write failure');
    }
    return super.transition(
      messageId,
      from: from,
      to: to,
      parts: parts,
      error: error,
    );
  }

  @override
  Future<CallStart> startCall(int messageId, {required bool write}) async {
    if (noopStartCall) return CallStart.moved;
    return super.startCall(messageId, write: write);
  }

  @override
  Future<int?> beginRound(
    int conversationId, {
    required int expectedRevision,
    required ChatBinding binding,
  }) async {
    beginRoundCalls++;
    if (loseBeginRoundCount > 0) {
      loseBeginRoundCount--;
      return null;
    }
    return super.beginRound(
      conversationId,
      expectedRevision: expectedRevision,
      binding: binding,
    );
  }
}

/// A fake [ChatLoop] that emits a custom [LoopAction] on every call without
/// changing any rows, to test the pump's progress fingerprint guard.
class _StuckActionLoop extends ChatLoop {
  _StuckActionLoop(this._build);

  final LoopAction Function(LoopTranscript transcript) _build;
  int calls = 0;

  @override
  LoopAction next(
    LoopTranscript transcript,
    LoopSettings settings,
    ChatCapabilities capabilities, {
    required bool armed,
    required DateTime now,
    bool continueInterrupted = false,
  }) {
    calls++;
    // Safety valve so an unguarded regression fails assertions immediately
    // instead of starving the Dart timer queue in an infinite microtask loop.
    if (calls > 10) return const Done();
    return _build(transcript);
  }
}

/// A [ChatLoop] that dispatches one allowed card per [RunTools] action so a
/// single round runs multiple consecutive `RunTools` batches without a
/// `RunModel` in between.
class _OneCardPerBatchLoop extends ChatLoop {
  const _OneCardPerBatchLoop();

  @override
  LoopAction next(
    LoopTranscript transcript,
    LoopSettings settings,
    ChatCapabilities capabilities, {
    required bool armed,
    required DateTime now,
    bool continueInterrupted = false,
  }) {
    final action = super.next(
      transcript,
      settings,
      capabilities,
      armed: armed,
      now: now,
      continueInterrupted: continueInterrupted,
    );
    if (action is RunTools && action.cards.length > 1) {
      return RunTools([action.cards.first]);
    }
    return action;
  }
}

void main() {
  late Rig rig;
  tearDown(() => rig.dispose());

  group('damaged call part quarantine', () {
    test(
      'allowed card with damaged call part is quarantined, pump ends bounded, '
      'later send works, wireTurn and flattenTurn accept the row',
      () async {
        rig = await Rig.create(
          script: [replies('after quarantine'), replies('second turn ok')],
        );
        final seeded = await rig.seedDamagedCallRound(
          state: AiMessageState.allowed,
          toolName: 'read_a',
        );
        expect(callOf(seeded.card), isNull);
        expect(seeded.card.parts.whereType<UnknownPart>(), hasLength(1));

        final spy = _ProgressSpyStore(rig.store);
        await rig.driver.dispose();
        rig.driver = rig.newDriver(store: spy);

        final started = await rig.driver.retry() as DriverStarted;
        await started.done;

        expect(rig.driver.turnState, TurnState.idle);
        expect(rig.errors, isEmpty);
        expect(rig.tool('read_a').runs, isEmpty);
        expect(spy.transitionCalls, 1);
        expect(spy.latestTurnReads, lessThanOrEqualTo(6));

        final after = (await rig.cards()).single;
        expect(after.state, AiMessageState.skipped);
        expect(callOf(after), isNull);
        expect(after.parts.whereType<UnknownPart>(), hasLength(1));
        expect(after.parts.whereType<ToolResultPart>(), isEmpty);

        // wireTurn accepts the quarantined row and tells the model it did not run.
        final history = await spy.history(rig.conv.id);
        final turns = groupTurns(history);
        final wired = wireTurn(turns.single, whole: true, skillBoundary: null);
        final toolWire = wired.firstWhere((m) => m['role'] == 'tool');
        final toolParts = toolWire['parts']! as List<Object?>;
        final resultWire = toolParts.single! as Map<String, Object?>;
        expect(resultWire['type'], 'tool_result');
        expect(resultWire['isError'], isTrue);
        final content = resultWire['content']! as List<Object?>;
        expect(
          (content.single! as Map<String, Object?>)['text'],
          'This call did not run.',
        );

        // flattenTurnIn accepts the quarantined row cleanly.
        expect(await rig.store.flattenTurn(seeded.turnId), isTrue);
        final flattenedCard = (await rig.cards()).single;
        expect(flattenedCard.state, AiMessageState.skipped);
        expect(flattenedCard.parts.whereType<UnknownPart>(), hasLength(1));

        // A later send still works normally.
        await rig.send('follow up');
        expect(rig.driver.turnState, TurnState.idle);
        expect(rig.runner.runs, 2);
      },
    );

    test(
      'pending expired card with damaged call part is quarantined, pump ends '
      'bounded, later send works, wireTurn and flattenTurn accept the row',
      () async {
        rig = await Rig.create(
          script: [replies('after expired quarantine'), replies('next turn')],
        );
        final seeded = await rig.seedDamagedCallRound(
          state: AiMessageState.pending,
          toolName: 'write_a',
          confirm: true,
        );
        expect(callOf(seeded.card), isNull);
        expect(seeded.card.parts.whereType<UnknownPart>(), hasLength(1));

        // Advance past pendingCardLifetime (24 h).
        rig.clock = () => DateTime.now().add(const Duration(hours: 25));

        final spy = _ProgressSpyStore(rig.store);
        await rig.driver.dispose();
        rig.driver = rig.newDriver(store: spy);

        final started = await rig.driver.retry() as DriverStarted;
        await started.done;

        expect(rig.driver.turnState, TurnState.idle);
        expect(rig.errors, isEmpty);
        expect(rig.tool('write_a').runs, isEmpty);
        expect(spy.transitionCalls, 1);
        expect(spy.latestTurnReads, lessThanOrEqualTo(6));

        final after = (await rig.cards()).single;
        expect(after.state, AiMessageState.skipped);
        expect(callOf(after), isNull);
        expect(after.parts.whereType<UnknownPart>(), hasLength(1));
        expect(after.parts.whereType<ConfirmPart>(), hasLength(1));
        expect(after.parts.whereType<ToolResultPart>(), isEmpty);

        // wireTurn accepts the quarantined row.
        final history = await spy.history(rig.conv.id);
        final turns = groupTurns(history);
        final wired = wireTurn(turns.single, whole: true, skillBoundary: null);
        final toolWire = wired.firstWhere((m) => m['role'] == 'tool');
        final toolParts = toolWire['parts']! as List<Object?>;
        final resultWire = toolParts.single! as Map<String, Object?>;
        expect(resultWire['isError'], isTrue);
        final content = resultWire['content']! as List<Object?>;
        expect(
          (content.single! as Map<String, Object?>)['text'],
          'This call did not run.',
        );

        // flattenTurnIn accepts the quarantined row cleanly.
        expect(await rig.store.flattenTurn(seeded.turnId), isTrue);

        // Later send works.
        await rig.send('follow up');
        expect(rig.driver.turnState, TurnState.idle);
        expect(rig.runner.runs, 2);
      },
    );

    test(
      'damaged call part in a halted round is quarantined via SkipCards',
      () async {
        rig = await Rig.create(script: [replies('recovered')]);
        final seeded = await rig.seedDamagedCallRound(
          state: AiMessageState.allowed,
          toolName: 'read_a',
          extraCalls: [
            (name: 'write_a', state: AiMessageState.unknown, confirm: false),
          ],
        );

        final spy = _ProgressSpyStore(rig.store);
        await rig.driver.dispose();
        rig.driver = rig.newDriver(store: spy);

        final started = await rig.driver.retry() as DriverStarted;
        await started.done;

        expect(rig.driver.turnState, TurnState.idle);
        expect(rig.errors, isEmpty);
        expect(spy.transitionCalls, 1);
        expect(spy.latestTurnReads, lessThanOrEqualTo(6));

        final damagedAfter = (await rig.cards()).firstWhere(
          (c) => c.id == seeded.card.id,
        );
        expect(damagedAfter.state, AiMessageState.skipped);
        expect(damagedAfter.parts.whereType<UnknownPart>(), hasLength(1));
      },
    );
  });

  group('expire failure', () {
    test('persistent expire failure ends in error after one attempt', () async {
      rig = await Rig.create();
      await rig.seedRound(['write_a'], confirm: true);
      rig.clock = () => DateTime.now().add(const Duration(hours: 25));

      final spy = _ProgressSpyStore(rig.store)..failPendingExpire = true;
      await rig.driver.dispose();
      rig.driver = rig.newDriver(store: spy);

      final started = await rig.driver.retry() as DriverStarted;
      await started.done;

      expect(rig.driver.turnState, TurnState.error);
      expect(rig.driver.lastView, internalErrorView);
      expect(spy.transitionCalls, 1);
      expect(spy.openCardsReads, 0);
      expect(spy.latestTurnReads, 2);
      expect(rig.errors, hasLength(1));
    });
  });

  group('progress fingerprint guard', () {
    for (final entry in <String, LoopAction Function(LoopTranscript)>{
      'ExpireCards': (_) => const ExpireCards([]),
      'HealRunning': (_) => const HealRunning([]),
      'SkipCards': (_) => const SkipCards([], text: 'noop', haltTurn: false),
      'RunTools': (_) => const RunTools([]),
    }.entries) {
      test(
        'trips on a fake ${entry.key} action that never changes rows',
        () async {
          rig = await Rig.create();
          await rig.seedRound(['read_a']);

          final fakeLoop = _StuckActionLoop(entry.value);
          await rig.driver.dispose();
          rig.driver = rig.newDriver(loop: fakeLoop);

          final started = await rig.driver.retry() as DriverStarted;
          await started.done;

          expect(rig.driver.turnState, TurnState.error);
          expect(rig.driver.lastView, internalErrorView);
          expect(fakeLoop.calls, 2);
          expect(rig.errors, hasLength(1));
        },
      );
    }

    test(
      'trips when a no-op store returns CallStart.moved without changing state',
      () async {
        rig = await Rig.create();
        await rig.seedRound(['read_a']);

        final spy = _ProgressSpyStore(rig.store)..noopStartCall = true;
        await rig.driver.dispose();
        rig.driver = rig.newDriver(store: spy);

        final started = await rig.driver.retry() as DriverStarted;
        await started.done;

        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView, internalErrorView);
        expect(rig.tool('read_a').runs, isEmpty);
        expect(spy.latestTurnReads, lessThanOrEqualTo(4));
        expect(rig.errors, hasLength(1));
      },
    );
  });

  group('progress guard non-regressions', () {
    test(
      'AwaitConfirms wake with an already-reflected answer parks cleanly',
      () async {
        rig = await Rig.create(script: [replies('all done')]);
        final seeded = await rig.seedRound([
          'write_a',
          'write_b',
        ], confirm: true);
        final callA = callOf(seeded[0])!.id;
        final callB = callOf(seeded[1])!.id;

        final spy = _ProgressSpyStore(rig.store);
        await rig.driver.dispose();
        rig.driver = rig.newDriver(store: spy);

        // When the pump takes its first snapshot, allow write_a BEFORE that
        // snapshot returns: the snapshot already reflects write_a:allowed while
        // the wake flag is set on the gate, so AwaitConfirms loops once onto
        // the exact same snapshot before parking.
        var injected = false;
        spy.onBeforeLatestTurn = (readIndex) async {
          if (injected) return;
          injected = true;
          final answer = await rig.driver.allow(callA);
          expect(answer, CardAnswer.accepted);
        };

        final started = await rig.driver.retry() as DriverStarted;
        await started.done;

        expect(rig.driver.turnState, TurnState.awaitingConfirm);
        expect(rig.driver.lastView, isNull);
        expect(rig.errors, isEmpty);
        expect(rig.tool('write_a').runs, isEmpty);

        // Answering the second card completes the turn normally.
        final answerB = await rig.driver.allow(callB);
        expect(answerB, CardAnswer.accepted);
        await rig.driver.inFlight;

        expect(rig.driver.turnState, TurnState.idle);
        expect(rig.errors, isEmpty);
        expect(rig.tool('write_a').runs, hasLength(1));
        expect(rig.tool('write_b').runs, hasLength(1));
      },
    );

    test('one _lost() retry in ModelRound succeeds without tripping', () async {
      rig = await Rig.create(script: [replies('ok after lost')]);
      final spy = _ProgressSpyStore(rig.store)..loseBeginRoundCount = 1;
      await rig.driver.dispose();
      rig.driver = rig.newDriver(store: spy);

      await rig.send('hello');

      expect(rig.driver.turnState, TurnState.idle);
      expect(rig.driver.lastView, isNull);
      expect(rig.errors, isEmpty);
      expect(spy.beginRoundCalls, 2);
      expect(rig.runner.runs, 1);
    });

    test('two consecutive RunModel actions succeed without tripping', () async {
      rig = await Rig.create(
        script: [
          // Unknown tool is stored directly as terminal skipped in
          // completeRound, so ChatLoop.next immediately asks for RunModel #2
          // without any RunTools step in between.
          replies('try unknown', calls: [toolCall('no_such_tool')]),
          replies('recovered text'),
        ],
      );

      await rig.send('go');

      expect(rig.driver.turnState, TurnState.idle);
      expect(rig.driver.lastView, isNull);
      expect(rig.errors, isEmpty);
      expect(rig.runner.runs, 2);
      expect((await rig.cards()).single.state, AiMessageState.skipped);
    });

    test('RunTools over several batches succeeds without tripping', () async {
      rig = await Rig.create(
        permission: AiPermission.auto,
        script: [
          replies('r1', calls: [toolCall('read_a'), toolCall('read_b')]),
          replies('r2', calls: [toolCall('read_a')]),
          replies('done'),
        ],
      );
      await rig.driver.dispose();
      // Dispatch one card per RunTools action so round 1 executes two
      // consecutive RunTools actions with no RunModel in between, followed by
      // a second round's RunTools batch.
      rig.driver = rig.newDriver(loop: const _OneCardPerBatchLoop());

      await rig.send('multi batch');

      expect(rig.driver.turnState, TurnState.idle);
      expect(rig.driver.lastView, isNull);
      expect(rig.errors, isEmpty);
      expect(rig.tool('read_a').runs, hasLength(2));
      expect(rig.tool('read_b').runs, hasLength(1));
      expect(rig.runner.runs, 3);
    });
  });
}
