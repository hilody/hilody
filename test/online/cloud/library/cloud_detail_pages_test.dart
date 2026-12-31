import 'dart:async';
import 'dart:convert' show base64Decode;
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody/src/database/database.dart' hide CoverColors, SavedItems;
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/data/membership/membership_writes.dart';
import 'package:hilody/src/library/data/membership/saved_item_store.dart';
import 'package:hilody/src/library/data/scan/native_cover_import.dart';
import 'package:hilody/src/library/data/scan/native_cover_maker.dart';
import 'package:hilody/src/library/domain/covers/cover_choice.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart';
import 'package:hilody/src/library/domain/scan/cover_read.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:logging/logging.dart';
import 'package:hilody/src/media/domain/cover_colors.dart';
import 'package:hilody/src/media/domain/cover_files.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/state/remote_cover_colors_provider.dart';
import 'package:hilody/src/online/data/cache/online_cover_colors.dart';
import 'package:hilody/src/online/data/lookup/online_library_locators.dart';
import 'package:hilody/src/online/state/online_cover_providers.dart';
import 'package:hilody/src/online/ui/cloud/cloud_routes.dart';
import 'package:hilody/src/online/ui/detail/detail_states.dart'
    show DetailSkeleton;
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../support/browse_lookup.dart';
import '../../../database/support/test_db.dart';
import '../../../support/async_settle.dart';
import '../../../support/cloud_kinds.dart';
import '../../../support/cloud_lock.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/memory_settings_store.dart';

import '../../../support/test_cloud_connections.dart';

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

  @override
  void reportReachable(String uid) {}
}

class _FakeDetailBrowse implements LibraryCloudBrowse {
  _FakeDetailBrowse({
    this.onAlbum,
    this.onAlbumWithCancel,
    this.onArtist,
    this.onPlaylist,
    this.onPlaylistWithCancel,
    this.onCover,
  });

  final Future<Result<CloudAlbumDetail, SourceError>> Function(String id)?
  onAlbum;
  final Future<Result<CloudAlbumDetail, SourceError>> Function(
    String id,
    CancelToken cancel,
  )?
  onAlbumWithCancel;
  final Future<Result<CloudArtistDetail, SourceError>> Function(String id)?
  onArtist;
  final Future<Result<CloudPlaylistDetail, SourceError>> Function(String id)?
  onPlaylist;
  final Future<Result<CloudPlaylistDetail, SourceError>> Function(
    String id,
    CancelToken cancel,
  )?
  onPlaylistWithCancel;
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
  }) async {
    if (onAlbumWithCancel != null) return onAlbumWithCancel!(id, cancel);
    return onAlbum != null
        ? onAlbum!(id)
        : const Err(SourceError(SourceErrorKind.notFound));
  }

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
  }) async {
    if (onPlaylistWithCancel != null) return onPlaylistWithCancel!(id, cancel);
    return onPlaylist != null
        ? onPlaylist!(id)
        : const Err(SourceError(SourceErrorKind.notFound));
  }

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
    required this.advanceClock,
  });

  final AppDatabase db;
  final ProviderContainer container;
  final GoRouter router;
  final FakePlaybackCommands commands;
  final List<CloudBrowseCoverRequest> coverRequests;
  final void Function(Duration delta) advanceClock;
}

class _GatedSavedItems implements SavedItems {
  _GatedSavedItems(this._inner);

  final SavedItems _inner;
  Completer<void>? gate;

  @override
  Future<Set<String>> savedRemoteIds(
    String sourceUid,
    String kind,
    Iterable<String> remoteIds,
  ) async {
    final active = gate;
    if (active != null) {
      gate = null;
      await active.future;
    }
    return _inner.savedRemoteIds(sourceUid, kind, remoteIds);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCoverImporter implements CoverImporter {
  _FakeCoverImporter(this.coverKey);

  final String coverKey;
  int calls = 0;

  @override
  Future<CoverImportResult> import({
    required String path,
    required String outDir,
    CoverCrop? crop,
  }) async {
    calls++;
    final thumb = File(
      p.join(outDir, coverRelativePath(coverKey, CoverSize.thumb)),
    );
    await thumb.parent.create(recursive: true);
    await thumb.writeAsBytes(await File(path).readAsBytes());
    return CoverImportResult.done(key: coverKey);
  }
}

class _FakeCoverMaker implements CoverMaker {
  _FakeCoverMaker(this.colorsByKey);

  final Map<String, CoverColors> colorsByKey;
  final List<String> colorCalls = [];

  @override
  Future<List<CoverRead>> extract({
    required String cacheDir,
    required List<({int trackId, String path})> items,
    required bool sidecars,
  }) async => const [];

  @override
  Future<List<CoverColorsRead>> colorsFor({
    required String cacheDir,
    required List<String> keys,
  }) async {
    colorCalls.addAll(keys);
    return [
      for (final key in keys)
        CoverColorsRead(key: key, colors: colorsByKey[key]),
    ];
  }
}

Future<_DetailEnv> _pumpDetailRoute(
  WidgetTester tester, {
  required String initialLocation,
  _FakeDetailBrowse? browse,
  Map<String, _FakeDetailBrowse>? adapters,
  List<CloudAccountView>? accounts,
  Map<String, Object?> store = const {},
  Future<void> Function(AppDatabase db, Map<String, int> sourceIds)? seedDb,
  List<Override> Function(AppDatabase db)? extraOverrides,
  double dpr = 1,
  Object? extra,
  bool settle = true,
}) async {
  tester.view.physicalSize = Size(412 * dpr, 840 * dpr);
  tester.view.devicePixelRatio = dpr;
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

  var now = DateTime.utc(2026, 12, 20);
  final container = ProviderContainer(
    overrides: [
      extensionRegistryProvider.overrideWithValue(testCloudRegistry),
      appDatabaseProvider.overrideWithValue(db),
      settingsStoreProvider.overrideWithValue(settings),
      networkCostProvider.overrideWithValue(network),
      cloudSyncProvider.overrideWithValue(sync),
      cloudAccountsProvider.overrideWith((ref) => Stream.value(list)),
      cloudBrowseClockProvider.overrideWithValue(() => now),
      cloudBrowseLookupProvider.overrideWithValue(
        browseLookup((uid, cancel) async => byUid[uid]),
      ),
      cloudBrowseTouchProvider.overrideWithValue((uid) async {}),
      localLibraryCoverLookupProvider.overrideWithValue((
        request, {
        cancel,
      }) async {
        coverRequests.add(request);
        return null;
      }),
      browseTrackWriterProvider.overrideWithValue(
        BrowseTrackWriter(db, traitsOf: testTraitsOf),
      ),
      playbackCommandsProvider.overrideWithValue(commands),
      isCurrentTrackProvider.overrideWith((ref, id) => false),
      isPlayingProvider.overrideWithValue(false),
      ...?extraOverrides?.call(db),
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
          ...cloudRoutes(testCloudRegistry),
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
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return _DetailEnv(
    db: db,
    container: container,
    router: router,
    commands: commands,
    coverRequests: coverRequests,
    advanceClock: (delta) => now = now.add(delta),
  );
}

void main() {
  testWidgets(
    'album detail renders hero, local cover hints, plays via BrowseTrackWriter, and refreshes on pull-to-refresh',
    (tester) async {
      var loadCount = 0;
      final menuCovers = <CloudBrowseCoverRequest>[];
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
        extraOverrides: (_) => [
          localLibraryCoverKeyLookupProvider.overrideWithValue((
            request, {
            cancel,
          }) async {
            menuCovers.add(request);
            return null;
          }),
        ],
      );

      expect(find.text('After Hours'), findsWidgets);
      expect(find.text('The Weeknd'), findsWidgets);
      expect(find.text('Blinding Lights'), findsOneWidget);
      expect(find.text('Save Your Tears'), findsNothing);
      // The ⋮ of a cloud page has no radio and no link rows.
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      expect(find.text('Lưu thành playlist mới'), findsOneWidget);
      for (final slot in [
        'Thêm vào playlist…',
        'Phát tiếp theo',
        'Thêm vào cuối hàng đợi',
      ]) {
        expect(byMenuAction(slot), findsOneWidget, reason: slot);
      }
      expect(find.text('Phát radio'), findsNothing);
      expect(find.text('Sao chép link'), findsNothing);
      // The header cover asks for the local copy first, as a card menu does.
      expect(
        menuCovers.any(
          (r) =>
              r.albumTitle == 'After Hours' &&
              r.albumArtist == 'The Weeknd' &&
              // Only the menu asks for this size, the page header does not.
              r.cardPx == 0,
        ),
        isTrue,
      );
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();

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
      await tester.tap(find.byIcon(KIcons.play));
      await tester.pumpAndSettle();
      final rows = await env.db.select(env.db.tracks).get();
      expect(rows.map((r) => r.locator), containsAll(['t-1', 't-2']));
      final call = env.commands.calls.single as PlayTracksCall;
      expect(call.startIndex, isNull);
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
      expect(find.byTooltip('Phát'), findsNothing);
      expect(find.byTooltip('Phát ngẫu nhiên'), findsOneWidget);

      // Tapping shuffle falls back to fetching the artist's album songs.
      await tester.tap(find.byTooltip('Phát ngẫu nhiên'));
      await tester.pumpAndSettle();
      expect(env.commands.calls, hasLength(1));
      final playCall = env.commands.calls.single as PlayTracksCall;
      expect(playCall.tracks, hasLength(1));
      expect(playCall.shuffle, isTrue);

      // The ⋮ offers what the page offers: Shuffle, and no Play.
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      Finder row(String label) => find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(label),
      );
      expect(row('Phát'), findsNothing);
      await tester.tap(row('Phát ngẫu nhiên'));
      await tester.pumpAndSettle();
      final again = env.commands.calls.last as PlayTracksCall;
      expect(env.commands.calls, hasLength(2));
      expect(again.shuffle, isTrue);
      expect(again.tracks, playCall.tracks);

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

  testWidgets('Phát in the ⋮ of a cloud playlist page plays what the page '
      'button plays', (tester) async {
    final browse = _FakeDetailBrowse(
      onPlaylist: (id) async => Ok(
        CloudPlaylistDetail(
          playlist: const CloudPlaylistCard(
            accountUid: 'sub-1',
            id: 'pl-1',
            name: 'Road Trip',
          ),
          songs: [
            _song('p-1', 'Shape of You', 'Ed Sheeran'),
            _song('p-2', 'Photograph', 'Ed Sheeran'),
          ],
        ),
      ),
    );
    final env = await _pumpDetailRoute(
      tester,
      initialLocation: cloudPlaylistPath('subsonic', 'sub-1', 'pl-1'),
      browse: browse,
    );

    await tester.tap(byIconButton('Tùy chọn khác').first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Phát'),
      ),
    );
    await tester.pumpAndSettle();
    final call = env.commands.calls.single as PlayTracksCall;
    expect(call.shuffle, isFalse);
    expect(call.tracks, hasLength(2));
    expect(call.context.kind, PlayContextKind.playlist);
    expect(call.context.label, 'Road Trip');
  });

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

      // Song without albumId/artistId hides the Go to row.
      await tester.tap(byIconButton('Tùy chọn khác').last);
      await tester.pumpAndSettle();
      expect(find.text('Đi tới'), findsNothing);
      expect(find.textContaining('Đi tới album'), findsNothing);
      expect(find.textContaining('Đi tới nghệ sĩ'), findsNothing);
      Navigator.of(tester.element(byMenuAction('Thêm vào playlist…'))).pop();
      await tester.pumpAndSettle();

      // Song with albumId/artistId consolidates both into "Đi tới"; Album opens album page.
      await tester.tap(byIconButton('Tùy chọn khác').at(1));
      await tester.pumpAndSettle();
      expect(find.text('Đi tới'), findsOneWidget);
      expect(find.text('Album · Nghệ sĩ'), findsOneWidget);
      await tester.tap(find.text('Đi tới'));
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      final albumRow = find.ancestor(
        of: find.descendant(of: sheet, matching: find.text('Album')),
        matching: find.byType(InkWell),
      );
      final artistRow = find.ancestor(
        of: find.descendant(of: sheet, matching: find.text('Nghệ sĩ')),
        matching: find.byType(InkWell),
      );
      expect(
        find.descendant(of: albumRow, matching: find.text('Divide')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: artistRow, matching: find.text('Ed Sheeran')),
        findsOneWidget,
      );
      await tester.tap(albumRow);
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
    'album detail tints from local cover_colors via LocalLibraryCoverReader without remote cover fetch',
    (tester) async {
      const localKey = 'ab/0123456789abcdef0123456789abcdef';
      final importer = _FakeCoverImporter(localKey);
      final browse = _FakeDetailBrowse(
        onAlbum: (id) async => Ok(
          CloudAlbumDetail(
            album: const CloudAlbumCard(
              accountUid: 'sub-1',
              id: 'al-local',
              title: 'Red Album',
              artist: 'Taylor Swift',
              coverRef: 'cov-red',
            ),
            songs: [_song('t-local', 'Red', 'Taylor Swift')],
          ),
        ),
        onCover: (ref) async => Ok(_redPng),
      );

      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-local'),
        browse: browse,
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
          await upsertCoverColors(
            db,
            coverKey: localKey,
            seed: 0xFF11AA22,
            colors: const [0xFF11AA22],
            version: coverColorsVersion,
            now: 1000,
          );
        },
        extraOverrides: (_) => [
          onlineCoverImporterProvider.overrideWithValue(importer),
        ],
      );

      final tintBg = tester.widget<CoverTintBackground>(
        find.byType(CoverTintBackground),
      );
      expect(tintBg.palette, const [Color(0xFF11AA22)]);
      expect(importer.calls, 0);
      expect(
        env.coverRequests.any((r) => r.trackLocators.contains('t-local')),
        isTrue,
      );
    },
  );

  testWidgets(
    'unimported album detail tints via native CoverMaker.colorsFor and shares one cover fetch',
    (tester) async {
      const remoteKey = 'cd/abcdef0123456789abcdef0123456789';
      var coverFetches = 0;
      final importer = _FakeCoverImporter(remoteKey);
      final maker = _FakeCoverMaker({
        remoteKey: const CoverColors(seed: 0xFFCC2222, palette: [0xFFCC2222]),
      });
      final browse = _FakeDetailBrowse(
        onAlbum: (id) async => Ok(
          CloudAlbumDetail(
            album: const CloudAlbumCard(
              accountUid: 'sub-1',
              id: 'al-remote',
              title: 'Red Album',
              artist: 'Taylor Swift',
              coverRef: 'cov-red',
            ),
            songs: [_song('t-remote', 'Red', 'Taylor Swift')],
          ),
        ),
        onCover: (ref) async {
          if (ref == 'cov-red') coverFetches++;
          return ref == 'cov-red' ? Ok(_redPng) : const Ok(null);
        },
      );

      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-remote'),
        browse: browse,
        dpr: 3,
        extraOverrides: (db) => [
          onlineCoverImporterProvider.overrideWithValue(importer),
          remoteCoverColorsSourceProvider.overrideWithValue(
            OnlineCoverColors(
              db: db,
              maker: maker,
              newScratchDir: () =>
                  Directory.systemTemp.createTemp('hilody-test-colors-'),
              now: () => 2000,
            ),
          ),
        ],
      );

      await pumpUntil(
        tester,
        () =>
            tester
                .widget<CoverTintBackground>(find.byType(CoverTintBackground))
                .palette !=
            null,
        what: 'native album cover tint palette',
      );
      final tintBg = tester.widget<CoverTintBackground>(
        find.byType(CoverTintBackground),
      );
      expect(maker.colorCalls, [remoteKey]);
      expect(tintBg.palette, const [Color(0xFFCC2222)]);
      expect(coverFetches, 1);
      final stored = await coverColorsFor(env.db, remoteKey);
      expect(stored?.colors, const [0xFFCC2222]);
    },
  );

  testWidgets(
    'direct same-ID cross-account transition shows skeleton instead of stale previous-account data',
    (tester) async {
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
      final b2Pending = Completer<Result<CloudAlbumDetail, SourceError>>();
      final b2 = _FakeDetailBrowse(onAlbum: (id) => b2Pending.future);

      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-1'),
        accounts: [
          _account('sub-1', 'Navidrome Home'),
          _account('sub-2', 'Gonic Office'),
        ],
        adapters: {'sub-1': b1, 'sub-2': b2},
      );
      expect(find.text('Navidrome Album'), findsWidgets);
      expect(find.text('Shape of You'), findsOneWidget);

      try {
        // Push colliding album ID on sub-2 while sub-2 load is still pending.
        unawaited(env.router.push(cloudAlbumPath('subsonic', 'sub-2', 'al-1')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();

        expect(find.byType(DetailSkeleton), findsOneWidget);
        expect(find.text('Navidrome Album'), findsNothing);
        expect(find.text('Shape of You'), findsNothing);

        b2Pending.complete(
          Ok(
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
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Gonic Album'), findsWidgets);
        expect(find.text('Blinding Lights'), findsOneWidget);
        expect(find.textContaining('Gonic Office'), findsOneWidget);
      } finally {
        if (!b2Pending.isCompleted) {
          b2Pending.complete(const Err(SourceError(SourceErrorKind.cancelled)));
        }
      }
    },
  );

  testWidgets(
    'artist hero cover and tint use artist portrait rather than imported top song album art',
    (tester) async {
      const songKey = '11/0123456789abcdef0123456789abcdef';
      const artistKey = '22/fedcba9876543210fedcba9876543210';
      final importer = _FakeCoverImporter(artistKey);
      final maker = _FakeCoverMaker({
        artistKey: const CoverColors(seed: 0xFFCC2222, palette: [0xFFCC2222]),
      });
      final browse = _FakeDetailBrowse(
        onArtist: (id) async => Ok(
          CloudArtistDetail(
            artist: const CloudArtistCard(
              accountUid: 'sub-1',
              id: 'ar-ed',
              name: 'Ed Sheeran',
              coverRef: 'cov-artist-ed',
              albumCount: 1,
            ),
            albums: const [],
            topSongs: [_song('top-1', 'Shape of You', 'Ed Sheeran')],
          ),
        ),
        onCover: (ref) async =>
            ref == 'cov-artist-ed' ? Ok(_redPng) : const Ok(null),
      );

      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudArtistPath('subsonic', 'sub-1', 'ar-ed'),
        browse: browse,
        seedDb: (db, sourceIds) async {
          await db
              .into(db.tracks)
              .insert(
                TracksCompanion.insert(
                  uid: 'tr-top-1',
                  sourceId: sourceIds['sub-1']!,
                  locator: 'top-1',
                  relPath: 'Ed Sheeran/Shape of You.flac',
                  title: 'Shape of You',
                  coverKey: const Value(songKey),
                  addedAt: 1000,
                  updatedAt: 1000,
                ),
              );
          await upsertCoverColors(
            db,
            coverKey: songKey,
            seed: 0xFF00AA00,
            colors: const [0xFF00AA00],
            version: coverColorsVersion,
            now: 1000,
          );
        },
        extraOverrides: (db) => [
          onlineCoverImporterProvider.overrideWithValue(importer),
          remoteCoverColorsSourceProvider.overrideWithValue(
            OnlineCoverColors(
              db: db,
              maker: maker,
              newScratchDir: () =>
                  Directory.systemTemp.createTemp('hilody-test-artist-'),
              now: () => 2000,
            ),
          ),
        ],
      );

      await pumpUntil(
        tester,
        () =>
            tester
                .widget<CoverTintBackground>(find.byType(CoverTintBackground))
                .palette !=
            null,
        what: 'artist portrait tint palette',
      );
      final artistHeroRequests = env.coverRequests
          .where((r) => r.coverRef == 'cov-artist-ed')
          .toList();
      expect(artistHeroRequests, isNotEmpty);
      expect(artistHeroRequests.every((r) => r.trackLocators.isEmpty), isTrue);
      final tintBg = tester.widget<CoverTintBackground>(
        find.byType(CoverTintBackground),
      );
      expect(tintBg.palette, const [Color(0xFFCC2222)]);
    },
  );

  testWidgets(
    'double-tapping play then shuffle on artist fallback cancels the first album fetch',
    (tester) async {
      final tokens = <CancelToken>[];
      final completers = <Completer<Result<CloudAlbumDetail, SourceError>>>[];
      addTearDown(() {
        for (final c in completers) {
          if (!c.isCompleted) {
            c.complete(const Err(SourceError(SourceErrorKind.cancelled)));
          }
        }
      });
      final browse = _FakeDetailBrowse(
        onArtist: (id) async => const Ok(
          CloudArtistDetail(
            artist: CloudArtistCard(
              accountUid: 'sub-1',
              id: 'ar-race',
              name: 'Coldplay',
              albumCount: 1,
            ),
            albums: [
              CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-1',
                title: 'Parachutes',
                artist: 'Coldplay',
              ),
            ],
          ),
        ),
        onAlbumWithCancel: (id, cancel) {
          tokens.add(cancel);
          final c = Completer<Result<CloudAlbumDetail, SourceError>>();
          completers.add(c);
          return c.future;
        },
      );

      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudArtistPath('subsonic', 'sub-1', 'ar-race'),
        browse: browse,
      );

      await tester.tap(find.byTooltip('Phát ngẫu nhiên'));
      await tester.pump();
      expect(tokens, hasLength(1));
      expect(tokens.first.isCancelled, isFalse);

      await tester.tap(find.byTooltip('Phát ngẫu nhiên'));
      await tester.pump();
      expect(tokens.first.isCancelled, isTrue);
      expect(tokens, hasLength(2));
      expect(tokens[1].isCancelled, isFalse);

      final albumResult = Ok<CloudAlbumDetail, SourceError>(
        CloudAlbumDetail(
          album: const CloudAlbumCard(
            accountUid: 'sub-1',
            id: 'al-1',
            title: 'Parachutes',
            artist: 'Coldplay',
          ),
          songs: [_song('cp-1', 'Yellow', 'Coldplay')],
        ),
      );
      completers[0].complete(albumResult);
      completers[1].complete(albumResult);
      await tester.pumpAndSettle();

      expect(env.commands.calls, hasLength(1));
      final call = env.commands.calls.single as PlayTracksCall;
      expect(call.shuffle, isTrue);
    },
  );

  testWidgets(
    'song menu header shows account display name and duration rather than host',
    (tester) async {
      final browse = _FakeDetailBrowse(
        onAlbum: (id) async => Ok(
          CloudAlbumDetail(
            album: const CloudAlbumCard(
              accountUid: 'sub-1',
              id: 'al-menu',
              title: 'Divide',
              artist: 'Ed Sheeran',
            ),
            songs: [
              _song('s-dur', 'Shape of You', 'Ed Sheeran', durationMs: 233000),
            ],
          ),
        ),
      );

      await _pumpDetailRoute(
        tester,
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-menu'),
        browse: browse,
      );

      await tester.tap(byIconButton('Tùy chọn khác').at(1));
      await tester.pumpAndSettle();

      expect(find.text('3:53 · Navidrome Home'), findsOneWidget);
      expect(find.textContaining('192.168.1.10'), findsNothing);
    },
  );

  testWidgets(
    'artist Top songs shows see-all chevron only over 5 songs and opens full list',
    (tester) async {
      final browse = _FakeDetailBrowse(
        onArtist: (id) async => Ok(
          CloudArtistDetail(
            artist: CloudArtistCard(
              accountUid: 'sub-1',
              id: id,
              name: 'Ed Sheeran',
              albumCount: 0,
            ),
            albums: const [],
            topSongs: [
              for (var i = 1; i <= (id == 'ar-many' ? 6 : 5); i++)
                _song('top-$i', 'Top Hit $i', 'Ed Sheeran'),
            ],
          ),
        ),
      );

      // <= 5 top songs: no see-all chevron.
      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudArtistPath('subsonic', 'sub-1', 'ar-five'),
        browse: browse,
      );
      expect(find.bySemanticsLabel('Xem tất cả: Bài nổi bật'), findsNothing);

      // > 5 top songs: see-all chevron opens all top songs including #6.
      unawaited(
        env.router.push(cloudArtistPath('subsonic', 'sub-1', 'ar-many')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Top Hit 6'), findsNothing);
      final seeAll = find.bySemanticsLabel('Xem tất cả: Bài nổi bật');
      expect(seeAll, findsOneWidget);
      await tester.tap(seeAll);
      await tester.pumpAndSettle();

      expect(find.text('Bài nổi bật'), findsOneWidget);
      expect(find.text('Top Hit 6'), findsOneWidget);
      expect(find.text('Hết danh sách'), findsOneWidget);

      await tester.tap(find.text('Top Hit 6'));
      await tester.pumpAndSettle();
      final call = env.commands.calls.single as PlayTracksCall;
      expect(call.tracks, hasLength(6));
    },
  );

  testWidgets(
    'artist Add to menu collects all artist album songs rather than only top songs',
    (tester) async {
      final browse = _FakeDetailBrowse(
        onArtist: (id) async => Ok(
          CloudArtistDetail(
            artist: const CloudArtistCard(
              accountUid: 'sub-1',
              id: 'ar-all',
              name: 'Ed Sheeran',
              albumCount: 2,
            ),
            topSongs: [
              _song('s-1', 'Shape of You', 'Ed Sheeran'),
              _song('s-top-only', 'Single Hit', 'Ed Sheeran'),
            ],
            albums: const [
              CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-1',
                title: 'Divide',
                artist: 'Ed Sheeran',
              ),
              CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-2',
                title: 'Multiply',
                artist: 'Ed Sheeran',
              ),
            ],
          ),
        ),
        onAlbum: (id) async => Ok(
          CloudAlbumDetail(
            album: CloudAlbumCard(
              accountUid: 'sub-1',
              id: id,
              title: id,
              artist: 'Ed Sheeran',
            ),
            songs: id == 'al-1'
                ? [
                    _song('s-1', 'Shape of You', 'Ed Sheeran'),
                    _song('s-2', 'Castle on the Hill', 'Ed Sheeran'),
                  ]
                : [
                    _song('s-3', 'Thinking Out Loud', 'Ed Sheeran'),
                    _song('s-4', 'Photograph', 'Ed Sheeran'),
                  ],
          ),
        ),
      );

      final env = await _pumpDetailRoute(
        tester,
        initialLocation: cloudArtistPath('subsonic', 'sub-1', 'ar-all'),
        browse: browse,
      );

      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thành playlist mới'));
      await tester.pumpAndSettle();

      final entries = await env.db.select(env.db.playlistEntries).get();
      // 4 album songs + 1 extra top song not in albums (deduplicated).
      expect(entries, hasLength(5));
    },
  );

  testWidgets(
    'detail page shows buttonless server busy notice on rateLimited and recovers via auto-reload',
    (tester) async {
      var busy = true;
      final browse = _FakeDetailBrowse(
        onAlbum: (id) async {
          if (busy) {
            return const Err(
              SourceError(
                SourceErrorKind.rateLimited,
                statusCode: 503,
                retryAfter: Duration(seconds: 3),
              ),
            );
          }
          return Ok(
            CloudAlbumDetail(
              album: const CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-busy',
                title: 'Busy Album',
                artist: 'Ed Sheeran',
              ),
              songs: [_song('s-1', 'Recovered Track', 'Ed Sheeran')],
            ),
          );
        },
      );

      await _pumpDetailRoute(
        tester,
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-busy'),
        browse: browse,
      );

      expect(find.text('Navidrome Home đang bận'), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);

      busy = false;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Recovered Track'), findsOneWidget);
      expect(find.text('Navidrome Home đang bận'), findsNothing);
    },
  );

  testWidgets(
    'detail page keeps loaded content under buttonless busy notice when refresh is rateLimited',
    (tester) async {
      var loadCount = 0;
      var busy = false;
      final browse = _FakeDetailBrowse(
        onAlbum: (id) async {
          loadCount++;
          if (busy) {
            return const Err(
              SourceError(
                SourceErrorKind.rateLimited,
                statusCode: 503,
                retryAfter: Duration(seconds: 10),
              ),
            );
          }
          return Ok(
            CloudAlbumDetail(
              album: const CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-keep',
                title: 'After Hours',
                artist: 'The Weeknd',
              ),
              songs: [_song('t-keep', 'Blinding Lights', 'The Weeknd')],
            ),
          );
        },
      );

      await _pumpDetailRoute(
        tester,
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-keep'),
        browse: browse,
      );

      expect(loadCount, 1);
      expect(find.text('After Hours'), findsWidgets);
      expect(find.text('Blinding Lights'), findsOneWidget);
      expect(find.text('Navidrome Home đang bận'), findsNothing);

      busy = true;
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();

      expect(loadCount, 2);
      expect(find.text('Navidrome Home đang bận'), findsOneWidget);
      expect(find.text('Blinding Lights'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Navidrome Home đang bận')).dy,
        lessThan(tester.getTopLeft(find.text('Blinding Lights')).dy),
      );
      expect(find.text('Thử lại'), findsNothing);
      final notice = find.byType(KInlineNotice);
      expect(notice, findsOneWidget);
      expect(
        find.descendant(of: notice, matching: find.byType(TextButton)),
        findsNothing,
      );
      expect(
        find.descendant(of: notice, matching: find.byType(FilledButton)),
        findsNothing,
      );
      // Kept-content busy state does not auto-reload.
      await tester.pump(const Duration(seconds: 15));
      expect(loadCount, 2);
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

      await tester.tap(byIconButton('Tùy chọn khác').first);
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

      await tester.tap(find.byTooltip('Phát ngẫu nhiên'));
      await tester.pumpAndSettle();
      // Stopped after 2 albums (600 + 400 = 1000), never fetched al-3.
      expect(albumFetches, 2);
      final call = env.commands.calls.single as PlayTracksCall;
      expect(call.tracks, hasLength(1000));
    },
  );

  testWidgets('the artist ⋮ opens before any album is fetched', (tester) async {
    var albumFetches = 0;
    final album = Completer<Result<CloudAlbumDetail, SourceError>>();
    final browse = _FakeDetailBrowse(
      onArtist: (id) async => const Ok(
        CloudArtistDetail(
          artist: CloudArtistCard(
            accountUid: 'sub-1',
            id: 'ar-slow',
            name: 'Slow Artist',
            albumCount: 1,
          ),
          albums: [
            CloudAlbumCard(
              accountUid: 'sub-1',
              id: 'al-1',
              title: 'Album 1',
              artist: 'Slow Artist',
            ),
          ],
        ),
      ),
      onAlbum: (id) {
        albumFetches++;
        return album.future;
      },
    );
    await _pumpDetailRoute(
      tester,
      initialLocation: cloudArtistPath('subsonic', 'sub-1', 'ar-slow'),
      browse: browse,
    );

    await tester.tap(byIconButton('Tùy chọn khác').first);
    await tester.pumpAndSettle();
    expect(byMenuAction('Thêm vào playlist…'), findsOneWidget);
    expect(albumFetches, 0);

    await tester.tap(find.text('Lưu thành playlist mới'));
    await tester.pump();
    expect(albumFetches, 1);

    album.complete(const Err(SourceError(SourceErrorKind.cancelled)));
    await tester.pumpAndSettle();
  });

  testWidgets('shuffle does not cancel a save picked in the artist ⋮', (
    tester,
  ) async {
    final loads =
        <(CancelToken, Completer<Result<CloudAlbumDetail, SourceError>>)>[];
    final browse = _FakeDetailBrowse(
      onArtist: (id) async => const Ok(
        CloudArtistDetail(
          artist: CloudArtistCard(
            accountUid: 'sub-1',
            id: 'ar-slow',
            name: 'Slow Artist',
            albumCount: 1,
          ),
          albums: [
            CloudAlbumCard(
              accountUid: 'sub-1',
              id: 'al-1',
              title: 'Album 1',
              artist: 'Slow Artist',
            ),
          ],
        ),
      ),
      onAlbumWithCancel: (id, cancel) {
        final load = Completer<Result<CloudAlbumDetail, SourceError>>();
        loads.add((cancel, load));
        return load.future;
      },
    );
    await _pumpDetailRoute(
      tester,
      initialLocation: cloudArtistPath('subsonic', 'sub-1', 'ar-slow'),
      browse: browse,
    );

    await tester.tap(byIconButton('Tùy chọn khác').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu thành playlist mới'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Phát ngẫu nhiên'));
    await tester.pump();

    expect(loads, isNotEmpty);
    expect(loads.first.$1.isCancelled, isFalse);

    for (final (_, load) in loads) {
      load.complete(const Err(SourceError(SourceErrorKind.cancelled)));
    }
    await tester.pumpAndSettle();
  });

  testWidgets(
    'reopening a saved Subsonic playlist shows cached songs at once, refreshes in background, and adds new server songs to Library',
    (tester) async {
      var loads = 0;
      Completer<Result<CloudPlaylistDetail, SourceError>>? secondGate;
      final browse = _FakeDetailBrowse(
        onPlaylist: (id) async {
          loads++;
          if (loads == 1) {
            return Ok(
              CloudPlaylistDetail(
                playlist: const CloudPlaylistCard(
                  accountUid: 'sub-1',
                  id: 'pl-saved',
                  name: 'E2E Playlist',
                  songCount: 2,
                ),
                songs: [
                  _song('s-1', 'Shape of You', 'Ed Sheeran'),
                  _song('s-2', 'Blinding Lights', 'The Weeknd'),
                ],
              ),
            );
          }
          return secondGate!.future;
        },
      );

      final path = cloudPlaylistPath('subsonic', 'sub-1', 'pl-saved');
      final env = await _pumpDetailRoute(
        tester,
        initialLocation: path,
        browse: browse,
      );
      expect(loads, 1);
      expect(find.text('Shape of You'), findsOneWidget);
      expect(find.text('Blinding Lights'), findsOneWidget);
      expect(find.text('Playlist · Navidrome Home · 2 bài'), findsOneWidget);

      // Save the playlist to the Library via the page's ⋮ menu.
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.textContaining(RegExp('(Thêm vào|Bỏ khỏi) thư viện')),
      );
      await tester.pumpAndSettle();

      final initialTracks = await env.db.select(env.db.tracks).get();
      expect(
        initialTracks.where((t) => t.inLibrary == 1).map((t) => t.locator),
        unorderedEquals(['s-1', 's-2']),
      );

      // Leave the playlist page so the detail provider disposes while the
      // session cache keeps the 2-song detail.
      env.router.go('/online/other');
      await tester.pumpAndSettle();
      expect(find.text('other-page'), findsOneWidget);

      // Advance past the reopen cooldown; server adds a 3rd song. Gate the
      // second fetch to verify instant cache display.
      env.advanceClock(const Duration(seconds: 31));
      secondGate = Completer<Result<CloudPlaylistDetail, SourceError>>();
      addTearDown(() {
        if (!secondGate!.isCompleted) {
          secondGate.complete(
            const Err(SourceError(SourceErrorKind.cancelled)),
          );
        }
      });
      env.router.go(path);
      await tester.pump();
      await tester.pump();

      // Cached 2 songs render immediately without a loading skeleton.
      expect(find.byType(DetailSkeleton), findsNothing);
      expect(find.text('Shape of You'), findsOneWidget);
      expect(find.text('Blinding Lights'), findsOneWidget);
      expect(find.text('Playlist · Navidrome Home · 2 bài'), findsOneWidget);

      // Complete the background refresh with the new 3rd song.
      secondGate.complete(
        Ok(
          CloudPlaylistDetail(
            playlist: const CloudPlaylistCard(
              accountUid: 'sub-1',
              id: 'pl-saved',
              name: 'E2E Playlist',
              songCount: 3,
            ),
            songs: [
              _song('s-1', 'Shape of You', 'Ed Sheeran'),
              _song('s-2', 'Blinding Lights', 'The Weeknd'),
              _song('s-3', 'Levitating', 'Dua Lipa'),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(loads, 2);
      expect(find.text('Playlist · Navidrome Home · 3 bài'), findsOneWidget);
      expect(find.text('Levitating'), findsOneWidget);

      final updatedTracks = await env.db.select(env.db.tracks).get();
      expect(
        updatedTracks.where((t) => t.inLibrary == 1).map((t) => t.locator),
        unorderedEquals(['s-1', 's-2', 's-3']),
      );
    },
  );

  testWidgets(
    'reopening an unsaved Subsonic playlist uses the session cache with zero extra requests',
    (tester) async {
      var loads = 0;
      final browse = _FakeDetailBrowse(
        onPlaylist: (id) async {
          loads++;
          return Ok(
            CloudPlaylistDetail(
              playlist: const CloudPlaylistCard(
                accountUid: 'sub-1',
                id: 'pl-unsaved',
                name: 'Unsaved Mix',
                songCount: 1,
              ),
              songs: [_song('u-1', 'Shape of You', 'Ed Sheeran')],
            ),
          );
        },
      );

      final path = cloudPlaylistPath('subsonic', 'sub-1', 'pl-unsaved');
      final env = await _pumpDetailRoute(
        tester,
        initialLocation: path,
        browse: browse,
      );
      expect(loads, 1);

      env.router.go('/online/other');
      await tester.pumpAndSettle();
      env.advanceClock(const Duration(seconds: 31));
      env.router.go(path);
      await tester.pumpAndSettle();

      expect(loads, 1);
      expect(find.text('Shape of You'), findsOneWidget);
    },
  );

  testWidgets(
    'reopening a saved Subsonic playlist keeps cached content across later reopens if background refresh fails and logs a warning',
    (tester) async {
      final warnings = <LogRecord>[];
      final sub = Logger('cloud.detail_controller').onRecord.listen((r) {
        if (r.level >= Level.WARNING) warnings.add(r);
      });
      addTearDown(sub.cancel);

      var loads = 0;
      final browse = _FakeDetailBrowse(
        onPlaylist: (id) async {
          loads++;
          if (loads == 1) {
            return Ok(
              CloudPlaylistDetail(
                playlist: const CloudPlaylistCard(
                  accountUid: 'sub-1',
                  id: 'pl-offline',
                  name: 'Offline Mix',
                  songCount: 1,
                ),
                songs: [_song('o-1', 'Shape of You', 'Ed Sheeran')],
              ),
            );
          }
          return const Err(SourceError(SourceErrorKind.unreachable));
        },
      );

      final path = cloudPlaylistPath('subsonic', 'sub-1', 'pl-offline');
      final env = await _pumpDetailRoute(
        tester,
        initialLocation: path,
        browse: browse,
      );
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.textContaining(RegExp('(Thêm vào|Bỏ khỏi) thư viện')),
      );
      await tester.pumpAndSettle();

      // Reopen 1 (past cooldown): background refresh fails, cache stays visible.
      env.router.go('/online/other');
      await tester.pumpAndSettle();
      env.advanceClock(const Duration(seconds: 31));
      env.router.go(path);
      await tester.pumpAndSettle();

      expect(loads, 2);
      expect(find.text('Shape of You'), findsOneWidget);
      expect(find.textContaining('Không kết nối được'), findsNothing);
      expect(warnings.any((r) => r.message.contains('unreachable')), isTrue);

      // Reopen 2 (cache must still be intact, not evicted by failed refresh).
      env.router.go('/online/other');
      await tester.pumpAndSettle();
      env.router.go(path);
      await tester.pumpAndSettle();

      expect(loads, 2);
      expect(find.text('Shape of You'), findsOneWidget);
      expect(find.textContaining('Không kết nối được'), findsNothing);

      // Reopen 3 (past cooldown again, server still unreachable): still serves
      // cached song immediately instead of error page.
      env.router.go('/online/other');
      await tester.pumpAndSettle();
      env.advanceClock(const Duration(seconds: 31));
      env.router.go(path);
      await tester.pumpAndSettle();

      expect(loads, 3);
      expect(find.text('Shape of You'), findsOneWidget);
      expect(find.textContaining('Không kết nối được'), findsNothing);
    },
  );

  testWidgets(
    'leaving while a saved playlist background refresh is in flight keeps the cache for the next reopen',
    (tester) async {
      var loads = 0;
      Completer<Result<CloudPlaylistDetail, SourceError>>? inFlightGate;
      final browse = _FakeDetailBrowse(
        onPlaylist: (id) async {
          loads++;
          if (loads == 1) {
            return Ok(
              CloudPlaylistDetail(
                playlist: const CloudPlaylistCard(
                  accountUid: 'sub-1',
                  id: 'pl-cancel',
                  name: 'Cancel Mix',
                  songCount: 1,
                ),
                songs: [_song('c-1', 'Shape of You', 'Ed Sheeran')],
              ),
            );
          }
          if (loads == 2) {
            return inFlightGate!.future;
          }
          return const Err(SourceError(SourceErrorKind.unreachable));
        },
      );

      final path = cloudPlaylistPath('subsonic', 'sub-1', 'pl-cancel');
      final env = await _pumpDetailRoute(
        tester,
        initialLocation: path,
        browse: browse,
      );
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.textContaining(RegExp('(Thêm vào|Bỏ khỏi) thư viện')),
      );
      await tester.pumpAndSettle();

      // Reopen past cooldown: background refresh starts and stays in flight.
      env.router.go('/online/other');
      await tester.pumpAndSettle();
      env.advanceClock(const Duration(seconds: 31));
      inFlightGate = Completer<Result<CloudPlaylistDetail, SourceError>>();
      addTearDown(() {
        if (!inFlightGate!.isCompleted) {
          inFlightGate.complete(
            const Err(SourceError(SourceErrorKind.cancelled)),
          );
        }
      });
      env.router.go(path);
      await tester.pump();
      await tester.pump();
      expect(loads, 2);

      // Navigate away while the background refresh is still in flight.
      env.router.go('/online/other');
      await tester.pumpAndSettle();

      // Reopen with the server now unreachable: cached song must still appear.
      env.advanceClock(const Duration(seconds: 31));
      env.router.go(path);
      await tester.pumpAndSettle();

      expect(loads, 3);
      expect(find.text('Shape of You'), findsOneWidget);
      expect(find.textContaining('Không kết nối được'), findsNothing);
    },
  );

  testWidgets(
    'reopening a saved Subsonic playlist repeatedly within the 30s cooldown does not send extra requests, while pull-to-refresh bypasses cooldown',
    (tester) async {
      var loads = 0;
      final browse = _FakeDetailBrowse(
        onPlaylist: (id) async {
          loads++;
          return Ok(
            CloudPlaylistDetail(
              playlist: CloudPlaylistCard(
                accountUid: 'sub-1',
                id: 'pl-cool',
                name: 'Cooldown Mix',
                songCount: loads,
              ),
              songs: [
                for (var i = 1; i <= loads; i++)
                  _song('cl-$i', 'Track $i', 'Artist'),
              ],
            ),
          );
        },
      );

      final path = cloudPlaylistPath('subsonic', 'sub-1', 'pl-cool');
      final env = await _pumpDetailRoute(
        tester,
        initialLocation: path,
        browse: browse,
      );
      expect(loads, 1);

      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.textContaining(RegExp('(Thêm vào|Bỏ khỏi) thư viện')),
      );
      await tester.pumpAndSettle();

      // Reopen twice within 30s: zero background requests.
      for (final step in [
        const Duration(seconds: 5),
        const Duration(seconds: 10),
      ]) {
        env.router.go('/online/other');
        await tester.pumpAndSettle();
        env.advanceClock(step);
        env.router.go(path);
        await tester.pumpAndSettle();
        expect(loads, 1);
      }

      // Past 30s total: one background refresh runs.
      env.router.go('/online/other');
      await tester.pumpAndSettle();
      env.advanceClock(const Duration(seconds: 20));
      env.router.go(path);
      await tester.pumpAndSettle();
      expect(loads, 2);
      expect(find.text('Track 2'), findsOneWidget);

      // Reopen again immediately after refresh: cooldown blocks extra requests.
      env.router.go('/online/other');
      await tester.pumpAndSettle();
      env.advanceClock(const Duration(seconds: 10));
      env.router.go(path);
      await tester.pumpAndSettle();
      expect(loads, 2);

      // Explicit pull-to-refresh bypasses the cooldown.
      await env.container
          .read(
            cloudPlaylistDetailProvider((kind: 'subsonic', id: 'pl-cool'))
                .notifier,
          )
          .refresh();
      await tester.pumpAndSettle();
      expect(loads, 3);
      expect(find.text('Track 3'), findsOneWidget);
    },
  );

  testWidgets(
    'delayed saved-check microtask during pull-to-refresh does not cancel the active build',
    (tester) async {
      late _GatedSavedItems gatedSaved;
      var loads = 0;
      CancelToken? pullToken;
      Completer<Result<CloudPlaylistDetail, SourceError>>? pullGate;
      final browse = _FakeDetailBrowse(
        onPlaylistWithCancel: (id, cancel) async {
          loads++;
          if (loads == 1) {
            return Ok(
              CloudPlaylistDetail(
                playlist: const CloudPlaylistCard(
                  accountUid: 'sub-1',
                  id: 'pl-race',
                  name: 'Race Mix',
                  songCount: 1,
                ),
                songs: [_song('r-1', 'Initial Track', 'Artist')],
              ),
            );
          }
          pullToken = cancel;
          return pullGate!.future;
        },
      );

      final path = cloudPlaylistPath('subsonic', 'sub-1', 'pl-race');
      final env = await _pumpDetailRoute(
        tester,
        initialLocation: path,
        browse: browse,
        extraOverrides: (db) => [
          savedItemsProvider.overrideWithValue(
            gatedSaved = _GatedSavedItems(SavedItemStore(db)),
          ),
        ],
      );
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.textContaining(RegExp('(Thêm vào|Bỏ khỏi) thư viện')),
      );
      await tester.pumpAndSettle();

      env.router.go('/online/other');
      await tester.pumpAndSettle();
      env.advanceClock(const Duration(seconds: 31));

      // Gate savedRemoteIds on the reopen visit so pull-to-refresh starts first.
      final savedGate = Completer<void>();
      gatedSaved.gate = savedGate;
      env.router.go(path);
      await tester.pump();
      await tester.pump();
      expect(loads, 1);

      // Start an explicit pull-to-refresh while savedRemoteIds is still pending.
      pullGate = Completer<Result<CloudPlaylistDetail, SourceError>>();
      addTearDown(() {
        if (!savedGate.isCompleted) savedGate.complete();
        if (!pullGate!.isCompleted) {
          pullGate.complete(const Err(SourceError(SourceErrorKind.cancelled)));
        }
      });
      final refreshFuture = env.container
          .read(
            cloudPlaylistDetailProvider((kind: 'subsonic', id: 'pl-race'))
                .notifier,
          )
          .refresh();
      await tester.pump();
      expect(loads, 2);
      expect(pullToken, isNotNull);

      // Now let the stale savedRemoteIds microtask finish while build() is in flight.
      savedGate.complete();
      await tester.pump();
      await tester.pump();

      // The active pull-to-refresh token must NOT have been cancelled, and no
      // 3rd request may have been dispatched.
      expect(pullToken!.isCancelled, isFalse);
      expect(loads, 2);

      pullGate.complete(
        Ok(
          CloudPlaylistDetail(
            playlist: const CloudPlaylistCard(
              accountUid: 'sub-1',
              id: 'pl-race',
              name: 'Race Mix',
              songCount: 2,
            ),
            songs: [
              _song('r-1', 'Initial Track', 'Artist'),
              _song('r-2', 'Pull Fresh Track', 'Artist'),
            ],
          ),
        ),
      );
      await refreshFuture;
      await tester.pumpAndSettle();

      expect(loads, 2);
      expect(find.text('Pull Fresh Track'), findsOneWidget);
      expect(find.textContaining('Không kết nối được'), findsNothing);
    },
  );

  testWidgets(
    'late background refresh completing after pull-to-refresh does not overwrite newer songs',
    (tester) async {
      var loads = 0;
      Completer<Result<CloudPlaylistDetail, SourceError>>? bgGate;
      final browse = _FakeDetailBrowse(
        onPlaylist: (id) async {
          loads++;
          if (loads == 1) {
            return Ok(
              CloudPlaylistDetail(
                playlist: const CloudPlaylistCard(
                  accountUid: 'sub-1',
                  id: 'pl-stale',
                  name: 'Stale Guard Mix',
                  songCount: 1,
                ),
                songs: [_song('sg-1', 'Cached Track', 'Artist')],
              ),
            );
          }
          if (loads == 2) {
            return bgGate!.future;
          }
          return Ok(
            CloudPlaylistDetail(
              playlist: const CloudPlaylistCard(
                accountUid: 'sub-1',
                id: 'pl-stale',
                name: 'Stale Guard Mix',
                songCount: 2,
              ),
              songs: [
                _song('sg-1', 'Cached Track', 'Artist'),
                _song('sg-3', 'Newer Pull Track', 'Artist'),
              ],
            ),
          );
        },
      );

      final path = cloudPlaylistPath('subsonic', 'sub-1', 'pl-stale');
      final env = await _pumpDetailRoute(
        tester,
        initialLocation: path,
        browse: browse,
      );
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.textContaining(RegExp('(Thêm vào|Bỏ khỏi) thư viện')),
      );
      await tester.pumpAndSettle();

      env.router.go('/online/other');
      await tester.pumpAndSettle();
      env.advanceClock(const Duration(seconds: 31));
      bgGate = Completer<Result<CloudPlaylistDetail, SourceError>>();
      addTearDown(() {
        if (!bgGate!.isCompleted) {
          bgGate.complete(const Err(SourceError(SourceErrorKind.cancelled)));
        }
      });

      env.router.go(path);
      await tester.pump();
      await tester.pump();
      expect(loads, 2);

      // Pull to refresh resolves with the newer server response first.
      await env.container
          .read(
            cloudPlaylistDetailProvider((kind: 'subsonic', id: 'pl-stale'))
                .notifier,
          )
          .refresh();
      await tester.pumpAndSettle();
      expect(loads, 3);
      expect(find.text('Newer Pull Track'), findsOneWidget);

      // Late completion of the older background fetch must not overwrite it.
      bgGate.complete(
        Ok(
          CloudPlaylistDetail(
            playlist: const CloudPlaylistCard(
              accountUid: 'sub-1',
              id: 'pl-stale',
              name: 'Stale Guard Mix',
              songCount: 2,
            ),
            songs: [
              _song('sg-1', 'Cached Track', 'Artist'),
              _song('sg-2', 'Stale Background Track', 'Artist'),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Newer Pull Track'), findsOneWidget);
      expect(find.text('Stale Background Track'), findsNothing);
    },
  );

  testWidgets(
    'reopening a saved Subsonic album refreshes in background and adds new songs to Library',
    (tester) async {
      var loads = 0;
      final browse = _FakeDetailBrowse(
        onAlbum: (id) async {
          loads++;
          return Ok(
            CloudAlbumDetail(
              album: CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-saved',
                title: 'After Hours',
                artist: 'The Weeknd',
                songCount: loads == 1 ? 1 : 2,
              ),
              songs: [
                _song('a-1', 'Blinding Lights', 'The Weeknd'),
                if (loads >= 2) _song('a-2', 'Save Your Tears', 'The Weeknd'),
              ],
            ),
          );
        },
      );

      final path = cloudAlbumPath('subsonic', 'sub-1', 'al-saved');
      final env = await _pumpDetailRoute(
        tester,
        initialLocation: path,
        browse: browse,
      );
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.textContaining(RegExp('(Thêm vào|Bỏ khỏi) thư viện')),
      );
      await tester.pumpAndSettle();

      env.router.go('/online/other');
      await tester.pumpAndSettle();
      env.advanceClock(const Duration(seconds: 31));
      env.router.go(path);
      await tester.pumpAndSettle();

      expect(loads, 2);
      expect(find.text('Save Your Tears'), findsOneWidget);
      final updatedTracks = await env.db.select(env.db.tracks).get();
      expect(
        updatedTracks.where((t) => t.inLibrary == 1).map((t) => t.locator),
        unorderedEquals(['a-1', 'a-2']),
      );
    },
  );

  testWidgets(
    'reopening an already-saved Subsonic playlist adds new songs to Library, keeps user-removed songs out, and preserves already-in-Library songs',
    (tester) async {
      final keepSong = _song('p-keep', 'Thờ Ơ (part 1)', 'Gapless Test');
      final removedSong = _song('p-removed', 'Thờ Ơ (part 2)', 'Gapless Test');
      final existingSong = _song('p-existing', 'Moon', 'Fixture');
      final newSong = _song('p-new', 'Levitating', 'Dua Lipa');

      var loads = 0;
      Completer<Result<CloudPlaylistDetail, SourceError>>? reopenGate;
      final browse = _FakeDetailBrowse(
        onPlaylist: (id) async {
          loads++;
          if (loads == 1) {
            return Ok(
              CloudPlaylistDetail(
                playlist: const CloudPlaylistCard(
                  accountUid: 'sub-1',
                  id: 'pl-reopen-guard',
                  name: 'E2E Playlist',
                  songCount: 2,
                ),
                songs: [keepSong, removedSong],
              ),
            );
          }
          return reopenGate!.future;
        },
      );

      final path = cloudPlaylistPath('subsonic', 'sub-1', 'pl-reopen-guard');
      final env = await _pumpDetailRoute(
        tester,
        initialLocation: path,
        browse: browse,
        seedDb: (db, _) async {
          final writer = BrowseTrackWriter(
            db,
            traitsOf: testTraitsOf,
            now: () => 1000,
          );
          await writer.saveItem(
            'sub-1',
            kind: SavedItemKind.playlistRemote,
            remoteId: 'pl-reopen-guard',
            snapshot: const SavedItemSnapshot(
              title: 'E2E Playlist',
              artistLine: '',
              trackCount: 2,
              capped: false,
            ),
            songs: [keepSong, removedSong],
            complete: true,
            capped: false,
          );
          // Song already in Library independently before being added to the
          // playlist on the server.
          await writer.addToLibrary('sub-1', [existingSong]);
        },
      );

      expect(loads, 1);
      expect(find.text('Playlist · Navidrome Home · 2 bài'), findsOneWidget);

      final afterFirstOpen = await env.db.select(env.db.tracks).get();
      expect(
        afterFirstOpen
            .where((t) => t.inLibrary == 1 && t.lib == 1)
            .map((t) => t.locator),
        unorderedEquals(['p-keep', 'p-removed', 'p-existing']),
      );

      // Leave the page so the detail provider disposes while keeping cache.
      env.router.go('/online/other');
      await tester.pumpAndSettle();
      expect(find.text('other-page'), findsOneWidget);

      // User removes p-removed from the Library -> tombstones its hold in
      // saved_item_tracks so the reopen refresh must not bring it back.
      final removedId = TrackId(
        afterFirstOpen.singleWhere((t) => t.locator == 'p-removed').id,
      );
      await env.db.transaction(
        () => removeRemoteWrite(env.db, [removedId], 2000),
      );

      // Wait past the 30s cooldown; server now lists the original songs, a
      // brand-new song, and the song that was already in Library.
      env.advanceClock(const Duration(seconds: 31));
      reopenGate = Completer<Result<CloudPlaylistDetail, SourceError>>();
      addTearDown(() {
        if (!reopenGate!.isCompleted) {
          reopenGate.complete(
            const Err(SourceError(SourceErrorKind.cancelled)),
          );
        }
      });
      env.router.go(path);
      await tester.pump();
      await tester.pump();

      // Cached songs appear immediately while background refresh runs.
      expect(find.byType(DetailSkeleton), findsNothing);
      expect(find.text('Playlist · Navidrome Home · 2 bài'), findsOneWidget);

      reopenGate.complete(
        Ok(
          CloudPlaylistDetail(
            playlist: const CloudPlaylistCard(
              accountUid: 'sub-1',
              id: 'pl-reopen-guard',
              name: 'E2E Playlist',
              songCount: 4,
            ),
            songs: [keepSong, removedSong, newSong, existingSong],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(loads, 2);
      expect(find.text('Playlist · Navidrome Home · 4 bài'), findsOneWidget);
      expect(find.text('Levitating'), findsOneWidget);
      expect(find.text('Moon'), findsOneWidget);

      final tracks = {
        for (final t in await env.db.select(env.db.tracks).get()) t.locator: t,
      };
      // Brand-new song joined the Library.
      expect(tracks['p-new']?.inLibrary, 1);
      expect(tracks['p-new']?.lib, 1);
      // Original saved song stays in the Library.
      expect(tracks['p-keep']?.inLibrary, 1);
      expect(tracks['p-keep']?.lib, 1);
      // User-removed song stayed out of the Library.
      expect(tracks['p-removed']?.inLibrary, 0);
      expect(tracks['p-removed']?.lib, 0);
      // Already-in-Library song stayed in the Library with its original date.
      expect(tracks['p-existing']?.inLibrary, 1);
      expect(tracks['p-existing']?.lib, 1);
      expect(tracks['p-existing']?.addedAt, 1000);

      // Online song menu lookup agrees with Library membership.
      final inLibraryLocators = await OnlineLibraryLocators(env.db)
          .read('sub-1', ['p-keep', 'p-removed', 'p-new', 'p-existing']);
      expect(
        inLibraryLocators,
        unorderedEquals(['p-keep', 'p-new', 'p-existing']),
      );

      // saved_item_tracks keeps the tombstone on p-removed and pins p-existing.
      final holdRows = await env.db
          .customSelect(
            'SELECT t.locator, sit.kept, sit.deleted_at '
            'FROM saved_item_tracks sit '
            'JOIN saved_items si ON si.id = sit.saved_item_id '
            'JOIN tracks t ON t.id = sit.track_id '
            'WHERE si.uid = ?',
            variables: [
              Variable.withString(
                savedItemUid(
                  'sub-1',
                  SavedItemKind.playlistRemote,
                  'pl-reopen-guard',
                ),
              ),
            ],
          )
          .get();
      final holdsByLocator = {
        for (final r in holdRows)
          r.read<String>('locator'): (
            kept: r.read<int>('kept'),
            deletedAt: r.readNullable<int>('deleted_at'),
          ),
      };
      expect(holdsByLocator['p-new'], (kept: 0, deletedAt: null));
      expect(holdsByLocator['p-existing'], (kept: 1, deletedAt: null));
      expect(holdsByLocator['p-removed']?.deletedAt, 2000);
    },
  );

  for (final (page, path) in [
    ('album', cloudAlbumPath('subsonic', 'sub-1', 'al-1')),
    ('artist', cloudArtistPath('subsonic', 'sub-1', 'ar-1')),
    ('top songs', cloudArtistTopSongsPath('subsonic', 'sub-1', 'ar-1')),
    ('playlist', cloudPlaylistPath('subsonic', 'sub-1', 'pl-1')),
  ]) {
    testWidgets('the $page page follows a lock while open', (tester) async {
      final locked = ValueNotifier(true);
      addTearDown(locked.dispose);
      var loads = 0;
      // Long enough to scroll, so a page built again would show its top.
      final songs = [
        for (var i = 0; i < 30; i++) _song('t-$i', 'Song $i', 'The Weeknd'),
      ];
      final browse = _FakeDetailBrowse(
        onAlbum: (id) async {
          loads++;
          return Ok(
            CloudAlbumDetail(
              album: const CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-1',
                title: 'After Hours',
              ),
              songs: songs,
            ),
          );
        },
        onArtist: (id) async {
          loads++;
          return Ok(
            CloudArtistDetail(
              artist: const CloudArtistCard(
                accountUid: 'sub-1',
                id: 'ar-1',
                name: 'The Weeknd',
              ),
              albums: const [],
              topSongs: songs,
            ),
          );
        },
        onPlaylist: (id) async {
          loads++;
          return Ok(
            CloudPlaylistDetail(
              playlist: const CloudPlaylistCard(
                accountUid: 'sub-1',
                id: 'pl-1',
                name: 'Night Drive',
                songCount: 30,
              ),
              songs: songs,
            ),
          );
        },
      );
      await _pumpDetailRoute(
        tester,
        initialLocation: path,
        browse: browse,
        extraOverrides: (_) => [cloudLockOverride(locked)],
      );
      expect(find.textContaining('cần Hilody Pro.'), findsOneWidget);
      expect(loads, 0);

      locked.value = false;
      await tester.pumpAndSettle();
      final loaded = loads;
      ScrollPosition position() =>
          tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      position().jumpTo(300);
      await tester.pumpAndSettle();

      locked.value = true;
      await tester.pumpAndSettle();
      expect(find.textContaining('cần Hilody Pro.'), findsOneWidget);
      expect(find.textContaining('Song '), findsNothing);

      locked.value = false;
      await tester.pumpAndSettle();
      expect(position().pixels, 300);
      expect(loads, loaded);
    });
  }

  testWidgets('unlocking reloads a detail page the lock cut off', (
    tester,
  ) async {
    final locked = ValueNotifier(false);
    addTearDown(locked.dispose);
    final answer = Completer<Result<CloudAlbumDetail, SourceError>>();
    var loads = 0;
    final browse = _FakeDetailBrowse(
      onAlbum: (id) async {
        if (++loads == 1) return answer.future;
        return Ok(
          CloudAlbumDetail(
            album: const CloudAlbumCard(
              accountUid: 'sub-1',
              id: 'al-1',
              title: 'After Hours',
            ),
            songs: [_song('t-1', 'Blinding Lights', 'The Weeknd')],
          ),
        );
      },
    );
    await _pumpDetailRoute(
      tester,
      initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-1'),
      browse: browse,
      extraOverrides: (_) => [cloudLockOverride(locked)],
      settle: false,
    );
    locked.value = true;
    await tester.pump();
    await tester.pump();
    answer.complete(const Err(SourceError(SourceErrorKind.protocol)));
    await tester.pump();
    await tester.pump();

    locked.value = false;
    await tester.pumpAndSettle();
    expect(find.text('Blinding Lights'), findsOneWidget);
    expect(loads, 2);
  });
}
