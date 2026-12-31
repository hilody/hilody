import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/domain/stored_data.dart';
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

  @override
  Future<int> sizeBytes() async {
    await gate?.future;
    if (failSize) throw StateError('unreadable');
    return bytes;
  }

  @override
  Future<void> clear() async {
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
  final library = _Data('d', bytes: 3 * 1024);
}

Future<void> _open(
  WidgetTester tester,
  _All all, {
  double width = 400,
  double scale = 1,
  Locale locale = const Locale('en'),
}) => pumpSettings(
  tester,
  location: SettingsPaths.data,
  size: Size(width, 2800),
  textScale: scale,
  locale: locale,
  overrides: [
    waveformStorageProvider.overrideWithValue(all.waveforms),
    onlineLyricsStorageProvider.overrideWithValue(all.lyrics),
    translationStorageProvider.overrideWithValue(all.translations),
    readingCacheProvider.overrideWithValue(all.readings),
    pluginLogStorageProvider.overrideWithValue(all.logs),
    libraryDataProvider.overrideWithValue(all.library),
  ],
);

Finder _trash(String name) =>
    find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == name);

void main() {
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
    all.lyrics.onClear = () => all.readings.bytes = 0;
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

  for (final locale in ['en', 'vi']) {
    testWidgets('fits a narrow screen at 200 % text in $locale', (
      tester,
    ) async {
      await _open(tester, _All(), width: 360, scale: 2, locale: Locale(locale));
      expect(tester.takeException(), isNull);
    });
  }
}
