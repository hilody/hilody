import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/scan/scan_folders.dart';
import 'package:hilody/src/library/domain/library_tabs.dart';
import 'package:hilody/src/library/state/library_tabs_providers.dart';
import 'package:hilody/src/library/state/music_folders_providers.dart';
import 'package:hilody/src/screens/settings/state/appearance_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
import 'support/first_run_host.dart';
import '../../support/memory_settings_store.dart';

Finder _tooltip(String message) => find.byWidgetPredicate(
  (w) => w is Tooltip && w.message == message,
  description: 'tooltip "$message"',
);

class _GatedFlush extends MemorySettingsStore {
  final gate = Completer<void>();

  @override
  Future<void> flush() => gate.future;
}

void main() {
  testWidgets('has no permission group', (tester) async {
    await pumpFirstRun(tester);
    expect(find.text('Welcome to Hilody'), findsOneWidget);
    expect(find.text('Permissions'), findsNothing);
    expect(find.byType(PermissionCard), findsNothing);
  });

  testWidgets('the system music folder is chosen and marked Suggested', (
    tester,
  ) async {
    final catalog = FakeCatalog()..suggestion = '/home/u/Music';
    final h = await pumpFirstRun(tester, catalog: catalog);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('Suggested'), findsOneWidget);
    expect(find.text('~/Music'), findsOneWidget);
    expect(await liveScanFolders(h.db), hasLength(1));
  });

  testWidgets('removing the suggested folder keeps it removed', (tester) async {
    final catalog = FakeCatalog()..suggestion = '/home/u/Music';
    final h = await pumpFirstRun(tester, catalog: catalog);
    await tester.tap(find.byIcon(KIcons.close));
    await tester.pumpAndSettle();
    expect(find.text('Music'), findsNothing);
    expect(find.text('No folder chosen yet.'), findsOneWidget);
    expect(await liveScanFolders(h.db), isEmpty);
  });

  testWidgets('without a system music folder it says so', (tester) async {
    await pumpFirstRun(tester);
    expect(
      find.text(
        'Hilody could not find the system Music folder. Add the folder that '
        'holds your music.',
      ),
      findsOneWidget,
    );
    expect(find.text('Suggested'), findsNothing);
  });

  testWidgets('the arrow is there, dimmed with a tooltip, until a folder is '
      'chosen', (tester) async {
    final h = await pumpFirstRun(tester);
    final button = find.byType(SetupNextButton);
    expect(button, findsOneWidget);
    expect(tester.widget<SetupNextButton>(button).visible, isTrue);
    expect(tester.widget<SetupNextButton>(button).onPressed, isNull);
    expect(_tooltip('Add at least one music folder'), findsOneWidget);

    h.catalog.picks.add('/home/u/Songs');
    await tester.tap(find.text('Add folder…'));
    await tester.pumpAndSettle();
    expect(tester.widget<SetupNextButton>(button).onPressed, isNotNull);
    expect(find.text('~/Songs'), findsOneWidget);
  });

  testWidgets('shows none of the Android rescan states and never refreshes the '
      'index; the system dialog still adds the folder', (tester) async {
    final h = await pumpFirstRun(tester);
    await tester.pumpAndSettle();
    for (final text in [
      'Android sees no music',
      'Still no music',
      'Rescan',
      'Rescanning',
      'Could not rescan',
      'Could not load the folder list',
      'Looking for folders',
    ]) {
      expect(find.textContaining(text), findsNothing, reason: text);
    }
    expect(h.catalog.refreshCalls, 0);

    h.catalog.picks.add('/home/u/Songs');
    await tester.tap(find.text('Add folder…'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(h.catalog.pickStarts, [null]);
    expect(find.text('~/Songs'), findsOneWidget);
    expect(await liveScanFolders(h.db), hasLength(1));
    expect(find.textContaining('Rescan'), findsNothing);
    expect(h.catalog.refreshCalls, 0);
  });

  testWidgets('the arrow finishes setup: flag set, one scan asked, settings '
      'flushed', (tester) async {
    final catalog = FakeCatalog()..suggestion = '/home/u/Music';
    final h = await pumpFirstRun(tester, catalog: catalog);
    await tester.tap(find.byType(SetupNextButton));
    // The ring turns on, so nothing settles: a few frames are enough.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(h.settings.read('library.setup_done'), isTrue);
    expect(h.scanner.rescans, 1);
  });

  testWidgets('while finishing the arrow is a progress ring that takes no '
      'second tap', (tester) async {
    final catalog = FakeCatalog()..suggestion = '/home/u/Music';
    final h = await pumpFirstRun(tester, catalog: catalog);
    final gate = Completer<void>();
    h.scanner.gate = gate;
    await tester.tap(find.byType(SetupNextButton));
    await tester.pump();
    final button = find.byType(SetupNextButton);
    expect(tester.widget<SetupNextButton>(button).busy, isTrue);
    expect(
      find.descendant(
        of: button,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(KIcons.arrowForward), findsNothing);
    expect(find.bySemanticsLabel('Finishing…'), findsOneWidget);
    await tester.tap(button);
    await tester.pump();
    expect(h.scanner.rescans, 1);

    gate.complete();
    // The ring turns on, so nothing settles: a few frames are enough.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    // Done: the page is on its way out, the ring stays until it is gone.
    expect(tester.widget<SetupNextButton>(button).busy, isTrue);
  });

  testWidgets('a failed finish gives the arrow back and says so', (
    tester,
  ) async {
    final catalog = FakeCatalog()..suggestion = '/home/u/Music';
    final h = await pumpFirstRun(tester, catalog: catalog);
    h.scanner.failure = StateError('disk full');
    await tester.tap(find.byType(SetupNextButton));
    await tester.pumpAndSettle();
    final button = tester.widget<SetupNextButton>(find.byType(SetupNextButton));
    expect(button.busy, isFalse);
    expect(button.onPressed, isNotNull);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(
      tester.widget<SnackBar>(find.byType(SnackBar)).behavior,
      SnackBarBehavior.floating,
    );
    expect(find.byIcon(KIcons.arrowForward), findsOneWidget);
  });

  testWidgets('a finish that fails after the page is gone throws nothing', (
    tester,
  ) async {
    final store = _GatedFlush();
    await pumpFirstRun(
      tester,
      catalog: FakeCatalog()..suggestion = '/home/u/Music',
      settings: store,
    );
    await tester.tap(find.byType(SetupNextButton));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    store.gate.completeError(StateError('disk full'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a nested folder is refused with a message naming it', (
    tester,
  ) async {
    final catalog = FakeCatalog()..suggestion = '/home/u/Music';
    final h = await pumpFirstRun(tester, catalog: catalog);
    h.catalog.picks.add('/home/u/Music/Rock');
    await tester.tap(find.text('Add folder…'));
    await tester.pumpAndSettle();
    expect(find.text('“Rock” is already inside “Music”.'), findsOneWidget);
    expect(await liveScanFolders(h.db), hasLength(1));
  });

  testWidgets('the same folder twice says it is already chosen', (
    tester,
  ) async {
    final catalog = FakeCatalog()..suggestion = '/home/u/Music';
    final h = await pumpFirstRun(tester, catalog: catalog);
    h.catalog.picks.add('/home/u/Music');
    await tester.tap(find.text('Add folder…'));
    await tester.pumpAndSettle();
    expect(find.text('“Music” is already chosen.'), findsOneWidget);
  });

  testWidgets('the theme applies at once to the app', (tester) async {
    await pumpFirstRun(tester);
    expect(tester.themeMode, ThemeMode.system);
    await tester.tap(find.text('Theme'));
    await tester.pumpAndSettle();
    // Desktop: an anchored panel, not a sheet.
    expect(find.byType(BottomSheet), findsNothing);
    for (final icon in [
      KIcons.themeSystem,
      KIcons.themeDark,
      KIcons.themeLight,
    ]) {
      expect(find.byIcon(icon), findsOneWidget);
    }
    await tester.tap(find.text('Dark').last);
    await tester.pumpAndSettle();
    expect(tester.themeMode, ThemeMode.dark);
    expect(find.text('Dark'), findsOneWidget);
  });

  testWidgets('the language applies at once', (tester) async {
    final h = await pumpFirstRun(tester);
    await tester.tap(find.text('Language'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tiếng Việt').last);
    await tester.pumpAndSettle();
    expect(h.container.read(appLanguageProvider), AppLanguage.vi);
    expect(find.text('Chào mừng đến Hilody'), findsOneWidget);
  });

  testWidgets('the last enabled tab switch is locked', (tester) async {
    final h = await pumpFirstRun(tester);
    final tabs = [
      'Songs',
      'Albums',
      'Artists',
      'Genres',
      'Languages',
      'Folders',
    ];
    for (final name in tabs.take(5)) {
      await tester.tap(switchOf(name));
      await tester.pumpAndSettle();
    }
    // Offline does not exist here, so its "on" in the settings keeps no other
    // switch unlocked.
    expect(switchOf('Offline'), findsNothing);
    expect(
      h.container.read(libraryTabsProvider).enabled,
      contains(LibraryTab.offline),
    );
    expect(h.container.read(visibleLibraryTabsProvider), [LibraryTab.folders]);
    expect(tester.widget<KSwitch>(switchOf('Folders')).onChanged, isNull);
    expect(tester.widget<KSwitch>(switchOf('Songs')).onChanged, isNotNull);
  });

  testWidgets('a drag lands where it shows while Offline is hidden', (
    tester,
  ) async {
    final h = await pumpFirstRun(tester);
    final notifier = h.container.read(libraryTabsProvider.notifier);
    // Offline second, between two rows that are on screen.
    await notifier.reorder(LibraryTab.values.indexOf(LibraryTab.offline), 1);
    await tester.pumpAndSettle();

    // Songs down by one row: below Albums.
    final step =
        tester.getCenter(switchOf('Albums')).dy -
        tester.getCenter(switchOf('Songs')).dy;
    await tester.timedDrag(
      find.byIcon(KIcons.dragIndicator).first,
      Offset(0, step * 1.2),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(h.container.read(visibleLibraryTabsProvider).take(2), [
      LibraryTab.albums,
      LibraryTab.songs,
    ]);
  });

  testWidgets('removing a music folder removes its exclusions', (tester) async {
    final catalog = FakeCatalog()..suggestion = '/home/u/Music';
    final h = await pumpFirstRun(tester, catalog: catalog);
    final folder = (await h.container.read(musicFoldersProvider.future)).single;
    await h.editor.excludeFolder(folder, '/home/u/Music/Podcasts');
    await tester.pumpAndSettle();
    expect(find.text('Podcasts'), findsOneWidget);
    expect(find.text('~/Music/Podcasts'), findsOneWidget);

    await tester.tap(byIconButton('Remove Music'));
    await tester.pumpAndSettle();
    expect(find.text('Podcasts'), findsNothing);
    expect(find.text('No folder excluded.'), findsOneWidget);
    expect(await excludedPaths(h), isEmpty);
  });

  testWidgets('an exclusion is added from the system dialog starting in the '
      'music folder', (tester) async {
    final catalog = FakeCatalog()..suggestion = '/home/u/Music';
    final h = await pumpFirstRun(tester, catalog: catalog);
    h.catalog.picks.add('/home/u/Music/Live');
    await tester.tap(find.text('Add excluded folder…'));
    await tester.pumpAndSettle();
    expect(h.catalog.pickStarts, ['/home/u/Music']);
    expect(find.text('~/Music/Live'), findsOneWidget);
  });

  testWidgets('an exclusion outside every music folder is refused', (
    tester,
  ) async {
    final catalog = FakeCatalog()..suggestion = '/home/u/Music';
    final h = await pumpFirstRun(tester, catalog: catalog);
    h.catalog.picks.add('/home/u/Other');
    await tester.tap(find.text('Add excluded folder…'));
    await tester.pumpAndSettle();
    expect(find.text('“Other” is not inside a music folder.'), findsOneWidget);
  });

  testWidgets('exclusions cannot be added before a folder exists', (
    tester,
  ) async {
    await pumpFirstRun(tester);
    final row = tester.widget<SetupAddRow>(
      find.ancestor(
        of: find.text('Add excluded folder…'),
        matching: find.byType(SetupAddRow),
      ),
    );
    expect(row.onTap, isNull);
  });

  testWidgets('two quick taps on the arrow finish setup once', (tester) async {
    final catalog = FakeCatalog()..suggestion = '/home/u/Music';
    final h = await pumpFirstRun(tester, catalog: catalog);
    h.scanner.gate = Completer<void>();
    await tester.tap(find.byType(SetupNextButton));
    await tester.tap(find.byType(SetupNextButton), warnIfMissed: false);
    await tester.pump();
    expect(h.scanner.rescans, 1);
    h.scanner.gate!.complete();
    // The ring turns on, so nothing settles: a few frames are enough.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(h.scanner.rescans, 1);
  });

  testWidgets('picking / names the path, not an empty folder', (tester) async {
    final h = await pumpFirstRun(tester);
    h.catalog.picks.add('/');
    await tester.tap(find.text('Add folder…'));
    await tester.pumpAndSettle();
    expect(find.text('“/” is too broad to scan.'), findsOneWidget);
  });

  testWidgets('a column no wider than 640 on a wide window', (tester) async {
    await pumpFirstRun(tester, width: 1600);
    final box = tester.getSize(find.byType(SetupSection).first);
    expect(box.width, lessThanOrEqualTo(640));
  });
}

Future<List<String>> excludedPaths(FirstRunHarness h) async => [
  for (final f in await liveScanFolders(h.db)) ...await _keys(h, f.sourceId),
];

Future<List<String>> _keys(FirstRunHarness h, int sourceId) async {
  final rows = await h.db
      .customSelect(
        'SELECT folder_key FROM excluded_folders WHERE source_id = ? '
        'AND deleted_at IS NULL',
        variables: [Variable.withInt(sourceId)],
      )
      .get();
  return [for (final r in rows) r.read<String>('folder_key')];
}
