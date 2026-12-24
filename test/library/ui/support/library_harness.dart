import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/state/music_folders_providers.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/library/ui/browse/library_routes.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/async_settle.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_app_paths.dart';

/// Reload interval of the lists in these tests (the app waits 1 s).
const testRefresh = Duration(milliseconds: 100);

/// The library routes in a router of their own (no app shell), with a test
/// database, a recording player and short reload intervals.
class LibraryHarness {
  LibraryHarness._(
    this.container,
    this.router,
    this.db,
    this.playback,
    this.sourceId,
    this._folderFeed,
    this._nowFeed,
  );

  final ProviderContainer container;
  final GoRouter router;
  final AppDatabase db;
  final FakePlaybackCommands playback;
  final int sourceId;
  final StreamController<List<MusicFolder>> _folderFeed;
  final StreamController<NowPlaying> _nowFeed;
  final List<MusicFolder> _folders = [];
  int _folderSeq = 0;

  /// Adds a music folder (a source with its own tracks) to what
  /// `musicFoldersProvider` reports and returns it.
  Future<MusicFolder> addFolder(
    String name, {
    String? root,
    StorageVolume volume = const StorageVolume(
      root: '/home/u',
      kind: StorageVolumeKind.home,
    ),
  }) async {
    final uid = 'uid-${_folderSeq++}-$name';
    final id = await addSource(db, uid: uid, name: name);
    final folder = MusicFolder(
      sourceId: id,
      sourceUid: uid,
      root: root ?? '/home/u/$name',
      volume: volume,
      name: name,
    );
    _folders.add(folder);
    _folderFeed.add(List.of(_folders));
    return folder;
  }

  /// Changes what the player reports as loaded.
  void setNowPlaying(NowPlaying value) => _nowFeed.add(value);

  /// The titles of the song rows built, top to bottom.
  List<String> songTitles(WidgetTester tester) => [
    for (final t in tester.widgetList<SongTile>(find.byType(SongTile)))
      t.info.title,
  ];

  /// Location of the page on top (pushed pages included).
  String get location => router.state.uri.toString();

  /// Runs the pending reloads: past the throttle of the lists. The in-memory
  /// database answers on the real event loop, the throttle waits in fake
  /// time, so each round runs the real event loop once and then the fake
  /// clock. This drains in-memory work only: it gives real file I/O no real
  /// time, so a test that waits on a file (stat, read, decode) must wait on
  /// the result with `pumpUntil`, never with more rounds of this.
  Future<void> settle(WidgetTester tester, {int rounds = 5}) async {
    // A reload waits as long as the last load took in real time (at most
    // 5 s), so each round moves the fake clock well past the interval.
    await settleIo(tester, rounds: rounds, step: const Duration(seconds: 2));
  }
}

/// Pumps the library routes at [initial] on a window of [width] x [height].
///
/// [settings] is the store behind the settings (a test that opens a second
/// container on the same data passes its own).
/// [header] wraps the pages the way the app shell does (a header scope).
/// [selectionBar] puts the selection slot under the pages in a shell route,
/// as the mobile shell does: inside the router, in the page route of the root
/// navigator, with the library pages in a navigator of their own.
/// Write fixtures after this returns: the database is the harness's own.
Future<LibraryHarness> pumpLibrary(
  WidgetTester tester, {
  String initial = '/library',
  double width = 390,
  double height = 844,
  List<Override> overrides = const [],
  FakePlaybackCommands? playback,
  Widget Function(Widget child)? header,
  List<MusicFolder> folders = const [],
  ScanStatus scan = const ScanIdle(),
  Locale locale = const Locale('en'),
  Widget? selectionBar,
  MemorySettingsStore? settings,
  List<RouteBase> extraRoutes = const [],
  bool rootScaffold = true,
  ExtensionRegistry? registry,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.reset);
  final root = Directory.systemTemp.createTempSync('hilody_library_ui');
  addTearDown(() => root.deleteSync(recursive: true));
  final db = openTestDb();
  addTearDown(db.close);
  final player = playback ?? FakePlaybackCommands();
  final pages = <RouteBase>[
    libraryRoute(),
    GoRoute(
      path: '/probe',
      builder: (context, _) => Column(
        children: [
          PageHeader(title: 'Probe', onBack: context.pop),
          const Text('probe page'),
        ],
      ),
    ),
    ...extraRoutes,
  ];
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      if (selectionBar == null)
        ...pages
      else
        ShellRoute(
          builder: (context, state, child) => Column(
            children: [
              Expanded(child: child),
              selectionBar,
            ],
          ),
          routes: pages,
        ),
    ],
  );
  addTearDown(router.dispose);
  final folderFeed = StreamController<List<MusicFolder>>();
  addTearDown(() => unawaited(folderFeed.close()));
  folderFeed.add(folders);
  final nowFeed = StreamController<NowPlaying>();
  addTearDown(() => unawaited(nowFeed.close()));
  nowFeed.add(NowPlaying.none);
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      extensionRegistryProvider.overrideWithValue(
        registry ?? ExtensionRegistry(),
      ),
      settingsStoreProvider.overrideWithValue(
        settings ?? MemorySettingsStore(),
      ),
      appPathsProvider.overrideWithValue(TestAppPaths.under(root)),
      playbackCommandsProvider.overrideWithValue(player),
      nowPlayingProvider.overrideWith((ref) => nowFeed.stream),
      scanStatusProvider.overrideWith((ref) => Stream.value(scan)),
      musicFoldersProvider.overrideWith((ref) => folderFeed.stream),
      browseRefreshIntervalProvider.overrideWithValue(testRefresh),
      folderRefreshIntervalProvider.overrideWithValue(testRefresh),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  final sourceId = await addSource(db);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: buildHilodyTheme(brightness: Brightness.light),
        locale: locale,
        routerConfig: router,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        // The app shell supplies a Scaffold (Material) and the header scope.
        builder: (context, child) {
          final page = child ?? const SizedBox.shrink();
          final body = header == null ? page : header(page);
          // Without it, as in the app: nothing over the sheets takes a toast.
          return rootScaffold ? Scaffold(body: body) : Material(child: body);
        },
      ),
    ),
  );
  final harness = LibraryHarness._(
    container,
    router,
    db,
    player,
    sourceId,
    folderFeed,
    nowFeed,
  );
  await harness.settle(tester);
  return harness;
}
