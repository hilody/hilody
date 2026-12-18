import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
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
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';

import 'loop_fixtures.dart';

class _SwitchableRecoveryStore extends LoopStoreAdapter {
  _SwitchableRecoveryStore(
    super.store, {
    this.failSkipAt,
    this.failSnapshot = false,
    this.failClose = false,
    this.failSkipCardId,
    this.failTransitionOnCardId,
  });

  int? failSkipAt;
  bool failSnapshot;
  bool failClose;
  int? failSkipCardId;
  int? failTransitionOnCardId;
  bool healthy = false;
  int skipsSeen = 0;

  @override
  Future<List<HistoryRow>> latestTurn(int conversationId) {
    if (!healthy && failSnapshot) {
      throw StateError('injected snapshot failure');
    }
    return super.latestTurn(conversationId);
  }

  @override
  Future<int?> closeOpenCards(
    int conversationId, {
    required List<AiPart>? Function(AiMessage card) skipParts,
    List<AiPart>? appendUser,
  }) {
    if (!healthy && failClose) {
      throw StateError('injected closeOpenCards failure');
    }
    var txSkips = 0;
    return super.closeOpenCards(
      conversationId,
      skipParts: (card) {
        if (!healthy) {
          final index = txSkips++;
          skipsSeen++;
          if (failSkipCardId != null && card.id == failSkipCardId) {
            throw StateError('injected skip failure for card ${card.id}');
          }
          if (failSkipAt != null && index >= failSkipAt!) {
            throw StateError('injected skip failure #$index');
          }
        }
        return skipParts(card);
      },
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
  }) async {
    if (!healthy &&
        to == AiMessageState.skipped &&
        failTransitionOnCardId != null &&
        messageId == failTransitionOnCardId) {
      throw StateError('injected transition failure for card $messageId');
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

void main() {
  late Rig rig;
  tearDown(() => rig.dispose());

  test(
    'write killed after running persisted → unknown after restart, not re-run',
    () async {
      rig = await Rig.create(permission: AiPermission.auto);
      final cards = await rig.seedRound(['write_a', 'write_b']);
      // write_a was persisted as running when the app died.
      await rig.store.transition(
        cards[0].id,
        from: AiMessageState.allowed,
        to: AiMessageState.running,
      );
      final swept = await rig.store.sweepAfterCrash();
      expect(swept.unknown, 1);
      expect(cardStates(await rig.cards()), [
        'write_a:unknown',
        'write_b:allowed',
      ]);

      final restarted = rig.newDriver();
      expect(await restarted.inspect(), isA<NeedsUserTap>());
      expect(rig.tool('write_a').runs, isEmpty);

      // Retrying skips the untouched sibling as interrupted, never runs either
      // call, and asks the model again with what happened.
      rig.runner.script.add(replies('done'));
      await ((await restarted.retry()) as DriverStarted).done;
      expect(rig.tool('write_a').runs, isEmpty);
      expect(rig.tool('write_b').runs, isEmpty);
      final after = await rig.cards();
      expect(cardStates(after), ['write_a:unknown', 'write_b:skipped']);
      expect(resultText(after[1]), interruptedSkippedText);
      expect(rig.runner.requests, hasLength(1));
      // The model reads that the first result is unknown and the sibling did
      // not run.
      final input = rig.runner.requests.single.input.toString();
      expect(input, contains('The result is unknown'));
      expect(input, contains(interruptedSkippedText));
      await restarted.dispose();
    },
  );

  test(
    'allowed cards that never started before restart are skipped interrupted, '
    'and retry asks the model again',
    () async {
      rig = await Rig.create(permission: AiPermission.auto);
      await rig.seedRound(['write_a', 'write_b']);
      expect(cardStates(await rig.cards()), [
        'write_a:allowed',
        'write_b:allowed',
      ]);

      final restarted = rig.newDriver();
      expect(await restarted.recoverAfterRestart(), isTrue);
      expect(rig.tool('write_a').runs, isEmpty);
      expect(rig.tool('write_b').runs, isEmpty);
      final skipped = await rig.cards();
      expect(cardStates(skipped), ['write_a:skipped', 'write_b:skipped']);
      expect(resultText(skipped[0]), interruptedSkippedText);
      expect(resultText(skipped[1]), interruptedSkippedText);

      // Nothing runs on inspect; retry asks the model again with what happened.
      expect(await restarted.inspect(), isA<NeedsUserTap>());
      expect(rig.runner.runs, 0);

      rig.runner.script.add(replies('done'));
      await ((await restarted.retry()) as DriverStarted).done;
      expect(rig.tool('write_a').runs, isEmpty);
      expect(rig.tool('write_b').runs, isEmpty);
      expect(rig.runner.runs, 1);
      expect(
        rig.runner.requests.single.input.toString(),
        contains(interruptedSkippedText),
      );
      await restarted.dispose();
    },
  );

  test('a write is stored as running before it runs', () async {
    AiMessageState? seen;
    late Rig local;
    final probe = FakeTool(
      'write_a',
      risk: ToolRisk.write,
      group: AiToolGroup.queueEdit,
      onRun: (_, _) async {
        seen = (await local.cards()).single.state;
        return ToolOutcome.ok('{}');
      },
    );
    rig = local = await Rig.create(
      permission: AiPermission.auto,
      tools: [probe],
      script: [
        replies('', calls: [toolCall('write_a')]),
        replies('ok'),
      ],
    );
    await rig.send('go');
    expect(seen, AiMessageState.running);
    expect(cardStates(await rig.cards()), ['write_a:done']);
  });

  group('no model run at launch, NeedsUserTap instead', () {
    test('a reply cut off while streaming', () async {
      rig = await Rig.create(script: [replies('after the tap')]);
      await rig.store.append(
        NewAiMessage(
          conversationId: rig.conv.id,
          role: AiMessageRole.user,
          parts: const [TextPart('hi')],
        ),
      );
      await rig.store.append(
        NewAiMessage(
          conversationId: rig.conv.id,
          role: AiMessageRole.assistant,
          state: AiMessageState.streaming,
          liveText: 'partial',
          installId: 'plug',
          installGeneration: 1,
          pluginVersion: 3,
          model: 'm1',
        ),
      );
      await rig.store.sweepAfterCrash();

      final restarted = rig.newDriver();
      final action = await restarted.inspect();
      expect(
        action,
        isA<NeedsUserTap>().having(
          (a) => a.reason,
          'reason',
          TapReason.modelRound,
        ),
      );
      expect(rig.runner.runs, 0);

      // Only the user's tap starts the round.
      await ((await restarted.retry()) as DriverStarted).done;
      expect(rig.runner.runs, 1);
      await restarted.dispose();
    });

    test('a message that never got a reply', () async {
      rig = await Rig.create(script: [replies('after the tap')]);
      await rig.store.append(
        NewAiMessage(
          conversationId: rig.conv.id,
          role: AiMessageRole.user,
          parts: const [TextPart('hi')],
        ),
      );
      final restarted = rig.newDriver();
      expect(await restarted.inspect(), isA<NeedsUserTap>());
      expect(restarted.turnState, TurnState.idle);
      expect(rig.runner.runs, 0);
      await restarted.dispose();
    });
  });

  test('pending card after restart acts only on tap', () async {
    rig = await Rig.create(script: [replies('done')]);
    final cards = await rig.seedRound(['write_a'], confirm: true);
    expect(cardStates(cards), ['write_a:pending']);
    final callId = cards.single.parts.whereType<ToolCallPart>().single.id;

    final restarted = rig.newDriver();
    expect(await restarted.inspect(), isA<AwaitConfirms>());
    expect(restarted.turnState, TurnState.awaitingConfirm);
    expect(rig.tool('write_a').runs, isEmpty);
    expect(rig.runner.runs, 0);

    // A Retry does not answer the card for the user.
    await ((await restarted.retry()) as DriverStarted).done;
    expect(cardStates(await rig.cards()), ['write_a:pending']);
    expect(rig.tool('write_a').runs, isEmpty);

    expect(await restarted.allow(callId), CardAnswer.accepted);
    await restarted.inFlight;
    expect(rig.tool('write_a').runs, hasLength(1));
    expect(rig.runner.runs, 1);
    await restarted.dispose();
  });

  group('D6 restart recovery for mixed and pending-only rounds', () {
    test('[A allowed, B pending] at restart skips both as interrupted and '
        'refuses Allow on B with zero runs', () async {
      rig = await Rig.create(
        permission: AiPermission.ask,
        script: [replies('recovered')],
      );
      final cards = await rig.seedRound(['write_a', 'write_b'], confirm: true);
      await rig.store.resolveConfirm(
        cards[0].id,
        ConfirmStatus.allowed,
        approvalHash: callHash(callOf(cards[0])!),
      );
      expect(cardStates(await rig.cards()), [
        'write_a:allowed',
        'write_b:pending',
      ]);

      final restarted = rig.newDriver(recoveryPending: true);
      expect(await restarted.recoverAfterRestart(), isTrue);

      final after = await rig.cards();
      expect(cardStates(after), ['write_a:skipped', 'write_b:skipped']);
      expect(resultText(after[0]), interruptedSkippedText);
      expect(resultText(after[1]), interruptedSkippedText);
      expect(confirmOf(after[0])?.reason, 'interrupted');
      expect(confirmOf(after[1])?.reason, 'interrupted');

      // Allowing B is impossible/refused and runs nothing.
      expect(
        await restarted.allow(callOf(cards[1])!.id),
        CardAnswer.notPending,
      );
      expect(rig.tool('write_a').runs, isEmpty);
      expect(rig.tool('write_b').runs, isEmpty);
      expect(rig.runner.runs, 0);

      // Retry asks the model once with zero old runs.
      await ((await restarted.retry()) as DriverStarted).done;
      expect(rig.tool('write_a').runs, isEmpty);
      expect(rig.tool('write_b').runs, isEmpty);
      expect(rig.runner.runs, 1);
      await restarted.dispose();
    });

    test(
      '[A pending, B pending] at restart stays untouched and Allow works',
      () async {
        rig = await Rig.create(
          permission: AiPermission.ask,
          script: [replies('done')],
        );
        final cards = await rig.seedRound([
          'write_a',
          'write_b',
        ], confirm: true);
        expect(cardStates(cards), ['write_a:pending', 'write_b:pending']);

        final restarted = rig.newDriver(recoveryPending: true);
        expect(await restarted.recoverAfterRestart(), isTrue);

        expect(cardStates(await rig.cards()), [
          'write_a:pending',
          'write_b:pending',
        ]);
        expect(
          await restarted.allow(callOf(cards[0])!.id),
          CardAnswer.accepted,
        );
        await restarted.inFlight;
        expect(
          await restarted.allow(callOf(cards[1])!.id),
          CardAnswer.accepted,
        );
        await restarted.inFlight;

        expect(rig.tool('write_a').runs, hasLength(1));
        expect(rig.tool('write_b').runs, hasLength(1));
        expect(rig.runner.runs, 1);
        await restarted.dispose();
      },
    );
  });

  group('F1 fail-closed startup recovery', () {
    for (final failSkipAt in [0, 1]) {
      test('skip #$failSkipAt failure at open blocks old runs; Retry recovers '
          'when store is healthy (zero old runs, one model request)', () async {
        rig = await Rig.create(
          permission: AiPermission.auto,
          script: [replies('recovered')],
        );
        await rig.seedRound(['write_a', 'write_b']);
        final store = _SwitchableRecoveryStore(
          rig.store,
          failSkipAt: failSkipAt,
        );
        var recoveredCallbacks = 0;
        final driver = rig.newDriver(
          store: store,
          recoveryPending: true,
          onRecovered: () => recoveredCallbacks++,
        );

        expect(await driver.recoverAfterRestart(), isFalse);
        expect(driver.turnState, TurnState.error);
        expect(driver.lastView, internalErrorView);
        expect(recoveredCallbacks, 0);

        // While store still fails, Retry fails closed with internalErrorView.
        await ((await driver.retry()) as DriverStarted).done;
        expect(driver.turnState, TurnState.error);
        expect(driver.lastView, internalErrorView);
        expect(rig.tool('write_a').runs, isEmpty);
        expect(rig.tool('write_b').runs, isEmpty);
        expect(rig.runner.runs, 0);
        expect(recoveredCallbacks, 0);

        // Store healthy again: Retry runs recovery first, skips both as
        // interrupted, executes zero old calls, and makes one model request.
        store.healthy = true;
        await ((await driver.retry()) as DriverStarted).done;
        expect(rig.tool('write_a').runs, isEmpty);
        expect(rig.tool('write_b').runs, isEmpty);
        expect(rig.runner.runs, 1);
        expect(recoveredCallbacks, 1);
        final after = await rig.cards();
        expect(cardStates(after), ['write_a:skipped', 'write_b:skipped']);
        expect(resultText(after[0]), interruptedSkippedText);
        expect(resultText(after[1]), interruptedSkippedText);
        expect(driver.turnState, TurnState.idle);
        await driver.dispose();
      });

      test('skip #$failSkipAt failure at open on [A allowed, B pending] gates '
          'Allow and Deny until healthy (zero old runs)', () async {
        rig = await Rig.create(
          permission: AiPermission.ask,
          script: [replies('never')],
        );
        final cards = await rig.seedRound([
          'write_a',
          'write_b',
        ], confirm: true);
        await rig.store.resolveConfirm(
          cards[0].id,
          ConfirmStatus.allowed,
          approvalHash: callHash(callOf(cards[0])!),
        );
        final callB = callOf(cards[1])!;
        final store = _SwitchableRecoveryStore(
          rig.store,
          failSkipAt: failSkipAt,
        );
        var recoveredCallbacks = 0;
        final driver = rig.newDriver(
          store: store,
          recoveryPending: true,
          onRecovered: () => recoveredCallbacks++,
        );

        expect(await driver.recoverAfterRestart(), isFalse);
        expect(driver.turnState, TurnState.error);
        expect(driver.lastView, internalErrorView);
        expect(recoveredCallbacks, 0);

        // While store still fails, Allow and Deny both fail closed.
        expect(await driver.allow(callB.id), CardAnswer.notPending);
        expect(driver.turnState, TurnState.error);
        expect(driver.lastView, internalErrorView);
        expect(await driver.deny(callB.id), CardAnswer.notPending);
        expect(driver.turnState, TurnState.error);
        expect(driver.lastView, internalErrorView);
        expect(rig.tool('write_a').runs, isEmpty);
        expect(rig.tool('write_b').runs, isEmpty);
        expect(rig.runner.runs, 0);

        // Store healthy again: Allow runs recovery first, skips both cards
        // as interrupted, returns notPending, zero runs, zero model calls.
        store.healthy = true;
        expect(await driver.allow(callB.id), CardAnswer.notPending);
        await driver.inFlight;
        expect(rig.tool('write_a').runs, isEmpty);
        expect(rig.tool('write_b').runs, isEmpty);
        expect(rig.runner.runs, 0);
        expect(recoveredCallbacks, 1);
        final after = await rig.cards();
        expect(cardStates(after), ['write_a:skipped', 'write_b:skipped']);
        expect(resultText(after[0]), interruptedSkippedText);
        expect(resultText(after[1]), interruptedSkippedText);
        expect(confirmOf(after[0])?.reason, 'interrupted');
        expect(confirmOf(after[1])?.reason, 'interrupted');
        expect(driver.turnState, TurnState.idle);
        await driver.dispose();
      });
    }

    test(
      'snapshot failure at open stays fail-closed until store recovers',
      () async {
        rig = await Rig.create(
          permission: AiPermission.auto,
          script: [replies('recovered')],
        );
        await rig.seedRound(['write_a']);
        final store = _SwitchableRecoveryStore(rig.store, failSnapshot: true);
        final driver = rig.newDriver(store: store, recoveryPending: true);

        expect(await driver.recoverAfterRestart(), isFalse);
        expect(driver.turnState, TurnState.error);
        expect(driver.lastView, internalErrorView);

        store.healthy = true;
        await ((await driver.retry()) as DriverStarted).done;
        expect(rig.tool('write_a').runs, isEmpty);
        expect(cardStates(await rig.cards()), ['write_a:skipped']);
        expect(rig.runner.runs, 1);
        await driver.dispose();
      },
    );

    test(
      'recovery quarantines an open row missing its ToolCallPart (state move '
      'only, parts unchanged) and stays fail-closed on close failure',
      () async {
        rig = await Rig.create(permission: AiPermission.auto);
        await rig.store.append(
          NewAiMessage(
            conversationId: rig.conv.id,
            role: AiMessageRole.user,
            parts: const [TextPart('go')],
          ),
        );
        await rig.store.append(
          NewAiMessage(
            conversationId: rig.conv.id,
            role: AiMessageRole.assistant,
            state: AiMessageState.complete,
            parts: const [TextPart('x')],
            installId: 'plug',
            installGeneration: 1,
            pluginVersion: 3,
            model: 'm1',
          ),
        );
        // Corrupt allowed tool row with no ToolCallPart.
        final corrupt = await rig.store.append(
          NewAiMessage(
            conversationId: rig.conv.id,
            role: AiMessageRole.tool,
            state: AiMessageState.allowed,
            parts: const [TextPart('orphan')],
          ),
        );

        final failStore = _SwitchableRecoveryStore(rig.store, failClose: true);
        final driver = rig.newDriver(store: failStore, recoveryPending: true);
        expect(await driver.recoverAfterRestart(), isFalse);
        expect(driver.turnState, TurnState.error);
        expect(driver.lastView, internalErrorView);
        expect(
          (await rig.cards())
              .singleWhere((c) => c.id == corrupt.message.id)
              .state,
          AiMessageState.allowed,
        );

        // Once healthy, recovery quarantines the corrupt row: state moves to
        // skipped while parts stay unchanged.
        failStore.healthy = true;
        expect(await driver.recoverAfterRestart(), isTrue);
        final quarantined = (await rig.cards()).singleWhere(
          (c) => c.id == corrupt.message.id,
        );
        expect(quarantined.state, AiMessageState.skipped);
        expect(quarantined.parts, const [TextPart('orphan')]);
        await driver.dispose();
      },
    );

    for (final reconstruct in [false, true]) {
      test(
        'R1 combined case: malformed allowed A + valid pending B failing on B '
        'rolls back A, keeps recovery pending, and Allow B '
        '${reconstruct ? 'after reconstruction' : 'on same driver'} closes B '
        'interrupted with zero runs',
        () async {
          rig = await Rig.create(
            permission: AiPermission.ask,
            script: [replies('never')],
          );
          await rig.store.append(
            NewAiMessage(
              conversationId: rig.conv.id,
              role: AiMessageRole.user,
              parts: const [TextPart('go')],
            ),
          );
          final callB = ToolCallPart.parsed(
            id: 't1-r1-1',
            name: 'write_b',
            args: const {},
          );
          await rig.store.append(
            NewAiMessage(
              conversationId: rig.conv.id,
              role: AiMessageRole.assistant,
              state: AiMessageState.complete,
              parts: [const TextPart('x'), callB],
              installId: 'plug',
              installGeneration: 1,
              pluginVersion: 3,
              model: 'm1',
            ),
          );
          // A comes first: malformed allowed row with no ToolCallPart.
          final rowA = await rig.store.append(
            NewAiMessage(
              conversationId: rig.conv.id,
              role: AiMessageRole.tool,
              state: AiMessageState.allowed,
              parts: const [TextPart('orphan')],
            ),
          );
          // B comes second: valid pending write card.
          final rowB = await rig.store.append(
            NewAiMessage(
              conversationId: rig.conv.id,
              role: AiMessageRole.tool,
              state: AiMessageState.pending,
              parts: [
                callB,
                ConfirmPart(callId: callB.id, status: ConfirmStatus.pending),
              ],
            ),
          );

          final store = _SwitchableRecoveryStore(
            rig.store,
            failSkipCardId: rowB.message.id,
          );
          var recoveredCallbacks = 0;
          final driver = rig.newDriver(
            store: store,
            recoveryPending: true,
            onRecovered: () => recoveredCallbacks++,
          );

          // Recovery fails while closing B: transaction must roll back A's
          // state-only quarantine too so nothing changed.
          expect(await driver.recoverAfterRestart(), isFalse);
          expect(driver.turnState, TurnState.error);
          expect(driver.lastView, internalErrorView);
          expect(recoveredCallbacks, 0);

          final mid = await rig.cards();
          final midA = mid.singleWhere((c) => c.id == rowA.message.id);
          final midB = mid.singleWhere((c) => c.id == rowB.message.id);
          expect(midA.state, AiMessageState.allowed);
          expect(midA.parts, const [TextPart('orphan')]);
          expect(midB.state, AiMessageState.pending);

          // Storage becomes healthy; try Allow on B either on the same driver
          // or on a freshly reconstructed driver (as after another restart).
          store.healthy = true;
          final target = reconstruct
              ? rig.newDriver(recoveryPending: true)
              : driver;
          if (reconstruct) await driver.dispose();

          expect(await target.allow(callB.id), CardAnswer.notPending);
          await target.inFlight;
          expect(rig.tool('write_b').runs, isEmpty);
          expect(rig.runner.runs, 0);

          final after = await rig.cards();
          final afterA = after.singleWhere((c) => c.id == rowA.message.id);
          final afterB = after.singleWhere((c) => c.id == rowB.message.id);
          expect(afterA.state, AiMessageState.skipped);
          expect(afterA.parts, const [TextPart('orphan')]);
          expect(afterB.state, AiMessageState.skipped);
          expect(resultText(afterB), interruptedSkippedText);
          expect(confirmOf(afterB)?.reason, 'interrupted');
          await target.dispose();
        },
      );
    }

    test('R2 stop cleanup waits behind pending recovery and cannot erase D6 '
        'evidence before storage recovers', () async {
      rig = await Rig.create(
        permission: AiPermission.ask,
        script: [replies('never')],
      );
      final cards = await rig.seedRound(['write_a', 'write_b'], confirm: true);
      await rig.store.resolveConfirm(
        cards[0].id,
        ConfirmStatus.allowed,
        approvalHash: callHash(callOf(cards[0])!),
      );
      final callB = callOf(cards[1])!;
      final store = _SwitchableRecoveryStore(
        rig.store,
        failSkipCardId: cards[1].id,
        failTransitionOnCardId: cards[1].id,
      );
      final driver = rig.newDriver(store: store, recoveryPending: true);

      expect(await driver.recoverAfterRestart(), isFalse);
      // Stop while recovery fails must not skip A with bare stoppedByUserText.
      await driver.stop();
      expect(driver.turnState, TurnState.error);
      expect(driver.lastView, internalErrorView);
      expect(cardStates(await rig.cards()), [
        'write_a:allowed',
        'write_b:pending',
      ]);

      // Storage healthy: Allow B closes both as interrupted, zero runs.
      store.healthy = true;
      expect(await driver.allow(callB.id), CardAnswer.notPending);
      await driver.inFlight;
      expect(rig.tool('write_a').runs, isEmpty);
      expect(rig.tool('write_b').runs, isEmpty);
      final after = await rig.cards();
      expect(cardStates(after), ['write_a:skipped', 'write_b:skipped']);
      expect(resultText(after[1]), interruptedSkippedText);
      expect(confirmOf(after[1])?.reason, 'interrupted');
      await driver.dispose();
    });

    test('a card already skipped with reason interrupted is a barrier in '
        'haltedRoundSkip so a remaining allowed sibling never runs', () async {
      rig = await Rig.create(
        permission: AiPermission.auto,
        script: [replies('recovered')],
      );
      final cards = await rig.seedRound(['write_a', 'write_b']);
      // Simulate partial recovery: write_a skipped as interrupted, write_b
      // still allowed.
      await rig.store.transition(
        cards[0].id,
        from: AiMessageState.allowed,
        to: AiMessageState.skipped,
        parts: skippedParts(
          cards[0],
          callOf(cards[0])!,
          interruptedSkippedText,
          reason: 'interrupted',
        ),
      );

      // Even a driver without recoveryPending must honor the barrier.
      final driver = rig.newDriver();
      await ((await driver.retry()) as DriverStarted).done;
      expect(rig.tool('write_b').runs, isEmpty);
      expect(cardStates(await rig.cards()), [
        'write_a:skipped',
        'write_b:skipped',
      ]);
      expect(resultText((await rig.cards())[1]), interruptedSkippedText);
      expect(rig.runner.runs, 1);
      await driver.dispose();
    });
  });
}
