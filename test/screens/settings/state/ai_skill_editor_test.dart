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

import '../../../ai/support/stand_in_tools.dart';
import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';

void main() {
  late SkillEditorTarget fresh;
  late ProviderContainer c;
  late AppDatabase db;

  setUp(() {
    fresh = SkillEditorTarget.create();
    db = openTestDb();
    addTearDown(db.close);
    c = ProviderContainer.test(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        aiToolRegistryProvider.overrideWithValue(
          AiToolRegistry(const [standInToolProvider]),
        ),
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
    final editor = await open(fresh);
    expect(state(fresh).dirty, isFalse);
    expect(state(fresh).tools, isNull);
    expect(issues(fresh), [
      SkillIssueKind.nameEmpty,
      SkillIssueKind.instructionsEmpty,
    ]);
    expect(
      state(fresh).canSave(c.read(skillEditorIssuesProvider(fresh))),
      false,
    );
    expect(await editor.save(), isA<SkillInvalid>());
    expect(await stored(), isEmpty);

    editor.setName('Mix');
    editor.setDescription('d' * skillDescriptionMaxChars);
    editor.setInstructions('{{input}}');
    expect(issues(fresh), [SkillIssueKind.inputVariable]);
    editor.setInstructions('{{queue}}');
    expect(state(fresh).dirty, isTrue);
    expect(
      state(fresh).canSave(c.read(skillEditorIssuesProvider(fresh))),
      true,
    );
    expect(await editor.save(), isA<SkillWritten>());
    expect((await stored()).single.tools, isNull);
    expect(state(fresh).dirty, isFalse);
    expect(state(fresh).canSave(const []), isFalse);
    // Its own name in the reloaded list is not "taken".
    await pumpEventQueue();
    await c.read(aiSkillsProvider.future);
    expect(issues(fresh), isEmpty);
  });

  test('two taps on save write once', () async {
    final editor = await open(fresh);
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
    final kept = ['gone_tool', namesOf(group)[1], 'gone_tool'];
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
    await open(fresh);
    final rows = c.read(skillEditorToolsProvider(fresh)).rows;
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
    bare.listen(skillEditorToolsProvider(fresh), (_, _) {});
    await bare.read(skillEditorProvider(fresh).future);
    expect(bare.read(skillEditorToolsProvider(fresh)).rows, isEmpty);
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

    final none = await open(fresh);
    none.setName('b');
    none.setInstructions('x');
    none.setAllTools(false);
    expect(state(fresh).dirty, isTrue);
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
    expect(state(target).dirty, isFalse);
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
    // The other editor's unsaved text would be lost with this one.
    expect(state(target).dirty, isTrue);
    expect(state(target).instructions, 'new text');
    expect(state(target).tools, isEmpty);
  });

  test('a copy gets a free name whatever the case and the spaces', () async {
    final id = await add('a');
    await add('A (Copy)');
    SkillDraft shown(String name) =>
        (name: name, description: '', instructions: 'x', tools: null);
    final target = SkillEditorTarget.copyOf(
      id,
      copySuffix: ' (copy)',
      shown: shown('  A'),
    );
    final editor = await open(target);
    expect(state(target).name, 'A (copy) (2)');
    expect(issues(target), isEmpty);
    editor.setName('A');
    expect(issues(target), [SkillIssueKind.duplicateName]);

    // Copied from the screen of a skill that is gone by now.
    final gone = SkillEditorTarget.copyOf(
      '99',
      copySuffix: ' (copy)',
      shown: shown('b'),
    );
    await open(gone);
    expect(state(gone).name, 'b (copy)');
  });

  test('each field alone makes the skill unsaved', () async {
    final id = await add('a');
    for (final change in <void Function(SkillEditor)>[
      (e) => e.setName('b'),
      (e) => e.setDescription('b'),
      (e) => e.setInstructions('b'),
      (e) => e.setAllTools(false),
    ]) {
      final target = SkillEditorTarget.edit(id);
      final editor = await open(target);
      expect(state(target).dirty, isFalse);
      change(editor);
      expect(state(target).dirty, isTrue);
    }
  });

  test('a long description and too many tools are issues', () async {
    final target = SkillEditorTarget.copyOf(
      await add('a'),
      copySuffix: ' (copy)',
      shown: (
        name: 'b',
        description: 'd' * (skillDescriptionMaxChars + 1),
        instructions: 'x',
        tools: [for (var i = 0; i <= skillToolsMax; i++) 'tool_$i'],
      ),
    );
    await open(target);
    expect(issues(target), [
      SkillIssueKind.descriptionTooLong,
      SkillIssueKind.tooManyTools,
    ]);
  });

  test('the same text again changes nothing', () async {
    final editor = await open(fresh);
    editor
      ..setName('a')
      ..setDescription('b')
      ..setInstructions('c');
    final before = state(fresh);
    editor
      ..setName('a')
      ..setDescription('b')
      ..setInstructions('c');
    expect(state(fresh), same(before));
  });

  test('a page opened again after a save starts afresh', () async {
    final editor = await open(fresh);
    editor.setName('Mix');
    editor.setInstructions('x');
    await editor.save();

    // The saved page is still open.
    final again = SkillEditorTarget.create();
    final next = await open(again);
    expect(state(again).name, isEmpty);
    next.setName('Two');
    next.setInstructions('x');
    expect(state(again).dirty, isTrue);
    expect(await next.save(), isA<SkillWritten>());
  });

  test('a list that cannot be read is an error at once', () async {
    await db.customStatement('ALTER TABLE ai_skills RENAME TO gone');
    c.listen(skillEditorProvider(fresh), (_, _) {});
    await pumpEventQueue();
    final read = c.read(skillEditorProvider(fresh));
    expect(read.hasError, isTrue);
    expect(read.isLoading, isFalse);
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
    final editor = await open(fresh);
    editor.setName('Mix');
    editor.setInstructions('x');
    await db.customStatement('ALTER TABLE ai_skills RENAME TO gone');
    expect(await editor.save(), isNull);
    expect(state(fresh).name, 'Mix');
    expect(state(fresh).dirty, isTrue);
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
    expect(await (await open(fresh)).delete(), isNull);
  });

  test('a skill that is not there loads as none', () async {
    for (final target in [
      SkillEditorTarget.edit('9'),
      SkillEditorTarget.copyOf('9', copySuffix: ' (copy)'),
    ]) {
      await open(target);
      expect(c.read(skillEditorProvider(target)).value, isNull);
    }
  });
}
