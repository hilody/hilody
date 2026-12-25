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
import 'package:hilody/src/ai/state/ai_skill_providers.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_skill.dart';
import 'package:hilody/src/ai/state/chat_view/composer_view.dart';
import 'package:hilody/src/ai/state/skill_ops.dart';
import 'package:hilody/src/ai/state/store_skill_providers.dart';

import '../../../support/async_settle.dart';
import '../../domain/tools/fake_tool_env.dart';
import '../../support/store_skill_packs.dart';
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
    t = await ChatHarness.create(makeStore: (db) => store = _GatedStore(db));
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

  /// A send held after its message was prepared, [meanwhile] run, released.
  Future<void> sendDuring(void Function() meanwhile) async {
    final gate = store.holdPrepared = Completer<void>();
    final sending = t.sendAndWait('hi');
    await pumpEventQueue();
    meanwhile();
    gate.complete();
    await sending;
  }

  test('an accepted send carries the skill and keeps it chosen', () async {
    final id = await pick('DJ');
    watchActive();
    await t.sendAndWait('hi');
    expect((await sentSkills()).single!.id, id);
    expect(choice(), SkillChoice.skill(id));

    // The next one follows without a new pick.
    await t.sendAndWait('again');
    expect([for (final s in await sentSkills()) s?.id], [id, id]);
  });

  test('the sent skill stays on screen through the send', () async {
    await t.sendAndWait('first');
    choices().remove(openId());
    final id = await makeSkill('DJ');
    final seen = <String?>[];
    final sub = t.container.listen(composerSkillProvider, (_, next) {
      seen.add(next.value?.name);
    });
    addTearDown(sub.close);
    choices().choose(openId(), SkillChoice.skill(id));
    await activeName();
    seen.clear();

    await t.sendAndWait('hi');
    await pumpEventQueue();

    expect(seen, everyElement('DJ'));
    expect(await activeName(), 'DJ');
  });

  test('a skill removed while the message is prepared stays removed', () async {
    await pick('DJ');
    await sendDuring(() => choices().choose(openId(), SkillChoice.none));
    expect((await sentSkills()).single!.name, 'DJ');
    expect(choice(), SkillChoice.none);
  });

  test('a skill picked while the message is prepared stays picked', () async {
    await pick('DJ');
    final other = await makeSkill('Other');
    await sendDuring(
      () => choices().choose(openId(), SkillChoice.skill(other)),
    );
    expect((await sentSkills()).single!.name, 'DJ');
    expect(choice(), SkillChoice.skill(other));
  });

  test('a choice made before the send opened the chat is kept', () async {
    final chat = openId();
    final id = await pick('DJ');
    t.container.invalidate(chatSessionProvider); // nothing open after a launch

    await t.sendAndWait('hi');

    expect(openId(), chat);
    expect((await sentSkills()).single!.id, id);
    expect(choice(), SkillChoice.skill(id));
  });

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

  test('a send ends when no screen listens and the store changes', () async {
    await pick('DJ');
    await t.sendAndWait('hi');
    choices().remove(openId());
    t.sessionListener.close();
    final gate = store.holdSkill = Completer<void>();

    final sending = t.session.send('again');
    await pumpEventQueue();
    await store.rename(openId(), 'Renamed');
    await pumpEventQueue();
    gate.complete();

    final sent = await sending.timeout(const Duration(seconds: 5));
    await (sent as SendSent).done;
    expect((await sentSkills()).last!.name, 'DJ');
  });

  test('without a choice the skill follows a new message', () async {
    final id = await makeSkill('DJ');
    watchActive();
    expect(await activeName(), isNull);
    await store.append(
      NewAiMessage(
        conversationId: openId(),
        role: AiMessageRole.user,
        parts: [
          SkillPart(source: SkillSource.user, id: id, name: 'DJ', tools: null),
        ],
      ),
    );
    await pumpEventQueue();
    expect(await activeName(), 'DJ');
  });

  test('a failed title write does not lose the choice', () async {
    store.failTitle = true;
    await t.sendAndWait('hi');
    expect(choice(), SkillChoice.none);
  });

  test('a new chat that reuses the empty one has no choice', () async {
    final chat = openId();
    await pick('DJ');
    expect(await t.session.newConversation(), chat);
    expect(choice(), isNull);

    await pick('Two');
    t.container.invalidate(chatSessionProvider);
    expect(await t.session.newConversation(), chat);
    expect(choice(), isNull);
  });

  test('deleting chats drops their choices', () async {
    final first = openId();
    await pick('DJ');
    await t.session.delete(first);
    expect(t.container.read(composerSkillOverridesProvider), isEmpty);

    await pick('Two');
    await t.session.deleteAll();
    expect(t.container.read(composerSkillOverridesProvider), isEmpty);
  });

  test('a removed skill is back after a restart, a deleted one not', () async {
    final id = await pick('DJ');
    watchActive();
    await t.sendAndWait('hi');
    choices().choose(openId(), SkillChoice.none);
    expect(await activeName(), isNull);

    t.container.invalidate(composerSkillOverridesProvider);
    expect(await activeName(), 'DJ');

    final skill = (await t.container.read(aiSkillsProvider.future)).single;
    await t.container
        .read(skillOpsProvider)
        .delete(id, expectedUpdatedAt: skill.updatedAt);
    await pumpEventQueue();
    expect(await activeName(), isNull);
    await t.sendAndWait('again');
    expect((await sentSkills()).last, isNull);
  });

  test('a skill of another source is not the user skill of that id', () async {
    final id = await makeSkill('DJ');
    await store.append(
      NewAiMessage(
        conversationId: openId(),
        role: AiMessageRole.user,
        parts: [
          SkillPart(source: SkillSource.store, id: id, name: 'DJ', tools: null),
        ],
      ),
    );
    watchActive();
    expect(await activeName(), isNull);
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

  test('a loading skill is not no skill and the send waits', () async {
    await pick('DJ');
    await t.sendAndWait('hi');
    choices().remove(openId());
    final gate = store.holdSkill = Completer<void>();
    watchActive();
    await pumpEventQueue();
    expect(shown(), isA<AsyncLoading<AiSkill?>>());

    var done = false;
    final sending = t.sendAndWait('again').then((_) => done = true);
    await pumpEventQueue();
    expect(done, isFalse);
    gate.complete();
    await sending;
    expect((await sentSkills()).last!.name, 'DJ');
  });

  test(
    'after a failed read a send shows the skill, the next takes it',
    () async {
      await pick('DJ');
      await t.sendAndWait('hi');
      choices().remove(openId());
      watchActive();
      store.failSkill = true;

      expect(await t.session.send('again'), isA<SendFailed>());
      expect(await sentSkills(), hasLength(1));
      await until(() => shown().hasError);

      store.failSkill = false;
      expect(await t.session.send('again'), isA<SendFailed>());
      expect(await sentSkills(), hasLength(1));
      expect(await activeName(), 'DJ');

      await t.sendAndWait('again');
      expect((await sentSkills()).last!.name, 'DJ');
    },
  );

  test('nothing can be sent while the skill is read', () async {
    await pick('DJ');
    await t.sendAndWait('hi');
    choices().remove(openId());
    final gate = store.holdSkill = Completer<void>();
    final view = t.container.listen(composerViewProvider, (_, _) {});
    addTearDown(view.close);
    await pumpEventQueue();
    expect(view.read().canSend, isFalse);
    expect(view.read().promptChipsEnabled, isFalse);

    gate.complete();
    await until(() => view.read().canSend);
    expect(view.read().promptChipsEnabled, isTrue);
  });

  test('a skill list still being read is not "no skill"', () async {
    choices().choose(openId(), SkillChoice.skill(await makeSkill('DJ')));
    // Nothing read the list before: its first read is still on its way.
    final shown = t.container.listen(composerSkillProvider, (_, _) {});
    addTearDown(shown.close);
    expect(shown.read(), isA<AsyncLoading<AiSkill?>>());
    await until(() => shown.read().value?.name == 'DJ');
  });

  test('a failed skill list sends nothing and is read again', () async {
    final db = t.h.db;
    final id = await makeSkill('DJ');
    choices().choose(openId(), SkillChoice.skill(id));
    await db.customStatement('ALTER TABLE ai_skills RENAME TO gone');

    expect(await t.session.send('hi'), isA<SendFailed>());
    expect(await sentSkills(), isEmpty);

    await db.customStatement('ALTER TABLE gone RENAME TO ai_skills');
    expect(await t.session.send('hi'), isA<SendFailed>());
    expect(await sentSkills(), isEmpty);
    await t.sendAndWait('hi');
    expect((await sentSkills()).single!.name, 'DJ');
  });

  test('the short version resend carries the skill', () async {
    await t.dispose();
    t = await ChatHarness.create(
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
