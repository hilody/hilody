import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/state/ai_skill_providers.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/ai/state/skill_ops.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/state/ai_prompt_editor_guard.dart';
import 'package:hilody/src/screens/settings/ui/ai/skill_editor_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../../../support/memory_settings_store.dart';
import '../support/settings_host.dart';
import 'ai_settings_host.dart';
import 'ai_skills_host.dart';

Finder get _name => find.byType(TextField).at(0);
Finder get _instructions => find.byType(TextField).at(2);

String _text(WidgetTester tester, Finder field) =>
    tester.widget<TextField>(field).controller!.text;

bool _saveOn(WidgetTester tester) =>
    tester
        .widget<KModalButton>(find.widgetWithText(KModalButton, 'Save'))
        .onPressed !=
    null;

String _top(SettingsHarness h) =>
    h.router.routerDelegate.currentConfiguration.last.matchedLocation;

/// The Skill page with [location] pushed on it, as a user gets there.
Future<SettingsHarness> _open(
  WidgetTester tester,
  SkillDb db,
  String location, {
  Size size = const Size(400, 4000),
  double textScale = 1,
  MemorySettingsStore? store,
  SkillOps Function(SkillOps)? ops,
}) async {
  final h = await openAiSettings(
    tester,
    location: SettingsPaths.aiSkills,
    size: size,
    textScale: textScale,
    store: store,
    overrides: [
      ...db.overrides,
      if (ops != null)
        skillOpsProvider.overrideWith(
          (ref) => ops(SkillOps(ref.watch(aiSkillStoreProvider))),
        ),
    ],
  );
  unawaited(h.router.push(location));
  await tester.pumpAndSettle();
  return h;
}

/// A save that waits for [gate], then fails as a broken database does.
class _BrokenOps implements SkillOps {
  _BrokenOps(this.gate);

  final Completer<void> gate;

  @override
  Future<SkillWrite> create(SkillDraft draft) async {
    await gate.future;
    throw StateError('disk');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Another screen's edit, behind the open editor.
Future<void> _change(SettingsHarness h, String id, String name) async {
  final skill = (await h.container.read(aiSkillStoreProvider).byId(id))!;
  await h.container.read(skillOpsProvider).edit(id, (
    name: name,
    description: skill.description,
    instructions: skill.instructions,
    tools: skill.tools,
  ), expectedUpdatedAt: skill.updatedAt);
}

void main() {
  testWidgets('a new skill: Save is off until it has a name and text', (
    tester,
  ) async {
    final db = SkillDb();
    final h = await _open(tester, db, SettingsPaths.aiSkillNew);
    expect(find.text('New skill'), findsOneWidget);
    expect(find.text('Duplicate'), findsNothing);
    expect(find.text('Delete skill'), findsNothing);
    expect(_saveOn(tester), isFalse);
    await tester.enterText(_name, 'Alpha');
    await tester.enterText(_instructions, 'Do it.');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(_top(h), SettingsPaths.aiSkills);
    expect(
      find.text('Saved “Alpha” · type “/” in the chat to use it'),
      findsOneWidget,
    );
    final saved = (await db.stored(h)).single;
    expect(
      (saved.name, saved.instructions, saved.tools),
      ('Alpha', 'Do it.', null),
    );
  });

  testWidgets(
    'tapping a row edits that skill; the create row opens a new one',
    (tester) async {
      final db = SkillDb();
      final id = await db.add('Alpha', description: 'first');
      final h = await openAiSettings(
        tester,
        location: SettingsPaths.aiSkills,
        overrides: db.overrides,
      );
      await tester.tap(find.text('first'));
      await tester.pumpAndSettle();
      expect(_top(h), SettingsPaths.aiSkill(id));
      expect(_text(tester, _name), 'Alpha');
      await tester.tap(byIconButton('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New skill'));
      await tester.pumpAndSettle();
      expect(_top(h), SettingsPaths.aiSkillNew);
      expect(_text(tester, _name), isEmpty);
    },
  );

  testWidgets('the lines under the fields, and what turns Save off', (
    tester,
  ) async {
    final db = SkillDb();
    await db.add('Taken');
    final store = MemorySettingsStore();
    await store.write(AiToolGroup.lyrics.fullKey, false);
    // The bypass switch does not reach a skill.
    await store.write('ai.var_bypass', true);
    await _open(tester, db, SettingsPaths.aiSkillNew, store: store);
    await tester.enterText(_name, 'taken');
    await tester.enterText(_instructions, 'x');
    await tester.pump();
    expect(
      find.text('A skill named “taken” already exists. Pick another name.'),
      findsOneWidget,
    );
    expect(_saveOn(tester), isFalse);
    await tester.enterText(_name, 'Free');
    await tester.enterText(_instructions, '{{weather}}');
    await tester.pump();
    expect(
      find.textContaining('Variable {{weather}} does not exist'),
      findsOneWidget,
    );
    expect(_saveOn(tester), isFalse);
    await tester.enterText(_instructions, '{{input}}');
    await tester.pump();
    expect(
      find.textContaining('{{input}} works in prompt templates only'),
      findsOneWidget,
    );
    expect(_saveOn(tester), isFalse);
    await tester.enterText(_instructions, '{{lyrics}}');
    await tester.pump();
    expect(find.textContaining('the skill cannot be sent'), findsOneWidget);
    expect(_saveOn(tester), isTrue);
    // The chips put a variable in; there is none for {{input}}.
    expect(find.widgetWithText(KChip, '{{input}}'), findsNothing);
    await tester.enterText(_instructions, '');
    await tester.tap(find.widgetWithText(KChip, '{{title}}'));
    await tester.pump();
    expect(_text(tester, _instructions), '{{title}}');
  });

  testWidgets('tool rows show only for chosen tools, and tick a group', (
    tester,
  ) async {
    final db = SkillDb();
    final store = MemorySettingsStore();
    await store.write(AiToolGroup.lyrics.fullKey, false);
    final h = await _open(tester, db, SettingsPaths.aiSkillNew, store: store);
    expect(find.text('Lyrics'), findsNothing);
    await tester.enterText(_name, 'Alpha');
    await tester.enterText(_instructions, 'x');
    await tester.tap(find.text('Only the tools chosen below'));
    await tester.pumpAndSettle();
    expect(find.text('This skill uses no tool'), findsOneWidget);
    expect(
      find.text('Off in Settings · the skill cannot use it yet'),
      findsOneWidget,
    );
    await tester.tap(find.text('Lyrics'));
    await tester.pumpAndSettle();
    final lyrics = [
      for (final t in h.container.read(aiToolRegistryProvider).all)
        if (t.group == AiToolGroup.lyrics) t.name,
    ];
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((await db.stored(h)).single.tools, lyrics);
  });

  testWidgets('a part of a group, an unknown name and a damaged list', (
    tester,
  ) async {
    final db = SkillDb();
    final registry = ProviderContainer();
    final all = registry.read(aiToolRegistryProvider).all.toList();
    registry.dispose();
    final group = AiToolGroup.values.firstWhere(
      (g) => all.where((t) => t.group == g).length > 1,
    );
    final names = [
      for (final t in all)
        if (t.group == group) t.name,
    ];
    final id = await db.add('Part', tools: [names.first, 'web_search']);
    final broken = await db.add('Broken');
    await db.db.customStatement(
      "UPDATE ai_skills SET tools_json = 'nope' WHERE id = '$broken'",
    );
    final h = await _open(tester, db, SettingsPaths.aiSkill(id));
    expect(find.textContaining('1 / ${names.length} tools'), findsOneWidget);
    expect(find.text('Not in Hilody'), findsOneWidget);
    expect(find.textContaining('is damaged'), findsNothing);
    await tester.tap(byIconButton('Remove web_search from the skill'));
    await tester.pumpAndSettle();
    expect(find.text('web_search'), findsNothing);
    await tester.tap(byIconButton('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    unawaited(h.router.push(SettingsPaths.aiSkill(broken)));
    await tester.pumpAndSettle();
    expect(find.textContaining('is damaged'), findsOneWidget);
    expect(find.text('This skill uses no tool'), findsOneWidget);
  });

  testWidgets('delete asks, removes and goes back', (tester) async {
    final db = SkillDb();
    final id = await db.add('Alpha');
    final h = await _open(tester, db, SettingsPaths.aiSkill(id));
    await tester.tap(find.text('Delete skill'));
    await tester.pumpAndSettle();
    expect(find.text('Delete the skill “Alpha”?'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(_top(h), SettingsPaths.aiSkill(id));
    expect(await db.stored(h), hasLength(1));
    await tester.tap(find.text('Delete skill'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(KDestructiveButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(_top(h), SettingsPaths.aiSkills);
    expect(find.text('Deleted “Alpha”'), findsOneWidget);
    expect(await db.stored(h), isEmpty);
  });

  testWidgets('Duplicate takes what is on screen and is shown in "/"', (
    tester,
  ) async {
    final db = SkillDb();
    final id = await db.add('Alpha', description: 'd');
    await db.db.customStatement(
      "UPDATE ai_skills SET show_in_slash = 0 WHERE id = '$id'",
    );
    final h = await _open(tester, db, SettingsPaths.aiSkill(id));
    await tester.enterText(_instructions, 'Typed.');
    await tester.pump();
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
    expect(_top(h), SettingsPaths.aiSkillNew);
    expect(_text(tester, _name), 'Alpha (copy)');
    expect(_text(tester, _instructions), 'Typed.');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(_top(h), SettingsPaths.aiSkills);
    final stored = {for (final s in await db.stored(h)) s.name: s};
    expect(stored['Alpha']!.instructions, 'Do it.');
    expect(stored['Alpha (copy)']!.instructions, 'Typed.');
    expect(stored['Alpha (copy)']!.showInSlash, isTrue);
  });

  testWidgets('Duplicate from the list copies the stored skill', (
    tester,
  ) async {
    final db = SkillDb();
    await db.add('Alpha');
    await openAiSettings(
      tester,
      location: SettingsPaths.aiSkills,
      overrides: db.overrides,
    );
    await tester.tap(find.byType(KMoreButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
    expect(_text(tester, _name), 'Alpha (copy)');
    expect(_text(tester, _instructions), 'Do it.');
  });

  testWidgets('a link to a skill that is gone leads to the list', (
    tester,
  ) async {
    final h = await _open(tester, SkillDb(), SettingsPaths.aiSkill('nope'));
    expect(_top(h), SettingsPaths.aiSkills);
  });

  testWidgets('a failed load can be retried and then fills the form', (
    tester,
  ) async {
    var fail = true;
    const skill = AiSkill(id: 'a', name: 'Alpha', instructions: 'Do it.');
    final h = await openAiSettings(
      tester,
      location: SettingsPaths.aiSkills,
      overrides: [
        aiSkillsProvider.overrideWith(
          (ref) async => fail ? throw StateError('no') : [skill],
        ),
      ],
    );
    unawaited(h.router.push(SettingsPaths.aiSkill('a')));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(_saveOn(tester), isFalse);
    fail = false;
    await tester.tap(find.text('Try again').last);
    await tester.pumpAndSettle();
    expect(_text(tester, _name), 'Alpha');
  });

  testWidgets('while saving the form is read-only; a failed save keeps it', (
    tester,
  ) async {
    final gate = Completer<void>();
    final h = await _open(
      tester,
      SkillDb(),
      SettingsPaths.aiSkillNew,
      ops: (_) => _BrokenOps(gate),
    );
    await tester.enterText(_name, 'Alpha');
    await tester.enterText(_instructions, 'x');
    await tester.tap(find.text('Only the tools chosen below'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pump();
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.enabled, isFalse);
    }
    for (final row in tester.widgetList<SelectionRow>(
      find.byType(SelectionRow),
    )) {
      expect(row.enabled, isFalse);
    }
    expect(_saveOn(tester), isFalse);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('The skill could not be saved'), findsOneWidget);
    expect(_top(h), SettingsPaths.aiSkillNew);
    expect(_text(tester, _name), 'Alpha');
    expect(tester.widget<TextField>(_name).enabled, isTrue);
    expect(_saveOn(tester), isTrue);
  });

  testWidgets('a skill changed elsewhere offers the stored one', (
    tester,
  ) async {
    final db = SkillDb();
    final id = await db.add('Alpha');
    final h = await _open(tester, db, SettingsPaths.aiSkill(id));
    await tester.enterText(_instructions, 'Typed.');
    await _change(h, id, 'Renamed');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('This skill was changed somewhere else'), findsOneWidget);
    await tester.tap(find.text('Reload'));
    await tester.pumpAndSettle();
    expect(_text(tester, _name), 'Renamed');
    expect(_text(tester, _instructions), 'Do it.');
    // The reloaded form saves: it holds the new version.
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(_top(h), SettingsPaths.aiSkills);
  });

  testWidgets('a skill deleted elsewhere keeps the text for Duplicate', (
    tester,
  ) async {
    final db = SkillDb();
    final id = await db.add('Alpha');
    final h = await _open(tester, db, SettingsPaths.aiSkill(id));
    await tester.enterText(_instructions, 'Typed.');
    final skill = (await db.stored(h)).single;
    await h.container
        .read(skillOpsProvider)
        .delete(id, expectedUpdatedAt: skill.updatedAt);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('deleted somewhere else'), findsOneWidget);
    expect(find.text('Reload'), findsNothing);
    expect(_text(tester, _instructions), 'Typed.');
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
    expect(_text(tester, _instructions), 'Typed.');
    // The message lies over the footer until it times out.
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((await db.stored(h)).single.instructions, 'Typed.');
  });

  testWidgets('"Discard" asked by the router brings the stored form back', (
    tester,
  ) async {
    final db = SkillDb();
    final id = await db.add('Alpha');
    final h = await _open(tester, db, SettingsPaths.aiSkill(id));
    await tester.enterText(_name, 'Changed');
    await tester.pump();
    final leave = h.container.read(promptEditorGuardProvider).mayLeave();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(await leave, isTrue);
    expect(_text(tester, _name), 'Alpha');
    // Clean again, and asks again once edited.
    expect(
      await h.container.read(promptEditorGuardProvider).mayLeave(),
      isTrue,
    );
    await tester.enterText(_name, 'Again');
    await tester.pump();
    unawaited(
      Future.value(h.container.read(promptEditorGuardProvider).mayLeave()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
  });

  for (final (shell, size) in const [
    ('phone', Size(400, 4000)),
    ('desktop', Size(1400, 4000)),
  ]) {
    for (final (exit, leave)
        in <(String, Future<void> Function(WidgetTester, SettingsHarness))>[
          ('Cancel', (t, _) => t.tap(find.text('Cancel'))),
          ('header Back', (t, _) => t.tap(byIconButton('Back'))),
          ('system Back', (t, _) => t.binding.handlePopRoute()),
          ('Esc', (t, _) => t.sendKeyEvent(LogicalKeyboardKey.escape)),
          ('a side jump', (_, h) async => h.router.go(SettingsPaths.root)),
        ]) {
      testWidgets('$shell, $exit: asks only when edited', (tester) async {
        final db = SkillDb();
        final id = await db.add('Alpha');
        final h = await _open(
          tester,
          db,
          SettingsPaths.aiSkill(id),
          size: size,
        );
        await tester.enterText(_name, 'Changed');
        await tester.pump();
        await leave(tester, h);
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsOneWidget);
        await tester.tap(find.text('Keep editing'));
        await tester.pumpAndSettle();
        expect(find.byType(AiSkillEditorPage), findsOneWidget);
        expect(_text(tester, _name), 'Changed');
        await tester.enterText(_name, 'Alpha');
        await tester.pump();
        await leave(tester, h);
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsNothing);
        expect(find.byType(AiSkillEditorPage), findsNothing);
      });
    }
  }

  group('real font', () {
    setUpAll(loadAppFont);

    for (final (shell, size) in const [
      ('phone', Size(320, 6000)),
      ('desktop', Size(1400, 6000)),
    ]) {
      testWidgets('200 % text on $shell: no overflow', (tester) async {
        final db = SkillDb();
        final id = await db.add(
          'N' * 40,
          description: 'Words ' * 100,
          instructions: '{{weather}} ${'word ' * 50}',
          tools: ['a_very_long_tool_name_that_hilody_does_not_have'],
        );
        await _open(
          tester,
          db,
          SettingsPaths.aiSkill(id),
          size: size,
          textScale: 2,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}
