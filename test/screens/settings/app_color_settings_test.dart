import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/system_accent.dart';
import 'package:hilody/src/platform/state/app_wallpaper_seed.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/screens/settings/state/app_color_settings.dart';
import 'package:hilody_ui/hilody_ui.dart' show hilodySeedArgb;
import 'package:logging/logging.dart';

import '../../support/memory_settings_store.dart';

const _green = 0xFF2E7D32;
const _violet = 0xFF6A1B9A;

/// Counts writes (the memory store reports only changes) and can fail them.
class _Store extends MemorySettingsStore {
  int writes = 0;
  bool failing = false;

  @override
  Future<void> write(String key, Object? value) {
    writes++;
    if (failing) return Future.error(StateError('disk full'));
    return super.write(key, value);
  }
}

void main() {
  late _Store store;
  late ProviderContainer c;

  setUp(() {
    store = _Store();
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

  test(
    'the last image source survives a visit to custom and the store',
    () async {
      await notifier().selectWallpaper();
      await notifier().selectCustom(_green);
      await notifier().setCustomDark(_violet);
      expect(config().imageKind, AppColorKind.wallpaper);
      final stored = store.read('app.color_source')! as Map;
      expect(stored['lastImage'], 'wallpaper');
      expect(
        appColorConfigSetting.decode(stored).imageKind,
        AppColorKind.wallpaper,
      );
    },
  );

  for (final (name, json, image)
      in <(String, Map<String, Object?>, AppColorKind)>[
        ('old, custom', {'kind': 'custom'}, AppColorKind.cover),
        ('old, wallpaper', {'kind': 'wallpaper'}, AppColorKind.wallpaper),
        (
          'unknown',
          {'kind': 'custom', 'lastImage': 'moon'},
          AppColorKind.cover,
        ),
        ('not a name', {'kind': 'custom', 'lastImage': 7}, AppColorKind.cover),
        (
          'behind a wallpaper kind',
          {'kind': 'wallpaper', 'lastImage': 'cover'},
          AppColorKind.wallpaper,
        ),
      ]) {
    test('the last image source, $name: the rest still loads', () {
      store.write('app.color_source', {...json, 'customLight': _green});
      expect(config().kind.name, json['kind']);
      expect(config().customLight, _green);
      expect(config().imageKind, image);
    });
  }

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

  test('picking a light colour switches the source to custom', () async {
    await notifier().setCustomLight(_green);
    expect(
      config(),
      const AppColorConfig(kind: AppColorKind.custom, customLight: _green),
    );
  });

  test('picking a dark colour switches to custom and turns the separate dark '
      'colour on', () async {
    await notifier().setCustomDark(_violet);
    expect(
      config(),
      const AppColorConfig(
        kind: AppColorKind.custom,
        customDark: _violet,
        separateDark: true,
      ),
    );
  });

  // The stored value is checked: the state is decoded again after a write,
  // which would hide a translucent one.
  for (final (name, key, pick)
      in <(String, String, Future<void> Function(AppColorConfigNotifier, int))>[
        ('selectCustom', 'customLight', (n, v) => n.selectCustom(v)),
        ('setCustomLight', 'customLight', (n, v) => n.setCustomLight(v)),
        ('setCustomDark', 'customDark', (n, v) => n.setCustomDark(v)),
      ]) {
    test('$name makes the colour opaque', () async {
      await pick(notifier(), _green & 0x00FFFFFF);
      expect((store.read('app.color_source')! as Map)[key], _green);
    });
  }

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

  Future<WidgetRef> pumpRef(WidgetTester tester) async {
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
    return ref;
  }

  testWidgets('the wallpaper colour follows the platform; pending keeps it', (
    tester,
  ) async {
    final ref = await pumpRef(tester);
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

  testWidgets('an unchanged wallpaper colour is not written again', (
    tester,
  ) async {
    final ref = await pumpRef(tester);
    syncAppWallpaperSeed(ref, SystemAccentAvailable(_green));
    syncAppWallpaperSeed(ref, SystemAccentAvailable(_green));
    expect(store.writes, 1);
    await tester.pump();
  });

  testWidgets('a failed wallpaper colour write is logged', (tester) async {
    final records = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(records.add);
    addTearDown(sub.cancel);
    final ref = await pumpRef(tester);
    store.failing = true;
    syncAppWallpaperSeed(ref, SystemAccentAvailable(_green));
    await tester.pump();
    expect(records.map((r) => (r.loggerName, r.level)), [
      ('AppWallpaperSeed', Level.WARNING),
    ]);
  });
}
