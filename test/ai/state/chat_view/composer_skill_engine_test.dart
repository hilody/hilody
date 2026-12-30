import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/skills/store_skill.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_skill.dart';
import 'package:hilody/src/ai/state/skill_ops.dart';
import 'package:hilody/src/ai/state/store_skill_providers.dart';

import '../../../support/async_settle.dart';
import '../../domain/tools/fake_tool_env.dart';
import '../../support/store_skill_packs.dart';
import '../../support/engine_defaults.dart';
import '../chat_harness.dart';

class _GatedStore extends ConversationStore {
  _GatedStore(super.db);

  /// Holds a send after it prepared its message.
  Completer<void>? holdPrepared;

  /// Holds or fails the read of the latest skill.
  Completer<void>? holdSkill;
  bool failSkill = false;

  bool failTitle = false;

  @override
  Future<bool> setAutoTitle(int id, String title) async {
    if (failTitle) throw StateError('no title write');
    return super.setAutoTitle(id, title);
  }

  @override
  Future<bool> hasUserMessage(int conversationId) async {
    await holdPrepared?.future;
    return super.hasUserMessage(conversationId);
  }

  @override
  Future<SkillPart?> latestUserSkill(
    int conversationId, {
    int? beforeSeq,
  }) async {
    await holdSkill?.future;
    if (failSkill) throw StateError('no skill read');
    return super.latestUserSkill(conversationId, beforeSeq: beforeSeq);
  }
}

void main() {
  late ChatHarness t;
  late _GatedStore store;

  setUp(() async {
    t = await ChatHarness.create(
      core: engineCore,
      toolProviders: engineTools,
      makeStore: (db) => store = _GatedStore(db),
    );
    await t.session.newConversation();
  });
  tearDown(() => t.dispose());

  int openId() => t.session.state.conversationId!;
  ComposerSkillOverrides choices() =>
      t.container.read(composerSkillOverridesProvider.notifier);
  SkillChoice? choice() =>
      t.container.read(composerSkillOverridesProvider)[openId()];

  Future<String> makeSkill(String name, {String? text}) async {
    final written = await t.container.read(skillOpsProvider).create((
      name: name,
      description: 'd',
      instructions: text ?? 'Instructions of $name',
      tools: null,
    ));
    return (written as SkillWritten).id;
  }

  Future<String> pick(String name, {String? text}) async {
    final id = await makeSkill(name, text: text);
    choices().choose(openId(), SkillChoice.skill(id));
    return id;
  }

  Future<List<SkillPart?>> sentSkills() async => [
    for (final m in await store.messages(openId(), limit: 100))
      if (m.message.role == AiMessageRole.user) skillOf(m.message.parts),
  ];

  /// Keeps the shown skill alive like a composer does.
  void watchActive() {
    final sub = t.container.listen(composerSkillProvider, (_, _) {});
    addTearDown(sub.close);
  }

  AsyncValue<AiSkill?> shown() => t.container.read(composerSkillProvider);

  Future<String?> activeName() async {
    await until(() => shown() is! AsyncLoading);
    return shown().value?.name;
  }

  test('a refused send that opened the chat keeps the choice', () async {
    final id = await pick('DJ', text: '{{now_playing}}');
    t.container.invalidate(chatSessionProvider);

    expect(await t.session.send('hi'), isA<SendMissingData>());
    expect(choice(), SkillChoice.skill(id));
    expect(await t.session.send('hi'), isA<SendMissingData>());
    expect(await sentSkills(), isEmpty);
  });

  test('a send while its chat is being deleted goes nowhere', () async {
    final chat = openId();
    await pick('DJ');
    await t.sendAndWait('hi');
    // The delete is stopping the turn; the chat is still the one on screen.
    final deleting = t.session.delete(chat);
    await Future<void>.value();
    expect(openId(), chat);
    final sending = t.session.send('again');
    await deleting;

    expect(await sending, isA<SendFailed>());
    expect(openId(), isNot(chat));
    expect(await sentSkills(), isEmpty);
    await t.sendAndWait('again');
    expect(await sentSkills(), [null]);
  });

  test(
    'an installed skill is chosen, followed and gone once removed',
    () async {
      final rows = t.container.read(storeSkillRowsProvider);
      await rows.insert(storeSkillPack());
      final id = storeSkillInstallId(storeSkillRepo, 'run');
      watchActive();
      choices().choose(openId(), SkillChoice.skill(id));
      expect(await activeName(), 'Running');
      await t.sendAndWait('hi');

      // The chip follows the sent message once the choice is forgotten.
      choices().remove(openId());
      await pumpEventQueue();
      expect(await activeName(), 'Running');

      await rows.update(storeSkillPack(version: 2), fromVersion: 1);
      await t.sendAndWait('again');
      expect(jsonEncode(t.engine.inputs.last['messages']), contains('v2'));

      await rows.delete(id);
      await pumpEventQueue();
      expect(await activeName(), isNull);
    },
  );

  test('the short version resend carries the skill', () async {
    await t.dispose();
    t = await ChatHarness.create(
      core: engineCore,
      toolProviders: engineTools,
      makeStore: (db) => store = _GatedStore(db),
      library: FakeLibrary(titles: {1: 'a' * 30000}),
      playback: FakePlayback(
        now: const NowPlayingSnapshot(
          trackId: 1,
          playing: true,
          index: 0,
          length: 1,
          positionMs: 0,
          durationMs: null,
        ),
      ),
    );
    await t.session.newConversation();
    await pick('Long', text: '{{title}}');

    final offer = await t.session.send('hi');
    expect((offer as SendOversize).skillName, 'Long');
    expect(offer.skill?.name, 'Long');
    expect(await sentSkills(), isEmpty);

    final sent = await t.session.send('hi', shortVersion: true);
    await (sent as SendSent).done;
    expect((await sentSkills()).single!.name, 'Long');
  });

  test('a retry after a restart sends the stored copy', () async {
    final id = await pick('DJ', text: 'Old words');
    t.engine.rounds.add(const ScriptedRound(output: 'not json'));
    await t.sendAndWait('hi');
    await t.h.db.customStatement(
      "UPDATE ai_skills SET instructions = 'New words' WHERE id = $id",
    );
    final chat = openId();
    t.container.invalidate(chatSessionProvider);
    await t.session.open(chat);

    await t.session.retry();
    await until(() => t.engine.inputs.length == 2);

    final wire = jsonEncode(t.engine.inputs.last['messages']);
    expect(wire, contains('Old words'));
    expect(wire, isNot(contains('New words')));
  });
}
