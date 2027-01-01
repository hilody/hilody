import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/foundation/domain/stored_data.dart';
import 'package:hilody/src/library/domain/info/unreadable_file.dart';
import 'package:hilody/src/library/domain/library_tabs.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/state/cover_storage_providers.dart';
import 'package:hilody/src/library/state/custom_cover_providers.dart';
import 'package:hilody/src/library/state/library_tabs_providers.dart';
import 'package:hilody/src/library/state/scan/display_volumes_provider.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/library/state/unreadable_files_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_storage_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/online/state/online_cover_providers.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody/src/playback/state/waveform_providers.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/text/state/text_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/settings_host.dart';

class _Data implements StoredData {
  _Data(this.id, {this.bytes = 1024});
  @override
  final String id;
  int bytes;
  bool failSize = false;
  Completer<void>? gate;
  void Function()? onClear;
  int measured = 0;
  bool failClear = false;
  Completer<void>? clearGate;

  @override
  Future<int> sizeBytes() async {
    measured++;
    await gate?.future;
    if (failSize) throw StateError('unreadable');
    return bytes;
  }

  @override
  Future<void> clear() async {
    await clearGate?.future;
    if (failClear) throw StateError('clear failed');
    bytes = 0;
    onClear?.call();
  }
}

class _All {
  final covers = _Data('c', bytes: 0);
  final onlineCovers = _Data('o', bytes: 0);
  final customCovers = _Data('u', bytes: 0);
  final dictionaries = _Data('x', bytes: 3 * 1024);
  bool hasDictionary = false;
  final scan = StreamController<ScanStatus>.broadcast();
  bool extracting = false;
  List<UnreadableFile> unreadable = [];
  ScanProblems problems = noScanProblems;
  final waveforms = _Data('w');
  final lyrics = _Data('l');
  final translations = _Data('t');
  final readings = _Data('r');
  final logs = _Data('p');

  /// Lyrics, translations, readings and 3 KB of library.
  final database = _Data('d', bytes: 6 * 1024);

  List<int> get measured => [
    for (final d in [waveforms, lyrics, translations, readings, logs, database])
      d.measured,
  ];
}

Future<SettingsHarness> _open(
  WidgetTester tester,
  _All all, {
  double width = 400,
  double scale = 1,
  Locale locale = const Locale('en'),
  bool offlineTab = false,
}) => pumpSettings(
  tester,
  location: SettingsPaths.data,
  size: Size(width, 2800),
  textScale: scale,
  locale: locale,
  overrides: [
    if (offlineTab)
      visibleLibraryTabsProvider.overrideWithValue([LibraryTab.offline]),
    extractedCoverStorageProvider.overrideWithValue(all.covers),
    onlineCoverStorageProvider.overrideWithValue(all.onlineCovers),
    customCoverStorageProvider.overrideWithValue(all.customCovers),
    hasDictionaryProvider.overrideWithValue(all.hasDictionary),
    dictionaryStorageProvider.overrideWithValue(all.dictionaries),
    scanStatusProvider.overrideWith((ref) => all.scan.stream),
    coverExtractingProvider.overrideWith((ref) => all.extracting),
    unreadableFilesProvider.overrideWith((ref) => Stream.value(all.unreadable)),
    scanProblemsProvider.overrideWith((ref) => all.problems),
    displayVolumesProvider.overrideWith(
      (ref) => Completer<StorageVolumes>().future,
    ),
    waveformStorageProvider.overrideWithValue(all.waveforms),
    onlineLyricsStorageProvider.overrideWithValue(all.lyrics),
    translationStorageProvider.overrideWithValue(all.translations),
    readingCacheProvider.overrideWithValue(all.readings),
    pluginLogStorageProvider.overrideWithValue(all.logs),
    databaseUsageProvider.overrideWithValue(all.database),
  ],
);

Finder _trash(String name) =>
    find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == name);

void main() {
  testWidgets('the backup row opens the export page', (tester) async {
    await _open(tester, _All());
    await tester.tap(find.text('Export to a file'));
    await tester.pumpAndSettle();
    expect(find.text('Pick what to export'), findsOneWidget);
  });

  testWidgets('lists every category and the total', (tester) async {
    await _open(tester, _All());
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
        _All()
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
    final h = await _open(tester, _All());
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
    final all = _All()..logs.failSize = true;
    await _open(tester, all);
    expect(find.text('7 KB'), findsOneWidget);
    expect(
      find.text('Size unavailable · Used when reporting a plugin problem'),
      findsOneWidget,
    );
  });

  testWidgets('the total waits for every size', (tester) async {
    final all = _All()..logs.gate = Completer<void>();
    await _open(tester, all);
    expect(find.text('Calculating…'), findsOneWidget);
    all.logs.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('8 KB'), findsOneWidget);
  });

  testWidgets('a clear measures the other rows and the total again', (
    tester,
  ) async {
    final all = _All();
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
    final all = _All();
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
    final all = _All()..covers.bytes = 2048;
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
      _All()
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
      _All()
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
    await _open(tester, _All());
    expect(find.text('Downloaded dictionaries'), findsNothing);
    expect(find.text('8 KB'), findsOneWidget);
  });

  testWidgets('downloaded dictionaries have a row and count', (tester) async {
    await _open(tester, _All()..hasDictionary = true);
    expect(find.text('Downloaded dictionaries'), findsOneWidget);
    expect(find.text('11 KB'), findsOneWidget);
  });

  testWidgets('the library is never negative', (tester) async {
    await _open(tester, _All()..database.bytes = 1024);
    expect(find.text('0 KB · Not cleared here'), findsOneWidget);
  });

  testWidgets('an unreadable database leaves the caches in the total', (
    tester,
  ) async {
    await _open(tester, _All()..database.failSize = true);
    expect(find.text('Size unavailable · Not cleared here'), findsOneWidget);
    expect(find.text('5 KB'), findsOneWidget);
  });

  for (final offlineTab in [false, true]) {
    testWidgets('the total points to the Offline tab only when there is one: '
        '$offlineTab', (tester) async {
      await _open(tester, _All(), offlineTab: offlineTab);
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
      await _open(tester, _All(), width: 360, scale: 2, locale: Locale(locale));
      expect(tester.takeException(), isNull);
    });

    // The longest lines of a row are the ones a finished page never shows.
    testWidgets('every row state fits at 200 % text in $locale', (
      tester,
    ) async {
      final l = lookupAppLocalizations(Locale(locale));
      final all = _All()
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
