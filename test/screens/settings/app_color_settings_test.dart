import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/system_accent.dart';
import 'package:hilody/src/platform/state/app_wallpaper_seed.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/screens/settings/state/app_color_settings.dart';
import 'package:hilody_ui/hilody_ui.dart' show hilodySeedArgb;

import '../../support/memory_settings_store.dart';

const _green = 0xFF2E7D32;
const _violet = 0xFF6A1B9A;

void main() {
  late MemorySettingsStore store;
  late ProviderContainer c;

  setUp(() {
    store = MemorySettingsStore();
    c = ProviderContainer(
      overrides: [settingsStoreProvider.overrideWithValue(store)],
    );
    addTearDown(c.dispose);
  });

  AppColorConfig config() => c.read(appColorConfigProvider);
  AppColorConfigNotifier notifier() => c.read(appColorConfigProvider.notifier);
  Color seed(Brightness b) => c.read(resolvedAppSeedProvider(b));

  test('nothing stored: the cover, with the brand seed behind it', () {
    expect(config(), const AppColorConfig());
    expect(config().kind, AppColorKind.cover);
    expect(seed(Brightness.light), const Color(hilodySeedArgb));
  });

  test('a config survives the store', () {
    const value = AppColorConfig(
      kind: AppColorKind.custom,
      customLight: _green,
      customDark: _violet,
      separateDark: true,
    );
    expect(
      appColorConfigSetting.decode(appColorConfigSetting.encode(value)),
      value,
    );
  });

  test('stored colours are made opaque', () {
    store.write('app.color_source', {
      'kind': 'custom',
      'customLight': 0x2E7D32,
    });
    expect(config().customLight, _green);
  });

  for (final (name, json) in <(String, Object)>[
    ('not a map', 'custom'),
    ('no kind', {'customLight': _green}),
    ('unknown kind', {'kind': 'moon'}),
    ('negative colour', {'kind': 'custom', 'customLight': -1}),
    ('over 32 bits', {'kind': 'custom', 'customDark': 0x100000000}),
    ('a double', {'kind': 'custom', 'customLight': 1.5}),
    ('a bad switch', {'kind': 'custom', 'separateDark': 'yes'}),
  ]) {
    test('unreadable ($name): the default', () {
      store.write('app.color_source', json);
      expect(config(), const AppColorConfig());
    });
  }

  test('custom with no colour stored falls back to the brand seed', () {
    store.write('app.color_source', {'kind': 'custom', 'separateDark': true});
    expect(seed(Brightness.light), const Color(hilodySeedArgb));
    expect(seed(Brightness.dark), const Color(hilodySeedArgb));
  });

  test('custom starts from the seed in use, then remembers its own', () async {
    await notifier().selectCustom(_green);
    expect(seed(Brightness.light), const Color(_green));
    await notifier().setCustomLight(_violet);
    await notifier().selectCover();
    expect(config().customLight, _violet);
    await notifier().selectCustom(_green);
    expect(seed(Brightness.light), const Color(_violet));
  });

  test('a separate dark colour starts as the light one and comes back after '
      'off and on', () async {
    await notifier().setCustomLight(_green);
    await notifier().setSeparateDark(true);
    expect(config().customDark, _green);
    await notifier().setCustomDark(_violet);
    expect(seed(Brightness.light), const Color(_green));
    expect(seed(Brightness.dark), const Color(_violet));
    await notifier().setSeparateDark(false);
    expect(seed(Brightness.dark), const Color(_green));
    await notifier().setSeparateDark(true);
    expect(seed(Brightness.dark), const Color(_violet));
  });

  test('wallpaper uses the stored wallpaper colour', () async {
    store.write('app.wallpaperSeed', _green);
    await notifier().selectWallpaper();
    expect(seed(Brightness.light), const Color(_green));
    expect(seed(Brightness.dark), const Color(_green));
  });

  test('an unreadable wallpaper colour is none', () {
    store.write('app.wallpaperSeed', -5);
    expect(c.read(appWallpaperSeedProvider), isNull);
  });

  testWidgets('the wallpaper colour follows the platform; pending keeps it', (
    tester,
  ) async {
    late WidgetRef ref;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: Consumer(
          builder: (_, r, _) {
            ref = r;
            return const SizedBox();
          },
        ),
      ),
    );
    syncAppWallpaperSeed(ref, SystemAccentAvailable(_green));
    expect(store.read('app.wallpaperSeed'), _green);
    syncAppWallpaperSeed(ref, const SystemAccentPending());
    expect(store.read('app.wallpaperSeed'), _green);
    syncAppWallpaperSeed(
      ref,
      const SystemAccentUnavailable(SystemAccentUnavailableReason.unsupported),
    );
    expect(store.read('app.wallpaperSeed'), isNull);
    await tester.pump();
  });
}
