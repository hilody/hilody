import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/ai/state/chat_core_provider.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/platform/data/noop_window_close_guard.dart';
import 'package:hilody/src/platform/domain/settings_store.dart';
import 'package:hilody/src/platform/domain/window_close.dart';
import 'package:hilody/src/platform/state/device_id_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/platform/state/window_close_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/state/suggested_repos_provider.dart';
import 'package:hilody/src/router/ui/hilody_app.dart';
import 'package:hilody/src/screens/first_run/state/first_run_gate.dart';

import '../ai/support/stand_in_chat_core.dart';
import '../database/support/test_db.dart';
import 'fake_playback_commands.dart';
import 'fake_scan_commands.dart';
import 'memory_settings_store.dart';
import 'test_app_paths.dart';

/// Pumps [HilodyApp] with every provider that has a replaceable body
/// (scanner, player, first run) and every platform/database provider pinned
/// to a test value, so a test never depends on what a module seeds.
///
/// - [extensions]: exactly these are installed; null installs
///   [builtInExtensions]. Mechanics tests pass a synthetic set.
/// - [width] / [height]: logical window size (device pixel ratio 1).
/// - [settings], [scanner], [scan], [playback]: replace the matching default.
/// - [windowCloseGuard]: replaces the no-op guard (default), e.g. a recorder.
/// - [firstRunRequired]: replaces the `firstRunRequiredProvider` override
///   (default: false), e.g. one driven by a test notifier.
/// - [chatEngine]: a stand-in chat engine is registered; false for a test that
///   overrides `chatCoreProvider` itself or through an extension.
/// - [nowPlaying]: what the player publishes (default: nothing playing).
/// - [overrides]: added to the defaults. A container refuses two overrides of
///   one provider, so they must not repeat a provider pinned above.
///
/// Returns the container. The database is closed after the container is
/// disposed, and the temporary directory is removed last.
Future<ProviderContainer> pumpHilodyApp(
  WidgetTester tester, {
  List<HilodyExtension>? extensions,
  List<Override> overrides = const [],
  double width = 1280,
  double height = 800,
  SettingsStore? settings,
  FakeScanCommands? scanner,
  ScanStatus scan = const ScanIdle(),
  FakePlaybackCommands? playback,
  WindowCloseGuard? windowCloseGuard,
  Override? firstRunRequired,
  bool settle = true,
  NowPlaying nowPlaying = NowPlaying.none,
  bool chatEngine = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.reset);

  // Teardowns run last-in first: container, then database, then directory.
  final root = Directory.systemTemp.createTempSync('hilody_widget_test');
  addTearDown(() => root.deleteSync(recursive: true));
  final db = openTestDb();
  addTearDown(db.close);

  final registry = ExtensionRegistry()
    ..install(extensions ?? builtInExtensions);
  final container = ProviderContainer(
    overrides: [
      extensionRegistryProvider.overrideWithValue(registry),
      nativeVersionsProvider.overrideWithValue('bridge test'),
      settingsStoreProvider.overrideWithValue(
        settings ?? MemorySettingsStore(),
      ),
      deviceIdProvider.overrideWithValue('test-device'),
      windowCloseGuardProvider.overrideWithValue(
        windowCloseGuard ?? const NoopWindowCloseGuard(),
      ),
      appPathsProvider.overrideWithValue(TestAppPaths.under(root)),
      appDatabaseProvider.overrideWithValue(db),
      scanStatusProvider.overrideWith((ref) => Stream.value(scan)),
      libraryScanCommandsProvider.overrideWithValue(
        scanner ?? FakeScanCommands(),
      ),
      playbackCommandsProvider.overrideWithValue(
        playback ?? FakePlaybackCommands(),
      ),
      nowPlayingProvider.overrideWith((ref) => Stream.value(nowPlaying)),
      // No page may start the download of the suggestions.
      suggestedReposProvider.overrideWith((ref) => Stream.value(const [])),
      firstRunRequired ?? firstRunRequiredProvider.overrideWithValue(false),
      if (chatEngine) chatCoreProvider.overrideWithValue(StandInChatCore()),
      ...registry.overrides,
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const HilodyApp()),
  );
  if (settle) await tester.pumpAndSettle();
  return container;
}
