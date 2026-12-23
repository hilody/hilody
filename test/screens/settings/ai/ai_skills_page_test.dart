import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/state/ai_skill_providers.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/settings_host.dart';
import 'ai_settings_host.dart';
import 'ai_skills_host.dart';

Future<SettingsHarness> _open(
  WidgetTester tester,
  SkillDb db, {
  String location = SettingsPaths.aiSkills,
  Size size = const Size(400, 4000),
  double textScale = 1,
}) => openAiSettings(
  tester,
  location: location,
  size: size,
  textScale: textScale,
  overrides: db.overrides,
);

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
}
