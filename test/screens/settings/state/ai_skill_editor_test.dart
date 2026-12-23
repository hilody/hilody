import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/skills/skill_validation.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool_registry.dart';
import 'package:hilody/src/ai/state/ai_settings_providers.dart';
import 'package:hilody/src/ai/state/ai_skill_providers.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/ai/state/skill_ops.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/screens/settings/state/ai_skill_editor.dart';

import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';

const _new = SkillEditorTarget.create();

void main() {
  late ProviderContainer c;
  late AppDatabase db;

  setUp(() {
    db = openTestDb();
    addTearDown(db.close);
    c = ProviderContainer.test(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      ],
    );
  });

  Future<String> add(
    String name, {
    String description = '',
    List<String>? tools,
  }) async {
    final written = await c.read(skillOpsProvider).create((
      name: name,
      description: description,
      instructions: 'Do it.',
      tools: tools,
    ));
    return (written as SkillWritten).id;
  }

  Future<SkillEditor> open(SkillEditorTarget target) async {
    c.listen(skillEditorProvider(target), (_, _) {});
    c.listen(skillEditorIssuesProvider(target), (_, _) {});
    c.listen(skillEditorToolsProvider(target), (_, _) {});
    await c.read(skillEditorProvider(target).future);
    return c.read(skillEditorProvider(target).notifier);
  }

  SkillEditorState state(SkillEditorTarget t) =>
      c.read(skillEditorProvider(t)).value!;
  List<SkillIssueKind> issues(SkillEditorTarget t) => [
    for (final i in c.read(skillEditorIssuesProvider(t))) i.kind,
  ];
  Future<List<AiSkill>> stored() => c.read(aiSkillStoreProvider).all();
  SkillToolRow row(SkillEditorTarget t, AiToolGroup g) =>
      c.read(skillEditorToolsProvider(t)).rows.singleWhere((r) => r.group == g);
  List<String> namesOf(AiToolGroup g) => [
    for (final t in c.read(aiToolRegistryProvider).all)
      if (t.group == g) t.name,
  ];
  AiToolGroup bigGroup() =>
      AiToolGroup.values.firstWhere((g) => namesOf(g).length > 1);

  test('a new skill: issues, dirty, save', () async {
    final editor = await open(_new);
    expect(state(_new).dirty, isFalse);
    expect(state(_new).tools, isNull);
    expect(issues(_new), [
      SkillIssueKind.nameEmpty,
      SkillIssueKind.instructionsEmpty,
    ]);
    expect(state(_new).canSave(c.read(skillEditorIssuesProvider(_new))), false);
    expect(await editor.save(), isA<SkillInvalid>());
    expect(await stored(), isEmpty);

    editor.setName('Mix');
    editor.setDescription('d' * skillDescriptionMaxChars);
    editor.setInstructions('{{input}}');
    expect(issues(_new), [SkillIssueKind.inputVariable]);
    editor.setInstructions('{{queue}}');
    expect(state(_new).dirty, isTrue);
    expect(state(_new).canSave(c.read(skillEditorIssuesProvider(_new))), true);
    expect(await editor.save(), isA<SkillWritten>());
    expect((await stored()).single.tools, isNull);
    expect(state(_new).dirty, isFalse);
    expect(state(_new).canSave(const []), isFalse);
  });

  test('two taps on save write once', () async {
    final editor = await open(_new);
    editor.setName('Mix');
    editor.setInstructions('x');
    final both = await Future.wait([editor.save(), editor.save()]);
    expect(both.first, isA<SkillWritten>());
    expect(both.last, isNull);
    expect(await editor.save(), isNull);
    expect(await stored(), hasLength(1));
  });

  test('an edit keeps the stored names in order when untouched', () async {
    final group = bigGroup();
    final kept = ['gone_tool', namesOf(group)[1]];
    final id = await add('a', tools: kept);
    final target = SkillEditorTarget.edit(id);
    final editor = await open(target);
    expect(state(target).dirty, isFalse);
    expect(issues(target), isEmpty);
    expect(row(target, group).choice, SkillToolChoice.part);
    expect(row(target, group).chosen, 1);
    expect(row(target, group).total, namesOf(group).length);
    expect(c.read(skillEditorToolsProvider(target)).unknown, ['gone_tool']);

    editor.setDescription('new');
    expect(await editor.save(), isA<SkillWritten>());
    expect((await stored()).single.tools, kept);
  });

  test('a group row adds or removes exactly its tools', () async {
    final group = bigGroup();
    final names = namesOf(group);
    final id = await add('a', tools: ['gone_tool', names[1]]);
    final target = SkillEditorTarget.edit(id);
    final editor = await open(target);

    editor.toggleGroup(group);
    expect(row(target, group).choice, SkillToolChoice.all);
    expect(state(target).tools, [
      'gone_tool',
      names[1],
      ...names.where((n) => n != names[1]),
    ]);
    editor.toggleGroup(group);
    expect(state(target).tools, ['gone_tool']);
    expect(row(target, group).choice, SkillToolChoice.none);
    editor.removeTool('gone_tool');
    expect(state(target).tools, isEmpty);
    expect(state(target).dirty, isTrue);
  });

  test('rows are the groups with tools, with their switch', () async {
    await c.read(aiToolGroupProvider(AiToolGroup.lyrics).notifier).set(false);
    await open(_new);
    final rows = c.read(skillEditorToolsProvider(_new)).rows;
    final registry = c.read(aiToolRegistryProvider);
    expect(rows.map((r) => r.group), [
      for (final g in AiToolGroup.values)
        if (registry.all.any((t) => t.group == g)) g,
    ]);
    expect(rows.where((r) => !r.enabled).map((r) => r.group), [
      AiToolGroup.lyrics,
    ]);
    expect(rows.map((r) => r.chosen), everyElement(0));
  });

  test('a group without tools has no row', () async {
    final bare = ProviderContainer.test(
      overrides: [
        aiToolRegistryProvider.overrideWithValue(AiToolRegistry(const [])),
        appDatabaseProvider.overrideWithValue(db),
      ],
    );
    bare.listen(skillEditorToolsProvider(_new), (_, _) {});
    await bare.read(skillEditorProvider(_new).future);
    expect(bare.read(skillEditorToolsProvider(_new)).rows, isEmpty);
  });

  test('every tool and no tool are stored apart', () async {
    final id = await add('a', tools: ['x']);
    final target = SkillEditorTarget.edit(id);
    final editor = await open(target);
    editor.setAllTools(true);
    expect(state(target).tools, isNull);
    expect(state(target).dirty, isTrue);
    editor.setAllTools(false);
    expect(state(target).tools, ['x']);
    expect(state(target).dirty, isFalse);

    final none = await open(_new);
    none.setName('b');
    none.setInstructions('x');
    none.setAllTools(false);
    expect(state(_new).dirty, isTrue);
    await none.save();
    expect((await stored()).last.tools, isEmpty);
  });

  test('a damaged tool list is saved as no tool', () async {
    final id = await add('a');
    await db.customStatement("UPDATE ai_skills SET tools_json = '{'");
    final target = SkillEditorTarget.edit(id);
    final editor = await open(target);
    expect(state(target).allTools, isFalse);
    expect(await editor.save(), isA<SkillWritten>());
    final skill = (await stored()).single;
    expect(skill.tools, isEmpty);
    expect(skill.toolsDamaged, isFalse);
  });

  test('a copy is prefilled with a free clipped name', () async {
    final long = 'n' * skillNameMaxChars;
    final id = await add(long, description: 'why', tools: ['x']);
    await add(clipSkillName(long, ' (copy)'));
    final target = SkillEditorTarget.copyOf(id, copySuffix: ' (copy)');
    final editor = await open(target);
    expect(state(target).name, clipSkillName(long, ' (copy) (2)'));
    expect(state(target).description, 'why');
    expect(state(target).instructions, 'Do it.');
    expect(state(target).tools, ['x']);
    expect(state(target).dirty, isTrue);
    expect(issues(target), isEmpty);
    // A copy has nothing of its own to delete, least of all its source.
    expect(await editor.delete(), isNull);
    expect(await editor.save(), isA<SkillWritten>());
    expect(await stored(), hasLength(3));
  });

  test('a copy of what is on screen', () async {
    final id = await add('a');
    final target = SkillEditorTarget.copyOf(
      id,
      copySuffix: ' (copy)',
      shown: (
        name: 'typed',
        description: '',
        instructions: 'new text',
        tools: const <String>[],
      ),
    );
    await open(target);
    expect(state(target).name, 'typed (copy)');
    expect(state(target).instructions, 'new text');
    expect(state(target).tools, isEmpty);
  });

  test('a refused save keeps what was typed', () async {
    final id = await add('a');
    await add('b');
    final target = SkillEditorTarget.edit(id);
    final editor = await open(target);
    editor.setInstructions('typed');

    editor.setName('B');
    expect(issues(target), [SkillIssueKind.duplicateName]);
    expect(await editor.save(), isA<SkillNameTaken>());
    expect(state(target).name, 'B');
    editor.setName('a2');

    // Changed elsewhere since the editor read it.
    await c.read(skillOpsProvider).edit(id, (
      name: 'other',
      description: '',
      instructions: 'theirs',
      tools: null,
    ), expectedUpdatedAt: state(target).updatedAt);
    await pumpEventQueue();
    expect(state(target).instructions, 'typed');
    expect(await editor.save(), isA<SkillStale>());
    expect(await editor.delete(), isA<SkillStale>());
    expect(state(target).name, 'a2');
    expect(state(target).dirty, isTrue);
    expect((await stored()).first.instructions, 'theirs');

    // Loading again takes the stored skill.
    c.invalidate(skillEditorProvider(target));
    await c.read(skillEditorProvider(target).future);
    expect(state(target).instructions, 'theirs');
  });

  test('a skill deleted meanwhile refuses the save', () async {
    final id = await add('a');
    final target = SkillEditorTarget.edit(id);
    final editor = await open(target);
    editor.setName('typed');
    await c
        .read(skillOpsProvider)
        .delete(id, expectedUpdatedAt: state(target).updatedAt);
    await pumpEventQueue();
    expect(await editor.save(), isA<SkillStale>());
    expect(state(target).name, 'typed');
    expect(await stored(), isEmpty);
  });

  test('a write that throws keeps the text and can be tried again', () async {
    final editor = await open(_new);
    editor.setName('Mix');
    editor.setInstructions('x');
    await db.customStatement('ALTER TABLE ai_skills RENAME TO gone');
    expect(await editor.save(), isNull);
    expect(state(_new).name, 'Mix');
    expect(state(_new).dirty, isTrue);
    await db.customStatement('ALTER TABLE gone RENAME TO ai_skills');
    expect(await editor.save(), isA<SkillWritten>());
  });

  test('delete removes the skill and leaves nothing to discard', () async {
    final id = await add('a');
    final target = SkillEditorTarget.edit(id);
    final editor = await open(target);
    editor.setName('typed');
    expect(await editor.delete(), isA<SkillWritten>());
    expect(state(target).dirty, isFalse);
    expect(await stored(), isEmpty);
    expect(await (await open(_new)).delete(), isNull);
  });

  test('a skill that is not there loads as none', () async {
    for (final target in [
      const SkillEditorTarget.edit('9'),
      const SkillEditorTarget.copyOf('9', copySuffix: ' (copy)'),
    ]) {
      await open(target);
      expect(c.read(skillEditorProvider(target)).value, isNull);
    }
  });
}
