import 'dart:async';

import 'package:hilody/src/foundation/undo_break.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/foundation/domain/stored_data.dart';
import 'package:hilody/src/library/domain/library_tabs.dart';
import 'package:hilody/src/library/state/library_tabs_providers.dart';
import 'package:hilody/src/lyrics/state/lyrics_storage_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/playback/state/waveform_providers.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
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

Future<void> _open(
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
  // The whole file once per break, so that no break hides another: group
  // `break 0` is the control and must stay green.
  for (final number in [0, 34]) {
    group('break $number:', () {
      setUp(() => undoBreak = number);
      tearDown(() => undoBreak = 0);
      _tests();
    });
  }
}

void _tests() {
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
    // Five caches can be cleared; the library cannot.
    expect(
      find.byWidgetPredicate(
        (w) => w is KIconButton && w.icon == KIcons.delete,
      ),
      findsNWidgets(5),
    );
    expect(find.text('3 KB · Not cleared here'), findsOneWidget);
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
