import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding, runApp;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/kanaru.dart';
import 'package:kanaru/kanaru_bootstrap.dart';
import 'package:kanaru/kanaru_error_app.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/extension/state/extension_providers.dart';
import 'package:kanaru/src/fonts/data/font_registrar.dart';
import 'package:kanaru/src/fonts/state/font_providers.dart';
import 'package:kanaru/src/foundation/app_logger.dart';
import 'package:kanaru/src/library/ui/menus/song_lyrics_entry.dart';
import 'package:kanaru/src/lyrics/data/native_local_lyrics_reader.dart';
import 'package:kanaru/src/lyrics/state/lyrics_reader_provider.dart';
import 'package:kanaru/src/lyrics/ui/song_lyrics_entry_impl.dart';
import 'package:kanaru/src/platform/data/app_paths_factory.dart';
import 'package:kanaru/src/platform/data/file_device_id.dart';
import 'package:kanaru/src/platform/data/json_settings_store.dart';
import 'package:kanaru/src/platform/data/native_library.dart';
import 'package:kanaru/src/platform/state/device_id_provider.dart';
import 'package:kanaru/src/platform/state/media_permissions_provider.dart';
import 'package:kanaru/src/platform/state/platform_providers.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/router/ui/kanaru_app.dart';
import 'package:kanaru/src/screens/first_run/state/first_run_gate.dart';
import 'package:kanaru_extensions/kanaru_extensions.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'fixtures.dart';
import 'harness.dart';

/// `startKanaru` of `harness.dart` with extra provider overrides.
///
/// `runKanaru` has no seam for overrides (the online module will override
/// `remotePlaybackProvider` inside it), so the start-up and the first-run
/// steps are mirrored here, without the font preparation. When `runKanaru`
/// takes overrides, this file goes away and the test calls `startKanaru`.
Future<RunningApp> startKanaruWithOverrides(
  WidgetTester tester, {
  required List<Override> overrides,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  setupLogging();
  MediaKit.ensureInitialized();

  final paths = await createAppPaths();
  // The fixtures are a few seconds long: the library's minimum duration off.
  final settingsFile = File('${paths.configDir.path}/settings.json');
  final values = <String, Object?>{};
  if (await settingsFile.exists()) {
    final json = jsonDecode(await settingsFile.readAsString());
    if (json is Map<String, Object?> && json['values'] is Map) {
      values.addAll((json['values'] as Map).cast<String, Object?>());
    }
  }
  values['library.min_duration_ms'] = 0;
  await settingsFile.writeAsString(
    jsonEncode({'format': 'kanaru-settings', 'version': 1, 'values': values}),
  );

  final started = await bootstrap(
    extensions: [...builtInExtensions, ...bundledExtensions],
    loadNative: loadNativeLibrary,
    createPaths: createAppPaths,
    openSettings: (p) =>
        JsonSettingsStore.open(File('${p.configDir.path}/settings.json')),
    loadDeviceId: (p) =>
        FileDeviceId(File('${p.dataDir.path}/device_id')).load(),
    openDatabase: (p) =>
        AppDatabase.file(File('${p.dataDir.path}/$databaseFileName')),
  );

  runApp(
    ProviderScope(
      overrides: [
        nativeVersionsProvider.overrideWithValue(started.nativeVersions),
        appPathsProvider.overrideWithValue(started.paths),
        settingsStoreProvider.overrideWithValue(started.settings),
        deviceIdProvider.overrideWithValue(started.deviceId),
        fontLoaderProvider.overrideWithValue(FontRegistrar()),
        appDatabaseProvider.overrideWithValue(started.database),
        extensionRegistryProvider.overrideWithValue(started.registry),
        localLyricsReaderProvider.overrideWithValue(NativeLocalLyricsReader()),
        songLyricsEntryProvider.overrideWithValue(const LyricsSongEntry()),
        translationAppLanguageOverride,
        chatHostOverride,
        askAiEntryOverride,
        ...overrides,
      ],
      child: const KanaruApp(),
    ),
  );
  await tester.pump();
  if (find.byType(KanaruErrorApp).evaluate().isNotEmpty) {
    throw TestFailure('The app failed to start (KanaruErrorApp is shown)');
  }
  final container = ProviderScope.containerOf(
    tester.element(find.byType(KanaruApp)),
  );
  final app = RunningApp(tester, container);

  if (container.read(firstRunRequiredProvider)) {
    final next = find.byType(SetupNextButton);
    var lastRefresh = DateTime.fromMillisecondsSinceEpoch(0);
    await app.pumpUntil(
      () {
        final now = DateTime.now();
        if (now.difference(lastRefresh) >= const Duration(seconds: 1)) {
          lastRefresh = now;
          unawaited(
            container
                .read(mediaPermissionStateProvider.notifier)
                .refresh()
                .then<void>(
                  (_) {},
                  onError: (Object e) =>
                      debugPrint('permission refresh failed: $e'),
                ),
          );
        }
        return next.hitTestable().evaluate().isNotEmpty &&
            tester.widget<SetupNextButton>(next).onPressed != null;
      },
      what:
          'first-run page with a default music folder (is XDG_MUSIC_DIR set?)',
    );
    await tester.tap(next);
    await app.pumpUntil(
      () => !container.read(firstRunRequiredProvider),
      what: 'setup to finish',
    );
  }

  container.read(routerProvider).go('/library/songs');
  await tester.pump();

  final wanted = {for (final t in fixtureTracks) t.title};
  await app.pumpUntil(
    () async => (await app.trackIdsByTitle()).keys.toSet().containsAll(wanted),
    what: 'every fixture track in the library (scan)',
    timeout: const Duration(seconds: 120),
  );
  return app;
}
