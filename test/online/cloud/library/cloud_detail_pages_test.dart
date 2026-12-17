import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/online/ui/cloud/cloud_routes.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/storage/domain/cloud/browse/browse_page.dart';
import 'package:hilody/src/storage/domain/cloud/browse/cloud_cards.dart';
import 'package:hilody/src/storage/domain/cloud/browse/library_cloud_browse.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/memory_settings_store.dart';

CloudAccountView _account(String uid, String name) => (
  uid: uid,
  kind: 'subsonic',
  name: name,
  account: 'user',
  root: 'http://192.168.1.10:4533',
  addedAt: 1000,
  lastScanAt: null,
);

CloudSongItem _song(
  String locator,
  String title,
  String artist, {
  String album = 'After Hours',
  int durationMs = 200000,
}) => CloudSongItem(
  accountUid: 'sub-1',
  locator: locator,
  relPath: '$artist/$title.flac',
  serverTags: CloudSongTags(
    title: title,
    artists: [artist],
    album: album,
    durationMs: durationMs,
    coverRef: 'cov-$locator',
  ),
);

class _FakeNetworkCost implements NetworkCost {
  final _changes = StreamController<NetworkCostLevel>.broadcast();

  @override
  NetworkCostLevel get current => NetworkCostLevel.unmetered;

  @override
  Stream<NetworkCostLevel> get changes => _changes.stream;

  @override
  Future<void> dispose() => _changes.close();
}

class _FakeSync extends Fake implements CloudSyncController {
  @override
  CloudSyncStatus status(String uid) => const CloudSyncStatus(SyncPhase.idle);

  @override
  Stream<CloudSyncStatus> watch(String uid) =>
      Stream.value(const CloudSyncStatus(SyncPhase.idle));

  @override
  void reportAuthFailed(String uid) {}
}

class _FakeDetailBrowse implements LibraryCloudBrowse {
  _FakeDetailBrowse({this.onAlbum, this.onArtist, this.onPlaylist});

  final Future<Result<CloudAlbumDetail, SourceError>> Function(String id)?
  onAlbum;
  final Future<Result<CloudArtistDetail, SourceError>> Function(String id)?
  onArtist;
  final Future<Result<CloudPlaylistDetail, SourceError>> Function(String id)?
  onPlaylist;

  @override
  Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> newest({
    String? pageToken,
    required CancelToken cancel,
  }) async => const Ok(BrowsePage(items: []));

  @override
  Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> albums({
    String? pageToken,
    required CancelToken cancel,
  }) async => const Ok(BrowsePage(items: []));

  @override
  Future<Result<BrowsePage<CloudArtistCard>, SourceError>> artists({
    String? pageToken,
    required CancelToken cancel,
  }) async => const Ok(BrowsePage(items: []));

  @override
  Future<Result<BrowsePage<CloudPlaylistCard>, SourceError>> playlists({
    String? pageToken,
    required CancelToken cancel,
  }) async => const Ok(BrowsePage(items: []));

  @override
  Future<Result<CloudAlbumDetail, SourceError>> album(
    String id, {
    required CancelToken cancel,
  }) async => onAlbum != null
      ? onAlbum!(id)
      : const Err(SourceError(SourceErrorKind.notFound));

  @override
  Future<Result<CloudArtistDetail, SourceError>> artist(
    String id, {
    required CancelToken cancel,
  }) async => onArtist != null
      ? onArtist!(id)
      : const Err(SourceError(SourceErrorKind.notFound));

  @override
  Future<Result<CloudPlaylistDetail, SourceError>> playlist(
    String id, {
    required CancelToken cancel,
  }) async => onPlaylist != null
      ? onPlaylist!(id)
      : const Err(SourceError(SourceErrorKind.notFound));

  @override
  Future<Result<CloudLibrarySearchResult, SourceError>> search(
    String query, {
    String? pageToken,
    required CancelToken cancel,
  }) async => const Ok(
    CloudLibrarySearchResult(
      songs: BrowsePage(items: []),
      albums: BrowsePage(items: []),
      artists: BrowsePage(items: []),
    ),
  );

  @override
  Future<Result<Uint8List?, SourceError>> cover(
    String coverRef, {
    int? size,
    required CancelToken cancel,
  }) async => const Ok(null);
}

class _DetailEnv {
  _DetailEnv({
    required this.db,
    required this.commands,
    required this.coverRequests,
  });

  final AppDatabase db;
  final FakePlaybackCommands commands;
  final List<CloudBrowseCoverRequest> coverRequests;
}

Future<_DetailEnv> _pumpDetailRoute(
  WidgetTester tester, {
  required String initialLocation,
  required _FakeDetailBrowse browse,
  Object? extra,
}) async {
  tester.view.physicalSize = const Size(412, 840);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final db = openTestDb();
  final sourceId = await addSource(
    db,
    kind: SourceKind.subsonic,
    uid: 'sub-1',
    name: 'Navidrome Home',
    root: 'http://192.168.1.10:4533',
  );
  await addMount(db, sourceId, root: 'http://192.168.1.10:4533');
  final settings = MemorySettingsStore();
  final network = _FakeNetworkCost();
  final sync = _FakeSync();
  final commands = FakePlaybackCommands();
  final coverRequests = <CloudBrowseCoverRequest>[];
  addTearDown(() async {
    await network.dispose();
    await db.close();
  });

  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      settingsStoreProvider.overrideWithValue(settings),
      networkCostProvider.overrideWithValue(network),
      cloudSyncProvider.overrideWithValue(sync),
      cloudAccountsProvider.overrideWith(
        (ref) => Stream.value([_account('sub-1', 'Navidrome Home')]),
      ),
      cloudBrowseLookupProvider.overrideWithValue(
        (uid, cancel) async => browse,
      ),
      cloudBrowseTouchProvider.overrideWithValue((uid) async {}),
      localLibraryCoverLookupProvider.overrideWithValue((
        request, {
        cancel,
      }) async {
        coverRequests.add(request);
        return null;
      }),
      browseTrackWriterProvider.overrideWithValue(BrowseTrackWriter(db)),
      playbackCommandsProvider.overrideWithValue(commands),
      isCurrentTrackProvider.overrideWith((ref, id) => false),
      isPlayingProvider.overrideWithValue(false),
    ],
  );
  addTearDown(container.dispose);

  final router = GoRouter(
    initialLocation: initialLocation,
    initialExtra: extra,
    routes: [
      GoRoute(
        path: '/online',
        builder: (_, _) => const Scaffold(body: Text('online-root')),
        routes: cloudRoutes(),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: buildHilodyTheme(brightness: Brightness.light),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _DetailEnv(db: db, commands: commands, coverRequests: coverRequests);
}

void main() {
  testWidgets(
    'album detail renders hero, local cover hints, plays via BrowseTrackWriter, and refreshes on pull-to-refresh',
    (tester) async {
      var loadCount = 0;
      final browse = _FakeDetailBrowse(
        onAlbum: (id) async {
          loadCount++;
          return Ok(
            CloudAlbumDetail(
              album: const CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-1',
                title: 'After Hours',
                artist: 'The Weeknd',
                year: 2020,
                coverRef: 'cov-al-1',
              ),
              songs: [
                _song('t-1', 'Blinding Lights', 'The Weeknd'),
                if (loadCount >= 2)
                  _song('t-2', 'Save Your Tears', 'The Weeknd'),
              ],
            ),
          );
        },
      );

      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-1'),
        browse: browse,
      );

      expect(find.text('After Hours'), findsWidgets);
      expect(find.text('The Weeknd'), findsWidgets);
      expect(find.text('Blinding Lights'), findsOneWidget);
      expect(find.text('Save Your Tears'), findsNothing);
      // No Radio or Copy link buttons on cloud detail hero.
      expect(byIconButton('Sao chép liên kết'), findsNothing);
      expect(byIconButton('Radio'), findsNothing);
      expect(byIconButton('Thêm vào…'), findsOneWidget);

      // Local cover hints passed on album hero including trackLocators.
      expect(
        env.coverRequests.any(
          (r) =>
              r.albumTitle == 'After Hours' &&
              r.albumArtist == 'The Weeknd' &&
              r.trackLocators.contains('t-1'),
        ),
        isTrue,
      );

      // Pull-to-refresh invokes controller.refresh() and bypasses cache.
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();
      expect(loadCount, 2);
      expect(find.text('Save Your Tears'), findsOneWidget);

      // Tapping Play ensures both tracks and plays them.
      await tester.tap(find.byTooltip('Phát'));
      await tester.pumpAndSettle();
      final rows = await env.db.select(env.db.tracks).get();
      expect(rows.map((r) => r.locator), containsAll(['t-1', 't-2']));
      final call = env.commands.calls.single as PlayTracksCall;
      expect(call.startIndex, 0);
      expect(call.shuffle, isFalse);
      expect(call.tracks, hasLength(2));
    },
  );

  testWidgets(
    'artist detail renders albums grid without play buttons and navigates to album',
    (tester) async {
      var artistLoads = 0;
      final browse = _FakeDetailBrowse(
        onArtist: (id) async {
          artistLoads++;
          return const Ok(
            CloudArtistDetail(
              artist: CloudArtistCard(
                accountUid: 'sub-1',
                id: 'ar-1',
                name: 'Ed Sheeran',
                albumCount: 1,
              ),
              albums: [
                CloudAlbumCard(
                  accountUid: 'sub-1',
                  id: 'al-div',
                  title: '÷ (Divide)',
                  artist: 'Ed Sheeran',
                ),
              ],
            ),
          );
        },
        onAlbum: (id) async => Ok(
          CloudAlbumDetail(
            album: const CloudAlbumCard(
              accountUid: 'sub-1',
              id: 'al-div',
              title: '÷ (Divide)',
              artist: 'Ed Sheeran',
            ),
            songs: [
              _song('s-1', 'Shape of You', 'Ed Sheeran', album: '÷ (Divide)'),
            ],
          ),
        ),
      );

      await _pumpDetailRoute(
        tester,
        initialLocation: cloudArtistPath('subsonic', 'sub-1', 'ar-1'),
        browse: browse,
      );

      expect(find.text('Ed Sheeran'), findsWidgets);
      expect(find.text('÷ (Divide)'), findsOneWidget);
      expect(find.byTooltip('Phát'), findsNothing);

      // Pull-to-refresh calls artist refresh.
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();
      expect(artistLoads, 2);

      // Tapping album pushes album detail route.
      await tester.tap(find.text('÷ (Divide)'));
      await tester.pumpAndSettle();
      expect(find.text('Shape of You'), findsOneWidget);
    },
  );

  testWidgets(
    'playlist detail plays songs via BrowseTrackWriter and refreshes on pull-to-refresh',
    (tester) async {
      var loads = 0;
      final browse = _FakeDetailBrowse(
        onPlaylist: (id) async {
          loads++;
          return Ok(
            CloudPlaylistDetail(
              playlist: const CloudPlaylistCard(
                accountUid: 'sub-1',
                id: 'pl-1',
                name: 'Workout Mix',
              ),
              songs: [
                _song(
                  'p-1',
                  'Levitating',
                  'Dua Lipa',
                  album: 'Future Nostalgia',
                ),
                if (loads >= 2)
                  _song(
                    'p-2',
                    'Flowers',
                    'Miley Cyrus',
                    album: 'Endless Summer',
                  ),
              ],
            ),
          );
        },
      );

      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudPlaylistPath('subsonic', 'sub-1', 'pl-1'),
        browse: browse,
      );

      expect(find.text('Workout Mix'), findsWidgets);
      expect(find.text('Levitating'), findsOneWidget);
      expect(find.text('Future Nostalgia'), findsOneWidget);

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();
      expect(loads, 2);
      expect(find.text('Flowers'), findsOneWidget);

      await tester.tap(find.text('Flowers'));
      await tester.pumpAndSettle();
      final rows = await env.db.select(env.db.tracks).get();
      expect(rows.map((r) => r.locator), containsAll(['p-1', 'p-2']));
      final call = env.commands.calls.single as PlayTracksCall;
      expect(call.startIndex, 1);
    },
  );

  testWidgets(
    'detail notFound shows GoneView with item title and retries via refresh',
    (tester) async {
      var fail = true;
      final browse = _FakeDetailBrowse(
        onAlbum: (id) async {
          if (fail) return const Err(SourceError(SourceErrorKind.notFound));
          return Ok(
            CloudAlbumDetail(
              album: const CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-gone',
                title: 'After Hours',
                artist: 'The Weeknd',
              ),
              songs: [_song('t-1', 'Blinding Lights', 'The Weeknd')],
            ),
          );
        },
      );

      await _pumpDetailRoute(
        tester,
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-gone'),
        extra: const CloudAlbumCard(
          accountUid: 'sub-1',
          id: 'al-gone',
          title: 'After Hours',
          artist: 'The Weeknd',
        ),
        browse: browse,
      );

      expect(
        find.text('“After Hours” không còn trên Navidrome Home.'),
        findsOneWidget,
      );

      fail = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Blinding Lights'), findsOneWidget);
    },
  );

  testWidgets('detail authFailed shows CloudNeedsLoginView', (tester) async {
    final browse = _FakeDetailBrowse(
      onAlbum: (id) async => const Err(SourceError(SourceErrorKind.authFailed)),
    );

    await _pumpDetailRoute(
      tester,
      initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-1'),
      browse: browse,
    );

    expect(find.text('Navidrome Home cần đăng nhập lại.'), findsOneWidget);
    expect(find.text('Đăng nhập'), findsOneWidget);
  });
}
