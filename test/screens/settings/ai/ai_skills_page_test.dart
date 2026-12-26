import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/state/ai_skill_providers.dart';
import 'package:hilody/src/ai/state/skill_ops.dart';
import 'package:hilody/src/ai/state/store_skill_ops.dart';
import 'package:hilody/src/ai/state/store_skill_providers.dart';
import 'package:hilody/src/plugins/state/store_filter.dart';
import 'package:hilody/src/screens/skills/skill_paths.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../skills/skill_page_host.dart';
import '../support/settings_host.dart';
import 'ai_settings_host.dart';
import 'ai_skills_host.dart';

Future<SettingsHarness> _open(
  WidgetTester tester,
  SkillDb db, {
  String location = SettingsPaths.aiSkills,
  Size size = const Size(400, 4000),
  double textScale = 1,
  SkillOps Function(SkillOps)? ops,
}) => openAiSettings(
  tester,
  location: location,
  size: size,
  textScale: textScale,
  overrides: [
    ...db.overrides,
    if (ops != null)
      skillOpsProvider.overrideWith(
        (ref) => ops(SkillOps(ref.watch(aiSkillStoreProvider))),
      ),
  ],
);

/// Each tap on the switch waits for its own gate.
class _GatePerTap implements SkillOps {
  _GatePerTap(this.real, this.gates, this.next);

  final SkillOps real;
  final List<Completer<void>> gates;
  final int Function() next;

  @override
  Future<bool> toggleSlash(String id, {required bool show}) async {
    await gates[next()].future;
    return real.toggleSlash(id, show: show);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('the card row counts skills and marks those to fix', (
    tester,
  ) async {
    final db = SkillDb();
    await db.add('Fine');
    await db.add('Weather', instructions: 'It is {{weather}}.');
    final h = await _open(tester, db, location: SettingsPaths.ai);
    expect(find.text('2 skills · 1 to fix'), findsOneWidget);
    expect(find.byType(KAlertDot), findsOneWidget);
    await tester.tap(find.text('2 skills · 1 to fix'));
    await tester.pumpAndSettle();
    expect(
      h.router.routerDelegate.currentConfiguration.last.matchedLocation,
      SettingsPaths.aiSkills,
    );
  });

  testWidgets('the card row says there is no skill', (tester) async {
    await _open(tester, SkillDb(), location: SettingsPaths.ai);
    expect(find.text('No skills'), findsOneWidget);
  });

  testWidgets('no list: the card row has no state line', (tester) async {
    await openAiSettings(
      tester,
      overrides: [
        aiSkillsProvider.overrideWith((ref) async => throw StateError('no')),
      ],
    );
    expect(find.text('Skills'), findsOneWidget);
    expect(find.text('No skills'), findsNothing);
  });

  testWidgets('empty list: the note and the create row', (tester) async {
    await _open(tester, SkillDb());
    expect(find.text('No skills yet.'), findsOneWidget);
    expect(find.text('New skill'), findsOneWidget);
  });

  testWidgets('a failed load is not an empty list, and can be retried', (
    tester,
  ) async {
    var fail = true;
    await openAiSettings(
      tester,
      location: SettingsPaths.aiSkills,
      overrides: [
        aiSkillsProvider.overrideWith(
          (ref) async => fail ? throw StateError('no') : <AiSkill>[],
        ),
      ],
    );
    expect(find.text('Could not read the skills'), findsOneWidget);
    expect(find.text('No skills yet.'), findsNothing);
    fail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('No skills yet.'), findsOneWidget);
  });

  testWidgets('loading is not an empty list', (tester) async {
    final never = Completer<List<AiSkill>>();
    // pumpAndSettle never returns with a spinner: pump the page by hand.
    await openAiSettings(
      tester,
      location: SettingsPaths.ai,
      overrides: [aiSkillsProvider.overrideWith((ref) => never.future)],
    );
    await tester.tap(find.text('Skills'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Reading skills…'), findsOneWidget);
    expect(find.text('No skills yet.'), findsNothing);
  });

  testWidgets('rows: description on one line, problems instead of it', (
    tester,
  ) async {
    final db = SkillDb();
    await db.add('Alpha', description: 'Words ' * 100);
    await db.add('Beta', description: 'b', instructions: '{{weather}}');
    await db.add('Gamma', description: 'g', instructions: '{{input}}');
    final id = await db.add('Delta', description: 'd');
    await db.db.customStatement(
      "UPDATE ai_skills SET tools_json = 'nope' WHERE id = '$id'",
    );
    await _open(tester, db);
    final long = tester.widget<Text>(find.textContaining('Words'));
    expect(long.maxLines, 1);
    expect(long.overflow, TextOverflow.ellipsis);
    final bad = find.text('Variable {{weather}} does not exist · tap to fix');
    expect(
      tester.widget<Text>(bad).style?.color,
      Theme.of(tester.element(bad)).colorScheme.error,
    );
    expect(
      find.text('Variable {{input}} does not exist · tap to fix'),
      findsOneWidget,
    );
    expect(find.text('Damaged tool list · tap to fix'), findsOneWidget);
    expect(find.text('b'), findsNothing);
    expect(find.text('d'), findsNothing);
  });

  testWidgets('the switch shows or hides the skill in "/"', (tester) async {
    final db = SkillDb();
    await db.add('Alpha');
    final h = await _open(tester, db);
    await tester.tap(find.byType(KSwitch));
    await tester.pumpAndSettle();
    expect((await db.stored(h)).single.showInSlash, isFalse);
    expect(tester.widget<KSwitch>(find.byType(KSwitch)).value, isFalse);
  });

  testWidgets('menu delete asks, then removes the skill', (tester) async {
    final db = SkillDb();
    await db.add('Alpha');
    final h = await _open(tester, db);
    await tester.tap(find.byType(KMoreButton));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Duplicate'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete the skill “Alpha”?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await db.stored(h), hasLength(1));
    await tester.tap(find.byType(KMoreButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(KDestructiveButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(await db.stored(h), isEmpty);
    expect(find.text('Deleted “Alpha”'), findsOneWidget);
    expect(find.text('No skills yet.'), findsOneWidget);
  });

  testWidgets('the part of the card row to fix is in the error colour', (
    tester,
  ) async {
    final db = SkillDb();
    await db.add('Weather', instructions: '{{weather}}');
    await _open(tester, db, location: SettingsPaths.ai);
    final line = find.text('1 skill · 1 to fix');
    final red = <String>[];
    tester.widget<Text>(line).textSpan!.visitChildren((span) {
      if (span is TextSpan &&
          span.style?.color ==
              Theme.of(tester.element(line)).colorScheme.error) {
        red.add(span.toPlainText());
      }
      return true;
    });
    expect(red.join(), contains('1 to fix'));
  });

  testWidgets('a row: one-line name, labels, a rounded-square bulb', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final db = SkillDb();
    await db.add('Alpha');
    await _open(tester, db);
    expect(tester.widget<Text>(find.text('Alpha')).maxLines, 1);
    expect(find.bySemanticsLabel(RegExp('^Alpha, tap to edit')), findsOne);
    expect(find.bySemanticsLabel(RegExp('Turn on skill “Alpha”')), findsOne);
    final tile = tester.widget<Container>(
      find
          .ancestor(
            of: find.byIcon(KIcons.skill),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(
      (tile.decoration! as BoxDecoration).borderRadius,
      BorderRadius.circular(6),
    );
    semantics.dispose();
  });

  testWidgets('two fast taps on the switch end where they started', (
    tester,
  ) async {
    final db = SkillDb();
    await db.add('Alpha');
    final gate = Completer<void>();
    final h = await _open(tester, db, ops: (real) => GatedOps(real, gate));
    await tester.tap(find.byType(KSwitch));
    await tester.pump();
    await tester.tap(find.byType(KSwitch));
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect((await db.stored(h)).single.showInSlash, isTrue);
    expect(tester.widget<KSwitch>(find.byType(KSwitch)).value, isTrue);
  });

  testWidgets('the switch keeps its value until the list has it', (
    tester,
  ) async {
    final db = SkillDb();
    await db.add('Alpha');
    Completer<void>? gate;
    await openAiSettings(
      tester,
      location: SettingsPaths.aiSkills,
      overrides: [
        ...db.overrides,
        aiSkillsProvider.overrideWith((ref) async {
          await gate?.future;
          return ref.watch(aiSkillStoreProvider).all();
        }),
      ],
    );
    gate = Completer<void>();
    await tester.tap(find.byType(KSwitch));
    await tester.pumpAndSettle();
    expect(tester.widget<KSwitch>(find.byType(KSwitch)).value, isFalse);
    gate.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<KSwitch>(find.byType(KSwitch)).value, isFalse);
  });

  testWidgets(
    'two taps: the switch keeps the last one until both are written',
    (tester) async {
      final db = SkillDb();
      await db.add('Alpha');
      final gates = [Completer<void>(), Completer<void>()];
      var calls = 0;
      await _open(
        tester,
        db,
        ops: (real) => _GatePerTap(real, gates, () => calls++),
      );
      await tester.tap(find.byType(KSwitch));
      await tester.pump();
      await tester.tap(find.byType(KSwitch));
      await tester.pump();
      gates.first.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<KSwitch>(find.byType(KSwitch)).value, isTrue);
      gates.last.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<KSwitch>(find.byType(KSwitch)).value, isTrue);
    },
  );

  testWidgets('a switch that was written is not called failed', (tester) async {
    final db = SkillDb();
    await db.add('Alpha');
    var fail = false;
    final h = await openAiSettings(
      tester,
      location: SettingsPaths.aiSkills,
      overrides: [
        ...db.overrides,
        aiSkillsProvider.overrideWith(
          (ref) async => fail
              ? throw StateError('no')
              : ref.watch(aiSkillStoreProvider).all(),
        ),
      ],
    );
    fail = true;
    await tester.tap(find.byType(KSwitch));
    await tester.pumpAndSettle();
    expect((await db.stored(h)).single.showInSlash, isFalse);
    expect(find.text('The change could not be saved'), findsNothing);
  });

  testWidgets('a failed switch and a failed delete are said', (tester) async {
    final db = SkillDb();
    await db.add('Alpha');
    await _open(
      tester,
      db,
      ops: (real) => GatedOps(real, Completer()..complete(), fail: true),
    );
    await tester.tap(find.byType(KSwitch));
    await tester.pumpAndSettle();
    expect(find.text('The change could not be saved'), findsOneWidget);
    expect(tester.widget<KSwitch>(find.byType(KSwitch)).value, isTrue);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(KMoreButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(KDestructiveButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('The change could not be saved'), findsOneWidget);
  });

  testWidgets('delete of a skill changed meanwhile says so', (tester) async {
    final db = SkillDb();
    final id = await db.add('Alpha');
    final h = await _open(tester, db);
    await tester.tap(find.byType(KMoreButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    final skill = (await db.stored(h)).single;
    await h.container.read(skillOpsProvider).edit(id, (
      name: 'Alpha',
      description: 'new',
      instructions: skill.instructions,
      tools: null,
    ), expectedUpdatedAt: skill.updatedAt);
    await tester.tap(find.widgetWithText(KDestructiveButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('This skill was changed somewhere else'), findsOneWidget);
    expect(await db.stored(h), hasLength(1));
  });

  testWidgets('menu Edit works when the row went while the menu was open', (
    tester,
  ) async {
    final db = SkillDb();
    final id = await db.add('Alpha');
    final h = await _open(tester, db);
    await tester.tap(find.byType(KMoreButton));
    await tester.pumpAndSettle();
    final skill = (await db.stored(h)).single;
    await h.container
        .read(skillOpsProvider)
        .delete(id, expectedUpdatedAt: skill.updatedAt);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  group('real font', () {
    setUpAll(loadAppFont);

    for (final (shell, size) in const [
      ('phone', Size(320, 6000)),
      ('desktop', Size(1400, 6000)),
    ]) {
      testWidgets('200 % text on $shell: no overflow', (tester) async {
        final db = SkillDb();
        await db.add('N' * 40, description: 'Words ' * 100);
        await db.add('Weather', instructions: '{{weather}}');
        await _open(tester, db, size: size, textScale: 2);
        expect(tester.takeException(), isNull);
      });
    }
  });
  group('from the store', () {
    Future<(SettingsHarness, FakeSkillOps)> open(
      WidgetTester tester,
      List<StoreSkillItem> items,
    ) async {
      final ops = FakeSkillOps();
      final h = await openAiSettings(
        tester,
        location: SettingsPaths.aiSkills,
        storeSkills: items,
        overrides: [
          ...SkillDb().overrides,
          storeSkillOpsProvider.overrideWith(() => ops),
        ],
      );
      return (h, ops);
    }

    String at(SettingsHarness h) =>
        h.router.routerDelegate.currentConfiguration.last.matchedLocation;

    testWidgets('empty: the note, and the button opens the store', (
      tester,
    ) async {
      final (h, _) = await open(tester, [skillItem()]);
      expect(find.text('From the store'), findsOneWidget);
      expect(find.text('No skills installed from the store.'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Store'));
      await tester.pumpAndSettle();
      expect(at(h), SkillPaths.home);
    });

    testWidgets('an installed skill: its switch writes, a tap opens its page', (
      tester,
    ) async {
      final item = skillItem(installed: skillPack());
      final (h, ops) = await open(tester, [item]);
      expect(find.textContaining('New version'), findsNothing);
      await tester.tap(find.byType(KSwitch));
      await tester.pumpAndSettle();
      expect(ops.switched, [false]);
      await tester.tap(find.text(item.name));
      await tester.pumpAndSettle();
      expect(at(h), SkillPaths.page(item.installId));
    });

    testWidgets('a new version is said before the description', (tester) async {
      await open(tester, [
        skillItem(
          installed: skillPack(),
          state: StoreItemState.updateAvailable,
        ),
      ]);
      expect(
        find.text('New version · Chọn nhạc để chạy', findRichText: true),
        findsOneWidget,
      );
    });
  });
}
