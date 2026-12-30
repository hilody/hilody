import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/skills/store_skill.dart';
import 'package:hilody/src/ai/domain/variables/fill_issue.dart';
import 'package:hilody/src/ai/domain/variables/variable_catalog.dart';
import 'package:hilody/src/ai/state/chat_send.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_skill.dart';
import 'package:hilody/src/ai/state/skill_ops.dart';
import 'package:hilody/src/ai/state/store_skill_providers.dart';

import '../../support/store_skill_packs.dart';
import '../chat_harness.dart';

void main() {
  late ChatHarness t;

  /// The chat's model with a window of [context] tokens: 1.5 bytes each.
  Future<void> open(int context, {int? partsBytes}) async {
    t = await ChatHarness.create(
      manifest: (m) {
        final chat = m['chat']! as Map<String, Object?>;
        final models = chat['models']! as List<Object?>;
        (models.single! as Map<String, Object?>)['context'] = context;
      },
      makeStore: partsBytes == null
          ? null
          : (db) => ConversationStore(
              db,
              limits: ConversationStoreLimits(partsJsonBytes: partsBytes),
            ),
    );
    await t.session.newConversation();
  }

  tearDown(() => t.dispose());

  int id() => t.session.state.conversationId!;

  Future<void> pick(String instructions) async {
    final written = await t.container.read(skillOpsProvider).create((
      name: 'DJ',
      description: 'd',
      instructions: instructions,
      tools: null,
    ));
    t.container
        .read(composerSkillOverridesProvider.notifier)
        .choose(id(), SkillChoice.skill((written as SkillWritten).id));
  }

  Future<List<AiMessage>> stored() async => [
    for (final m in await t.store.messages(id(), limit: 10)) m.message,
  ];

  test('a skill switched off does not go with the next message', () async {
    await open(100000);
    await pick('Be a DJ.');
    await t.sendAndWait('hi');
    expect(skillOf((await stored()).first.parts), isNotNull);
    final skill = skillOf((await stored()).first.parts)!;

    // The chip of the next message follows the skill just sent.
    await t.container.read(skillOpsProvider).toggleSlash(skill.id, show: false);
    await t.sendAndWait('again');
    final users = [
      for (final m in await stored())
        if (m.role == AiMessageRole.user) m,
    ];
    expect(users, hasLength(2));
    expect(users.where((m) => skillOf(m.parts) != null), hasLength(1));
  });

  test('a skill with no tool goes out with the message', () async {
    await open(100000);
    final written = await t.container.read(skillOpsProvider).create((
      name: 'Talk',
      description: 'd',
      instructions: 'Only talk.',
      tools: const <String>[],
    ));
    t.container
        .read(composerSkillOverridesProvider.notifier)
        .choose(id(), SkillChoice.skill((written as SkillWritten).id));
    await t.sendAndWait('hi');
    expect(skillOf((await stored()).first.parts)!.tools, isEmpty);
  });

  Future<String> pickInstalled() async {
    await t.container.read(storeSkillRowsProvider).insert(storeSkillPack());
    final skill = storeSkillInstallId(storeSkillRepo, 'run');
    t.container
        .read(composerSkillOverridesProvider.notifier)
        .choose(id(), SkillChoice.skill(skill));
    return skill;
  }

  test('an installed skill goes out with its source and its tools', () async {
    await open(100000);
    final skill = await pickInstalled();
    await t.sendAndWait('hi');
    final part = skillOf((await stored()).first.parts)!;
    expect((part.source, part.id), (SkillSource.store, skill));
  });

  test('a failed installed list sends nothing and is read again', () async {
    await open(100000);
    await pickInstalled();
    final db = t.h.db;
    await db.customStatement('ALTER TABLE ai_store_skills RENAME TO gone');

    expect(await t.session.send('hi'), isA<SendFailed>());
    expect(await stored(), isEmpty);

    await db.customStatement('ALTER TABLE gone RENAME TO ai_store_skills');
    expect(await t.session.send('hi'), isA<SendFailed>());
    expect(await stored(), isEmpty);
    await t.sendAndWait('hi');
    expect(skillOf((await stored()).first.parts)!.name, 'Running');
  });

  Future<SendResult> refusedWith(VariableIssue issue) async {
    await pick('Be a DJ.');
    t.standIn.failure = SendMissingData([issue]);
    return t.session.send('hi');
  }

  test('a refusal of the skill variable is given its owner', () async {
    await open(100000);
    final result = await refusedWith(
      const VariableIssue(
        FillMissing(AiVariable.lyrics, 'none'),
        skillName: 'DJ',
      ),
    );
    final skill = (result as SendMissingData).skill!;
    expect((skill.conversationId, skill.name), (id(), 'DJ'));
  });

  test('a refusal of the field variable is given no owner', () async {
    await open(100000);
    final result = await refusedWith(
      const VariableIssue(FillMissing(AiVariable.lyrics, 'none')),
    );
    expect((result as SendMissingData).skill, isNull);
  });
}
