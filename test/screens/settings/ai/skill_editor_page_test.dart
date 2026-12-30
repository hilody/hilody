import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool_registry.dart';
import 'package:hilody/src/ai/state/ai_skill_providers.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/ai/state/skill_ops.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/state/ai_prompt_editor_guard.dart';
import 'package:hilody/src/screens/settings/ui/ai/skill_editor_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../ai/support/stand_in_tools.dart';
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

final _standInTools = aiToolRegistryProvider.overrideWithValue(
  AiToolRegistry(const [standInToolProvider]),
);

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
      _standInTools,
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

/// The answer of the router's question, null while its dialog is open.
Future<bool?> _mayLeave(WidgetTester tester, SettingsHarness h) async {
  bool? answer;
  unawaited(
    Future.value(h.container.read(promptEditorGuardProvider).mayLeave())
        .then((v) => answer = v),
  );
  await tester.pumpAndSettle();
  return answer;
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

/// An edited skill that changed elsewhere, saved, with "Reload" tapped; every
/// list read from then on waits for the gate.
Future<({SettingsHarness h, SkillDb db, Completer<void> gate})> _reloading(
  WidgetTester tester, {
  bool saves = true,
  bool tapReload = true,
}) async {
  final db = SkillDb();
  final id = await db.add('Alpha');
  final gate = Completer<void>();
  var gated = false;
  final h = await openAiSettings(
    tester,
    location: SettingsPaths.aiSkills,
    size: const Size(400, 4000),
    overrides: [
      ...db.overrides,
      aiSkillsProvider.overrideWith((ref) async {
        if (gated) await gate.future;
        return ref.watch(aiSkillStoreProvider).all();
      }),
    ],
  );
  unawaited(h.router.push(SettingsPaths.aiSkill(id)));
  await tester.pumpAndSettle();
  await tester.enterText(_instructions, 'Typed.');
  await _change(h, id, 'Renamed');
  if (saves) {
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }
  gated = true;
  if (saves && tapReload) {
    await tester.tap(find.text('Reload'));
    await tester.pumpAndSettle();
  }
  return (h: h, db: db, gate: gate);
}

/// The store finding the name taken at the write.
class _TakenOps implements SkillOps {
  @override
  Future<SkillWrite> create(SkillDraft draft) async => const SkillNameTaken();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

  testWidgets('the keyboard goes from the name to the description', (
    tester,
  ) async {
    await _open(tester, SkillDb(), SettingsPaths.aiSkillNew);
    await tester.showKeyboard(_name);
    // The key the field asks the keyboard for.
    await tester.testTextInput.receiveAction(
      tester
          .widget<EditableText>(find.byType(EditableText).at(0))
          .textInputAction!,
    );
    await tester.pump();
    final second = tester.widget<EditableText>(find.byType(EditableText).at(1));
    expect(second.focusNode.hasFocus, isTrue);
  });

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
    final registry = ProviderContainer(overrides: [_standInTools]);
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
      ops: (real) => GatedOps(real, gate, fail: true),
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
    expect(await _mayLeave(tester, h), isTrue);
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
      for (final saved in [true, false]) {
        final what = saved ? 'a saved skill' : 'a new skill';
        testWidgets('$shell, $exit on $what: asks only when edited', (
          tester,
        ) async {
          final db = SkillDb();
          final id = await db.add('Alpha');
          final h = await _open(
            tester,
            db,
            saved ? SettingsPaths.aiSkill(id) : SettingsPaths.aiSkillNew,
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
          await tester.enterText(_name, saved ? 'Alpha' : '');
          await tester.pump();
          await leave(tester, h);
          await tester.pumpAndSettle();
          expect(find.text('Discard changes?'), findsNothing);
          expect(find.byType(AiSkillEditorPage), findsNothing);
        });
      }
    }
  }

  for (final (exit, leave)
      in <(String, Future<void> Function(WidgetTester, SettingsHarness))>[
        ('a side jump', (_, h) async => h.router.go(SettingsPaths.root)),
        ('system Back', (t, _) => t.binding.handlePopRoute()),
        // Its text is long: on the phone it opens as a sheet over the page.
        (
          'the instructions help',
          (t, _) => t.tap(find.byType(KHelpIcon).first),
        ),
      ]) {
    for (final write in ['Save', 'Delete']) {
      testWidgets('$exit while $write runs: the write ends on the list', (
        tester,
      ) async {
        final db = SkillDb();
        final id = await db.add('Alpha');
        final gate = Completer<void>();
        final h = await _open(
          tester,
          db,
          SettingsPaths.aiSkill(id),
          ops: (real) => GatedOps(real, gate),
        );
        if (write == 'Save') {
          await tester.enterText(_name, 'Changed');
          await tester.pump();
          await tester.tap(find.text('Save'));
        } else {
          await tester.tap(find.text('Delete skill'));
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(KDestructiveButton, 'Delete'));
        }
        await tester.pumpAndSettle();
        await leave(tester, h);
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsNothing);
        expect(_top(h), SettingsPaths.aiSkill(id));
        gate.complete();
        await tester.pumpAndSettle();
        expect(_top(h), SettingsPaths.aiSkills);
        expect(find.byType(AiSkillEditorPage), findsNothing);
      });
    }
  }

  testWidgets('"Discard" keeps the destination when the skill is gone', (
    tester,
  ) async {
    final db = SkillDb();
    final id = await db.add('Alpha');
    final h = await _open(tester, db, SettingsPaths.aiSkill(id));
    await tester.enterText(_name, 'Changed');
    final skill = (await db.stored(h)).single;
    await h.container
        .read(skillOpsProvider)
        .delete(id, expectedUpdatedAt: skill.updatedAt);
    await tester.pumpAndSettle();
    h.router.go(SettingsPaths.root);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(_top(h), SettingsPaths.root);
  });

  testWidgets('"Discard" needs no list to drop the text', (tester) async {
    var fail = false;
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
    await tester.enterText(_name, 'Changed');
    fail = true;
    h.container.invalidate(aiSkillsProvider);
    await tester.pumpAndSettle();
    final guard = h.container.read(promptEditorGuardProvider);
    final leave = guard.mayLeave();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(await leave, isTrue);
    expect(_text(tester, _name), 'Alpha');
  });

  testWidgets('a discarded copy of unsaved text is clean until edited', (
    tester,
  ) async {
    final db = SkillDb();
    final id = await db.add('Alpha');
    final h = await _open(tester, db, SettingsPaths.aiSkill(id));
    await tester.enterText(_instructions, 'Typed.');
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
    final guard = h.container.read(promptEditorGuardProvider);
    final leave = guard.mayLeave();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(await leave, isTrue);
    expect(await _mayLeave(tester, h), isTrue);
    await tester.enterText(_name, 'Other');
    unawaited(Future.value(guard.mayLeave()));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
  });

  for (final fails in [false, true]) {
    final outcome = fails ? 'that fails keeps the text' : 'fills the form';
    testWidgets('the form is read-only while a reload that $outcome', (
      tester,
    ) async {
      final db = SkillDb();
      final id = await db.add('Alpha', tools: []);
      Completer<void>? gate;
      final h = await openAiSettings(
        tester,
        location: SettingsPaths.aiSkills,
        size: const Size(400, 4000),
        overrides: [
          ...db.overrides,
          aiSkillsProvider.overrideWith((ref) async {
            await gate?.future;
            return ref.watch(aiSkillStoreProvider).all();
          }),
        ],
      );
      unawaited(h.router.push(SettingsPaths.aiSkill(id)));
      await tester.pumpAndSettle();
      await tester.enterText(_instructions, 'Typed.');
      await _change(h, id, 'Renamed');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      gate = Completer<void>();
      await tester.tap(find.text('Reload'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_name).enabled, isFalse);
      expect(_saveOn(tester), isFalse);
      await tester.tap(find.widgetWithText(KChip, '{{title}}'));
      await tester.pump();
      expect(_text(tester, _instructions), 'Typed.');
      if (fails) {
        gate.completeError(StateError('no'));
      } else {
        gate.complete();
      }
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_name).enabled, isTrue);
      expect(_saveOn(tester), isTrue);
      expect(_text(tester, _instructions), fails ? 'Typed.' : 'Do it.');
      expect(
        find.text('The skill could not be saved'),
        fails ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('"Discard" ends a reload that still reads', (tester) async {
    final r = await _reloading(tester);
    final leave = r.h.container.read(promptEditorGuardProvider).mayLeave();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(await leave, isTrue);
    // Kept alive behind another tab, the form is typed in before the list is
    // there.
    await tester.enterText(_name, 'Mine');
    r.gate.complete();
    await tester.pumpAndSettle();
    expect(_text(tester, _name), 'Mine');
    // Still the version of before: a save offers the reload again.
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('This skill was changed somewhere else'), findsOneWidget);
    await tester.tap(find.text('Reload'));
    await tester.pumpAndSettle();
    expect(_text(tester, _name), 'Renamed');
  });

  testWidgets('"Discard", then the reload fails: nothing is said', (
    tester,
  ) async {
    final r = await _reloading(tester);
    unawaited(
      Future.value(r.h.container.read(promptEditorGuardProvider).mayLeave()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    r.gate.completeError(StateError('no'));
    await tester.pumpAndSettle();
    expect(find.text('The skill could not be saved'), findsNothing);
  });

  testWidgets('a skill deleted while the reload is offered keeps the text', (
    tester,
  ) async {
    final r = await _reloading(tester, tapReload: false);
    final skill = (await r.db.stored(r.h)).single;
    await r.h.container
        .read(skillOpsProvider)
        .delete(skill.id, expectedUpdatedAt: skill.updatedAt);
    r.gate.complete();
    await tester.tap(find.text('Reload'));
    await tester.pumpAndSettle();
    expect(find.textContaining('deleted somewhere else'), findsOneWidget);
    expect(_text(tester, _instructions), 'Typed.');
    expect(tester.widget<TextField>(_name).enabled, isTrue);
  });

  testWidgets('a stale save whose list cannot be read says so', (tester) async {
    final r = await _reloading(tester, saves: false);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    r.gate.completeError(StateError('no'));
    await tester.pumpAndSettle();
    expect(find.text('The skill could not be saved'), findsOneWidget);
    expect(_text(tester, _instructions), 'Typed.');
    expect(_saveOn(tester), isTrue);
  });

  testWidgets('while a save runs, nothing on the form acts', (tester) async {
    final db = SkillDb();
    final id = await db.add('Alpha', tools: ['web_search']);
    final gate = Completer<void>();
    await _open(
      tester,
      db,
      SettingsPaths.aiSkill(id),
      ops: (real) => GatedOps(real, gate),
    );
    await tester.enterText(_name, 'Changed');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.tap(find.widgetWithText(KChip, '{{title}}'));
    await tester.pump();
    expect(_text(tester, _instructions), 'Do it.');
    for (final label in ['Duplicate', 'Delete skill']) {
      expect(
        tester
            .widget<SetupRowFrame>(find.widgetWithText(SetupRowFrame, label))
            .enabled,
        isFalse,
      );
    }
    expect(
      tester
          .widget<KIconButton>(
            find.ancestor(
              of: byIconButton('Remove web_search from the skill'),
              matching: find.byType(KIconButton),
              matchRoot: true,
            ),
          )
          .onPressed,
      isNull,
    );
    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a name taken at the write is said', (tester) async {
    final db = SkillDb();
    await _open(tester, db, SettingsPaths.aiSkillNew, ops: (_) => _TakenOps());
    await tester.enterText(_name, 'Alpha');
    await tester.enterText(_instructions, 'x');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text('A skill named “Alpha” already exists. Pick another name.'),
      findsOneWidget,
    );
  });

  testWidgets('a link to another skill opens a fresh form', (tester) async {
    final db = SkillDb();
    final a = await db.add('Alpha');
    final b = await db.add('Beta');
    final h = await _open(tester, db, SettingsPaths.aiSkill(a));
    h.router.go(SettingsPaths.aiSkill(b));
    await tester.pumpAndSettle();
    expect(_text(tester, _name), 'Beta');
  });

  testWidgets('typing keeps the caret where it is', (tester) async {
    await _open(tester, SkillDb(), SettingsPaths.aiSkillNew);
    await tester.showKeyboard(_name);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'abc',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_name).controller!.selection.baseOffset, 1);
  });

  testWidgets('a chip puts the caret back; an error hides the warning', (
    tester,
  ) async {
    final store = MemorySettingsStore();
    await store.write(AiToolGroup.lyrics.fullKey, false);
    await _open(tester, SkillDb(), SettingsPaths.aiSkillNew, store: store);
    await tester.tap(find.widgetWithText(KChip, '{{title}}'));
    await tester.pump();
    expect(tester.widget<TextField>(_instructions).focusNode!.hasFocus, isTrue);
    await tester.enterText(_instructions, '{{lyrics}} {{weather}}');
    await tester.pump();
    expect(find.textContaining('does not exist'), findsOneWidget);
    expect(find.textContaining('the skill cannot be sent'), findsNothing);
  });

  testWidgets('tick, dash, what a tool does, and the banner', (tester) async {
    final db = SkillDb();
    final registry = ProviderContainer(overrides: [_standInTools]);
    final all = registry.read(aiToolRegistryProvider).all.toList();
    registry.dispose();
    final group = AiToolGroup.values.firstWhere(
      (g) => all.where((t) => t.group == g).length > 1,
    );
    final part = await db.add(
      'Part',
      tools: [all.firstWhere((t) => t.group == group).name],
    );
    final broken = await db.add('Broken');
    await db.db.customStatement(
      "UPDATE ai_skills SET tools_json = 'nope' WHERE id = '$broken'",
    );
    final h = await _open(tester, db, SettingsPaths.aiSkill(part));
    SelectionRow row() =>
        tester.widget<SelectionRow>(find.byKey(ValueKey(group)));
    expect((row().selected, row().partial), (false, true));
    await tester.tap(find.byKey(ValueKey(group)));
    await tester.pumpAndSettle();
    expect((row().selected, row().partial), (true, false));
    expect(find.text('Edits data'), findsWidgets);
    expect(find.text('Read only'), findsWidgets);

    h.router.go(SettingsPaths.aiSkills);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    unawaited(h.router.push(SettingsPaths.aiSkill(broken)));
    await tester.pumpAndSettle();
    expect(find.byIcon(KIcons.warning), findsOneWidget);
    final banner = tester.widget<Container>(
      find
          .ancestor(
            of: find.byIcon(KIcons.warning),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(
      banner.margin,
      const EdgeInsets.symmetric(horizontal: KSpace.x4, vertical: KSpace.x2),
    );
    expect((banner.decoration! as BoxDecoration).borderRadius, KRadius.sm);
    await tester.tap(find.byKey(ValueKey(group)));
    await tester.pumpAndSettle();
    expect(find.textContaining('is damaged'), findsNothing);
  });

  for (final (shell, size, edges, indent, padding, column) in const [
    ('phone', Size(400, 4000), KRowEdges.card, 28.0, 0.0, 16.0),
    ('desktop', Size(1400, 4000), KRowEdges.inset, 20.0, 6.0, 24.0),
  ]) {
    testWidgets('$shell: the shape of the tool block', (tester) async {
      final db = SkillDb();
      final id = await db.add('Alpha', tools: ['web_search']);
      await _open(tester, db, SettingsPaths.aiSkill(id), size: size);
      final rows = find.byType(SelectionRow);
      for (final element in rows.evaluate()) {
        expect(KRowEdgesScope.maybeOf(element), edges);
      }
      final box = tester.widget<Container>(
        find
            .ancestor(
              of: find.text('web_search'),
              matching: find.byType(Container),
            )
            .last,
      );
      final nested = tester
          .widgetList<Container>(
            find.ancestor(
              of: find.text('web_search'),
              matching: find.byType(Container),
            ),
          )
          .firstWhere((c) => c.margin != null, orElse: () => box);
      expect(nested.margin, EdgeInsets.only(left: indent, top: KSpace.x1));
      expect(nested.padding, EdgeInsets.only(left: padding));
      // One column of check marks, the unknown name's included.
      final marks = find.descendant(
        of: find.bySemanticsLabel('Chosen tools'),
        matching: find.byType(KCheckMark),
      );
      final left = {
        for (var i = 0; i < marks.evaluate().length; i++)
          tester.getTopLeft(marks.at(i)).dx,
      };
      expect(marks.evaluate().length, greaterThan(1));
      expect(left, hasLength(1));
      // The two choices above start on the same column of the card.
      final card = tester.getTopLeft(find.byType(SetupChoices)).dx;
      expect(
        tester.getTopLeft(find.byType(KCheckMark).first).dx - card,
        column,
      );
      expect(
        tester.widget<Text>(find.text('web_search')).style?.fontFamily,
        KFont.mono,
      );
    });
  }

  testWidgets('only unknown names: the skill uses no tool', (tester) async {
    final db = SkillDb();
    final id = await db.add('Alpha', tools: ['web_search']);
    await _open(tester, db, SettingsPaths.aiSkill(id));
    expect(find.text('This skill uses no tool'), findsOneWidget);
    expect(find.text('1 tool'), findsNothing);
  });

  testWidgets('too many tool names says how many are allowed', (tester) async {
    final db = SkillDb();
    final id = await db.add(
      'Alpha',
      tools: [for (var i = 0; i <= skillToolsMax; i++) 'tool_$i'],
    );
    await _open(
      tester,
      db,
      SettingsPaths.aiSkill(id),
      size: const Size(400, 9000),
    );
    final line = find.text(
      'At most $skillToolsMax tool names. Remove some to save.',
    );
    expect(
      tester.widget<Text>(line).style?.color,
      Theme.of(tester.element(line)).colorScheme.error,
    );
    expect(tester.getSemantics(line), isSemantics(isLiveRegion: true));
    await tester.tap(byIconButton('Remove tool_0 from the skill'));
    await tester.pumpAndSettle();
    expect(line, findsNothing);
  });

  testWidgets('an unknown tool is read on its own', (tester) async {
    final semantics = tester.ensureSemantics();
    final db = SkillDb();
    final id = await db.add('Alpha', tools: ['web_search']);
    await _open(tester, db, SettingsPaths.aiSkill(id));
    final label = tester.getSemantics(find.text('web_search')).label;
    expect(label, contains('web_search'));
    expect(label, isNot(contains('Chosen tools')));
    semantics.dispose();
  });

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
