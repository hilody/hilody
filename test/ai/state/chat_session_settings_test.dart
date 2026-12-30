import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_conversation.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/state/ai_settings_providers.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/ai/state/chat_session_env.dart';

import '../../support/async_settle.dart';
import 'chat_harness.dart';

void main() {
  late ChatHarness t;

  setUp(() async => t = await ChatHarness.create());
  tearDown(() async => t.dispose());

  int openId() => t.session.state.conversationId!;

  test('the loop plugin carries the reply limit and the host', () async {
    await t.dispose();
    t = await ChatHarness.create(
      manifest: (m) {
        (m['config']! as Map<String, Object?>)['maxOutputTokens'] = {
          'title': 'Max',
          'mode': 'input',
          'format': 'integer',
        };
      },
    );
    await t.h.config.setValue(t.installId, 'maxOutputTokens', 512);
    final id = await t.session.newConversation();
    final env = Provider(SessionEnvironment.new);

    final plugin = await t.container
        .read(env)
        .plugin((await t.store.conversation(id))!);

    expect(plugin!.maxOutputTokens, 512);
    expect(plugin.host, 'api.example.com');
  });

  test('the loop settings follow the group switches and the prompt', () async {
    final env = t.container.read(Provider(SessionEnvironment.new));
    await t.container
        .read(aiToolGroupProvider(AiToolGroup.lyrics).notifier)
        .set(false);
    await t.container.read(aiInstructionsProvider.notifier).set('Be short');
    t.container.read(aiPlayContextLabelProvider.notifier).set('Trợ lý');

    final settings = await env.settings();

    expect(settings.groupEnabled(AiToolGroup.lyrics), isFalse);
    expect(settings.groupEnabled(AiToolGroup.queue), isTrue);
    expect(settings.instructions, 'Be short');
    expect(env.toolEnv.playContextLabel, 'Trợ lý');
  });

  test('the loop plugin takes the chat model, and only its install', () async {
    final id = await t.session.newConversation();
    final env = t.container.read(Provider(SessionEnvironment.new));
    Future<AiConversation> chat() async => (await t.store.conversation(id))!;
    final bound = await chat();
    Future<void> bind({required int? generation, String? model}) =>
        t.store.bind(
          id,
          installId: t.installId,
          installGeneration: generation,
          model: model,
        );

    await bind(generation: bound.installGeneration);
    expect((await env.plugin(await chat()))!.model, 'gemini-2.5-flash');
    await bind(generation: bound.installGeneration, model: 'own-model');
    expect((await env.plugin(await chat()))!.model, 'own-model');
    await bind(generation: bound.installGeneration! + 1, model: 'own-model');
    expect(await env.plugin(await chat()), isNull);
  });

  test('an empty open conversation is reused by newConversation', () async {
    final first = await t.session.newConversation();
    expect(await t.session.newConversation(), first);
    await t.sendAndWait('hi');
    expect(await t.session.newConversation(), isNot(first));
  });

  test('a chat made with no plugin takes the one installed later', () async {
    await t.dispose();
    t = await ChatHarness.create(installed: false);
    final id = await t.session.newConversation();
    expect((await t.store.conversation(id))!.installId, isNull);

    await t.installPlugin();
    await t.configure();
    await until(
      () async => (await t.store.conversation(id))!.installId != null,
    );

    expect((await t.store.conversation(id))!.installId, t.installId);
    await t.sendAndWait('hi');
    final roles = [
      for (final m in await t.store.messages(id, limit: 10)) m.message.role,
    ];
    expect(roles.first, AiMessageRole.user, reason: 'no switch line');
  });

  test('opening an unbound chat binds it', () async {
    final conversation = await t.store.create(
      title: '',
      permission: AiPermission.ask,
    );
    await t.session.open(conversation.id);
    final bound = (await t.store.conversation(conversation.id))!;
    expect(bound.installId, t.installId);
  });

  test('opening a chat whose plugin was removed leaves it as it is', () async {
    final conversation = await t.store.create(
      title: '',
      permission: AiPermission.ask,
      installId: 'removed',
      installGeneration: 1,
    );
    await t.session.open(conversation.id);
    final kept = (await t.store.conversation(conversation.id))!;
    expect(kept.installId, 'removed');
    expect(await t.store.messages(conversation.id), isEmpty);
  });

  test('a new conversation takes the plugin and its model', () async {
    final id = await t.session.newConversation();
    final c = (await t.store.conversation(id))!;
    expect(c.installId, t.installId);
    expect(c.installGeneration, isNotNull);
    expect(c.model, 'gemini-2.5-flash');
  });

  test('switchModel binds the model; the next send uses it', () async {
    await t.session.newConversation();
    await t.session.switchModel('my-model');
    expect((await t.store.conversation(openId()))!.model, 'my-model');

    await t.sendAndWait('hi');

    expect(t.standIn.requests.single.conversation.model, 'my-model');
  });

  test('switchModel stops the running turn first', () async {
    await t.session.newConversation();
    // The engine stops the turn inside runExclusive: the chat is rebound only
    // there.
    String? before;
    t.standIn.driverNow.beforeExclusive = () async =>
        before = (await t.store.conversation(openId()))!.model;

    await t.session.switchModel('other');

    expect(t.standIn.log, contains('runExclusive ${openId()}'));
    expect(before, 'gemini-2.5-flash');
    expect((await t.store.conversation(openId()))!.model, 'other');
  });

  test('switchPlugin refuses a plugin that is not installed', () async {
    await t.session.newConversation();
    expect(await t.session.switchPlugin('plugin-${'0' * 32}'), isFalse);
  });

  test('switching to the plugin the chat already has writes no line', () async {
    await t.session.newConversation();
    expect(await t.session.switchPlugin(t.installId), isTrue);
    expect(await t.store.latestSeq(openId()), 0);
  });

  test('rename sets the title for good; a blank title is ignored', () async {
    final id = await t.session.newConversation();
    await t.session.rename(id, '   ');
    expect((await t.store.conversation(id))!.title, '');

    await t.session.rename(id, ' Road trip ');
    await t.sendAndWait('a very different first message');

    final c = (await t.store.conversation(id))!;
    expect(c.title, 'Road trip');
    expect(c.titleAuto, isFalse);
  });

  test('read-only denies the pending write at once', () async {
    await t.session.newConversation();

    await t.session.setPermission(AiPermission.readOnly);

    expect(t.standIn.log, contains('applyPermission ${openId()}'));
    expect(
      (await t.store.conversation(openId()))!.permission,
      AiPermission.readOnly,
    );
  });
}
