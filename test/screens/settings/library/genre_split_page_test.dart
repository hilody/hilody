import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import 'library_host.dart';

void main() {
  Future<LibraryHarness> open(WidgetTester tester) => openLibrary(
    tester,
    location: SettingsPaths.genreSplit,
    size: const Size(400, 2400),
  );

  Object? stored(LibraryHarness h, String key) => h.settings.store.read(key);

  testWidgets(
    'defaults: 3 separators, 7 kept genres, example, restore dimmed',
    (tester) async {
      await open(tester);
      expect(find.text('Split genres'), findsWidgets);
      expect(find.text(';'), findsOneWidget);
      expect(find.text('/'), findsOneWidget);
      expect(find.text(','), findsOneWidget);
      // `,` is already in defaults so only `&` appears as a suggestion chip.
      expect(find.text('+ ,'), findsNothing);
      expect(find.text('+ &'), findsOneWidget);
      // Example splits into four genres while keeping R&B/Soul whole.
      expect(find.text('Indie Rock'), findsOneWidget);
      expect(find.text('Synth-Pop'), findsOneWidget);
      expect(find.text('R&B/Soul'), findsNWidgets(2));
      expect(find.text('Electronic'), findsOneWidget);
      expect(find.text('Already the default'), findsOneWidget);
      final semantics = tester.ensureSemantics();
      expect(
        tester.getSemantics(
          find.widgetWithText(SetupRowFrame, 'Restore defaults'),
        ),
        isSemantics(isEnabled: false),
      );
      semantics.dispose();
    },
  );

  testWidgets('tapping + & suggestion adds it, rescans, and hints', (
    tester,
  ) async {
    final h = await open(tester);
    await tester.tap(find.text('+ &'));
    await tester.pump();
    expect(stored(h, 'library.genre_separators'), [
      ...defaultGenreSeparators,
      '&',
    ]);
    expect(h.scanner.plainRescans, 1);
    expect(h.scanner.fullRescans, 0);
    expect(
      find.textContaining('add compound genres that contain it to Keep whole'),
      findsOneWidget,
    );
  });

  testWidgets('removing a separator updates setting and rescans', (
    tester,
  ) async {
    final h = await open(tester);
    await tester.tap(find.bySemanticsLabel('Remove ;'));
    await tester.pump();
    expect(
      stored(h, 'library.genre_separators'),
      defaultGenreSeparators.where((e) => e != ';').toList(),
    );
    expect(h.scanner.plainRescans, 1);
  });

  testWidgets('restore asks first; confirm restores defaults and rescans', (
    tester,
  ) async {
    final h = await open(tester);
    await tester.tap(find.bySemanticsLabel('Remove ;'));
    await tester.pump();
    await tester.pumpAndSettle(const Duration(seconds: 5));
    await tester.tap(find.text('Restore defaults'));
    await tester.pumpAndSettle();
    expect(find.text('Restore the default genre split rules?'), findsOneWidget);
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(stored(h, 'library.genre_separators'), defaultGenreSeparators);
    expect(stored(h, 'library.genre_keep_whole'), defaultGenreKeepWhole);
    expect(h.scanner.plainRescans, 2);
    expect(find.text('Already the default'), findsOneWidget);
  });

  testWidgets('Library row shows count and opens Split genres', (tester) async {
    final h = await openLibrary(tester);
    expect(find.text('3 separators'), findsOneWidget);
    await tester.tap(find.text('Split genres'));
    await tester.pumpAndSettle();
    expect(h.settings.router.state.uri.toString(), SettingsPaths.genreSplit);
  });

  testWidgets('back arrow leads to Library', (tester) async {
    final h = await open(tester);
    await tester.tap(byIconButton('Back'));
    await tester.pumpAndSettle();
    expect(h.settings.router.state.uri.toString(), SettingsPaths.library);
  });
}
