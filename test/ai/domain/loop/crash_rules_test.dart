import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/loop/loop_driver.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';

import 'loop_fixtures.dart';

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
}
