import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/permission.dart';

import '../../support/async_settle.dart';
import '../support/engine_defaults.dart';
import 'chat_harness.dart';

void main() {
  late ChatHarness t;

  setUp(
    () async => t = await ChatHarness.create(
      core: engineCore,
      toolProviders: engineTools,
    ),
  );
  tearDown(() async => t.dispose());

  int openId() => t.session.state.conversationId!;

  test('switchModel binds the model; the next send uses it', () async {
    await t.session.newConversation();
    await t.session.switchModel('my-model');
    expect((await t.store.conversation(openId()))!.model, 'my-model');

    await t.sendAndWait('hi');

    expect(t.engine.inputs.single['model'], 'my-model');
    final assistant = (await t.store.messages(openId())).last.message;
    expect(assistant.model, 'my-model');
  });

  test('switchModel stops the running turn first', () async {
    t.engine.rounds.add(const ScriptedRound(untilCancelled: true));
    expect(t.engine.streamRequests, isEmpty);
    await t.session.send('go');
    await until(
      () => t.engine.streamRequests.isNotEmpty,
      what: 'the turn to reach the engine',
    );

    await t.session.switchModel('other');

    final assistant = (await t.store.messages(openId())).last.message;
    expect(assistant.state, AiMessageState.stopped);
    expect(t.session.state.turnState, TurnState.idle);
  });

  test('read-only denies the pending write at once', () async {
    await t.session.newConversation();
    t.engine.rounds.add(
      ScriptedRound.calls([
        {
          'name': 'create_playlist',
          'args': {'name': 'Trip', 'trackIds': <int>[]},
        },
      ]),
    );
    await t.sendAndWait('make it');
    expect(t.session.state.turnState, TurnState.awaitingConfirm);

    await t.session.setPermission(AiPermission.readOnly);

    final card = (await t.store.messages(openId())).last.message;
    expect(card.state, AiMessageState.skipped);
    expect(t.session.state.turnState, isNot(TurnState.awaitingConfirm));
    expect(
      (await t.store.conversation(openId()))!.permission,
      AiPermission.readOnly,
    );
  });
}
