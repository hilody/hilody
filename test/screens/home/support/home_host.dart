import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/home/home_store_provider.dart';
import 'package:hilody/src/library/state/music_folders_providers.dart';
import 'package:hilody/src/library/state/scan/scan_startup.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/media_permissions.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody/src/platform/state/media_permissions_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/screens/ui/home_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/home/state/fake_home_store.dart';
import '../../../support/blocked_source_support.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/fake_scan_commands.dart';
import '../../../support/memory_settings_store.dart';

/// A [MediaPermissions] whose answers a test sets and counts.
class FakeMediaPermissions implements MediaPermissions {
  FakeMediaPermissions([MediaPermissionState? state])
    : state = state ?? const MediaPermissionState.notApplicable();

  MediaPermissionState state;

  /// What a request leaves behind (null: the state stays).
  MediaPermissionState? afterRequest;
  int requests = 0;

  /// A request waits for it when set; throws [failure] when that is set.
  Completer<void>? gate;
  Object? failure;
  int settingsOpened = 0;

  static const missing = MediaPermissionState(
    audio: MediaPermissionStatus.denied,
    images: MediaPermissionStatus.denied,
  );
  static const blocked = MediaPermissionState(
    audio: MediaPermissionStatus.permanentlyDenied,
    images: MediaPermissionStatus.denied,
  );
  static const granted = MediaPermissionState(
    audio: MediaPermissionStatus.granted,
    images: MediaPermissionStatus.granted,
  );

  @override
  Future<MediaPermissionState> status() async => state;

  @override
  Future<MediaPermissionState> requestAudio() async {
    requests++;
    if (failure != null) throw failure!;
    await gate?.future;
    return state = afterRequest ?? state;
  }

  @override
  Future<MediaPermissionState> requestImages() async => state;

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }
}

/// Everything a test of Home needs to look at after the pump.
class HomeHost {
  HomeHost({
    required this.store,
    required this.playback,
    required this.scan,
    required this.permissions,
    required this.router,
    required this.container,
  });

  final FakeHomeStore store;
  final FakePlaybackCommands playback;
  final FakeScanCommands scan;
  final FakeMediaPermissions permissions;
  final GoRouter router;
  final ProviderContainer container;
  int startups = 0;
}

const _defaultHomeFolder = MusicFolder(
  sourceId: 1,
  sourceUid: 'local-1',
  root: '/storage/emulated/0/Music',
  volume: StorageVolume(
    root: '/storage/emulated/0',
    kind: StorageVolumeKind.internal,
  ),
  name: 'Music',
);

/// Home over a fake store in a router whose only real page is Home: any other
/// location shows `page <location>`, so a test reads where a tap went.
Future<HomeHost> pumpHome(
  WidgetTester tester, {
  FakeHomeStore? store,
  double width = 400,
  double height = 900,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  FakeMediaPermissions? permissions,
  List<MusicFolder> musicFolders = const [_defaultHomeFolder],
  ScanStatus scanStatus = const ScanIdle(),
  Set<TrackId> current = const {},
  DateTime Function()? clock,
  List<Override> overrides = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.reset);
  final fake = store ?? FakeHomeStore();
  final playback = FakePlaybackCommands();
  final scan = FakeScanCommands();
  final perms = permissions ?? FakeMediaPermissions();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: HomePage()),
      ),
    ],
    errorBuilder: (_, state) =>
        Scaffold(body: Text('page ${state.uri.toString()}')),
  );
  addTearDown(router.dispose);
  late HomeHost host;
  final container = ProviderContainer(
    overrides: [
      homeStoreProvider.overrideWithValue(fake),
      homeClockProvider.overrideWithValue(
        clock ?? () => DateTime(2026, 12, 9, 12),
      ),
      playbackCommandsProvider.overrideWithValue(playback),
      libraryScanCommandsProvider.overrideWithValue(scan),
      scanStatusProvider.overrideWith((ref) => Stream.value(scanStatus)),
      scanStartupWorkProvider.overrideWithValue(() => host.startups++),
      mediaPermissionsProvider.overrideWithValue(perms),
      musicFoldersProvider.overrideWith((ref) => Stream.value(musicFolders)),
      favoriteTrackIdsProvider.overrideWith((ref) => Stream.value(const {})),
      isCurrentTrackProvider.overrideWith((ref, id) => current.contains(id)),
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      ...blockedSourceOverrides(),
      ...overrides,
    ],
  );
  host = HomeHost(
    store: fake,
    playback: playback,
    scan: scan,
    permissions: perms,
    router: router,
    container: container,
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        theme: buildHilodyTheme(brightness: brightness),
        locale: const Locale('en'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return host;
}

/// Takes the tree and the container down before the test ends (the Home
/// refresh and the database streams hold timers a finished test must not
/// leave behind).
Future<void> endHome(WidgetTester tester, HomeHost host) async {
  await tester.pumpWidget(const SizedBox());
  host.container.dispose();
  await tester.pump(const Duration(seconds: 1));
}
