import 'dart:async';

import 'package:hilody/src/foundation/undo_break.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/backup/state/backup_pending_provider.dart';
import 'package:hilody/src/backup/state/backup_work_provider.dart';
import 'package:hilody/src/library/domain/info/unreadable_file.dart';
import 'package:hilody/src/library/domain/library_tabs.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/state/library_tabs_providers.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/data_page_fakes.dart';
import 'support/settings_host.dart';

Future<SettingsHarness> _open(
  WidgetTester tester,
  AllData all, {
  double width = 400,
  double scale = 1,
  Locale locale = const Locale('en'),
  bool offlineTab = false,
  List<Override> overrides = const [],
}) => pumpSettings(
  tester,
  location: SettingsPaths.data,
  size: Size(width, 2800),
  textScale: scale,
  locale: locale,
  overrides: [
    if (offlineTab)
      visibleLibraryTabsProvider.overrideWithValue([LibraryTab.offline]),
    ...dataPageOverrides(all),
    ...overrides,
  ],
  scaffold: true,
);

Finder _trash(String name) =>
    find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == name);

class _Importing extends BackupWorkNotifier {
  @override
  BackupWork? build() => BackupWork.import;
}

void main() {
  // The tests once per break, so that no break hides another: group `break 0`
  // is the control and must stay green.
  for (final number in const [0, 13, 19, 28]) {
    group('break $number:', () {
      setUp(() => undoBreak = number);
      tearDown(() => undoBreak = 0);
      _tests();
    });
  }
}

void _tests() {
  testWidgets('no row while nothing waits', (tester) async {
    await _open(tester, AllData());
    expect(find.textContaining('waiting'), findsNothing);
  });

  testWidgets('nothing is discarded while an import runs', (tester) async {
    await _open(
      tester,
      AllData()..pending = 3,
      overrides: [backupWorkProvider.overrideWith(_Importing.new)],
    );
    final l = lookupAppLocalizations(const Locale('en'));
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, l.settingsImportPendingDrop),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('a discard that fails says so', (tester) async {
    await _open(
      tester,
      AllData()..pending = 3,
      overrides: [
        dropBackupPendingProvider.overrideWithValue(
          () async => throw StateError('no'),
        ),
      ],
    );
    final l = lookupAppLocalizations(const Locale('en'));
    await tester.tap(
      find.widgetWithText(FilledButton, l.settingsImportPendingDrop),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(KDestructiveButton, l.settingsImportPendingDrop),
    );
    await tester.pumpAndSettle();
    expect(find.text(l.libraryActionFailed), findsOneWidget);
    expect(find.text(l.settingsImportPendingDropped), findsNothing);
  });

  testWidgets('waiting items are discarded only after asking', (tester) async {
    var drops = 0;
    await _open(
      tester,
      AllData()..pending = 318,
      overrides: [
        dropBackupPendingProvider.overrideWithValue(() async => drops++),
      ],
    );
    final l = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l.settingsImportPending(318)), findsOneWidget);
    final button = find.widgetWithText(
      FilledButton,
      l.settingsImportPendingDrop,
    );

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text(l.settingsImportPendingDropTitle(318)), findsOneWidget);
    expect(drops, 0);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(drops, 0);

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(KDestructiveButton, l.settingsImportPendingDrop),
    );
    await tester.pumpAndSettle();
    expect(drops, 1);
    expect(find.text(l.settingsImportPendingDropped), findsOneWidget);
  });

  for (final locale in ['en', 'vi']) {
    testWidgets('the waiting row fits at 200% in $locale', (tester) async {
      await _open(
        tester,
        AllData()..pending = 318,
        width: 360,
        scale: 2,
        locale: Locale(locale),
      );
      final l = lookupAppLocalizations(Locale(locale));
      expect(find.text(l.settingsImportPending(318)), findsOneWidget);
      expect(find.text(l.settingsImportPendingDrop), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the backup row opens the export page', (tester) async {
    await _open(tester, AllData());
    await tester.tap(find.text('Export to a file'));
    await tester.pumpAndSettle();
    expect(find.text('Pick what to export'), findsOneWidget);
  });

  testWidgets('lists every category and the total', (tester) async {
    await _open(tester, AllData());
    for (final name in [
      'Waveforms',
      'Downloaded lyrics',
      'Lyrics translations',
      'Transliterations',
      'Plugin logs',
      'Library, playlists, listening history',
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.text('8 KB'), findsOneWidget);
    // Eight categories and the streamed music can be cleared; the library
    // cannot.
    expect(
      find.byWidgetPredicate(
        (w) => w is KIconButton && w.icon == KIcons.delete,
      ),
      findsNWidgets(9),
    );
    expect(find.text('3 KB · Not cleared here'), findsOneWidget);
  });

  for (final (files, skipped, folders, value) in [
    (0, 0, <String>[], 'No files'),
    (1, 0, <String>[], '1 file'),
    (12, 3, <String>[], '15 files'),
    (1000, 0, <String>[], '1,000 files'),
    (0, 0, ['/card'], '1 folder cannot be opened'),
  ]) {
    testWidgets('the Music files row says "$value"', (tester) async {
      await _open(
        tester,
        AllData()
          ..unreadable = [
            for (var i = 0; i < files; i++)
              (path: '/music/$i.mp3', reason: UnreadableReason.broken),
          ]
          ..problems = (unreachable: folders, skipped: skipped),
      );
      expect(find.text(value), findsOneWidget);
    });
  }

  testWidgets('the Unreadable files row opens the list', (tester) async {
    final h = await _open(tester, AllData());
    await tester.tap(find.text('Unreadable files'));
    await tester.pumpAndSettle();
    expect(
      h.router.routerDelegate.currentConfiguration.last.matchedLocation,
      SettingsPaths.unreadable,
    );
  });

  testWidgets('one unreadable size leaves the others in the total', (
    tester,
  ) async {
    final all = AllData()..logs.failSize = true;
    await _open(tester, all);
    expect(find.text('7 KB'), findsOneWidget);
    expect(
      find.text('Size unavailable · Used when reporting a plugin problem'),
      findsOneWidget,
    );
  });

  testWidgets('the total waits for every size', (tester) async {
    final all = AllData()..logs.gate = Completer<void>();
    await _open(tester, all);
    expect(find.text('Calculating…'), findsOneWidget);
    all.logs.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('8 KB'), findsOneWidget);
  });

  testWidgets('a clear measures the other rows and the total again', (
    tester,
  ) async {
    final all = AllData();
    all.lyrics.onClear = () {
      all.readings.bytes = 0;
      all.database.bytes = 4 * 1024;
    };
    await _open(tester, all);
    await tester.tap(_trash('Clear downloaded lyrics'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 KB. Lyrics are looked up'), findsOneWidget);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(
      find.text('0 KB · Ones made on this device come back with the lyrics'),
      findsOneWidget,
    );
    expect(find.text('6 KB'), findsOneWidget);
  });

  testWidgets('a clear measures only what it can change', (tester) async {
    final all = AllData();
    await _open(tester, all);
    // Waveforms, lyrics, translations, readings, logs, database.
    expect(all.measured, [1, 1, 1, 1, 1, 1]);
    for (final (trash, expected) in [
      ('Clear waveforms', [2, 1, 1, 1, 1, 1]),
      ('Clear plugin logs', [2, 1, 1, 1, 2, 1]),
      ('Clear lyrics translations', [2, 1, 2, 1, 2, 2]),
      ('Clear downloaded lyrics', [2, 2, 2, 2, 2, 3]),
    ]) {
      await tester.tap(_trash(trash));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(all.measured, expected, reason: trash);
    }
  });

  testWidgets('a scan that starts under the question keeps the covers', (
    tester,
  ) async {
    final all = AllData()..covers.bytes = 2048;
    await _open(tester, all);
    expect(find.text('10 KB'), findsOneWidget);
    await tester.tap(_trash('Clear covers from your music'));
    await tester.pumpAndSettle();
    all.scan.add(const ScanRunning(phase: ScanPhase.covers, done: 0, total: 1));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(all.covers.bytes, 2048);
    expect(
      find.text('2 KB · Scanning: can be cleared when the scan ends'),
      findsOneWidget,
    );
  });

  testWidgets('covers being made again keep the trash off', (tester) async {
    await _open(
      tester,
      AllData()
        ..covers.bytes = 2048
        ..extracting = true,
    );
    expect(
      tester
          .widget<KIconButton>(_trash('Clear covers from your music'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('only the chosen covers ask with the destructive button', (
    tester,
  ) async {
    await _open(
      tester,
      AllData()
        ..customCovers.bytes = 1024
        ..onlineCovers.bytes = 1024,
    );
    for (final (trash, destructive) in [
      ('Delete covers you chose', findsOneWidget),
      ('Clear online covers', findsNothing),
    ]) {
      await tester.tap(_trash(trash));
      await tester.pumpAndSettle();
      expect(find.byType(KDestructiveButton), destructive, reason: trash);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('no dictionaries, no row', (tester) async {
    await _open(tester, AllData());
    expect(find.text('Downloaded dictionaries'), findsNothing);
    expect(find.text('8 KB'), findsOneWidget);
  });

  testWidgets('downloaded dictionaries have a row and count', (tester) async {
    await _open(tester, AllData()..hasDictionary = true);
    expect(find.text('Downloaded dictionaries'), findsOneWidget);
    expect(find.text('11 KB'), findsOneWidget);
  });

  testWidgets('the library is never negative', (tester) async {
    await _open(tester, AllData()..database.bytes = 1024);
    expect(find.text('0 KB · Not cleared here'), findsOneWidget);
  });

  testWidgets('an unreadable database leaves the caches in the total', (
    tester,
  ) async {
    await _open(tester, AllData()..database.failSize = true);
    expect(find.text('Size unavailable · Not cleared here'), findsOneWidget);
    expect(find.text('5 KB'), findsOneWidget);
  });

  for (final offlineTab in [false, true]) {
    testWidgets('the total points to the Offline tab only when there is one: '
        '$offlineTab', (tester) async {
      await _open(tester, AllData(), offlineTab: offlineTab);
      expect(
        find.text(
          offlineTab
              ? 'Estimate. Songs kept offline are under Library › Offline'
              : 'Estimate',
        ),
        findsOneWidget,
      );
    });
  }

  for (final locale in ['en', 'vi']) {
    testWidgets('fits a narrow screen at 200 % text in $locale', (
      tester,
    ) async {
      await _open(
        tester,
        AllData(),
        width: 360,
        scale: 2,
        locale: Locale(locale),
      );
      expect(tester.takeException(), isNull);
    });

    // The longest lines of a row are the ones a finished page never shows.
    testWidgets('every row state fits at 200 % text in $locale', (
      tester,
    ) async {
      final l = lookupAppLocalizations(Locale(locale));
      final all = AllData()
        ..waveforms.gate = Completer<void>()
        ..logs.failSize = true
        ..lyrics.failClear = true
        ..translations.clearGate = Completer<void>();
      await _open(
        tester,
        all,
        width: 360,
        scale: 2,
        locale: Locale(locale),
        offlineTab: true,
      );
      for (final trash in [
        l.settingsDataLyricsClear,
        l.settingsDataTranslationsClear,
      ]) {
        await tester.ensureVisible(_trash(trash));
        await tester.pump();
        await tester.tap(_trash(trash));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l.settingsDataClear));
        // The spinner of the clear that is held back never stops.
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.text(l.settingsDataError), findsOneWidget);
      expect(find.text(l.settingsDataClearing), findsOneWidget);
      expect(find.textContaining(l.settingsDataMeasuring), findsWidgets);
      expect(find.textContaining(l.settingsDataUnknown), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
