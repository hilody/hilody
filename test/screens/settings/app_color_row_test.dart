import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/cover_colors.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/platform/domain/system_accent.dart';
import 'package:hilody/src/platform/state/system_accent_provider.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/player_ready.dart';
import 'package:hilody/src/playback/state/playing_cover_colors.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/state/app_color_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/setup/k_hex_color_field.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_system_accent.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';
import 'support/settings_host.dart';

const _green = 0xFF43A047;
const _violet = 0xFF8E24AA;
const _wallpaper = 0xFF4F7FC4;

Future<SettingsHarness> _open(
  WidgetTester tester, {
  Map<String, Object?>? config,
  int? storedWallpaper,
  SystemAccentState accent = const SystemAccentPending(),
  Size size = const Size(400, 1800),
}) async {
  final store = MemorySettingsStore();
  if (config != null) await store.write('app.color_source', config);
  if (storedWallpaper != null) {
    await store.write('app.wallpaperSeed', storedWallpaper);
  }
  final source = FakeSystemAccent(accent);
  addTearDown(source.dispose);
  final h = await pumpSettings(
    tester,
    location: SettingsPaths.appearance,
    size: size,
    store: store,
    overrides: [systemAccentSourceProvider.overrideWithValue(source)],
  );
  await tester.tap(find.text('Color'));
  await tester.pumpAndSettle();
  expect(find.byType(KColorSourcePicker), findsOneWidget);
  return h;
}

AppColorConfig _config(SettingsHarness h) =>
    h.container.read(appColorConfigProvider);

KColorSourcePicker _picker(WidgetTester tester) =>
    tester.widget(find.byType(KColorSourcePicker));

/// What the row's swatch paints.
LinearGradient _swatch(WidgetTester tester) {
  final box = tester.widget<DecoratedBox>(
    find.descendant(
      of: find.byType(KColorSwatch),
      matching: find.byType(DecoratedBox),
    ),
  );
  return (box.decoration as BoxDecoration).gradient! as LinearGradient;
}

KHexColorField _code(WidgetTester tester) =>
    tester.widget(find.byType(KHexColorField));

/// Types [code] in the open colour dialog and chooses it.
Future<void> _choose(WidgetTester tester, String code) async {
  await tester.enterText(find.byType(TextField), code);
  await tester.pump();
  await tester.tap(find.text('Choose'));
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, config, value) in [
    ('cover', null, 'From cover art'),
    ('wallpaper', {'kind': 'wallpaper'}, 'From device wallpaper'),
    ('custom', {'kind': 'custom'}, 'Custom'),
  ]) {
    testWidgets('the row names its source, above Pure black: $name', (
      tester,
    ) async {
      final store = MemorySettingsStore();
      if (config != null) await store.write('app.color_source', config);
      await pumpSettings(
        tester,
        location: SettingsPaths.appearance,
        size: const Size(400, 1800),
        store: store,
      );
      expect(find.text(value), findsOneWidget);
      expect(find.byType(KColorSwatch), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Color')).dy,
        lessThan(tester.getTopLeft(find.text('Pure black')).dy),
      );
    });
  }

  testWidgets('nothing playing: the default colour is announced, and opening '
      'the picker does not create the player', (tester) async {
    final h = await _open(tester);
    expect(find.text('Nothing playing · default color'), findsOneWidget);
    expect(h.container.read(playerControllerProvider.exists), isFalse);
  });

  for (final (name, accent, stored, seed, caption) in [
    (
      'available',
      SystemAccentAvailable(_wallpaper),
      null,
      _wallpaper,
      'Material You color',
    ),
    (
      'pending with a stored colour',
      const SystemAccentPending(),
      _wallpaper,
      _wallpaper,
      'Material You color',
    ),
    ('pending without one', const SystemAccentPending(), null, null, null),
    (
      'old Android',
      const SystemAccentUnavailable(
        SystemAccentUnavailableReason.needsAndroid12,
      ),
      null,
      null,
      'Needs Android 12 or later',
    ),
    (
      'unsupported',
      const SystemAccentUnavailable(SystemAccentUnavailableReason.unsupported),
      _wallpaper,
      null,
      'The system gives no color',
    ),
  ]) {
    testWidgets('the wallpaper card: $name', (tester) async {
      final h = await _open(tester, accent: accent, storedWallpaper: stored);
      final picker = _picker(tester);
      expect(picker.wallpaperSeed, seed == null ? null : Color(seed));
      expect(picker.wallpaperCaption, caption);
      await tester.tap(find.text('Device wallpaper'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(
        _config(h).kind,
        seed == null ? AppColorKind.cover : AppColorKind.wallpaper,
      );
    });
  }

  testWidgets('the desktop panel ends where its row ends', (tester) async {
    await _open(tester, size: const Size(1400, 900));
    expect(
      tester.getRect(find.byType(KColorSourcePicker)).right,
      tester
          .getRect(
            find.ancestor(
              of: find.text('Color').first,
              matching: find.byType(SetupValueRow),
            ),
          )
          .right,
    );
  });

  testWidgets('Linux names the accent colour', (tester) async {
    await _open(tester, accent: SystemAccentAvailable(_wallpaper));
    expect(_picker(tester).wallpaperCaption, 'System accent color');
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('iOS never has a wallpaper colour: no card for it', (
    tester,
  ) async {
    await _open(
      tester,
      accent: const SystemAccentUnavailable(
        SystemAccentUnavailableReason.unsupported,
      ),
    );
    expect(find.text('Cover art'), findsOneWidget);
    expect(find.text('Device wallpaper'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('custom starts from the colour in use', (tester) async {
    final h = await _open(
      tester,
      config: {'kind': 'wallpaper'},
      storedWallpaper: _wallpaper,
    );
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    expect(
      _config(h),
      const AppColorConfig(
        kind: AppColorKind.custom,
        customLight: _wallpaper,
        lastImage: AppColorKind.wallpaper,
      ),
    );
  });

  testWidgets('From an image returns to the wallpaper', (tester) async {
    final h = await _open(
      tester,
      config: {'kind': 'wallpaper'},
      accent: SystemAccentAvailable(_wallpaper),
    );
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('From an image'));
    await tester.pumpAndSettle();
    expect(_config(h).kind, AppColorKind.wallpaper);
  });

  testWidgets('linked: either box changes the one colour', (tester) async {
    final h = await _open(
      tester,
      config: {'kind': 'custom', 'customLight': _green},
    );
    await tester.tap(find.bySemanticsLabel('Dark, Follows Light'));
    await tester.pumpAndSettle();
    await _choose(tester, '8E24AA');
    expect(
      _config(h),
      const AppColorConfig(kind: AppColorKind.custom, customLight: _violet),
    );
  });

  testWidgets('separate: the dark box changes only the dark colour, and the '
      'switch keeps it', (tester) async {
    final h = await _open(
      tester,
      config: {'kind': 'custom', 'customLight': _green},
    );
    await tester.tap(find.text('Separate color for the dark theme'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Dark, #43A047'));
    await tester.pumpAndSettle();
    expect(find.text('Color · Dark'), findsOneWidget);
    await _choose(tester, '8E24AA');
    const separate = AppColorConfig(
      kind: AppColorKind.custom,
      customLight: _green,
      customDark: _violet,
      separateDark: true,
    );
    expect(_config(h), separate);
    await tester.tap(find.text('Separate color for the dark theme'));
    await tester.pumpAndSettle();
    expect(_config(h).effectiveDarkArgb, _green);
    await tester.tap(find.text('Separate color for the dark theme'));
    await tester.pumpAndSettle();
    expect(_config(h), separate);
  });

  testWidgets('Esc closes the colour dialog first, then the picker', (
    tester,
  ) async {
    final h = await _open(
      tester,
      size: const Size(1400, 1000),
      config: {'kind': 'custom', 'customLight': _green},
    );
    await tester.tap(find.bySemanticsLabel('Light, #43A047'));
    await tester.pumpAndSettle();
    expect(find.text('Choose'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Choose'), findsNothing);
    expect(find.byType(KColorSourcePicker), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(KColorSourcePicker), findsNothing);
    expect(_config(h).customLight, _green);
  });

  testWidgets('a playing track whose info is still loading is not called '
      'nothing', (tester) async {
    const id = TrackId(1);
    await pumpSettings(
      tester,
      location: SettingsPaths.appearance,
      size: const Size(400, 1800),
      overrides: [
        playerReadyProvider.overrideWithValue(true),
        nowPlayingProvider.overrideWith(
          (ref) => Stream.value(const NowPlaying(entryId: 1, trackId: id)),
        ),
        trackInfoProvider(id).overrideWith((ref) => const Stream.empty()),
      ],
    );
    await tester.tap(find.text('Color'));
    await tester.pumpAndSettle();
    expect(_picker(tester).coverCaption, isNull);
    expect(find.text('Nothing playing · default color'), findsNothing);
  });

  for (final (name, config, begin, colors) in [
    ('two tones of a picture', null, Alignment.topLeft, null),
    (
      'one custom colour',
      {'kind': 'custom', 'customLight': _green},
      Alignment.centerLeft,
      null,
    ),
    (
      'light and dark side by side',
      {
        'kind': 'custom',
        'customLight': _green,
        'customDark': _violet,
        'separateDark': true,
      },
      Alignment.centerLeft,
      const [Color(0xFF3B6939), Color(0xFFE8B5EF)],
    ),
  ]) {
    testWidgets('the swatch: $name', (tester) async {
      final store = MemorySettingsStore();
      if (config != null) await store.write('app.color_source', config);
      await pumpSettings(
        tester,
        location: SettingsPaths.appearance,
        size: const Size(400, 1800),
        store: store,
      );
      final scheme = Theme.of(tester.element(find.byType(KColorSwatch)))
          .colorScheme;
      final paint = _swatch(tester);
      expect(paint.begin, begin);
      final (first, second) = (paint.colors.first, paint.colors.last);
      if (config == null) {
        expect([first, second], [scheme.primary, scheme.tertiary]);
      } else if (colors == null) {
        expect([first, second], [scheme.primary, scheme.primary]);
      } else {
        expect([first, second], colors);
      }
    });
  }

  testWidgets('linked: the dialog is titled Color, opens on the colour and '
      'tones it for the theme in use', (tester) async {
    final store = MemorySettingsStore();
    await store.write('app.color_source', {
      'kind': 'custom',
      'customLight': _green,
    });
    await pumpSettings(
      tester,
      location: SettingsPaths.appearance,
      size: const Size(400, 1800),
      store: store,
      theme: buildHilodyTheme(brightness: Brightness.dark),
    );
    await tester.tap(find.text('Color'));
    await tester.pumpAndSettle();
    final titles = find.text('Color').evaluate().length;
    await tester.tap(find.bySemanticsLabel('Light, #43A047'));
    await tester.pumpAndSettle();
    expect(find.text('Color'), findsNWidgets(titles + 1));
    expect(_code(tester).value, const Color(_green));
    expect(_code(tester).dot, const Color(0xFFA1D39A));
  });

  testWidgets('separate: the dark dialog opens on the dark colour', (
    tester,
  ) async {
    await _open(
      tester,
      config: {
        'kind': 'custom',
        'customLight': _green,
        'customDark': _violet,
        'separateDark': true,
      },
    );
    await tester.tap(find.bySemanticsLabel('Dark, #8E24AA'));
    await tester.pumpAndSettle();
    expect(_code(tester).value, const Color(_violet));
  });

  testWidgets('the card gets the playing cover and its seed', (tester) async {
    const id = TrackId(1);
    final dir = Directory.systemTemp.createTempSync('app_color_row');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = MemorySettingsStore();
    await store.write('app.coverSeed', _violet);
    await pumpSettings(
      tester,
      location: SettingsPaths.appearance,
      size: const Size(400, 1800),
      store: store,
      overrides: [
        appPathsProvider.overrideWithValue(TestAppPaths.under(dir)),
        playerReadyProvider.overrideWithValue(true),
        nowPlayingProvider.overrideWith(
          (ref) => Stream.value(const NowPlaying(entryId: 1, trackId: id)),
        ),
        trackInfoProvider(id).overrideWith(
          (ref) => Stream.value(
            const TrackInfo(
              id: id,
              title: 'Blinding Lights',
              status: TrackAvailability.present,
              relPath: 'a.flac',
              coverKey: 'ab/0123456789abcdef0123456789abcdef',
            ),
          ),
        ),
      ],
    );
    await tester.tap(find.text('Color'));
    await tester.pumpAndSettle();
    expect(_picker(tester).cover, isA<TrackCover>());
    expect(_picker(tester).coverSeed, const Color(_violet));
  });

  testWidgets('the playing track: its title on the card, its colours and the '
      'wallpaper in the dialog', (tester) async {
    const id = TrackId(1);
    final source = FakeSystemAccent(SystemAccentAvailable(_wallpaper));
    addTearDown(source.dispose);
    final store = MemorySettingsStore();
    await store.write('app.color_source', {'kind': 'custom'});
    await pumpSettings(
      tester,
      location: SettingsPaths.appearance,
      size: const Size(400, 1800),
      store: store,
      overrides: [
        systemAccentSourceProvider.overrideWithValue(source),
        playerReadyProvider.overrideWithValue(true),
        nowPlayingProvider.overrideWith(
          (ref) => Stream.value(const NowPlaying(entryId: 1, trackId: id)),
        ),
        trackInfoProvider(id).overrideWith(
          (ref) => Stream.value(
            const TrackInfo(
              id: id,
              title: 'Blinding Lights',
              status: TrackAvailability.present,
              relPath: 'a.flac',
            ),
          ),
        ),
        playingCoverColorsProvider.overrideWithValue(
          const PlayingCoverColorsFound(
            CoverColors(seed: _violet, palette: [_violet, _violet, _green]),
          ),
        ),
      ],
    );
    await tester.tap(find.text('Color'));
    await tester.pumpAndSettle();
    expect(_picker(tester).coverCaption, 'Blinding Lights');
    await tester.tap(find.bySemanticsLabel(RegExp('^Light, ')));
    await tester.pumpAndSettle();
    for (final label in [
      'Cover #8E24AA',
      'Cover #43A047',
      'Wallpaper #4F7FC4',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
  });
}
