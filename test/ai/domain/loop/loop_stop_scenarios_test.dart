import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/loop_store_adapter.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/input/history_turns.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/loop/loop_driver.dart';
import 'package:hilody/src/ai/domain/loop/loop_ports.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/loop/may_execute.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import 'loop_fixtures.dart';

/// A store whose `closeOpenCards` call can be held (the set-up of a send) and
/// whose user-message write can fail.
class _HookedStore extends LoopStoreAdapter {
  _HookedStore(super.store);

  Completer<void>? holdOpenCards;
  Completer<void>? reachedOpenCards;
  bool failAppendUser = false;

  @override
  Future<int?> closeOpenCards(
    int conversationId, {
    required List<AiPart>? Function(AiMessage card) skipParts,
    List<AiPart>? appendUser,
  }) async {
    if (appendUser != null) {
      final hold = holdOpenCards;
      if (hold != null) {
        holdOpenCards = null;
        reachedOpenCards?.complete();
        await hold.future;
      }
      if (failAppendUser) throw StateError('write failed');
    }
    return super.closeOpenCards(
      conversationId,
      skipParts: skipParts,
      appendUser: appendUser,
    );
  }
}

void main() {
  late Rig rig;
  tearDown(() => rig.dispose());

  /// Calls the driver from outside any switch body, the way the UI does.
  Future<void> stopFromOutside() => rig.driver.stop();

  Future<_HookedStore> hooked() async {
    final spy = _HookedStore(rig.store);
    await rig.driver.dispose();
    rig.driver = LoopDriver(
      conversationId: rig.conv.id,
      store: spy,
      runner: rig.runner,
      env: rig.env,
      newBoundary: () => 'kfixedbound',
      onInternalError: (e, s) => rig.errors.add(e),
    );
    return spy;
  }

  test(
    'Stop during a switch with no turn leaves the next send normal',
    () async {
      rig = await Rig.create(script: [replies('hello')]);
      late Future<void> stopped;
      await rig.driver.runExclusive(() async {
        stopped = stopFromOutside();
      });
      await stopped;
      expect(rig.driver.turnState, TurnState.idle);

      await rig.send('hi');

      expect(rig.runner.runs, 1);
      expect(rig.driver.turnState, TurnState.idle);
      expect(rig.errors, isEmpty);
    },
  );

  group('Stop while a send sets up', () {
    test('starts no round and the next send runs', () async {
      rig = await Rig.create(script: [replies('first'), replies('second')]);
      final spy = await hooked();
      final hold = Completer<void>();
      spy
        ..holdOpenCards = hold
        ..reachedOpenCards = Completer<void>();

      final start = rig.driver.send([const TextPart('one')]);
      await spy.reachedOpenCards!.future;
      final stopped = rig.driver.stop();
      hold.complete();
      final result = await start;
      await stopped;
      if (result is DriverStarted) await result.done;

      expect(rig.runner.runs, 0);
      expect(rig.driver.turnState, TurnState.idle);

      await rig.send('two');
      expect(rig.runner.runs, 1);
      expect(rig.errors, isEmpty);
    });

    test('with a failing user-message write, stop returns and the next '
        'send runs', () async {
      rig = await Rig.create(script: [replies('after')]);
      final spy = await hooked();
      final hold = Completer<void>();
      spy
        ..holdOpenCards = hold
        ..reachedOpenCards = Completer<void>()
        ..failAppendUser = true;

      final start = rig.driver.send([const TextPart('one')]);
      await spy.reachedOpenCards!.future;
      final stopped = rig.driver.stop();
      hold.complete();

      expect(await start, isA<DriverFailed>());
      await stopped;
      expect(rig.driver.turnState, TurnState.idle);

      spy.failAppendUser = false;
      await rig.send('two');
      expect(rig.runner.runs, 1);
      expect(rig.driver.turnState, TurnState.idle);
    });
  });

  test('Stop and dispose inside a switch body leave the cards pending and '
      'hang nothing', () async {
    rig = await Rig.create(
      script: [
        replies('', calls: [toolCall('write_a')]),
      ],
    );
    await rig.send('go');
    late Future<void> stopped;
    late Future<void> disposed;
    await rig.driver.runExclusive(() async {
      stopped = stopFromOutside();
      disposed = rig.driver.dispose();
    });
    await stopped;
    await disposed;

    expect(cardStates(await rig.cards()), ['write_a:pending']);
    expect(rig.runner.runs, 1);
    expect(rig.errors, isEmpty);
  });

  test('Allow, Stop, then an exception in the switch body: the Stop wins and '
      'the exception reaches the caller', () async {
    rig = await Rig.create(
      script: [
        replies('', calls: [toolCall('write_a')]),
        replies('unexpected second round'),
      ],
    );
    await rig.send('go');
    final id = (await rig.cards()).single.parts
        .whereType<ToolCallPart>()
        .first
        .id;
    late Future<void> stopped;

    await expectLater(
      rig.driver.runExclusive<void>(() async {
        expect(await rig.driver.allow(id), CardAnswer.accepted);
        stopped = stopFromOutside();
        throw StateError('body failed');
      }),
      throwsA(isA<StateError>()),
    );
    await stopped;
    await rig.driver.inFlight;

    expect(rig.runner.runs, 1);
    expect(rig.tool('write_a').runs, isEmpty);
    expect(cardStates(await rig.cards()), ['write_a:skipped']);
    expect(rig.driver.turnState, TurnState.idle);
  });

  group('Phase 2: durable Stop and atomic close', () {
    String callIdOf(AiMessage card) =>
        card.parts.whereType<ToolCallPart>().first.id;

    test('Stop with A allowed and B/C pending closes all three in one commit '
        'with batch_stopped and refuses Allow on C (req 3, RC-13)', () async {
      rig = await Rig.create(
        tools: [
          FakeTool('write_a', risk: ToolRisk.write),
          FakeTool('write_b', risk: ToolRisk.write),
          FakeTool('write_c', risk: ToolRisk.write),
        ],
        script: [
          replies(
            '',
            calls: [
              toolCall('write_a'),
              toolCall('write_b'),
              toolCall('write_c'),
            ],
          ),
          replies('never'),
        ],
      );
      await rig.send('go');
      final initial = await rig.cards();
      final callA = callOf(initial[0])!;
      final idC = callIdOf(initial[2]);
      expect(
        await rig.store.resolveConfirm(
          initial[0].id,
          ConfirmStatus.allowed,
          approvalHash: callHash(callA),
        ),
        isTrue,
      );
      expect(cardStates(await rig.cards()), [
        'write_a:allowed',
        'write_b:pending',
        'write_c:pending',
      ]);

      // Drain notifications before Stop, then count commits made by Stop.
      await Future<void>.delayed(Duration.zero);
      var notifies = 0;
      final sub = rig.store.changes.listen((_) => notifies++);
      addTearDown(sub.cancel);

      await rig.driver.stop();
      await Future<void>.delayed(Duration.zero);

      expect(notifies, 1);
      final after = await rig.cards();
      expect(cardStates(after), [
        'write_a:skipped',
        'write_b:skipped',
        'write_c:skipped',
      ]);
      for (final card in after) {
        expect(resultText(card), stoppedByUserText);
        expect(confirmOf(card)?.reason, 'stopped');
        expect(
          card.parts.whereType<ErrorPart>().single,
          const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
        );
      }

      // Allow on C is refused; nothing runs.
      expect(await rig.driver.allow(idC), CardAnswer.notPending);
      expect(rig.tool('write_a').runs, isEmpty);
      expect(rig.tool('write_b').runs, isEmpty);
      expect(rig.tool('write_c').runs, isEmpty);
      expect(rig.runner.runs, 1);
      expect(rig.driver.turnState, TurnState.idle);

      // RC-13: haltedRoundSkip recognizes batch_stopped even without a
      // ConfirmPart.
      final bareCard = AiMessage(
        id: 999,
        conversationId: rig.conv.id,
        seq: 999,
        role: AiMessageRole.tool,
        state: AiMessageState.skipped,
        parts: [
          callA,
          errorResult(callA, stoppedByUserText),
          const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
        ],
        createdAt: DateTime(2026),
      );
      expect(haltedRoundSkip([bareCard]), (
        text: stoppedByUserText,
        reason: 'stopped',
      ));
    });

    test('parked Stop latch: failing close blocks allow(C) and retry() until '
        'DB recovers, then closes all with zero tool runs (req 4)', () async {
      for (final trigger in ['allow', 'retry']) {
        final writeA = FakeTool('write_a', risk: ToolRisk.write);
        final writeB = FakeTool('write_b', risk: ToolRisk.write);
        final writeC = FakeTool('write_c', risk: ToolRisk.write);
        rig = await Rig.create(
          tools: [writeA, writeB, writeC],
          script: [
            replies(
              '',
              calls: [
                toolCall('write_a'),
                toolCall('write_b'),
                toolCall('write_c'),
              ],
            ),
            replies('never'),
          ],
        );
        final failStore = _FailCloseStore(rig.store);
        await rig.driver.dispose();
        rig.driver = rig.newDriver(store: failStore);

        await rig.send('go');
        final initial = await rig.cards();
        final callA = callOf(initial[0])!;
        final idC = callIdOf(initial[2]);
        expect(
          await rig.store.resolveConfirm(
            initial[0].id,
            ConfirmStatus.allowed,
            approvalHash: callHash(callA),
          ),
          isTrue,
        );

        // Parked Stop fails on every skip; latch is set.
        failStore.failClose = true;
        await rig.driver.stop();
        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView, internalErrorView);
        expect(rig.env.stopDebt.hasDebt(rig.conv.id), isTrue);
        expect(cardStates(await rig.cards()), [
          'write_a:allowed',
          'write_b:pending',
          'write_c:pending',
        ]);

        // While DB still fails, allow(C) and retry() stay in error and never
        // run tools.
        expect(await rig.driver.allow(idC), CardAnswer.notPending);
        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView, internalErrorView);
        await ((await rig.driver.retry()) as DriverStarted).done;
        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView, internalErrorView);
        expect(writeA.runs, isEmpty);
        expect(writeC.runs, isEmpty);

        // DB recovers: allow(C) or retry() commits the Stop close first,
        // never running A or C.
        failStore.failClose = false;
        if (trigger == 'allow') {
          expect(await rig.driver.allow(idC), CardAnswer.notPending);
        } else {
          await ((await rig.driver.retry()) as DriverStarted).done;
        }

        expect(writeA.runs, isEmpty);
        expect(writeB.runs, isEmpty);
        expect(writeC.runs, isEmpty);
        expect(rig.runner.runs, 1);
        expect(rig.env.stopDebt.hasDebt(rig.conv.id), isFalse);
        expect(rig.driver.turnState, TurnState.idle);
        final after = await rig.cards();
        expect(cardStates(after), [
          'write_a:skipped',
          'write_b:skipped',
          'write_c:skipped',
        ]);
        for (final card in after) {
          expect(resultText(card), stoppedByUserText);
          expect(
            card.parts.whereType<ErrorPart>().single,
            const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
          );
        }
        await rig.dispose();
      }
      // Re-create dummy rig for tearDown.
      rig = await Rig.create();
    });

    test(
      'CX-3c: queued Stop with failing close ends in error; queued Stop '
      'after a failing flight keeps error + view when close succeeds; parked '
      'Stop after an older error ends idle when it succeeds (req 5)',
      () async {
        // 1) Queued Stop + failing close -> final error + internalErrorView.
        final readStarted = Completer<void>();
        final readGate = Completer<void>();
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: [
            FakeTool(
              'read_a',
              onRun: (_, _) async {
                readStarted.complete();
                await readGate.future;
                return const ToolOutcome.ok('ok');
              },
            ),
            FakeTool('write_b', risk: ToolRisk.write),
          ],
          script: [
            replies('', calls: [toolCall('read_a'), toolCall('write_b')]),
          ],
        );
        final failStore = _FailCloseStore(rig.store)
          ..failTransitionSkip = true
          ..failClose = true;
        await rig.driver.dispose();
        rig.driver = rig.newDriver(store: failStore);

        final started = await rig.driver.send([const TextPart('go')]);
        await readStarted.future;
        final stopping = rig.driver.stop();
        readGate.complete();
        await stopping;
        await (started as DriverStarted).done;

        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView, internalErrorView);
        expect(rig.env.stopDebt.hasDebt(rig.conv.id), isTrue);
        await rig.dispose();

        // 2) Queued Stop after a failing flight whose Stop close succeeds ->
        // keeps TurnState.error and internalErrorView.
        final readStarted2 = Completer<void>();
        final readGate2 = Completer<void>();
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: [
            FakeTool(
              'read_a',
              onRun: (_, _) async {
                readStarted2.complete();
                await readGate2.future;
                return const ToolOutcome.ok('ok');
              },
            ),
            FakeTool('write_b', risk: ToolRisk.write),
          ],
          script: [
            replies('', calls: [toolCall('read_a'), toolCall('write_b')]),
          ],
        );
        final recoverStore = _FailCloseStore(rig.store)
          ..failTransitionSkip = true
          ..failClose = false;
        await rig.driver.dispose();
        rig.driver = rig.newDriver(store: recoverStore);

        final started2 = await rig.driver.send([const TextPart('go')]);
        await readStarted2.future;
        final stopping2 = rig.driver.stop();
        readGate2.complete();
        await stopping2;
        await (started2 as DriverStarted).done;

        expect(cardStates(await rig.cards()), [
          'read_a:done',
          'write_b:skipped',
        ]);
        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView, internalErrorView);
        expect(rig.env.stopDebt.hasDebt(rig.conv.id), isFalse);
        await rig.dispose();

        // 3) Parked Stop after an older error -> ends idle with null view.
        rig = await Rig.create(
          script: [(_) async => const RunFailed(RunFailReason.internal)],
        );
        await rig.send('go');
        expect(rig.driver.turnState, TurnState.error);
        expect(rig.driver.lastView, isNotNull);

        await rig.driver.stop();
        expect(rig.driver.turnState, TurnState.idle);
        expect(rig.driver.lastView, isNull);
      },
    );

    test('regression: switch cleanup uses bare text and leaves pending cards '
        'approvable (req 3)', () async {
      final writeA = FakeTool('write_a', risk: ToolRisk.write);
      final writeB = FakeTool('write_b', risk: ToolRisk.write);
      rig = await Rig.create(
        tools: [writeA, writeB],
        script: [
          replies('', calls: [toolCall('write_a'), toolCall('write_b')]),
          replies('after B'),
        ],
      );
      await rig.send('go');
      final cards = await rig.cards();
      final idA = callIdOf(cards[0]);
      final idB = callIdOf(cards[1]);
      final reached = Completer<void>();
      final release = Completer<void>();
      rig.env.onPlugin = () async {
        rig.env.onPlugin = null;
        reached.complete();
        await release.future;
      };
      expect(await rig.driver.allow(idA), CardAnswer.accepted);
      await reached.future;

      final sw = rig.driver.runExclusive(() async {});
      release.complete();
      await sw;

      final mid = await rig.cards();
      expect(cardStates(mid), ['write_a:skipped', 'write_b:pending']);
      expect(resultText(mid[0]), stoppedByUserText);
      expect(confirmOf(mid[0])?.reason, isNull);
      expect(mid[0].parts.whereType<ErrorPart>(), isEmpty);
      expect(rig.driver.turnState, TurnState.awaitingConfirm);

      // Pending card B is still approvable and executes normally.
      expect(await rig.driver.allow(idB), CardAnswer.accepted);
      await rig.driver.inFlight;
      expect(writeA.runs, isEmpty);
      expect(writeB.runs, hasLength(1));
      expect(cardStates(await rig.cards()), [
        'write_a:skipped',
        'write_b:done',
      ]);
      expect(rig.runner.runs, 2);
    });

    test('CardAnswers.answer distinguishes moved vs failed: deny and expire '
        're-read openCards only on moved, never on failed (req 6)', () async {
      // 1) deny: failed does not re-read; moved re-reads once via openCards.
      rig = await Rig.create(
        script: [
          replies('', calls: [toolCall('write_a')]),
        ],
      );
      final spy = _AnswerRaceStore(rig.store);
      await rig.driver.dispose();
      rig.driver = rig.newDriver(store: spy);
      await rig.send('go');
      final idA = callIdOf((await rig.cards()).single);

      spy.failPendingSkip = true;
      expect(await rig.driver.deny(idA), CardAnswer.notPending);
      expect(spy.openCardsCalls, 0);

      spy
        ..failPendingSkip = false
        ..returnMovedOnce = true;
      expect(await rig.driver.deny(idA), CardAnswer.accepted);
      expect(spy.openCardsCalls, 1);
      await rig.driver.inFlight;
      await rig.dispose();

      // 2) expire: failed does not re-read and ends pump in error; moved
      // re-reads once and succeeds without looping.
      rig = await Rig.create(
        script: [
          replies('', calls: [toolCall('write_a'), toolCall('write_b')]),
          replies('done'),
        ],
      );
      final expireSpy = _AnswerRaceStore(rig.store);
      await rig.driver.dispose();
      rig.driver = rig.newDriver(store: expireSpy);
      await rig.send('go');
      rig.clock = () => DateTime.now().add(const Duration(hours: 25));

      expireSpy.failPendingSkip = true;
      await ((await rig.driver.retry()) as DriverStarted).done;
      expect(expireSpy.openCardsCalls, 0);
      expect(rig.driver.turnState, TurnState.error);
      expect(rig.driver.lastView, internalErrorView);

      expireSpy
        ..failPendingSkip = false
        ..returnMovedOnce = true;
      await ((await rig.driver.retry()) as DriverStarted).done;
      expect(expireSpy.openCardsCalls, 1);
      expect(cardStates(await rig.cards()), [
        'write_a:skipped',
        'write_b:skipped',
      ]);
      expect(rig.driver.turnState, TurnState.idle);
    });

    test('switch-cleanup close failure keeps TurnState.error and '
        'internalErrorView across runExclusive (req 7)', () async {
      rig = await Rig.create(
        script: [
          replies('', calls: [toolCall('write_a'), toolCall('write_b')]),
        ],
      );
      final failStore = _FailCloseStore(rig.store);
      await rig.driver.dispose();
      rig.driver = rig.newDriver(store: failStore);
      await rig.send('go');
      final idA = callIdOf((await rig.cards()).first);
      final reached = Completer<void>();
      final release = Completer<void>();
      rig.env.onPlugin = () async {
        rig.env.onPlugin = null;
        reached.complete();
        await release.future;
      };
      expect(await rig.driver.allow(idA), CardAnswer.accepted);
      await reached.future;

      failStore.failTransitionSkip = true;
      final sw = rig.driver.runExclusive(() async {});
      release.complete();
      await sw;

      expect(rig.driver.turnState, TurnState.error);
      expect(rig.driver.lastView, internalErrorView);
      expect(rig.tool('write_a').runs, isEmpty);
    });

    test(
      'Req 8: Stop arriving during paused unmarked result transition sticks '
      'across driver replacement when sibling skip and Stop close fail',
      () async {
        final sibling = FakeTool('write_b', risk: ToolRisk.write);
        rig = await Rig.create(
          permission: AiPermission.auto,
          tools: [FakeTool('read_a'), sibling],
          script: [
            replies('', calls: [toolCall('read_a'), toolCall('write_b')]),
            replies('never'),
          ],
        );
        final pauseStore = _PauseResultThenFailStopStore(rig.store);
        await rig.driver.dispose();
        rig.driver = rig.newDriver(store: pauseStore);

        final started = await rig.driver.send([const TextPart('go')]);
        // Wait until read_a has built its unmarked done parts and entered
        // store.transition(running -> done).
        await pauseStore.resultTransitionPaused.future;
        // Stop arrives while unmarked parts are in flight; sibling skip and
        // parked Stop cleanup both fail.
        final stopping = rig.driver.stop();
        pauseStore.resumeResultTransition.complete();
        await stopping;
        await (started as DriverStarted).done;

        final before = await rig.cards();
        expect(cardStates(before), ['read_a:done', 'write_b:allowed']);
        // Confirm no durable stop marker was written on read_a.
        expect(before[0].parts.whereType<ErrorPart>(), isEmpty);
        expect(rig.driver.turnState, TurnState.error);
        expect(rig.env.stopDebt.hasDebt(rig.conv.id), isTrue);

        // Replace the driver (same session, healthy store) and call retry():
        // session-scoped Stop latch must close write_b without executing it.
        await rig.driver.dispose();
        final replacement = rig.newDriver();
        await ((await replacement.retry()) as DriverStarted).done;

        expect(sibling.runs, isEmpty);
        expect(rig.runner.runs, 1);
        expect(replacement.turnState, TurnState.idle);
        expect(rig.env.stopDebt.hasDebt(rig.conv.id), isFalse);
        final after = await rig.cards();
        expect(cardStates(after), ['read_a:done', 'write_b:skipped']);
        expect(resultText(after[1]), stoppedByUserText);
        expect(
          after[1].parts.whereType<ErrorPart>().single,
          const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
        );
        await replacement.dispose();
      },
    );

    test('Req 9a: Stop failing on prerequisite recovery read keeps Stop latch '
        'across driver replacement before admitting allow()', () async {
      final writeA = FakeTool('write_a', risk: ToolRisk.write);
      rig = await Rig.create(tools: [writeA], script: [replies('never')]);
      final seeded = await rig.seedRound(['write_a'], confirm: true);
      final idA = callIdOf(seeded.single);

      final flaky = _FailLatestTurnStore(rig.store)..failLatestTurn = true;
      await rig.driver.dispose();
      rig.driver = rig.newDriver(store: flaky, recoveryPending: true);

      await rig.driver.stop();
      expect(rig.driver.turnState, TurnState.error);
      expect(rig.driver.lastView, internalErrorView);
      expect(cardStates(await rig.cards()), ['write_a:pending']);
      expect(rig.env.stopDebt.hasDebt(rig.conv.id), isTrue);

      // DB recovers; replacement driver must retry the Stop close before
      // admitting allow() (even on a pending-only round).
      flaky.failLatestTurn = false;
      await rig.driver.dispose();
      final replacement = rig.newDriver(recoveryPending: true);
      expect(await replacement.allow(idA), CardAnswer.notPending);

      expect(writeA.runs, isEmpty);
      expect(rig.runner.runs, 0);
      expect(rig.env.stopDebt.hasDebt(rig.conv.id), isFalse);
      final after = await rig.cards();
      expect(cardStates(after), ['write_a:skipped']);
      expect(resultText(after.single), stoppedByUserText);
      expect(
        after.single.parts.whereType<ErrorPart>().single,
        const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
      );
      await replacement.dispose();
    });

    test('Req 9b: send returning early on recovery failure while Stop arrived '
        'keeps Stop latch across driver replacement', () async {
      final writeA = FakeTool('write_a', risk: ToolRisk.write);
      rig = await Rig.create(tools: [writeA], script: [replies('never')]);
      final seeded = await rig.seedRound(['write_a'], confirm: true);
      final idA = callIdOf(seeded.single);

      final hold = Completer<void>();
      final flaky = _FailLatestTurnStore(rig.store)
        ..holdLatestTurn = hold
        ..reachedLatestTurn = Completer<void>()
        ..failLatestTurn = true;
      await rig.driver.dispose();
      rig.driver = rig.newDriver(store: flaky, recoveryPending: true);

      final sendFuture = rig.driver.send([const TextPart('next')]);
      await flaky.reachedLatestTurn!.future;
      final stopFuture = rig.driver.stop();
      hold.complete();

      expect(await sendFuture, isA<DriverFailed>());
      await stopFuture;
      expect(rig.driver.turnState, TurnState.error);
      expect(cardStates(await rig.cards()), ['write_a:pending']);
      expect(rig.env.stopDebt.hasDebt(rig.conv.id), isTrue);

      // DB recovers; replacement driver must honor the Stop latch before
      // admitting allow().
      flaky.failLatestTurn = false;
      await rig.driver.dispose();
      final replacement = rig.newDriver(recoveryPending: true);
      expect(await replacement.allow(idA), CardAnswer.notPending);

      expect(writeA.runs, isEmpty);
      expect(rig.runner.runs, 0);
      expect(rig.env.stopDebt.hasDebt(rig.conv.id), isFalse);
      final after = await rig.cards();
      expect(cardStates(after), ['write_a:skipped']);
      expect(resultText(after.single), stoppedByUserText);
      await replacement.dispose();
    });
  });
}

class _FailCloseStore extends LoopStoreAdapter {
  _FailCloseStore(super.store);

  bool failClose = false;
  bool failTransitionSkip = false;

  @override
  Future<int?> closeOpenCards(
    int conversationId, {
    required List<AiPart>? Function(AiMessage card) skipParts,
    List<AiPart>? appendUser,
  }) {
    if (failClose && appendUser == null) {
      throw StateError('injected closeOpenCards failure');
    }
    return super.closeOpenCards(
      conversationId,
      skipParts: skipParts,
      appendUser: appendUser,
    );
  }

  @override
  Future<bool> transition(
    int messageId, {
    required AiMessageState from,
    required AiMessageState to,
    List<AiPart>? parts,
    LoopError? error,
  }) {
    if (failTransitionSkip && to == AiMessageState.skipped) {
      throw StateError('injected skip transition failure');
    }
    return super.transition(
      messageId,
      from: from,
      to: to,
      parts: parts,
      error: error,
    );
  }
}

class _AnswerRaceStore extends LoopStoreAdapter {
  _AnswerRaceStore(super.store);

  bool failPendingSkip = false;
  bool returnMovedOnce = false;
  int openCardsCalls = 0;

  @override
  Future<List<AiMessage>> openCards(int conversationId) {
    openCardsCalls++;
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
    if (from == AiMessageState.pending && to == AiMessageState.skipped) {
      if (failPendingSkip) throw StateError('injected answer failure');
      if (returnMovedOnce) {
        returnMovedOnce = false;
        return Future.value(false);
      }
    }
    return super.transition(
      messageId,
      from: from,
      to: to,
      parts: parts,
      error: error,
    );
  }
}

class _PauseResultThenFailStopStore extends LoopStoreAdapter {
  _PauseResultThenFailStopStore(super.store);

  final resultTransitionPaused = Completer<void>();
  final resumeResultTransition = Completer<void>();

  @override
  Future<bool> transition(
    int messageId, {
    required AiMessageState from,
    required AiMessageState to,
    List<AiPart>? parts,
    LoopError? error,
  }) async {
    if (from == AiMessageState.running &&
        to == AiMessageState.done &&
        !resultTransitionPaused.isCompleted) {
      resultTransitionPaused.complete();
      await resumeResultTransition.future;
      return super.transition(
        messageId,
        from: from,
        to: to,
        parts: parts,
        error: error,
      );
    }
    if (from == AiMessageState.allowed && to == AiMessageState.skipped) {
      throw StateError('injected sibling skip failure');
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
  Future<int?> closeOpenCards(
    int conversationId, {
    required List<AiPart>? Function(AiMessage card) skipParts,
    List<AiPart>? appendUser,
  }) {
    if (appendUser == null) {
      throw StateError('injected parked Stop close failure');
    }
    return super.closeOpenCards(
      conversationId,
      skipParts: skipParts,
      appendUser: appendUser,
    );
  }
}

class _FailLatestTurnStore extends LoopStoreAdapter {
  _FailLatestTurnStore(super.store);

  bool failLatestTurn = false;
  Completer<void>? holdLatestTurn;
  Completer<void>? reachedLatestTurn;

  @override
  Future<List<HistoryRow>> latestTurn(int conversationId) async {
    final hold = holdLatestTurn;
    if (hold != null) {
      holdLatestTurn = null;
      reachedLatestTurn?.complete();
      await hold.future;
    }
    if (failLatestTurn) {
      throw StateError('injected latestTurn failure');
    }
    return super.latestTurn(conversationId);
  }
}
