import 'dart:async';
import 'dart:convert' show base64Decode;
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/online/ui/cloud/cloud_routes.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_cover.dart';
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
  root: 'http://192.168.1.10:4533/$uid',
  addedAt: 1000,
  lastScanAt: null,
);

// Valid 1x1 solid red PNG for testing cover colour tint extraction.
final Uint8List _redPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
);

CloudSongItem _song(
  String locator,
  String title,
  String artist, {
  String accountUid = 'sub-1',
  String album = 'After Hours',
  String? albumId,
  String? artistId,
  int durationMs = 200000,
}) => CloudSongItem(
  accountUid: accountUid,
  locator: locator,
  relPath: '$artist/$title.flac',
  serverTags: CloudSongTags(
    title: title,
    artists: [artist],
    album: album,
    albumId: albumId,
    artistId: artistId,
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
  _FakeDetailBrowse({
    this.onAlbum,
    this.onArtist,
    this.onPlaylist,
    this.onCover,
  });

  final Future<Result<CloudAlbumDetail, SourceError>> Function(String id)?
  onAlbum;
  final Future<Result<CloudArtistDetail, SourceError>> Function(String id)?
  onArtist;
  final Future<Result<CloudPlaylistDetail, SourceError>> Function(String id)?
  onPlaylist;
  final Future<Result<Uint8List?, SourceError>> Function(String coverRef)?
  onCover;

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
  }) async => onCover != null ? onCover!(coverRef) : const Ok(null);
}

class _DetailEnv {
  _DetailEnv({
    required this.db,
    required this.container,
    required this.router,
    required this.commands,
    required this.coverRequests,
  });

  final AppDatabase db;
  final ProviderContainer container;
  final GoRouter router;
  final FakePlaybackCommands commands;
  final List<CloudBrowseCoverRequest> coverRequests;
}

Future<_DetailEnv> _pumpDetailRoute(
  WidgetTester tester, {
  required String initialLocation,
  _FakeDetailBrowse? browse,
  Map<String, _FakeDetailBrowse>? adapters,
  List<CloudAccountView>? accounts,
  Map<String, Object?> store = const {},
  Future<void> Function(AppDatabase db, Map<String, int> sourceIds)? seedDb,
  Future<List<Color>?> Function(Uint8List)? paletteExtractor,
  Object? extra,
}) async {
  tester.view.physicalSize = const Size(412, 840);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final list = accounts ?? [_account('sub-1', 'Navidrome Home')];
  final byUid = adapters ?? {'sub-1': browse!};
  final db = openTestDb();
  final sourceIds = <String, int>{};
  for (final a in list) {
    final id = await addSource(
      db,
      kind: a.kind,
      uid: a.uid,
      name: a.name,
      root: a.root ?? 'http://192.168.1.10:4533',
    );
    await addMount(db, id, root: a.root ?? 'http://192.168.1.10:4533');
    sourceIds[a.uid] = id;
  }
  if (seedDb != null) {
    await seedDb(db, sourceIds);
  }
  final settings = MemorySettingsStore();
  for (final e in store.entries) {
    await settings.write(e.key, e.value);
  }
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
      cloudAccountsProvider.overrideWith((ref) => Stream.value(list)),
      cloudBrowseLookupProvider.overrideWithValue(
        (uid, cancel) async => byUid[uid],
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
      if (paletteExtractor != null)
        cloudCoverPaletteExtractorProvider.overrideWithValue(paletteExtractor),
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
        routes: [
          ...cloudRoutes(),
          GoRoute(
            path: 'other',
            builder: (_, _) => const Scaffold(body: Text('other-page')),
          ),
        ],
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
        builder: (_, child) => Scaffold(body: child),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _DetailEnv(
    db: db,
    container: container,
    router: router,
    commands: commands,
    coverRequests: coverRequests,
  );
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
    'artist detail without top songs hides top songs section, plays album songs, and navigates to album',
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

      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudArtistPath('subsonic', 'sub-1', 'ar-1'),
        browse: browse,
      );

      expect(find.text('Ed Sheeran'), findsWidgets);
      expect(find.text('÷ (Divide)'), findsOneWidget);
      expect(find.text('Bài nổi bật'), findsNothing);
      expect(find.byTooltip('Phát'), findsOneWidget);
      expect(find.byTooltip('Phát ngẫu nhiên'), findsOneWidget);

      // Tapping Play falls back to fetching the artist's album songs.
      await tester.tap(find.byTooltip('Phát'));
      await tester.pumpAndSettle();
      expect(env.commands.calls, hasLength(1));
      final playCall = env.commands.calls.single as PlayTracksCall;
      expect(playCall.tracks, hasLength(1));
      expect(playCall.shuffle, isFalse);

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

  testWidgets(
    'detail route loads, labels, and plays from URL account even when another account is viewed',
    (tester) async {
      var sub2Calls = 0;
      final b1 = _FakeDetailBrowse(
        onAlbum: (id) async => Ok(
          CloudAlbumDetail(
            album: const CloudAlbumCard(
              accountUid: 'sub-1',
              id: 'al-1',
              title: 'Navidrome Album',
              artist: 'Ed Sheeran',
            ),
            songs: [
              _song('s-1', 'Shape of You', 'Ed Sheeran', accountUid: 'sub-1'),
            ],
          ),
        ),
      );
      final b2 = _FakeDetailBrowse(
        onAlbum: (id) async {
          sub2Calls++;
          return Ok(
            CloudAlbumDetail(
              album: const CloudAlbumCard(
                accountUid: 'sub-2',
                id: 'al-1',
                title: 'Gonic Album',
                artist: 'The Weeknd',
              ),
              songs: [
                _song(
                  'g-1',
                  'Blinding Lights',
                  'The Weeknd',
                  accountUid: 'sub-2',
                ),
              ],
            ),
          );
        },
      );

      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-1'),
        accounts: [
          _account('sub-1', 'Navidrome Home'),
          _account('sub-2', 'Gonic Office'),
        ],
        adapters: {'sub-1': b1, 'sub-2': b2},
        store: const {
          'cloud.accounts': {
            'used': {'sub-2': 900, 'sub-1': 100},
            'view': {'subsonic': 'sub-2'},
          },
        },
      );

      expect(sub2Calls, 0);
      expect(find.text('Navidrome Album'), findsWidgets);
      expect(find.text('Gonic Album'), findsNothing);
      expect(find.textContaining('Navidrome Home'), findsOneWidget);
      expect(find.text('Shape of You'), findsOneWidget);

      await tester.tap(find.text('Shape of You'));
      await tester.pumpAndSettle();
      expect(env.commands.calls, hasLength(1));
      final rows = await env.db.select(env.db.tracks).get();
      expect(rows.map((r) => r.locator), ['s-1']);

      // Switching account while another route is on top, then returning Back,
      // re-selects the route account and displays its data.
      env.router.push('/online/other');
      await tester.pumpAndSettle();
      await env.container
          .read(cloudAccountPrefsProvider.notifier)
          .select('subsonic', 'sub-2');
      await tester.pumpAndSettle();
      env.router.pop();
      await tester.pumpAndSettle();

      expect(find.text('Navidrome Album'), findsWidgets);
      expect(find.text('Gonic Album'), findsNothing);
    },
  );

  testWidgets(
    'detail route for a removed account shows non-actionable gone view without loading viewed account',
    (tester) async {
      var sub2Calls = 0;
      final b2 = _FakeDetailBrowse(
        onAlbum: (id) async {
          sub2Calls++;
          return const Err(SourceError(SourceErrorKind.notFound));
        },
      );
      await _pumpDetailRoute(
        tester,
        initialLocation: cloudAlbumPath('subsonic', 'sub-missing', 'al-1'),
        accounts: [_account('sub-2', 'Gonic Office')],
        adapters: {'sub-2': b2},
      );

      expect(sub2Calls, 0);
      expect(find.textContaining('không còn trên'), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);
    },
  );

  testWidgets(
    'album artist links to artist page and song menu Go to album / Go to artist obey id presence',
    (tester) async {
      final browse = _FakeDetailBrowse(
        onPlaylist: (id) async => Ok(
          CloudPlaylistDetail(
            playlist: const CloudPlaylistCard(
              accountUid: 'sub-1',
              id: 'pl-1',
              name: 'Roadtrip',
            ),
            songs: [
              _song(
                's-linked',
                'Shape of You',
                'Ed Sheeran',
                album: 'Divide',
                albumId: 'al-div',
                artistId: 'ar-ed',
              ),
              _song('s-plain', 'Untitled Demo', 'Unknown', album: 'Loose'),
            ],
          ),
        ),
        onAlbum: (id) async => Ok(
          CloudAlbumDetail(
            album: const CloudAlbumCard(
              accountUid: 'sub-1',
              id: 'al-div',
              title: 'Divide',
              artist: 'Ed Sheeran',
              artistId: 'ar-ed',
            ),
            songs: [
              _song(
                's-linked',
                'Shape of You',
                'Ed Sheeran',
                album: 'Divide',
                albumId: 'al-div',
                artistId: 'ar-ed',
              ),
            ],
          ),
        ),
        onArtist: (id) async => Ok(
          CloudArtistDetail(
            artist: const CloudArtistCard(
              accountUid: 'sub-1',
              id: 'ar-ed',
              name: 'Ed Sheeran',
              albumCount: 1,
            ),
            albums: const [
              CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-div',
                title: 'Divide',
                artist: 'Ed Sheeran',
                artistId: 'ar-ed',
              ),
            ],
            topSongs: [
              for (var i = 1; i <= 6; i++)
                _song(
                  'top-$i',
                  'Top Hit $i',
                  'Ed Sheeran',
                  album: 'Divide',
                  albumId: 'al-div',
                  artistId: 'ar-ed',
                ),
            ],
          ),
        ),
      );

      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudPlaylistPath('subsonic', 'sub-1', 'pl-1'),
        browse: browse,
      );

      // Song without albumId/artistId hides both Go to rows.
      await tester.tap(byIconButton('Tùy chọn khác').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Đi tới album'), findsNothing);
      expect(find.textContaining('Đi tới nghệ sĩ'), findsNothing);
      Navigator.of(tester.element(find.text('Thêm vào playlist…'))).pop();
      await tester.pumpAndSettle();

      // Song with albumId/artistId shows both Go to rows; Go to album opens album page.
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      expect(find.text('Đi tới album: Divide'), findsOneWidget);
      expect(find.text('Đi tới nghệ sĩ: Ed Sheeran'), findsOneWidget);
      await tester.tap(find.text('Đi tới album: Divide'));
      await tester.pumpAndSettle();

      // Album hero artist name is a link to the artist page.
      expect(find.byType(KDetailLine), findsOneWidget);
      await tester.tap(find.byType(KDetailLine));
      await tester.pumpAndSettle();

      // Artist page shows Top songs (capped at 5 rows) and plays all top songs.
      expect(find.text('Bài nổi bật'), findsOneWidget);
      for (var i = 1; i <= 5; i++) {
        expect(find.text('Top Hit $i'), findsOneWidget);
      }
      expect(find.text('Top Hit 6'), findsNothing);

      await tester.tap(find.byTooltip('Phát ngẫu nhiên'));
      await tester.pumpAndSettle();
      final call = env.commands.calls.single as PlayTracksCall;
      expect(call.shuffle, isTrue);
      expect(call.tracks, hasLength(6));
    },
  );

  testWidgets(
    'album detail applies CoverTintBackground from hero cover bytes and forwards localCoverKey',
    (tester) async {
      const localKey =
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      final browse = _FakeDetailBrowse(
        onAlbum: (id) async => Ok(
          CloudAlbumDetail(
            album: const CloudAlbumCard(
              accountUid: 'sub-1',
              id: 'al-tint',
              title: 'Red Album',
              artist: 'Taylor Swift',
              coverRef: 'cov-red',
            ),
            songs: [_song('t-local', 'Red', 'Taylor Swift')],
          ),
        ),
        onCover: (ref) async => Ok(_redPng),
      );

      final extractedBytes = <Uint8List>[];
      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-tint'),
        browse: browse,
        paletteExtractor: (bytes) async {
          extractedBytes.add(bytes);
          return const [Color(0xFFCC2222)];
        },
        seedDb: (db, sourceIds) async {
          await db
              .into(db.tracks)
              .insert(
                TracksCompanion.insert(
                  uid: 'tr-uid-local',
                  sourceId: sourceIds['sub-1']!,
                  locator: 't-local',
                  relPath: 'Taylor Swift/Red.flac',
                  title: 'Red',
                  coverKey: const Value(localKey),
                  addedAt: 1000,
                  updatedAt: 1000,
                ),
              );
        },
      );

      final tintBg = tester.widget<CoverTintBackground>(
        find.byType(CoverTintBackground),
      );
      expect(extractedBytes, isNotEmpty);
      expect(tintBg.palette, const [Color(0xFFCC2222)]);
      expect(env.coverRequests.any((r) => r.localCoverKey == localKey), isTrue);
    },
  );

  testWidgets(
    'saving a playlist over 1000 songs caps at 1000 and shows capped snackbar',
    (tester) async {
      final songs = [
        for (var i = 0; i < 1005; i++)
          _song('p-$i', 'Song $i', 'Ed Sheeran', album: 'Big Mix'),
      ];
      final browse = _FakeDetailBrowse(
        onPlaylist: (id) async => Ok(
          CloudPlaylistDetail(
            playlist: const CloudPlaylistCard(
              accountUid: 'sub-1',
              id: 'pl-big',
              name: 'Mega Mix',
            ),
            songs: songs,
          ),
        ),
      );

      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudPlaylistPath('subsonic', 'sub-1', 'pl-big'),
        browse: browse,
      );

      await tester.tap(byIconButton('Thêm vào…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thành playlist mới'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Đã lưu 1.000 bài đầu thành playlist “Mega Mix” (tối đa 1.000 bài mỗi lần lưu).',
        ),
        findsOneWidget,
      );
      final entries = await env.db.select(env.db.playlistEntries).get();
      expect(entries, hasLength(1000));
    },
  );

  test('extractPaletteFromRgba picks saturated colours and skips gray', () {
    final red = Uint8List.fromList([220, 40, 40, 255, 220, 40, 40, 255]);
    final palette = extractPaletteFromRgba(red);
    expect(palette, isNotNull);
    expect(palette!.single, const Color(0xFFDC2828));

    final gray = Uint8List.fromList([128, 128, 128, 255, 200, 200, 200, 255]);
    expect(extractPaletteFromRgba(gray), isNull);
  });

  testWidgets(
    'artist fallback album play caps collected songs at 1000 and skips extra albums',
    (tester) async {
      var albumFetches = 0;
      final browse = _FakeDetailBrowse(
        onArtist: (id) async => const Ok(
          CloudArtistDetail(
            artist: CloudArtistCard(
              accountUid: 'sub-1',
              id: 'ar-big',
              name: 'Prolific Artist',
              albumCount: 3,
            ),
            albums: [
              CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-1',
                title: 'Album 1',
                artist: 'Prolific Artist',
              ),
              CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-2',
                title: 'Album 2',
                artist: 'Prolific Artist',
              ),
              CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-3',
                title: 'Album 3',
                artist: 'Prolific Artist',
              ),
            ],
          ),
        ),
        onAlbum: (id) async {
          albumFetches++;
          return Ok(
            CloudAlbumDetail(
              album: CloudAlbumCard(
                accountUid: 'sub-1',
                id: id,
                title: id,
                artist: 'Prolific Artist',
              ),
              songs: [
                for (var i = 0; i < 600; i++)
                  _song('$id-$i', 'Song $id-$i', 'Prolific Artist'),
              ],
            ),
          );
        },
      );

      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudArtistPath('subsonic', 'sub-1', 'ar-big'),
        browse: browse,
      );

      await tester.tap(find.byTooltip('Phát'));
      await tester.pumpAndSettle();
      // Stopped after 2 albums (600 + 400 = 1000), never fetched al-3.
      expect(albumFetches, 2);
      final call = env.commands.calls.single as PlayTracksCall;
      expect(call.tracks, hasLength(1000));
    },
  );
}
