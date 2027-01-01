import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/foundation/domain/stored_data.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/state/cover_storage_providers.dart';
import 'package:hilody/src/library/state/custom_cover_providers.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/library/state/unreadable_files_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_storage_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/online/state/online_cover_providers.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/state/stream_store_provider.dart';
import 'package:hilody/src/playback/state/waveform_providers.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/text/state/text_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/memory_settings_store.dart';
import 'support/fake_stream_cache.dart';
import 'support/settings_host.dart';

const _mb = 1 << 20;

final _en = lookupAppLocalizations(const Locale('en'));

/// An empty category: the other rows of the page.
class _Empty implements StoredData {
  _Empty(this.id);
  @override
  final String id;
  @override
  Future<int> sizeBytes() async => 0;
  @override
  Future<void> clear() async {}
}

Future<SettingsHarness> _open(
  WidgetTester tester,
  FakeStreamCache cache, {
  int? mb,
  double width = 400,
  double scale = 1,
  Locale locale = const Locale('en'),
  bool settle = true,
}) async {
  final store = MemorySettingsStore();
  if (mb != null) await writeSetting(store, streamCacheMbSetting, mb);
  return pumpSettings(
    tester,
    location: SettingsPaths.data,
    size: Size(width, 3200),
    textScale: scale,
    locale: locale,
    store: store,
    settle: settle,
    quietStreamCache: false,
    overrides: [
      streamCacheStorageProvider.overrideWithValue(cache),
      hasDictionaryProvider.overrideWithValue(false),
      scanStatusProvider.overrideWith((ref) => const Stream.empty()),
      unreadableFilesProvider.overrideWith((ref) => Stream.value(const [])),
      scanProblemsProvider.overrideWith((ref) => noScanProblems),
      coverExtractingProvider.overrideWith((ref) => false),
      for (final (provider, id) in [
        (extractedCoverStorageProvider, 'c'),
        (onlineCoverStorageProvider, 'o'),
        (customCoverStorageProvider, 'u'),
        (waveformStorageProvider, 'w'),
        (onlineLyricsStorageProvider, 'l'),
        (translationStorageProvider, 't'),
        (readingCacheProvider, 'r'),
        (pluginLogStorageProvider, 'p'),
        (databaseUsageProvider, 'd'),
      ])
        provider.overrideWithValue(_Empty(id)),
    ],
  );
}

int _stored(SettingsHarness h) => readSetting(h.store, streamCacheMbSetting);

final _row = find.text('Music you have streamed');

final _trashButton = find.byWidgetPredicate(
  (w) => w is KIconButton && w.tooltip == _en.settingsStreamClear,
);

KIconButton _trash(WidgetTester tester) => tester.widget(_trashButton);

Future<void> _pick(WidgetTester tester, String label) async {
  await tester.tap(find.text(_en.settingsStreamMax));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows what is kept and counts it in the total', (tester) async {
    final cache = FakeStreamCache(bytes: 740 * _mb);
    await _open(tester, cache);
    expect(
      find.text('740.0 MB · Plays again without using data'),
      findsOneWidget,
    );
    expect(find.text('1 GB'), findsOneWidget);
    expect(find.text('740.0 MB'), findsOneWidget);
  });

  testWidgets('measures, then keeps the trash off while empty', (tester) async {
    final cache = FakeStreamCache()..sizeGate = Completer<void>();
    await _open(tester, cache);
    expect(find.textContaining(_en.settingsDataMeasuring), findsWidgets);
    expect(_trash(tester).onPressed, isNull);
    cache.sizeGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('0 KB · Plays again without using data'), findsOneWidget);
    expect(_trash(tester).onPressed, isNull);
  });

  testWidgets('clearing asks, shows progress and a failure', (tester) async {
    final cache = FakeStreamCache(bytes: 2 * _mb)
      ..clearGate = Completer<void>()
      ..failClear = true;
    await _open(tester, cache);
    await tester.tap(_trashButton);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('2.0 MB. Playing these songs again'),
      findsOneWidget,
    );
    await tester.tap(find.text(_en.settingsDataClear));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(_en.settingsDataClearing), findsOneWidget);
    cache.clearGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text(_en.settingsDataError), findsOneWidget);
  });

  testWidgets('a lower limit asks what it drops; cancel keeps it', (
    tester,
  ) async {
    final h = await _open(tester, FakeStreamCache(bytes: 700 * _mb));
    await _pick(tester, '512 MB');
    expect(find.text('Lower to 512 MB?'), findsOneWidget);
    expect(find.textContaining('About 188.0 MB'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(_stored(h), 1024);
    // The picker stayed open.
    await tester.tap(find.text('512 MB').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.settingsStreamLower));
    await tester.pumpAndSettle();
    expect(_stored(h), 512);
  });

  testWidgets('a limit that cannot be weighed stays, and the row says why', (
    tester,
  ) async {
    final cache = FakeStreamCache(bytes: 700 * _mb)..failWouldDrop = true;
    final h = await _open(tester, cache);
    await _pick(tester, '512 MB');
    expect(_stored(h), 1024);
    expect(find.text('700.0 MB · ${_en.settingsDataUnknown}'), findsOneWidget);

    cache.failWouldDrop = false;
    await tester.tap(find.text('512 MB').last);
    await tester.pumpAndSettle();
    expect(find.textContaining(_en.settingsDataUnknown), findsNothing);
  });

  testWidgets('a lower limit that drops nothing is not asked about', (
    tester,
  ) async {
    final h = await _open(tester, FakeStreamCache(bytes: 100 * _mb));
    await _pick(tester, '512 MB');
    expect(find.text('Lower to 512 MB?'), findsNothing);
    expect(_stored(h), 512);
  });

  testWidgets('off asks, deletes everything and hides the row', (tester) async {
    final cache = FakeStreamCache(bytes: 2 * _mb);
    final h = await _open(tester, cache);
    await _pick(tester, _en.settingsStreamOff);
    expect(find.textContaining('2.0 MB of saved music'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(_stored(h), 1024);
    expect(cache.cleared, 0);

    await tester.tap(find.text(_en.settingsStreamOff).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.settingsStreamTurnOff));
    await tester.pumpAndSettle();
    expect(_stored(h), 0);
    expect(cache.cleared, 1);
    expect(_row, findsNothing);
    // The total dropped with it.
    expect(find.textContaining('2.0 MB'), findsNothing);

    await _pick(tester, '1 GB');
    expect(_row, findsOneWidget);
  });

  testWidgets('off that leaves files keeps the row until a retry', (
    tester,
  ) async {
    final cache = FakeStreamCache(bytes: 2 * _mb)..failClear = true;
    await _open(tester, cache);
    await _pick(tester, _en.settingsStreamOff);
    await tester.tap(find.text(_en.settingsStreamTurnOff));
    await tester.pumpAndSettle();
    expect(find.text('2.0 MB · ${_en.settingsDataError}'), findsOneWidget);

    cache.failClear = false;
    await tester.tap(_trashButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.settingsDataClear));
    await tester.pumpAndSettle();
    expect(_row, findsNothing);
  });

  for (final knows in [true, false]) {
    testWidgets('free space is promised only when known: $knows', (
      tester,
    ) async {
      await _open(tester, FakeStreamCache()..knowsSpace = knows);
      await tester.tap(find.text(_en.settingsStreamMax));
      await tester.pumpAndSettle();
      expect(
        find.text(
          knows
              ? _en.settingsStreamMaxCaption
              : _en.settingsStreamMaxCaptionNoReserve,
        ),
        findsOneWidget,
      );
    });
  }

  testWidgets('opened while off there is only the limit', (tester) async {
    await _open(tester, FakeStreamCache(), mb: 0);
    expect(_row, findsNothing);
    expect(find.text(_en.settingsStreamOff), findsOneWidget);
    // The total does not wait for the missing row.
    expect(find.textContaining(_en.settingsDataMeasuring), findsNothing);
  });

  testWidgets('downloading ahead is on by default and can be turned off', (
    tester,
  ) async {
    final h = await _open(tester, FakeStreamCache());
    expect(find.text(_en.settingsStreamPreloadDesc), findsOneWidget);
    expect(readSetting(h.store, preloadNextSetting), isTrue);
    await tester.tap(find.text(_en.settingsStreamPreload));
    await tester.pumpAndSettle();
    expect(readSetting(h.store, preloadNextSetting), isFalse);

    // Nothing is stored while the cache is off, so there is nothing to offer.
    await _pick(tester, _en.settingsStreamOff);
    expect(find.text(_en.settingsStreamPreload), findsNothing);
  });

  testWidgets('a window without the folder shows the size only', (
    tester,
  ) async {
    final h = await _open(
      tester,
      FakeStreamCache(bytes: 2 * _mb)..locked = true,
    );
    expect(find.textContaining('2.0 MB · '), findsOneWidget);
    expect(_trash(tester).onPressed, isNull);
    await tester.tap(find.text(_en.settingsStreamMax));
    await tester.pumpAndSettle();
    expect(find.text('512 MB'), findsNothing);
    expect(_stored(h), 1024);
  });

  testWidgets('a nearly full disk is told on the row', (tester) async {
    await _open(tester, FakeStreamCache(bytes: _mb)..outOfSpace = true);
    expect(find.text('1.0 MB · ${_en.settingsStreamFull}'), findsOneWidget);
  });

  testWidgets('measures again after a change and on return', (tester) async {
    final cache = FakeStreamCache(bytes: _mb);
    await _open(tester, cache);
    cache.bytes = 3 * _mb;
    cache.changed();
    await tester.pumpAndSettle();
    expect(find.textContaining('3.0 MB · '), findsOneWidget);

    cache.bytes = 0;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('0 KB · Plays again'), findsOneWidget);
  });

  for (final width in [360.0, 1400.0]) {
    for (final locale in [const Locale('en'), const Locale('vi')]) {
      testWidgets('fits at 200 % text, $width wide, $locale', (tester) async {
        final l = lookupAppLocalizations(locale);
        final cache = FakeStreamCache(bytes: 700 * _mb)..outOfSpace = true;
        await _open(tester, cache, width: width, scale: 2, locale: locale);
        expect(find.textContaining(l.settingsStreamFull), findsOneWidget);
        await tester.tap(find.text(l.settingsStreamMax));
        await tester.pumpAndSettle();
        await tester.tap(find.text('512 MB').last);
        await tester.pumpAndSettle();
        expect(find.text(l.settingsStreamLower), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
