import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart' hide SavedItems;
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/data/membership/saved_item_writes.dart';
import 'package:hilody/src/library/domain/info/song_details.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart';
import 'package:hilody/src/library/state/info/song_details_providers.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_search_controller.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/library/state/playlists/playlist_providers.dart';
import 'package:hilody/src/library/ui/menus/menu_page_presenter.dart'
    show menuLoadLimit;
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/lookup/online_library_locators.dart';
import 'package:hilody/src/online/ui/cloud/cloud_routes.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_play.dart'
    show cloudLibraryLocatorsProvider;
import 'package:hilody/src/online/ui/cloud/page/cloud_page.dart';
import 'package:hilody/src/online/ui/cloud/page/cloud_page_states.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/browse_lookup.dart';
import '../../../database/support/test_db.dart';
import '../../../library/ui/menus/menu_fakes.dart' show FakeFileManager;
import '../../../library/ui/membership/membership_invariant.dart';
import '../../ui/menus/menu_support.dart' show pressAltEnterOn;
import '../../../support/cloud_kinds.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/hilody_ui_finders.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/memory_settings_store.dart';

import '../../../support/test_cloud_connections.dart';

CloudAccountView _account(
  String uid,
  String name, {
  String account = 'user',
  String? root,
}) => (
  uid: uid,
  kind: 'subsonic',
  name: name,
  account: account,
  root: root ?? 'http://192.168.1.10:4533/$uid',
  addedAt: 1000,
  lastScanAt: null,
);

CloudSongItem _song(
  String uid,
  String locator,
  String title,
  String artist, {
  String album = '÷ (Divide)',
  int durationMs = 233000,
  String? coverRef,
}) => CloudSongItem(
  accountUid: uid,
  locator: locator,
  relPath: '$artist/$title.flac',
  serverTags: CloudSongTags(
    title: title,
    artists: [artist],
    album: album,
    durationMs: durationMs,
    coverRef: coverRef,
  ),
);

class _StubLibraryLocators implements OnlineLibraryLocators {
  _StubLibraryLocators(this._onRead);

  final Future<Set<String>> Function(
    String sourceUid,
    Iterable<String> locators,
  )
  _onRead;

  @override
  Future<Set<String>> read(String sourceUid, Iterable<String> locators) =>
      _onRead(sourceUid, locators);
}

class _StubSavedItems implements SavedItems {
  _StubSavedItems(this._onSavedRemoteIds);

  final Future<Set<String>> Function(
    String sourceUid,
    String kind,
    Iterable<String> remoteIds,
  )
  _onSavedRemoteIds;

  @override
  Future<Set<String>> savedRemoteIds(
    String sourceUid,
    String kind,
    Iterable<String> remoteIds,
  ) => _onSavedRemoteIds(sourceUid, kind, remoteIds);

  @override
  Future<void> commitUnsave(Unsave receipt) async {}

  @override
  Future<void> undoUnsave(Unsave receipt, int now) async {}

  @override
  Future<Unsave?> unsave(SavedRef ref, int now) async => null;

  @override
  Future<UnsaveImpact> unsaveImpact(SavedRef ref) async =>
      (leaving: 0, total: 0);

  @override
  Stream<bool> watchSaved(SavedRef ref) => Stream.value(false);
}

class _FakePluginRows extends Fake implements PluginRows {}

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

class _FakeLibraryBrowse implements LibraryCloudBrowse {
  _FakeLibraryBrowse({
    this.onNewest,
    this.onAlbums,
    this.onArtists,
    this.onPlaylists,
    this.onAlbum,
    this.onArtist,
    this.onPlaylist,
    this.onSearch,
  });

  final Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> Function(
    String? pageToken,
  )?
  onNewest;
  final Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> Function(
    String? pageToken,
  )?
  onAlbums;
  final Future<Result<BrowsePage<CloudArtistCard>, SourceError>> Function(
    String? pageToken,
  )?
  onArtists;
  final Future<Result<BrowsePage<CloudPlaylistCard>, SourceError>> Function(
    String? pageToken,
  )?
  onPlaylists;
  final Future<Result<CloudAlbumDetail, SourceError>> Function(
    String id,
    CancelToken cancel,
  )?
  onAlbum;
  final Future<Result<CloudArtistDetail, SourceError>> Function(
    String id,
    CancelToken cancel,
  )?
  onArtist;
  final Future<Result<CloudPlaylistDetail, SourceError>> Function(
    String id,
    CancelToken cancel,
  )?
  onPlaylist;
  final Future<Result<CloudLibrarySearchResult, SourceError>> Function(
    String query,
    String? pageToken,
  )?
  onSearch;

  @override
  Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> newest({
    String? pageToken,
    required CancelToken cancel,
  }) async =>
      onNewest != null ? onNewest!(pageToken) : const Ok(BrowsePage(items: []));

  @override
  Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> albums({
    String? pageToken,
    required CancelToken cancel,
  }) async =>
      onAlbums != null ? onAlbums!(pageToken) : const Ok(BrowsePage(items: []));

  @override
  Future<Result<BrowsePage<CloudArtistCard>, SourceError>> artists({
    String? pageToken,
    required CancelToken cancel,
  }) async => onArtists != null
      ? onArtists!(pageToken)
      : const Ok(BrowsePage(items: []));

  @override
  Future<Result<BrowsePage<CloudPlaylistCard>, SourceError>> playlists({
    String? pageToken,
    required CancelToken cancel,
  }) async => onPlaylists != null
      ? onPlaylists!(pageToken)
      : const Ok(BrowsePage(items: []));

  @override
  Future<Result<CloudAlbumDetail, SourceError>> album(
    String id, {
    required CancelToken cancel,
  }) async => onAlbum != null
      ? onAlbum!(id, cancel)
      : const Err(SourceError(SourceErrorKind.notFound));

  @override
  Future<Result<CloudArtistDetail, SourceError>> artist(
    String id, {
    required CancelToken cancel,
  }) async => onArtist != null
      ? onArtist!(id, cancel)
      : const Err(SourceError(SourceErrorKind.notFound));

  @override
  Future<Result<CloudPlaylistDetail, SourceError>> playlist(
    String id, {
    required CancelToken cancel,
  }) async => onPlaylist != null
      ? onPlaylist!(id, cancel)
      : const Err(SourceError(SourceErrorKind.notFound));

  @override
  Future<Result<CloudLibrarySearchResult, SourceError>> search(
    String query, {
    String? pageToken,
    required CancelToken cancel,
  }) async => onSearch != null
      ? onSearch!(query, pageToken)
      : const Ok(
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

class _Env {
  _Env({
    required this.db,
    required this.container,
    required this.commands,
    required this.coverRequests,
    required this.pushed,
  });

  final AppDatabase db;
  final ProviderContainer container;
  final FakePlaybackCommands commands;
  final List<CloudBrowseCoverRequest> coverRequests;
  final List<String> pushed;
}

class _GatedPlaylistWriter extends BrowseTrackWriter {
  _GatedPlaylistWriter(super.db, this._gate) : super(traitsOf: testTraitsOf);

  final Completer<void> _gate;
  int saveAsNewPlaylistCalls = 0;

  @override
  Future<SavedBrowsePlaylist> saveAsNewPlaylist(
    String accountUid, {
    required String name,
    required List<CloudSongItem> songs,
  }) async {
    saveAsNewPlaylistCalls++;
    await _gate.future;
    return super.saveAsNewPlaylist(accountUid, name: name, songs: songs);
  }
}

class _FailingWriter extends BrowseTrackWriter {
  _FailingWriter(super.db) : super(traitsOf: testTraitsOf);

  @override
  Future<List<TrackId>> ensureTrack(
    String accountUid,
    List<CloudSongItem> items, {
    int? priorityIndex,
  }) async => throw StateError('no write');
}

Future<_Env> _pumpSubsonic(
  WidgetTester tester, {
  List<CloudAccountView>? accounts,
  Stream<List<CloudAccountView>>? accountsStream,
  required Map<String, _FakeLibraryBrowse> adapters,
  OnlineLibraryLocators? libraryLocators,
  SavedItems? savedItems,
  BrowseTrackWriter Function(AppDatabase db)? buildWriter,
  String initialLocation = '/online',
  bool useRealDetailRoutes = false,
  Future<void> Function(AppDatabase db, ProviderContainer container)?
  beforePump,
  double width = 412,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = Size(width, 840);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final list = accounts ?? [_account('sub-1', 'Navidrome Home')];
  final db = openTestDb();
  for (final a in list) {
    final sourceId = await addSource(
      db,
      kind: SourceKind.subsonic,
      uid: a.uid,
      name: a.name,
      root: a.root,
    );
    await addMount(db, sourceId, root: a.root!);
  }
  final settings = MemorySettingsStore();
  await settings.write('online.cloudKind', 'subsonic');
  final network = _FakeNetworkCost();
  final sync = _FakeSync();
  final commands = FakePlaybackCommands();
  final coverRequests = <CloudBrowseCoverRequest>[];
  final pushed = <String>[];
  addTearDown(() async {
    await network.dispose();
    await db.close();
  });

  final container = ProviderContainer(
    overrides: [
      extensionRegistryProvider.overrideWithValue(testCloudRegistry),
      appDatabaseProvider.overrideWithValue(db),
      if (libraryLocators != null)
        cloudLibraryLocatorsProvider.overrideWithValue(libraryLocators),
      if (savedItems != null) savedItemsProvider.overrideWithValue(savedItems),
      settingsStoreProvider.overrideWithValue(settings),
      networkCostProvider.overrideWithValue(network),
      cloudSyncProvider.overrideWithValue(sync),
      cloudAccountsProvider.overrideWith(
        (ref) => accountsStream ?? Stream.value(list),
      ),
      installedPluginsProvider.overrideWith(
        (ref) => Stream.value(const <PluginRow>[]),
      ),
      pluginRowsProvider.overrideWithValue(_FakePluginRows()),
      pluginActivityProvider.overrideWith((ref) => const Stream.empty()),
      pluginStreamingUnlockedProvider.overrideWithValue(false),
      cloudBrowseLookupProvider.overrideWithValue(
        browseLookup((uid, cancel) async => adapters[uid]),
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
        buildWriter?.call(db) ?? BrowseTrackWriter(db, traitsOf: testTraitsOf),
      ),
      playbackCommandsProvider.overrideWithValue(commands),
      isCurrentTrackProvider.overrideWith((ref, id) => false),
      isPlayingProvider.overrideWithValue(false),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);

  if (beforePump != null) {
    await beforePump(db, container);
  }

  final sourcesFocus = FocusNode();
  addTearDown(sourcesFocus.dispose);

  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/online',
        builder: (_, _) => Scaffold(
          body: CloudPage(
            kind: subsonicKind,
            onSources: () {},
            sourcesFocus: sourcesFocus,
          ),
        ),
        routes: useRealDetailRoutes ? cloudRoutes(testCloudRegistry) : const [],
      ),
      if (!useRealDetailRoutes)
        GoRoute(
          path: '/online/cloud/:kind/:segment/:uid/:id',
          builder: (_, s) {
            pushed.add(s.uri.toString());
            return Scaffold(body: Text('detail:${s.uri}'));
          },
        ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildHilodyTheme(brightness: brightness),
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: useRealDetailRoutes ? Scaffold(body: child) : child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Env(
    db: db,
    container: container,
    commands: commands,
    coverRequests: coverRequests,
    pushed: pushed,
  );
}

void main() {
  testWidgets(
    'Subsonic renders all 4 tabs with expected card lines, local cover hints, and empty playlists text',
    (tester) async {
      final browse = _FakeLibraryBrowse(
        onNewest: (_) async => const Ok(
          BrowsePage(
            items: [
              CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-1',
                title: 'After Hours',
                artist: 'The Weeknd',
                coverRef: 'cov-al-1',
              ),
            ],
          ),
        ),
        onAlbums: (_) async => const Ok(
          BrowsePage(
            items: [
              CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-2',
                title: '÷ (Divide)',
                artist: 'Ed Sheeran',
              ),
            ],
          ),
        ),
        onArtists: (_) async => const Ok(
          BrowsePage(
            items: [
              CloudArtistCard(
                accountUid: 'sub-1',
                id: 'ar-1',
                name: 'Ed Sheeran',
                albumCount: 4,
              ),
            ],
          ),
        ),
        onPlaylists: (_) async => const Ok(BrowsePage(items: [])),
      );

      final env = await _pumpSubsonic(tester, adapters: {'sub-1': browse});

      expect(find.text('Mới thêm'), findsOneWidget);
      expect(find.text('Album'), findsOneWidget);
      expect(find.text('Nghệ sĩ'), findsOneWidget);
      expect(find.text('Playlist'), findsOneWidget);
      expect(find.text('After Hours'), findsOneWidget);
      expect(find.text('The Weeknd'), findsOneWidget);
      // Account name must not appear on cards.
      expect(find.text('Navidrome Home'), findsNothing);
      // Local cover hints passed on album card.
      expect(
        env.coverRequests.any(
          (r) => r.albumTitle == 'After Hours' && r.albumArtist == 'The Weeknd',
        ),
        isTrue,
      );

      await tester.tap(find.text('Album'));
      await tester.pumpAndSettle();
      expect(find.text('÷ (Divide)'), findsOneWidget);

      await tester.tap(find.text('Nghệ sĩ'));
      await tester.pumpAndSettle();
      expect(find.text('Ed Sheeran'), findsOneWidget);
      expect(find.text('4 album'), findsOneWidget);

      await tester.ensureVisible(find.text('Playlist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Playlist'));
      await tester.pumpAndSettle();
      expect(
        find.text('Chưa có playlist nào trên Navidrome Home.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('albums wait as the filled cards they become', (tester) async {
    final albums = Completer<Result<BrowsePage<CloudAlbumCard>, SourceError>>();
    final browse = _FakeLibraryBrowse(onNewest: (_) => albums.future);
    await _pumpSubsonic(tester, adapters: {'sub-1': browse});
    final grey = tester
        .widgetList<KShelfSkeletonTile>(find.byType(KShelfSkeletonTile))
        .map((t) => t.kind);
    expect(grey, hasLength(6));
    expect(grey.toSet(), {KShelfSkeletonKind.album});
    // The read has a time limit: answer it.
    albums.complete(const Ok(BrowsePage(items: [])));
    await tester.pumpAndSettle();
  });

  testWidgets('the artists tab waits as round cards', (tester) async {
    final artists =
        Completer<Result<BrowsePage<CloudArtistCard>, SourceError>>();
    final browse = _FakeLibraryBrowse(
      onNewest: (_) async => const Ok(BrowsePage(items: [])),
      onArtists: (_) => artists.future,
    );
    await _pumpSubsonic(tester, adapters: {'sub-1': browse});
    await tester.tap(find.text('Nghệ sĩ'));
    await tester.pumpAndSettle();
    final grey = tester
        .widgetList<KShelfSkeletonTile>(find.byType(KShelfSkeletonTile))
        .map((t) => t.kind);
    expect(grey, hasLength(6));
    expect(grey.toSet(), {KShelfSkeletonKind.artist});
    // The read has a time limit: answer it.
    artists.complete(const Ok(BrowsePage(items: [])));
    await tester.pumpAndSettle();
  });

  testWidgets('playlist cards show song count and open detail route on tap', (
    tester,
  ) async {
    final browse = _FakeLibraryBrowse(
      onPlaylists: (_) async => const Ok(
        BrowsePage(
          items: [
            CloudPlaylistCard(
              accountUid: 'sub-1',
              id: 'pl-1',
              name: 'Late Night Drive',
              songCount: 24,
            ),
          ],
        ),
      ),
    );

    final env = await _pumpSubsonic(tester, adapters: {'sub-1': browse});
    await tester.ensureVisible(find.text('Playlist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Playlist'));
    await tester.pumpAndSettle();
    expect(find.text('Late Night Drive'), findsOneWidget);
    expect(find.text('24 bài'), findsOneWidget);

    await tester.tap(find.text('Late Night Drive'));
    await tester.pumpAndSettle();
    expect(env.pushed, ['/online/cloud/subsonic/playlist/sub-1/pl-1']);
  });

  for (final artist in [null, '  ']) {
    testWidgets('an album without an artist says Album and the source (artist: '
        '${artist == null ? 'none' : 'blank'})', (tester) async {
      final browse = _FakeLibraryBrowse(
        onNewest: (_) async => Ok(
          BrowsePage(
            items: [
              CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-1',
                title: 'After Hours',
                artist: artist,
              ),
            ],
          ),
        ),
      );
      await _pumpSubsonic(tester, adapters: {'sub-1': browse});
      expect(find.text('Album · Subsonic'), findsOneWidget);
    });
  }

  Future<void> openPlaylists(WidgetTester tester, {int? songCount}) async {
    final browse = _FakeLibraryBrowse(
      onPlaylists: (_) async => Ok(
        BrowsePage(
          items: [
            CloudPlaylistCard(
              accountUid: 'sub-1',
              id: 'pl-1',
              name: 'Late Night Drive',
              songCount: songCount,
            ),
          ],
        ),
      ),
    );
    await _pumpSubsonic(tester, adapters: {'sub-1': browse});
    await tester.ensureVisible(find.text('Playlist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Playlist'));
    await tester.pumpAndSettle();
  }

  testWidgets('a playlist without a count says Playlist and the source', (
    tester,
  ) async {
    await openPlaylists(tester);
    expect(find.text('Playlist · Subsonic'), findsOneWidget);
  });

  testWidgets('a playlist with a count keeps it', (tester) async {
    await openPlaylists(tester, songCount: 24);
    expect(find.text('24 bài'), findsOneWidget);
    expect(find.text('Playlist · Subsonic'), findsNothing);
  });

  testWidgets(
    'the menu of a playlist without a count keeps its plain heading',
    (tester) async {
      await openPlaylists(tester);
      await tester.longPress(find.text('Late Night Drive'));
      await tester.pumpAndSettle();
      // The card, the header and "go to" repeat it; "copy" is in Advanced.
      expect(find.text('Late Night Drive'), findsNWidgets(3));
      expect(find.text('Playlist · Subsonic'), findsOneWidget);
    },
  );

  for (final (albumCount, line) in [
    (5, '5 album'),
    (null, 'Nghệ sĩ · Subsonic'),
  ]) {
    testWidgets('the artist shelf of a search shows the album count '
        '($albumCount)', (tester) async {
      final browse = _FakeLibraryBrowse(
        onSearch: (query, token) async => Ok(
          CloudLibrarySearchResult(
            songs: const BrowsePage(items: []),
            albums: const BrowsePage(items: []),
            artists: BrowsePage(
              items: [
                CloudArtistCard(
                  accountUid: 'sub-1',
                  id: 'ar-ed',
                  name: 'Ed Sheeran',
                  albumCount: albumCount,
                ),
              ],
            ),
          ),
        ),
      );
      await _pumpSubsonic(tester, adapters: {'sub-1': browse});
      await tester.enterText(find.byType(TextField), 'Ed');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();
      expect(find.text(line), findsOneWidget);
      expect(
        find.text('Nghệ sĩ · Subsonic'),
        albumCount == null ? findsOneWidget : findsNothing,
      );
    });
  }

  Future<_Env> altEnterOnSong(
    WidgetTester tester, {
    BrowseTrackWriter Function(AppDatabase db)? buildWriter,
  }) async {
    final browse = _FakeLibraryBrowse(
      onSearch: (query, token) async => Ok(
        CloudLibrarySearchResult(
          songs: BrowsePage(
            items: [_song('sub-1', 'song-1', 'Shape of You', 'Ed Sheeran')],
          ),
          albums: const BrowsePage(items: []),
          artists: const BrowsePage(items: []),
        ),
      ),
    );
    final env = await _pumpSubsonic(
      tester,
      adapters: {'sub-1': browse},
      buildWriter: buildWriter,
      overrides: [
        songDetailsProvider.overrideWith(
          (ref, id) => Stream<SongDetails?>.value(null),
        ),
        favoriteTrackIdsProvider.overrideWith(
          (ref) => const Stream<Set<TrackId>>.empty(),
        ),
        fileManagerProvider.overrideWithValue(FakeFileManager()),
      ],
    );
    await tester.enterText(find.byType(TextField), 'Shape');
    await tester.pump(CloudSearchController.debounceDuration);
    await tester.pumpAndSettle();
    await pressAltEnterOn(tester, 'Shape of You');
    return env;
  }

  testWidgets('Alt+Enter opens the info of the focused cloud song', (
    tester,
  ) async {
    final env = await altEnterOnSong(tester);
    final rows = await env.db.select(env.db.tracks).get();
    expect(rows.map((r) => r.locator), ['song-1']);
    expect(find.byType(SongInfoView), findsOneWidget);
  });

  testWidgets('Alt+Enter on a cloud song that cannot be written says so', (
    tester,
  ) async {
    await altEnterOnSong(tester, buildWriter: _FailingWriter.new);
    expect(find.byType(SongInfoView), findsNothing);
    expect(
      find.text(
        lookupAppLocalizations(const Locale('vi')).libraryInfoLoadFailed,
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'tab pagination keeps page 1 cards when page 2 fails and retries cleanly',
    (tester) async {
      var failPage2 = true;
      final browse = _FakeLibraryBrowse(
        onNewest: (token) async {
          if (token == null) {
            return const Ok(
              BrowsePage(
                items: [
                  CloudAlbumCard(
                    accountUid: 'sub-1',
                    id: 'al-1',
                    title: 'After Hours',
                    artist: 'The Weeknd',
                  ),
                ],
                nextPageToken: 'p2',
              ),
            );
          }
          if (failPage2) {
            return const Err(SourceError(SourceErrorKind.unreachable));
          }
          return const Ok(
            BrowsePage(
              items: [
                CloudAlbumCard(
                  accountUid: 'sub-1',
                  id: 'al-2',
                  title: 'Future Nostalgia',
                  artist: 'Dua Lipa',
                ),
              ],
            ),
          );
        },
      );

      await _pumpSubsonic(tester, adapters: {'sub-1': browse});
      // Short first page triggers NearEndListener automatically -> page 2 fails.
      expect(find.text('After Hours'), findsOneWidget);
      expect(find.text('Không tải được trang tiếp theo.'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);

      failPage2 = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();

      expect(find.text('After Hours'), findsOneWidget);
      expect(find.text('Future Nostalgia'), findsOneWidget);
      expect(find.text('Không tải được trang tiếp theo.'), findsNothing);
    },
  );

  testWidgets(
    'search caps songs at 5, shows Album and Artist shelves after, does not auto-fetch page 2, and plays via BrowseTrackWriter',
    (tester) async {
      var searchCalls = 0;
      final songs = [
        for (var i = 1; i <= 7; i++)
          _song(
            'sub-1',
            'song-$i',
            'Track $i',
            'Ed Sheeran',
            album: '÷ (Divide)',
            durationMs: 200000 + i * 1000,
            coverRef: 'cov-s$i',
          ),
      ];
      final browse = _FakeLibraryBrowse(
        onSearch: (query, token) async {
          searchCalls++;
          return Ok(
            CloudLibrarySearchResult(
              songs: BrowsePage(items: songs, nextPageToken: 'sp2'),
              albums: const BrowsePage(
                items: [
                  CloudAlbumCard(
                    accountUid: 'sub-1',
                    id: 'al-div',
                    title: '÷ (Divide)',
                    artist: 'Ed Sheeran',
                  ),
                ],
              ),
              artists: const BrowsePage(
                items: [
                  CloudArtistCard(
                    accountUid: 'sub-1',
                    id: 'ar-ed',
                    name: 'Ed Sheeran',
                    albumCount: 5,
                  ),
                ],
              ),
            ),
          );
        },
      );

      final env = await _pumpSubsonic(tester, adapters: {'sub-1': browse});
      await tester.enterText(find.byType(TextField), 'Ed Sheeran');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();

      // Page 2 must not be auto-fetched on frame 1.
      expect(searchCalls, 1);
      // Songs section caps at 5 rows.
      expect(find.text('Bài hát'), findsOneWidget);
      for (var i = 1; i <= 5; i++) {
        expect(find.text('Track $i'), findsOneWidget);
      }
      expect(find.text('Track 6'), findsNothing);
      expect(find.text('Track 7'), findsNothing);
      expect(find.text('Đang tải thêm…'), findsNothing);

      // Album and Artist shelves follow immediately after songs.
      final lastSongBottom = tester.getBottomLeft(find.text('Track 5')).dy;
      final albumHeadingTop = tester.getTopLeft(find.text('Album')).dy;
      expect(albumHeadingTop, greaterThan(lastSongBottom));
      expect(
        find.byWidgetPredicate((w) => w is KShelf && w.title == 'Nghệ sĩ'),
        findsOneWidget,
      );

      // Local cover hints passed for song row.
      expect(
        env.coverRequests.any(
          (r) =>
              r.trackLocators.contains('song-1') &&
              r.albumTitle == '÷ (Divide)' &&
              r.albumArtist == 'Ed Sheeran',
        ),
        isTrue,
      );

      // Tapping song writes tracks via BrowseTrackWriter and plays them.
      await tester.tap(find.text('Track 1'));
      await tester.pumpAndSettle();
      final rows = await env.db.select(env.db.tracks).get();
      expect(rows.map((r) => r.locator), hasLength(5));
      expect(env.commands.calls, hasLength(1));
      final playCall = env.commands.calls.single as PlayTracksCall;
      expect(playCall.startIndex, 0);
      expect(playCall.tracks, hasLength(5));
    },
  );

  testWidgets(
    'favorite heart and song menu write via BrowseTrackWriter without web link or radio items',
    (tester) async {
      final song = _song(
        'sub-1',
        'song-1',
        'Shape of You',
        'Ed Sheeran',
        durationMs: 233000,
      );
      final browse = _FakeLibraryBrowse(
        onSearch: (query, token) async => Ok(
          CloudLibrarySearchResult(
            songs: BrowsePage(items: [song]),
            albums: const BrowsePage(items: []),
            artists: const BrowsePage(items: []),
          ),
        ),
      );

      final env = await _pumpSubsonic(tester, adapters: {'sub-1': browse});
      await tester.enterText(find.byType(TextField), 'Shape');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();

      // Tap heart button on song row -> persists track row and marks favorite.
      await tester.tap(byIconButton('Thêm vào Yêu thích'));
      await tester.pumpAndSettle();
      final tracks = await env.db.select(env.db.tracks).get();
      expect(tracks.map((t) => t.locator), ['song-1']);
      expect(byIconButton('Bỏ khỏi Yêu thích'), findsOneWidget);

      // Open song menu via ⋮ button.
      await tester.tap(byIconButton('Tùy chọn khác'));
      await tester.pumpAndSettle();
      expect(find.text('3:53 · Navidrome Home'), findsOneWidget);
      expect(byMenuAction('Thêm vào playlist…'), findsOneWidget);
      expect(byMenuAction('Phát tiếp theo'), findsOneWidget);
      expect(byMenuAction('Thêm vào cuối hàng đợi'), findsOneWidget);
      expect(find.text('Sao chép liên kết'), findsNothing);
      expect(find.text('Phát radio từ bài này'), findsNothing);
      expect(find.text('Thêm vào thư viện'), findsNothing);
      expect(find.text('Nâng cao'), findsNothing);
      expect(find.text('Bỏ khỏi thư viện'), findsOneWidget);
    },
  );

  testWidgets(
    'Subsonic song menu adds never-written song to library and removes with Undo',
    (tester) async {
      final song = _song(
        'sub-1',
        'song-lib',
        'Blinding Lights',
        'The Weeknd',
        durationMs: 200000,
      );
      final browse = _FakeLibraryBrowse(
        onSearch: (query, token) async => Ok(
          CloudLibrarySearchResult(
            songs: BrowsePage(items: [song]),
            albums: const BrowsePage(items: []),
            artists: const BrowsePage(items: []),
          ),
        ),
      );

      final env = await _pumpSubsonic(tester, adapters: {'sub-1': browse});
      await tester.enterText(find.byType(TextField), 'Blinding');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();

      // Song was never written to DB -> menu shows "Thêm vào thư viện".
      expect(await env.db.select(env.db.tracks).get(), isEmpty);
      await tester.tap(byIconButton('Tùy chọn khác'));
      await tester.pumpAndSettle();
      expect(find.text('Thêm vào thư viện'), findsOneWidget);
      expect(find.text('Bỏ khỏi thư viện'), findsNothing);

      // Tap Add -> persists row with in_library = 1 and shows toast.
      await tester.tap(find.text('Thêm vào thư viện'));
      await tester.pumpAndSettle();
      var rows = await env.db.select(env.db.tracks).get();
      expect(rows, hasLength(1));
      expect(rows.single.inLibrary, 1);
      expect(find.text('Đã thêm vào thư viện'), findsOneWidget);

      // Reopen menu -> "Bỏ khỏi thư viện" is a row of the menu.
      await tester.tap(byIconButton('Tùy chọn khác'));
      await tester.pumpAndSettle();
      expect(find.text('Thêm vào thư viện'), findsNothing);
      expect(find.text('Nâng cao'), findsNothing);
      expect(find.text('Bỏ khỏi thư viện'), findsOneWidget);

      // Tap Remove -> opens confirmation dialog, confirm removes, Undo restores.
      await tester.tap(find.text('Bỏ khỏi thư viện'));
      await tester.pumpAndSettle();
      expect(find.text('Bỏ khỏi thư viện?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Bỏ khỏi thư viện'));
      await tester.pumpAndSettle();

      rows = await env.db.select(env.db.tracks).get();
      expect(rows.single.inLibrary, 0);
      expect(
        find.text('Đã bỏ “Blinding Lights” khỏi thư viện'),
        findsOneWidget,
      );

      await tester.tap(find.text('Hoàn tác'));
      await tester.pumpAndSettle();
      rows = await env.db.select(env.db.tracks).get();
      expect(rows.single.inLibrary, 1);
    },
  );

  testWidgets(
    'Subsonic heart button and song menu route un-favorite through confirmation flow',
    (tester) async {
      final song = _song(
        'sub-1',
        'song-fav',
        'Shape of You',
        'Ed Sheeran',
        durationMs: 233000,
      );
      final browse = _FakeLibraryBrowse(
        onSearch: (query, token) async => Ok(
          CloudLibrarySearchResult(
            songs: BrowsePage(items: [song]),
            albums: const BrowsePage(items: []),
            artists: const BrowsePage(items: []),
          ),
        ),
      );

      final env = await _pumpSubsonic(tester, adapters: {'sub-1': browse});
      await tester.enterText(find.byType(TextField), 'Shape');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();

      // 1) Row heart ON on new song -> sets favorite + in_library = 1 + library toast.
      await tester.tap(byIconButton('Thêm vào Yêu thích'));
      await tester.pumpAndSettle();
      expect(byIconButton('Bỏ khỏi Yêu thích'), findsOneWidget);
      expect(find.text('Đã thêm vào Yêu thích và Thư viện'), findsOneWidget);
      var rows = await env.db.select(env.db.tracks).get();
      expect(rows.single.inLibrary, 1);

      // 2) Row heart OFF -> Cancel keeps heart filled and song in Favorites + Library.
      await tester.tap(byIconButton('Bỏ khỏi Yêu thích'));
      await tester.pumpAndSettle();
      expect(find.text('Bỏ khỏi Yêu thích?'), findsOneWidget);
      await tester.tap(find.byType(TextButton));
      await tester.pumpAndSettle();
      expect(byIconButton('Bỏ khỏi Yêu thích'), findsOneWidget);
      rows = await env.db.select(env.db.tracks).get();
      expect(rows.single.inLibrary, 1);

      // 3) Row heart OFF with check ON -> removes from Favorites and Library; Undo restores.
      await tester.tap(byIconButton('Bỏ khỏi Yêu thích'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SelectionRow));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Bỏ khỏi thư viện'));
      await tester.pumpAndSettle();
      expect(byIconButton('Thêm vào Yêu thích'), findsOneWidget);
      rows = await env.db.select(env.db.tracks).get();
      expect(rows.single.inLibrary, 0);
      expect(
        find.text('Đã bỏ “Shape of You” khỏi Yêu thích và thư viện'),
        findsOneWidget,
      );

      await tester.tap(find.text('Hoàn tác'));
      await tester.pumpAndSettle();
      expect(byIconButton('Bỏ khỏi Yêu thích'), findsOneWidget);
      rows = await env.db.select(env.db.tracks).get();
      expect(rows.single.inLibrary, 1);

      // 4) Song menu OFF with check OFF -> unfavorites only, keeps in Library.
      await tester.tap(byIconButton('Tùy chọn khác'));
      await tester.pumpAndSettle();
      await tester.tap(bySheetIconButton('Bỏ khỏi Yêu thích'));
      await tester.pumpAndSettle();
      expect(find.text('Bỏ khỏi Yêu thích?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Bỏ khỏi Yêu thích'));
      await tester.pumpAndSettle();
      expect(find.text('Đã bỏ khỏi Yêu thích'), findsOneWidget);
      rows = await env.db.select(env.db.tracks).get();
      expect(rows.single.inLibrary, 1);

      // 5) Song menu ON when already in Library -> toggles in place and shows
      // plain "Đã thêm vào Yêu thích" toast.
      await tester.tap(byIconButton('Tùy chọn khác'));
      await tester.pumpAndSettle();
      await tester.tap(bySheetIconButton('Thêm vào Yêu thích'));
      await tester.pumpAndSettle();
      expect(bySheetIconButton('Bỏ khỏi Yêu thích'), findsOneWidget);
      expect(find.text('Đã thêm vào Yêu thích'), findsOneWidget);
    },
  );

  testWidgets(
    'Subsonic library lookup error hides Thêm/Bỏ row for an in-library song and logs only the error type',
    (tester) async {
      final song = _song(
        'sub-1',
        'song-in-lib',
        'Blinding Lights',
        'The Weeknd',
        durationMs: 200000,
      );
      final browse = _FakeLibraryBrowse(
        onSearch: (query, token) async => Ok(
          CloudLibrarySearchResult(
            songs: BrowsePage(items: [song]),
            albums: const BrowsePage(items: []),
            artists: const BrowsePage(items: []),
          ),
        ),
      );
      final records = <LogRecord>[];
      final sub = Logger('cloud.menus').onRecord.listen(records.add);
      addTearDown(sub.cancel);

      final env = await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        libraryLocators: _StubLibraryLocators(
          (_, _) => Future.error(StateError('secret-db-detail')),
        ),
      );
      await env.container.read(browseTrackWriterProvider).addToLibrary(
        'sub-1',
        [song],
      );

      await tester.enterText(find.byType(TextField), 'Blinding');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();

      await tester.tap(byIconButton('Tùy chọn khác'));
      await tester.pumpAndSettle();

      expect(byMenuAction('Thêm vào playlist…'), findsOneWidget);
      expect(find.text('Thêm vào thư viện'), findsNothing);
      expect(find.text('Bỏ khỏi thư viện'), findsNothing);
      expect(find.text('Nâng cao'), findsNothing);
      expect(
        records.any(
          (r) =>
              r.message.contains('StateError') &&
              !r.message.contains('secret-db-detail') &&
              r.error == null,
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'Subsonic library lookup timeout hides Thêm/Bỏ row for an in-library song and logs only TimeoutException',
    (tester) async {
      final song = _song(
        'sub-1',
        'song-timeout',
        'Blinding Lights',
        'The Weeknd',
        durationMs: 200000,
      );
      final browse = _FakeLibraryBrowse(
        onSearch: (query, token) async => Ok(
          CloudLibrarySearchResult(
            songs: BrowsePage(items: [song]),
            albums: const BrowsePage(items: []),
            artists: const BrowsePage(items: []),
          ),
        ),
      );
      final records = <LogRecord>[];
      final sub = Logger('cloud.menus').onRecord.listen(records.add);
      addTearDown(sub.cancel);

      final env = await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        libraryLocators: _StubLibraryLocators(
          (_, _) => Completer<Set<String>>().future,
        ),
      );
      await env.container.read(browseTrackWriterProvider).addToLibrary(
        'sub-1',
        [song],
      );

      await tester.enterText(find.byType(TextField), 'Blinding');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();

      await tester.tap(byIconButton('Tùy chọn khác'));
      await tester.pump();
      await tester.pump(menuLoadLimit + const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(byMenuAction('Thêm vào playlist…'), findsOneWidget);
      expect(find.text('Thêm vào thư viện'), findsNothing);
      expect(find.text('Bỏ khỏi thư viện'), findsNothing);
      expect(find.text('Nâng cao'), findsNothing);
      expect(
        records.any(
          (r) => r.message.contains('TimeoutException') && r.error == null,
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'empty search shows account name and switching viewed account re-searches new account',
    (tester) async {
      final b1 = _FakeLibraryBrowse(
        onSearch: (query, _) async => const Ok(
          CloudLibrarySearchResult(
            songs: BrowsePage(items: []),
            albums: BrowsePage(items: []),
            artists: BrowsePage(items: []),
          ),
        ),
      );
      final b2 = _FakeLibraryBrowse(
        onSearch: (query, _) async => Ok(
          CloudLibrarySearchResult(
            songs: BrowsePage(
              items: [_song('sub-2', 's-2', 'Blinding Lights', 'The Weeknd')],
            ),
            albums: const BrowsePage(items: []),
            artists: const BrowsePage(items: []),
          ),
        ),
      );

      final env = await _pumpSubsonic(
        tester,
        accounts: [
          _account('sub-1', 'Navidrome Home'),
          _account('sub-2', 'Gonic Office'),
        ],
        adapters: {'sub-1': b1, 'sub-2': b2},
      );

      await tester.enterText(find.byType(TextField), 'Blinding');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();
      expect(find.text('Không có kết quả cho “Blinding”.'), findsOneWidget);
      expect(find.text('Đã tìm trên Navidrome Home.'), findsOneWidget);

      await env.container
          .read(cloudAccountPrefsProvider.notifier)
          .select('subsonic', 'sub-2');
      await tester.pump();
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();

      expect(find.text('Blinding Lights'), findsOneWidget);
    },
  );

  testWidgets(
    'editing the viewed account username with the same UID reissues the active search once',
    (tester) async {
      final queries = <String>[];
      var call = 0;
      final browse = _FakeLibraryBrowse(
        onSearch: (query, _) async {
          queries.add(query);
          call++;
          if (call == 1) {
            return const Ok(
              CloudLibrarySearchResult(
                songs: BrowsePage(items: []),
                albums: BrowsePage(items: []),
                artists: BrowsePage(items: []),
              ),
            );
          }
          return Ok(
            CloudLibrarySearchResult(
              songs: BrowsePage(
                items: [_song('sub-1', 's-1', 'Blinding Lights', 'The Weeknd')],
              ),
              albums: const BrowsePage(items: []),
              artists: const BrowsePage(items: []),
            ),
          );
        },
      );
      final initial = [_account('sub-1', 'Navidrome Home', account: 'alice')];
      final accounts = StreamController<List<CloudAccountView>>.broadcast();
      addTearDown(accounts.close);

      await _pumpSubsonic(
        tester,
        accounts: initial,
        accountsStream: () async* {
          yield initial;
          yield* accounts.stream;
        }(),
        adapters: {'sub-1': browse},
      );

      await tester.enterText(find.byType(TextField), 'Blinding');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();
      expect(queries, ['Blinding']);
      expect(find.text('Không có kết quả cho “Blinding”.'), findsOneWidget);

      accounts.add([_account('sub-1', 'Navidrome Home', account: 'bob')]);
      await tester.pump();
      await tester.pump();
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();

      expect(queries, ['Blinding', 'Blinding']);
      expect(find.text('Blinding Lights'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'Blinding',
      );
    },
  );

  testWidgets(
    '200% text scale and dark theme do not overflow on Subsonic tabs',
    (tester) async {
      final browse = _FakeLibraryBrowse(
        onNewest: (_) async => const Ok(
          BrowsePage(
            items: [
              CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-1',
                title: 'After Hours (Deluxe Edition)',
                artist: 'The Weeknd',
              ),
            ],
          ),
        ),
      );
      await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        width: 360,
        textScale: 2,
        brightness: Brightness.dark,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('switching accounts resets Subsonic tabs back to the first tab', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final b1 = _FakeLibraryBrowse(
      onNewest: (_) async => const Ok(
        BrowsePage(
          items: [
            CloudAlbumCard(
              accountUid: 'sub-1',
              id: 'al-1',
              title: 'After Hours',
              artist: 'The Weeknd',
            ),
          ],
        ),
      ),
      onPlaylists: (_) async => const Ok(BrowsePage(items: [])),
    );
    final b2 = _FakeLibraryBrowse(
      onNewest: (_) async => const Ok(
        BrowsePage(
          items: [
            CloudAlbumCard(
              accountUid: 'sub-2',
              id: 'al-2',
              title: 'Future Nostalgia',
              artist: 'Dua Lipa',
            ),
          ],
        ),
      ),
    );

    final env = await _pumpSubsonic(
      tester,
      accounts: [
        _account('sub-1', 'Navidrome Home'),
        _account('sub-2', 'Gonic Office'),
      ],
      adapters: {'sub-1': b1, 'sub-2': b2},
    );

    await tester.ensureVisible(find.text('Playlist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Playlist'));
    await tester.pumpAndSettle();
    expect(bySemanticsSelected('Playlist'), findsOneWidget);
    expect(bySemanticsSelected('Mới thêm'), findsNothing);

    await env.container
        .read(cloudAccountPrefsProvider.notifier)
        .select('subsonic', 'sub-2');
    await tester.pumpAndSettle();

    expect(bySemanticsSelected('Mới thêm'), findsOneWidget);
    expect(bySemanticsSelected('Playlist'), findsNothing);
    expect(find.text('Future Nostalgia'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('retargeting back to tab 0 mid-transition lands on tab 0', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final browse = _FakeLibraryBrowse(
      onNewest: (_) async => const Ok(
        BrowsePage(
          items: [
            CloudAlbumCard(
              accountUid: 'sub-1',
              id: 'al-newest',
              title: 'After Hours',
              artist: 'The Weeknd',
            ),
          ],
        ),
      ),
      onAlbums: (_) async => const Ok(
        BrowsePage(
          items: [
            CloudAlbumCard(
              accountUid: 'sub-1',
              id: 'al-all',
              title: 'Divide',
              artist: 'Ed Sheeran',
            ),
          ],
        ),
      ),
    );

    await _pumpSubsonic(tester, adapters: {'sub-1': browse});
    await tester.tap(find.text('Album'));
    // Mid-flight (< half page so page.round() is still 0).
    await tester.pump(const Duration(milliseconds: 30));
    await tester.tap(find.text('Mới thêm'));
    await tester.pumpAndSettle();

    expect(bySemanticsSelected('Mới thêm'), findsOneWidget);
    expect(find.text('After Hours'), findsOneWidget);
    expect(find.text('Divide'), findsNothing);
    handle.dispose();
  });

  testWidgets(
    'tab-0 initial unreachable replaces tab bar and recovers on retry',
    (tester) async {
      var fail = true;
      final browse = _FakeLibraryBrowse(
        onNewest: (_) async => fail
            ? const Err(SourceError(SourceErrorKind.unreachable))
            : const Ok(
                BrowsePage(
                  items: [
                    CloudAlbumCard(
                      accountUid: 'sub-1',
                      id: 'al-1',
                      title: 'After Hours',
                      artist: 'The Weeknd',
                    ),
                  ],
                ),
              ),
      );

      await _pumpSubsonic(tester, adapters: {'sub-1': browse});
      expect(find.text('Không kết nối được Navidrome Home.'), findsOneWidget);
      expect(find.byType(KSecondaryTabBar), findsNothing);

      fail = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();

      expect(find.byType(KSecondaryTabBar), findsOneWidget);
      expect(find.text('After Hours'), findsOneWidget);
    },
  );

  testWidgets(
    'browse and search rateLimited show server busy notice without retry button instead of unreachable',
    (tester) async {
      final browse = _FakeLibraryBrowse(
        onNewest: (_) async =>
            const Err(SourceError(SourceErrorKind.rateLimited)),
        onSearch: (_, _) async =>
            const Err(SourceError(SourceErrorKind.rateLimited)),
      );

      await _pumpSubsonic(tester, adapters: {'sub-1': browse});
      expect(find.text('Navidrome Home đang bận'), findsOneWidget);
      expect(find.text('Không kết nối được Navidrome Home.'), findsNothing);
      expect(find.text('Thử lại'), findsNothing);

      await tester.enterText(find.byType(TextField), 'Shape');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();
      expect(find.text('Navidrome Home đang bận'), findsOneWidget);
      expect(find.text('Không kết nối được Navidrome Home.'), findsNothing);
      expect(find.text('Thử lại'), findsNothing);
    },
  );

  testWidgets('unreachable view keeps retry button', (tester) async {
    await _pumpSubsonic(
      tester,
      adapters: {
        'sub-1': _FakeLibraryBrowse(
          onNewest: (_) async =>
              const Err(SourceError(SourceErrorKind.unreachable)),
        ),
      },
    );
    expect(find.text('Không kết nối được Navidrome Home.'), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
  });

  testWidgets('needs-login view keeps sign-in button', (tester) async {
    await _pumpSubsonic(
      tester,
      adapters: {
        'sub-1': _FakeLibraryBrowse(
          onNewest: (_) async =>
              const Err(SourceError(SourceErrorKind.authFailed)),
        ),
      },
    );
    expect(find.text('Navidrome Home cần đăng nhập lại.'), findsOneWidget);
    expect(find.text('Đăng nhập'), findsOneWidget);
  });

  testWidgets('non-initial tab rateLimited shows server busy notice in grid', (
    tester,
  ) async {
    final browse = _FakeLibraryBrowse(
      onNewest: (_) async => const Ok(
        BrowsePage(
          items: [
            CloudAlbumCard(
              accountUid: 'sub-1',
              id: 'al-1',
              title: 'After Hours',
              artist: 'The Weeknd',
            ),
          ],
        ),
      ),
      onAlbums: (_) async =>
          const Err(SourceError(SourceErrorKind.rateLimited)),
    );

    await _pumpSubsonic(tester, adapters: {'sub-1': browse});
    await tester.tap(find.text('Album'));
    await tester.pumpAndSettle();

    expect(find.text('Navidrome Home đang bận'), findsOneWidget);
    expect(find.text('Thử lại'), findsNothing);
  });

  testWidgets(
    'busy refresh keeps existing album cards under buttonless busy notice and recovers',
    (tester) async {
      var busy = false;
      final browse = _FakeLibraryBrowse(
        onNewest: (_) async {
          if (busy) {
            return const Err(
              SourceError(
                SourceErrorKind.rateLimited,
                statusCode: 503,
                retryAfter: Duration(seconds: 20),
              ),
            );
          }
          return const Ok(
            BrowsePage(
              items: [
                CloudAlbumCard(
                  accountUid: 'sub-1',
                  id: 'al-1',
                  title: 'After Hours',
                  artist: 'The Weeknd',
                ),
              ],
            ),
          );
        },
      );

      final env = await _pumpSubsonic(tester, adapters: {'sub-1': browse});
      expect(find.text('After Hours'), findsOneWidget);

      busy = true;
      await env.container
          .read(cloudNewestAlbumsProvider('subsonic').notifier)
          .refresh();
      await tester.pumpAndSettle();

      expect(find.text('After Hours'), findsOneWidget);
      expect(find.text('Navidrome Home đang bận'), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Navidrome Home đang bận')).dy,
        lessThan(tester.getTopLeft(find.text('After Hours')).dy),
      );

      busy = false;
      await env.container
          .read(cloudNewestAlbumsProvider('subsonic').notifier)
          .refresh();
      await tester.pumpAndSettle();
      expect(find.text('After Hours'), findsOneWidget);
      expect(find.text('Navidrome Home đang bận'), findsNothing);
    },
  );

  testWidgets(
    'empty busy page recovers via pull-to-refresh and auto-reloads once after Retry-After capped at 5 min',
    (tester) async {
      // 1. Pull-to-refresh recovers while busy with no content yet.
      var busy = true;
      var calls = 0;
      final browse = _FakeLibraryBrowse(
        onNewest: (_) async {
          calls++;
          if (busy) {
            return const Err(
              SourceError(
                SourceErrorKind.rateLimited,
                statusCode: 503,
                retryAfter: Duration(minutes: 10),
              ),
            );
          }
          return const Ok(
            BrowsePage(
              items: [
                CloudAlbumCard(
                  accountUid: 'sub-1',
                  id: 'al-1',
                  title: 'Recovered Album',
                  artist: 'The Weeknd',
                ),
              ],
            ),
          );
        },
      );

      await _pumpSubsonic(tester, adapters: {'sub-1': browse});
      expect(find.text('Navidrome Home đang bận'), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);
      expect(calls, 1);

      // 10 min Retry-After is capped at 5 min; at 4m59s nothing fired yet.
      await tester.pump(const Duration(minutes: 4, seconds: 59));
      expect(calls, 1);

      // At 5 min, auto-reload fires once (still busy -> does not loop).
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('Navidrome Home đang bận'), findsOneWidget);

      await tester.pump(const Duration(minutes: 6));
      await tester.pumpAndSettle();
      expect(calls, 2);

      // Server recovers; pull-to-refresh on the busy view loads content.
      busy = false;
      await tester.fling(
        find.byType(CloudServerBusyNotice),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text('Recovered Album'), findsOneWidget);
      expect(find.text('Navidrome Home đang bận'), findsNothing);
    },
  );

  testWidgets(
    'empty busy auto-reload succeeds once server is back and cancels when page is disposed',
    (tester) async {
      var busy = true;
      var calls = 0;
      final browse = _FakeLibraryBrowse(
        onNewest: (_) async {
          calls++;
          if (busy) {
            return const Err(
              SourceError(
                SourceErrorKind.rateLimited,
                statusCode: 503,
                retryAfter: Duration(seconds: 3),
              ),
            );
          }
          return const Ok(
            BrowsePage(
              items: [
                CloudAlbumCard(
                  accountUid: 'sub-1',
                  id: 'al-2',
                  title: 'Auto Reloaded',
                  artist: 'Daft Punk',
                ),
              ],
            ),
          );
        },
      );

      await _pumpSubsonic(tester, adapters: {'sub-1': browse});
      expect(calls, 1);
      busy = false;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('Auto Reloaded'), findsOneWidget);
      expect(find.text('Navidrome Home đang bận'), findsNothing);

      // Dispose before timer fires -> timer is cancelled and no reload runs.
      var disposedCalls = 0;
      final disposeBrowse = _FakeLibraryBrowse(
        onNewest: (_) async {
          disposedCalls++;
          return const Err(
            SourceError(
              SourceErrorKind.rateLimited,
              statusCode: 503,
              retryAfter: Duration(seconds: 4),
            ),
          );
        },
      );
      await _pumpSubsonic(tester, adapters: {'sub-1': disposeBrowse});
      expect(disposedCalls, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 10));
      expect(disposedCalls, 1);
    },
  );

  testWidgets(
    'Subsonic album card menu saves, switches to Bỏ khỏi thư viện, shows stay note only when some songs stay, and Undo restores',
    (tester) async {
      final song1 = _song(
        'sub-1',
        's-1',
        'Blinding Lights',
        'The Weeknd',
        album: 'After Hours',
      );
      final song2 = _song(
        'sub-1',
        's-2',
        'Save Your Tears',
        'The Weeknd',
        album: 'After Hours',
      );
      const albumCard = CloudAlbumCard(
        accountUid: 'sub-1',
        id: 'al-1',
        title: 'After Hours',
        artist: 'The Weeknd',
        year: 2020,
        songCount: 2,
      );
      final browse = _FakeLibraryBrowse(
        onNewest: (_) async => const Ok(BrowsePage(items: [albumCard])),
        onAlbum: (id, _) async =>
            Ok(CloudAlbumDetail(album: albumCard, songs: [song1, song2])),
      );

      final env = await _pumpSubsonic(tester, adapters: {'sub-1': browse});

      // Open album card menu -> unsaved shows "Thêm vào thư viện" before "Lưu thành playlist".
      await tester.longPress(find.text('After Hours'));
      await tester.pumpAndSettle();
      expect(find.text('Thêm vào thư viện'), findsOneWidget);
      expect(find.text('Bỏ khỏi thư viện'), findsNothing);
      expect(find.text('Lưu thành playlist'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Thêm vào thư viện')).dy,
        lessThan(tester.getTopLeft(find.text('Lưu thành playlist')).dy),
      );

      // Tap "Thêm vào thư viện" -> saves album and both songs into Library.
      await tester.tap(find.text('Thêm vào thư viện'));
      await tester.pumpAndSettle();
      expect(find.text('Đã thêm 2 bài vào thư viện'), findsOneWidget);
      expect(
        await env.container.read(savedItemsProvider).savedRemoteIds(
          'sub-1',
          SavedItemKind.album,
          ['al-1'],
        ),
        {'al-1'},
      );
      var tracks = await env.db.select(env.db.tracks).get();
      expect(tracks.where((t) => t.inLibrary == 1), hasLength(2));
      await expectLibraryMembershipInvariant(env.db);
      await expectSavedItemInvariant(env.db);

      // Reopen menu -> shows "Bỏ khỏi thư viện".
      await tester.longPress(find.text('After Hours'));
      await tester.pumpAndSettle();
      expect(find.text('Bỏ khỏi thư viện'), findsOneWidget);
      expect(find.text('Thêm vào thư viện'), findsNothing);

      // All 2 songs leave -> dialog has NO stay note.
      await tester.tap(find.text('Bỏ khỏi thư viện'));
      await tester.pumpAndSettle();
      expect(find.text('Bỏ 2 bài khỏi thư viện?'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Bài đã ♥, trong playlist hoặc thêm riêng vẫn ở lại.',
        ),
        findsNothing,
      );
      await tester.tap(find.text('Huỷ'));
      await tester.pumpAndSettle();

      // Favorite song1 so 1 stays and 1 leaves -> dialog SHOWS stay note.
      final song1Row = tracks.firstWhere((t) => t.locator == 's-1');
      await env.container.read(favoritesControllerProvider).setFavorite([
        TrackId(song1Row.id),
      ], true);

      await tester.longPress(find.text('After Hours'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bỏ khỏi thư viện'));
      await tester.pumpAndSettle();
      expect(find.text('Bỏ 1 bài khỏi thư viện?'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Bài đã ♥, trong playlist hoặc thêm riêng vẫn ở lại.',
        ),
        findsOneWidget,
      );

      // Confirm un-save -> song1 stays in Library, song2 leaves, Undo restores both.
      await tester.tap(find.widgetWithText(FilledButton, 'Bỏ 1 bài'));
      await tester.pumpAndSettle();
      expect(find.text('Đã bỏ “After Hours” khỏi thư viện'), findsOneWidget);
      tracks = await env.db.select(env.db.tracks).get();
      final byLoc = {for (final t in tracks) t.locator: t.inLibrary};
      expect(byLoc, {'s-1': 1, 's-2': 0});
      await expectLibraryMembershipInvariant(env.db);
      await expectSavedItemInvariant(env.db);

      // Tap Hoàn tác -> restores saved album and song2 in Library.
      await tester.tap(find.text('Hoàn tác'));
      await tester.pumpAndSettle();
      tracks = await env.db.select(env.db.tracks).get();
      expect(
        {for (final t in tracks) t.locator: t.inLibrary},
        {'s-1': 1, 's-2': 1},
      );
      expect(
        await env.container.read(savedItemsProvider).savedRemoteIds(
          'sub-1',
          SavedItemKind.album,
          ['al-1'],
        ),
        {'al-1'},
      );
      await expectLibraryMembershipInvariant(env.db);
      await expectSavedItemInvariant(env.db);
    },
  );

  testWidgets(
    'Subsonic playlist card menu un-saves without dialog when all songs stay held and supports Undo',
    (tester) async {
      final song = _song('sub-1', 'p-1', 'Levitating', 'Dua Lipa');
      const playlistCard = CloudPlaylistCard(
        accountUid: 'sub-1',
        id: 'pl-1',
        name: 'Workout Mix',
        songCount: 1,
      );
      final browse = _FakeLibraryBrowse(
        onPlaylists: (_) async => const Ok(BrowsePage(items: [playlistCard])),
        onPlaylist: (id, _) async =>
            Ok(CloudPlaylistDetail(playlist: playlistCard, songs: [song])),
      );

      final env = await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        width: 600,
      );
      await tester.ensureVisible(find.text('Playlist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Playlist'));
      await tester.pumpAndSettle();

      // Save playlist from card menu.
      await tester.longPress(find.text('Workout Mix'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thêm vào thư viện'));
      await tester.pumpAndSettle();
      expect(find.text('Đã thêm 1 bài vào thư viện'), findsOneWidget);

      // Favorite its only song so un-save leaves 0 songs.
      final row = (await env.db.select(env.db.tracks).get()).single;
      await env.container.read(favoritesControllerProvider).setFavorite([
        TrackId(row.id),
      ], true);

      // Reopen menu -> tap "Bỏ khỏi thư viện" -> NO dialog, immediate SnackBar + Hoàn tác.
      await tester.longPress(find.text('Workout Mix'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bỏ khỏi thư viện'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Đã bỏ “Workout Mix” khỏi thư viện'), findsOneWidget);
      expect(
        await env.container.read(savedItemsProvider).savedRemoteIds(
          'sub-1',
          SavedItemKind.playlistRemote,
          ['pl-1'],
        ),
        isEmpty,
      );

      await tester.tap(find.text('Hoàn tác'));
      await tester.pumpAndSettle();
      expect(
        await env.container.read(savedItemsProvider).savedRemoteIds(
          'sub-1',
          SavedItemKind.playlistRemote,
          ['pl-1'],
        ),
        {'pl-1'},
      );
    },
  );

  testWidgets(
    'Subsonic card menu hides library row on saved-state error or timeout and logs type only',
    (tester) async {
      const albumCard = CloudAlbumCard(
        accountUid: 'sub-1',
        id: 'al-err',
        title: 'After Hours',
        artist: 'The Weeknd',
      );
      final browse = _FakeLibraryBrowse(
        onNewest: (_) async => const Ok(BrowsePage(items: [albumCard])),
      );
      final records = <LogRecord>[];
      final sub = Logger('cloud.menus').onRecord.listen(records.add);
      addTearDown(sub.cancel);

      await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        savedItems: _StubSavedItems(
          (_, _, _) => Future.error(StateError('secret-saved-err')),
        ),
      );

      await tester.longPress(find.text('After Hours'));
      await tester.pumpAndSettle();
      expect(find.text('Lưu thành playlist'), findsOneWidget);
      expect(find.text('Thêm vào thư viện'), findsNothing);
      expect(find.text('Bỏ khỏi thư viện'), findsNothing);
      expect(
        records.any(
          (r) =>
              r.message.contains('StateError') &&
              !r.message.contains('secret-saved-err') &&
              r.error == null,
        ),
        isTrue,
      );
    },
  );

  testWidgets('Subsonic card save double tap runs only one fetch and write', (
    tester,
  ) async {
    final gate = Completer<Result<CloudAlbumDetail, SourceError>>();
    var fetchCount = 0;
    const albumCard = CloudAlbumCard(
      accountUid: 'sub-1',
      id: 'al-dbl',
      title: 'After Hours',
      artist: 'The Weeknd',
    );
    final song = _song('sub-1', 's-dbl', 'Blinding Lights', 'The Weeknd');
    final browse = _FakeLibraryBrowse(
      onNewest: (_) async => const Ok(BrowsePage(items: [albumCard])),
      onAlbum: (id, _) {
        fetchCount++;
        return gate.future;
      },
    );

    final env = await _pumpSubsonic(tester, adapters: {'sub-1': browse});

    await tester.longPress(find.text('After Hours'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thêm vào thư viện'));
    await tester.pumpAndSettle();
    expect(fetchCount, 1);

    // Reopen menu while first fetch is still in flight and tap again.
    await tester.longPress(find.text('After Hours'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thêm vào thư viện'));
    await tester.pumpAndSettle();
    expect(fetchCount, 1);

    gate.complete(Ok(CloudAlbumDetail(album: albumCard, songs: [song])));
    await tester.pumpAndSettle();
    expect(
      await env.container.read(savedItemsProvider).savedRemoteIds(
        'sub-1',
        SavedItemKind.album,
        ['al-dbl'],
      ),
      {'al-dbl'},
    );
  });

  testWidgets(
    'Subsonic detail Thêm vào menu shows Thư viện before Playlist của bạn, toggles saved subtitle, and omits on artist page',
    (tester) async {
      const albumCard = CloudAlbumCard(
        accountUid: 'sub-1',
        id: 'al-page',
        title: 'After Hours',
        artist: 'The Weeknd',
        year: 2020,
      );
      final song = _song('sub-1', 's-p1', 'Blinding Lights', 'The Weeknd');
      final browse = _FakeLibraryBrowse(
        onAlbum: (id, _) async =>
            Ok(CloudAlbumDetail(album: albumCard, songs: [song])),
        onArtist: (id, _) async => Ok(
          CloudArtistDetail(
            artist: const CloudArtistCard(
              accountUid: 'sub-1',
              id: 'ar-1',
              name: 'The Weeknd',
            ),
            albums: const [albumCard],
            topSongs: [song],
          ),
        ),
      );

      final env = await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-page'),
        useRealDetailRoutes: true,
      );

      // Open the ⋮: Library before the playlist row, not saved yet.
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      expect(find.text('Thêm vào thư viện'), findsOneWidget);
      expect(byMenuAction('Thêm vào playlist…'), findsOneWidget);
      expect(find.text('Bỏ khỏi thư viện'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Thêm vào thư viện')).dy,
        lessThan(tester.getTopLeft(byMenuAction('Thêm vào playlist…')).dy),
      );

      // Save from Thêm vào… -> reopen shows saved subtitle.
      await tester.tap(find.text('Thêm vào thư viện'));
      await tester.pumpAndSettle();
      expect(find.text('Đã thêm 1 bài vào thư viện'), findsOneWidget);

      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      expect(find.text('Bỏ khỏi thư viện'), findsOneWidget);

      // Un-save from the ⋮.
      await tester.tap(find.text('Bỏ khỏi thư viện'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Bỏ 1 bài'));
      await tester.pumpAndSettle();
      expect(
        await env.container.read(savedItemsProvider).savedRemoteIds(
          'sub-1',
          SavedItemKind.album,
          ['al-page'],
        ),
        isEmpty,
      );

      // Artist detail page Thêm vào… has NO "Thư viện" row.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
      await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        initialLocation: cloudArtistPath('subsonic', 'sub-1', 'ar-1'),
        useRealDetailRoutes: true,
      );
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      expect(byMenuAction('Thêm vào playlist…'), findsOneWidget);
      expect(find.text('Thêm vào thư viện'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'Subsonic saved album page refreshes on open, adds new songs, skips unsaved, and limits to at most two refreshes per visit',
    (tester) async {
      final song1 = _song('sub-1', 'r-1', 'Blinding Lights', 'The Weeknd');
      final song2 = _song('sub-1', 'r-2', 'Save Your Tears', 'The Weeknd');
      final song3 = _song('sub-1', 'r-3', 'In Your Eyes', 'The Weeknd');
      final song4 = _song('sub-1', 'r-4', 'Heartless', 'The Weeknd');
      const albumCard = CloudAlbumCard(
        accountUid: 'sub-1',
        id: 'al-ref',
        title: 'After Hours',
        artist: 'The Weeknd',
        year: 2020,
      );

      // 1) Unsaved album opened: writes ZERO tracks.
      final unsavedEnv = await _pumpSubsonic(
        tester,
        adapters: {
          'sub-1': _FakeLibraryBrowse(
            onAlbum: (_, _) async =>
                Ok(CloudAlbumDetail(album: albumCard, songs: [song1, song2])),
          ),
        },
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-ref'),
        useRealDetailRoutes: true,
      );
      expect(await unsavedEnv.db.select(unsavedEnv.db.tracks).get(), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));

      // 2) Saved album opened: initial load refreshes (1st), first pull-to-refresh
      //    refreshes (2nd), second pull-to-refresh does NOT refresh (capped at 2).
      var load = 0;
      final savedEnv = await _pumpSubsonic(
        tester,
        adapters: {
          'sub-1': _FakeLibraryBrowse(
            onAlbum: (_, _) async {
              load++;
              return Ok(
                CloudAlbumDetail(
                  album: albumCard,
                  songs: [
                    song1,
                    song2,
                    if (load >= 2) song3,
                    if (load >= 3) song4,
                  ],
                ),
              );
            },
          ),
        },
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-ref'),
        useRealDetailRoutes: true,
        beforePump: (db, container) async {
          final ids = await container
              .read(browseTrackWriterProvider)
              .ensureTrack('sub-1', [song1]);
          final source = await (db.select(
            db.sources,
          )..where((s) => s.uid.equals('sub-1'))).getSingle();
          await db.transaction(
            () => saveItemWrite(
              db,
              sourceId: source.id,
              sourceUid: 'sub-1',
              kind: SavedItemKind.album,
              remoteId: 'al-ref',
              snapshot: const SavedItemSnapshot(
                title: 'After Hours',
                artistLine: 'The Weeknd',
                year: 2020,
                trackCount: 1,
                capped: false,
              ),
              ids: ids,
              complete: true,
              capped: false,
              now: 1000,
              createIfMissing: true,
            ),
          );
        },
      );

      // After initial load (1st refresh): r-2 is now in Library.
      var rows = await savedEnv.db.select(savedEnv.db.tracks).get();
      expect(
        rows.where((t) => t.inLibrary == 1).map((t) => t.locator),
        unorderedEquals(['r-1', 'r-2']),
      );

      // 1st pull-to-refresh (2nd refresh): r-3 added.
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();
      expect(load, 2);
      rows = await savedEnv.db.select(savedEnv.db.tracks).get();
      expect(
        rows.where((t) => t.inLibrary == 1).map((t) => t.locator),
        unorderedEquals(['r-1', 'r-2', 'r-3']),
      );

      // 2nd pull-to-refresh (3rd load): refresh cap (2/visit) stops r-4 from being added.
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();
      expect(load, 3);
      rows = await savedEnv.db.select(savedEnv.db.tracks).get();
      expect(
        rows.where((t) => t.inLibrary == 1).map((t) => t.locator),
        unorderedEquals(['r-1', 'r-2', 'r-3']),
      );
      await expectLibraryMembershipInvariant(savedEnv.db);
      await expectSavedItemInvariant(savedEnv.db);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'Subsonic Lưu thành playlist Hoàn tác releases newly added songs and reports failure when already deleted',
    (tester) async {
      final existingSong = _song(
        'sub-1',
        'pl-existing',
        'Blinding Lights',
        'The Weeknd',
      );
      final newSong = _song('sub-1', 'pl-new', 'Save Your Tears', 'The Weeknd');
      const playlistCard = CloudPlaylistCard(
        accountUid: 'sub-1',
        id: 'pl-undo',
        name: 'Road Trip',
        songCount: 2,
      );
      final browse = _FakeLibraryBrowse(
        onPlaylist: (_, _) async => Ok(
          CloudPlaylistDetail(
            playlist: playlistCard,
            songs: [existingSong, newSong],
          ),
        ),
      );

      final env = await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        initialLocation: cloudPlaylistPath('subsonic', 'sub-1', 'pl-undo'),
        useRealDetailRoutes: true,
        beforePump: (db, container) async {
          // existingSong is already in the Library before saving as playlist.
          await container.read(browseTrackWriterProvider).addToLibrary(
            'sub-1',
            [existingSong],
          );
        },
      );

      // Save as new playlist -> both songs in Library; Undo removes only newSong.
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thành playlist mới'));
      await tester.pumpAndSettle();

      var rows = await env.db.select(env.db.tracks).get();
      expect(
        {for (final t in rows) t.locator: t.inLibrary},
        {'pl-existing': 1, 'pl-new': 1},
      );

      await tester.tap(find.text('Hoàn tác'));
      await tester.pumpAndSettle();
      expect(find.text('Đã xoá playlist vừa lưu'), findsOneWidget);
      rows = await env.db.select(env.db.tracks).get();
      expect(
        {for (final t in rows) t.locator: t.inLibrary},
        {'pl-existing': 1, 'pl-new': 0},
      );

      // Save again, delete playlist manually before tapping Undo -> reports failure and keeps songs.
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thành playlist mới'));
      await tester.pumpAndSettle();
      final playlists = await env.db.select(env.db.playlists).get();
      final created = playlists.firstWhere((p) => p.name == 'Road Trip');
      await env.container
          .read(playlistStoreProvider)
          .deletePlaylist(created.uid);

      await tester.tap(find.text('Hoàn tác'));
      await tester.pumpAndSettle();
      expect(find.text('Không xoá được playlist'), findsOneWidget);
      rows = await env.db.select(env.db.tracks).get();
      expect(
        {for (final t in rows) t.locator: t.inLibrary},
        {'pl-existing': 1, 'pl-new': 1},
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'Subsonic card menu hides library row on saved-state timeout and logs TimeoutException only',
    (tester) async {
      const albumCard = CloudAlbumCard(
        accountUid: 'sub-1',
        id: 'al-to',
        title: 'After Hours',
        artist: 'The Weeknd',
      );
      final browse = _FakeLibraryBrowse(
        onNewest: (_) async => const Ok(BrowsePage(items: [albumCard])),
      );
      final records = <LogRecord>[];
      final sub = Logger('cloud.menus').onRecord.listen(records.add);
      addTearDown(sub.cancel);

      await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        savedItems: _StubSavedItems(
          (_, _, _) => Completer<Set<String>>().future,
        ),
      );

      await tester.longPress(find.text('After Hours'));
      await tester.pump();
      await tester.pump(menuLoadLimit + const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.text('Lưu thành playlist'), findsOneWidget);
      expect(find.text('Thêm vào thư viện'), findsNothing);
      expect(find.text('Bỏ khỏi thư viện'), findsNothing);
      expect(
        records.any(
          (r) => r.message.contains('TimeoutException') && r.error == null,
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'Subsonic detail Thêm vào menu hides Thư viện when saved-state lookup fails',
    (tester) async {
      const albumCard = CloudAlbumCard(
        accountUid: 'sub-1',
        id: 'al-add-err',
        title: 'After Hours',
        artist: 'The Weeknd',
      );
      final song = _song('sub-1', 's-ae', 'Blinding Lights', 'The Weeknd');
      final browse = _FakeLibraryBrowse(
        onAlbum: (_, _) async =>
            Ok(CloudAlbumDetail(album: albumCard, songs: [song])),
      );

      await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        savedItems: _StubSavedItems(
          (_, _, _) => Future.error(StateError('secret-add-err')),
        ),
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-add-err'),
        useRealDetailRoutes: true,
      );

      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      expect(byMenuAction('Thêm vào playlist…'), findsOneWidget);
      expect(find.text('Thêm vào thư viện'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'Subsonic saved playlist page refreshes on open, limits to at most two refreshes per visit, and logs refresh failure by type only',
    (tester) async {
      final song1 = _song('sub-1', 'pr-1', 'Levitating', 'Dua Lipa');
      final song2 = _song('sub-1', 'pr-2', 'Flowers', 'Miley Cyrus');
      final song3 = _song('sub-1', 'pr-3', 'Espresso', 'Sabrina Carpenter');
      final song4 = _song(
        'sub-1',
        'pr-4',
        'Birds of a Feather',
        'Billie Eilish',
      );
      const playlistCard = CloudPlaylistCard(
        accountUid: 'sub-1',
        id: 'pl-ref',
        name: 'Workout Mix',
      );
      var load = 0;
      final browse = _FakeLibraryBrowse(
        onPlaylist: (_, _) async {
          load++;
          return Ok(
            CloudPlaylistDetail(
              playlist: playlistCard,
              songs: [song1, song2, if (load >= 2) song3, if (load >= 3) song4],
            ),
          );
        },
      );

      // 1) Saved playlist refreshes on open (1st) and 1st pull-to-refresh (2nd),
      //    then 2nd pull-to-refresh (3rd load) is capped and does NOT add pr-4.
      final env = await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        initialLocation: cloudPlaylistPath('subsonic', 'sub-1', 'pl-ref'),
        useRealDetailRoutes: true,
        beforePump: (db, container) async {
          await container
              .read(browseTrackWriterProvider)
              .saveItem(
                'sub-1',
                kind: SavedItemKind.playlistRemote,
                remoteId: 'pl-ref',
                snapshot: const SavedItemSnapshot(
                  title: 'Workout Mix',
                  artistLine: '',
                  trackCount: 1,
                  capped: false,
                ),
                songs: [song1],
                complete: true,
                capped: false,
              );
        },
      );
      var rows = await env.db.select(env.db.tracks).get();
      expect(
        rows.where((t) => t.inLibrary == 1).map((t) => t.locator),
        unorderedEquals(['pr-1', 'pr-2']),
      );

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();
      expect(load, 2);
      rows = await env.db.select(env.db.tracks).get();
      expect(
        rows.where((t) => t.inLibrary == 1).map((t) => t.locator),
        unorderedEquals(['pr-1', 'pr-2', 'pr-3']),
      );

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();
      expect(load, 3);
      rows = await env.db.select(env.db.tracks).get();
      expect(
        rows.where((t) => t.inLibrary == 1).map((t) => t.locator),
        unorderedEquals(['pr-1', 'pr-2', 'pr-3']),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));

      // 2) Refresh failure is swallowed and logged by type only.
      final records = <LogRecord>[];
      final sub = Logger('cloud.playlist_page').onRecord.listen(records.add);
      addTearDown(sub.cancel);
      await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        savedItems: _StubSavedItems(
          (_, _, _) => Future.error(StateError('https://secret.example/token')),
        ),
        initialLocation: cloudPlaylistPath('subsonic', 'sub-1', 'pl-ref'),
        useRealDetailRoutes: true,
      );
      expect(find.text('Workout Mix'), findsWidgets);
      expect(
        records.any(
          (r) =>
              r.message.contains('StateError') &&
              !r.message.contains('secret.example') &&
              r.error == null,
        ),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'Subsonic playlist card save caps at 1000 songs with capped toast and un-save dialog fits at 200% text scale',
    (tester) async {
      final songs = [
        for (var i = 0; i < 1005; i++)
          _song('sub-1', 'cap-$i', 'Track $i', 'The Weeknd', album: 'Mega Mix'),
      ];
      const playlistCard = CloudPlaylistCard(
        accountUid: 'sub-1',
        id: 'pl-cap',
        name: 'Mega Mix',
        songCount: 1005,
      );
      final browse = _FakeLibraryBrowse(
        onPlaylists: (_) async => const Ok(BrowsePage(items: [playlistCard])),
        onPlaylist: (_, _) async =>
            Ok(CloudPlaylistDetail(playlist: playlistCard, songs: songs)),
      );

      final env = await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        width: 600,
        textScale: 2,
      );
      await tester.ensureVisible(find.text('Playlist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Playlist'));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Mega Mix'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thêm vào thư viện'));
      await tester.pumpAndSettle();

      final savedTracks = await env.db.select(env.db.tracks).get();
      expect(savedTracks.where((t) => t.inLibrary == 1), hasLength(1000));
      expect(
        find.text(
          'Đã thêm 1.000 bài đầu của “Mega Mix” vào thư viện (tối đa 1.000 bài mỗi lần).',
        ),
        findsOneWidget,
      );
      final savedRow = (await env.db.select(env.db.savedItems).get()).single;
      final snapshot = SavedItemSnapshot.fromJson(
        jsonDecode(savedRow.snapshotJson) as Map<String, Object?>,
      );
      expect(snapshot.capped, isTrue);
      expect(snapshot.trackCount, 1000);

      // Reopen and tap Bỏ khỏi thư viện at 200% text scale -> no overflow, both buttons reachable.
      await tester.longPress(find.text('Mega Mix'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bỏ khỏi thư viện'));
      await tester.pumpAndSettle();
      expect(find.text('Huỷ'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Bỏ 1.000 bài'), findsOneWidget);
      await tester.tap(find.text('Huỷ'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Subsonic short playlist response does not detach saved songs, while repeated entries matching declared count do',
    (tester) async {
      final songA = _song('sub-1', 'short-a', 'Song A', 'The Weeknd');
      final songB = _song('sub-1', 'short-b', 'Song B', 'The Weeknd');
      final songC = _song('sub-1', 'short-c', 'Song C', 'The Weeknd');
      const playlistCard = CloudPlaylistCard(
        accountUid: 'sub-1',
        id: 'pl-short',
        name: 'Short Mix',
        songCount: 3,
      );
      var load = 0;
      final browse = _FakeLibraryBrowse(
        onPlaylist: (_, _) async {
          load++;
          return Ok(
            CloudPlaylistDetail(
              playlist: playlistCard,
              // Load 1: short response (1 entry vs declared songCount 3).
              // Load 2: complete uncapped list with repeated entry (3 entries == 3).
              songs: load == 1 ? [songB] : [songB, songB, songC],
            ),
          );
        },
      );

      final env = await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        initialLocation: cloudPlaylistPath('subsonic', 'sub-1', 'pl-short'),
        useRealDetailRoutes: true,
        beforePump: (db, container) async {
          await container
              .read(browseTrackWriterProvider)
              .saveItem(
                'sub-1',
                kind: SavedItemKind.playlistRemote,
                remoteId: 'pl-short',
                snapshot: const SavedItemSnapshot(
                  title: 'Short Mix',
                  artistLine: '',
                  trackCount: 1,
                  capped: false,
                ),
                songs: [songA],
                complete: true,
                capped: false,
              );
        },
      );

      const ref = (
        sourceUid: 'sub-1',
        kind: SavedItemKind.playlistRemote,
        remoteId: 'pl-short',
      );
      // Short response adds songB without detaching songA: impact is 2/2.
      var rows = await env.db.select(env.db.tracks).get();
      expect(
        rows.where((t) => t.inLibrary == 1).map((t) => t.locator),
        unorderedEquals(['short-a', 'short-b']),
      );
      expect(await env.container.read(savedItemsProvider).unsaveImpact(ref), (
        leaving: 2,
        total: 2,
      ));

      // Pull-to-refresh with 3 raw entries (repeated songB + songC) matching
      // declared songCount 3: complete refresh detaches songA while keeping it
      // in Library.
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();
      expect(load, 2);
      rows = await env.db.select(env.db.tracks).get();
      expect(
        rows.where((t) => t.inLibrary == 1).map((t) => t.locator),
        unorderedEquals(['short-a', 'short-b', 'short-c']),
      );
      final liveHeld = await env.db
          .customSelect(
            'SELECT t.locator FROM saved_item_tracks sit '
            'JOIN saved_items si ON si.id = sit.saved_item_id '
            'JOIN tracks t ON t.id = sit.track_id '
            'WHERE si.remote_id = ? AND sit.deleted_at IS NULL',
            variables: [Variable.withString('pl-short')],
          )
          .get();
      expect(
        liveHeld.map((r) => r.read<String>('locator')),
        unorderedEquals(['short-b', 'short-c']),
      );
      await expectLibraryMembershipInvariant(env.db);
      await expectSavedItemInvariant(env.db);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'Subsonic overlapping Lưu thành playlist card and detail actions run only once and create one playlist',
    (tester) async {
      final gate = Completer<Result<CloudAlbumDetail, SourceError>>();
      var fetchCount = 0;
      const albumCard = CloudAlbumCard(
        accountUid: 'sub-1',
        id: 'al-pl-dbl',
        title: 'After Hours',
        artist: 'The Weeknd',
        songCount: 1,
      );
      final song = _song('sub-1', 's-pl-dbl', 'Blinding Lights', 'The Weeknd');
      final browse = _FakeLibraryBrowse(
        onNewest: (_) async => const Ok(BrowsePage(items: [albumCard])),
        onAlbum: (id, _) {
          fetchCount++;
          return gate.future;
        },
      );

      final env = await _pumpSubsonic(tester, adapters: {'sub-1': browse});

      await tester.longPress(find.text('After Hours'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thành playlist'));
      await tester.pumpAndSettle();
      expect(fetchCount, 1);

      // Reopen menu while first save-as-playlist fetch is still in flight.
      await tester.longPress(find.text('After Hours'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thành playlist'));
      await tester.pumpAndSettle();
      expect(fetchCount, 1);

      gate.complete(Ok(CloudAlbumDetail(album: albumCard, songs: [song])));
      await tester.pumpAndSettle();

      final playlists = await env.db.select(env.db.playlists).get();
      expect(playlists.where((p) => p.name == 'After Hours'), hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));

      // Detail Thêm vào… menu also guards overlapping "Lưu thành playlist mới".
      final writeGate = Completer<void>();
      late _GatedPlaylistWriter gatedWriter;
      final detailEnv = await _pumpSubsonic(
        tester,
        adapters: {
          'sub-1': _FakeLibraryBrowse(
            onAlbum: (_, _) async =>
                Ok(CloudAlbumDetail(album: albumCard, songs: [song])),
          ),
        },
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-pl-dbl'),
        useRealDetailRoutes: true,
        buildWriter: (db) => gatedWriter = _GatedPlaylistWriter(db, writeGate),
      );

      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thành playlist mới'));
      await tester.pumpAndSettle();
      expect(gatedWriter.saveAsNewPlaylistCalls, 1);

      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thành playlist mới'));
      await tester.pumpAndSettle();
      expect(gatedWriter.saveAsNewPlaylistCalls, 1);

      writeGate.complete();
      await tester.pumpAndSettle();
      final detailPlaylists = await detailEnv.db
          .select(detailEnv.db.playlists)
          .get();
      expect(
        detailPlaylists.where((p) => p.name == 'After Hours'),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'Subsonic mismatched detail id does not refresh or save wrong collection, and re-tag notFound keeps songs',
    (tester) async {
      final oldAlbumSong = _song('sub-1', 'mm-al-1', 'Old Track', 'The Weeknd');
      final newAlbumSong = _song(
        'sub-1',
        'mm-al-2',
        'Wrong Track',
        'The Weeknd',
      );
      final oldPlSong = _song('sub-1', 'mm-pl-1', 'Old Pl Track', 'Dua Lipa');
      final newPlSong = _song('sub-1', 'mm-pl-2', 'Wrong Pl Track', 'Dua Lipa');
      final retagSong = _song('sub-1', 'retag-1', 'Kept Track', 'The Weeknd');

      // 1) Mismatched album detail id: request for al-ref returns al-new.
      final albumEnv = await _pumpSubsonic(
        tester,
        adapters: {
          'sub-1': _FakeLibraryBrowse(
            onAlbum: (_, _) async => Ok(
              CloudAlbumDetail(
                album: const CloudAlbumCard(
                  accountUid: 'sub-1',
                  id: 'al-new',
                  title: 'Wrong Album',
                  artist: 'The Weeknd',
                  songCount: 1,
                ),
                songs: [newAlbumSong],
              ),
            ),
          ),
        },
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-ref'),
        useRealDetailRoutes: true,
        beforePump: (db, container) async {
          await container
              .read(browseTrackWriterProvider)
              .saveItem(
                'sub-1',
                kind: SavedItemKind.album,
                remoteId: 'al-ref',
                snapshot: const SavedItemSnapshot(
                  title: 'After Hours',
                  artistLine: 'The Weeknd',
                  trackCount: 1,
                  capped: false,
                ),
                songs: [oldAlbumSong],
                complete: true,
                capped: false,
              );
        },
      );
      var rows = await albumEnv.db.select(albumEnv.db.tracks).get();
      expect(rows.map((t) => t.locator), ['mm-al-1']);
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      expect(find.text('Thêm vào thư viện'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));

      // 2) Mismatched playlist detail id: request for pl-ref returns pl-new.
      final plEnv = await _pumpSubsonic(
        tester,
        adapters: {
          'sub-1': _FakeLibraryBrowse(
            onPlaylist: (_, _) async => Ok(
              CloudPlaylistDetail(
                playlist: const CloudPlaylistCard(
                  accountUid: 'sub-1',
                  id: 'pl-new',
                  name: 'Wrong Playlist',
                  songCount: 1,
                ),
                songs: [newPlSong],
              ),
            ),
          ),
        },
        initialLocation: cloudPlaylistPath('subsonic', 'sub-1', 'pl-ref'),
        useRealDetailRoutes: true,
        beforePump: (db, container) async {
          await container
              .read(browseTrackWriterProvider)
              .saveItem(
                'sub-1',
                kind: SavedItemKind.playlistRemote,
                remoteId: 'pl-ref',
                snapshot: const SavedItemSnapshot(
                  title: 'Road Trip',
                  artistLine: '',
                  trackCount: 1,
                  capped: false,
                ),
                songs: [oldPlSong],
                complete: true,
                capped: false,
              );
        },
      );
      rows = await plEnv.db.select(plEnv.db.tracks).get();
      expect(rows.map((t) => t.locator), ['mm-pl-1']);
      await tester.tap(byIconButton('Tùy chọn khác').first);
      await tester.pumpAndSettle();
      expect(find.text('Thêm vào thư viện'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));

      // 3) Mismatched card save rejects response and writes nothing.
      const card = CloudAlbumCard(
        accountUid: 'sub-1',
        id: 'al-card',
        title: 'After Hours',
        artist: 'The Weeknd',
      );
      final cardEnv = await _pumpSubsonic(
        tester,
        adapters: {
          'sub-1': _FakeLibraryBrowse(
            onNewest: (_) async => const Ok(BrowsePage(items: [card])),
            onAlbum: (_, _) async => Ok(
              CloudAlbumDetail(
                album: const CloudAlbumCard(
                  accountUid: 'sub-1',
                  id: 'al-wrong',
                  title: 'Wrong Album',
                  artist: 'The Weeknd',
                  songCount: 1,
                ),
                songs: [newAlbumSong],
              ),
            ),
          ),
        },
      );
      await tester.longPress(find.text('After Hours'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thêm vào thư viện'));
      await tester.pumpAndSettle();
      expect(await cardEnv.db.select(cardEnv.db.savedItems).get(), isEmpty);
      expect(await cardEnv.db.select(cardEnv.db.tracks).get(), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));

      // 4) Re-tag case: old album id returns notFound -> saved item keeps songs.
      final retagEnv = await _pumpSubsonic(
        tester,
        adapters: {
          'sub-1': _FakeLibraryBrowse(
            onAlbum: (_, _) async =>
                const Err(SourceError(SourceErrorKind.notFound)),
          ),
        },
        initialLocation: cloudAlbumPath('subsonic', 'sub-1', 'al-retag'),
        useRealDetailRoutes: true,
        beforePump: (db, container) async {
          await container
              .read(browseTrackWriterProvider)
              .saveItem(
                'sub-1',
                kind: SavedItemKind.album,
                remoteId: 'al-retag',
                snapshot: const SavedItemSnapshot(
                  title: 'After Hours',
                  artistLine: 'The Weeknd',
                  trackCount: 1,
                  capped: false,
                ),
                songs: [retagSong],
                complete: true,
                capped: false,
              );
        },
      );
      rows = await retagEnv.db.select(retagEnv.db.tracks).get();
      expect(rows.where((t) => t.inLibrary == 1).map((t) => t.locator), [
        'retag-1',
      ]);
      expect(
        await retagEnv.container.read(savedItemsProvider).savedRemoteIds(
          'sub-1',
          SavedItemKind.album,
          ['al-retag'],
        ),
        {'al-retag'},
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'Subsonic card save whose origin route is popped writes nothing',
    (tester) async {
      final gate = Completer<Result<CloudAlbumDetail, SourceError>>();
      var fetchCount = 0;
      const albumCard = CloudAlbumCard(
        accountUid: 'sub-1',
        id: 'al-pop',
        title: 'After Hours',
        artist: 'The Weeknd',
        songCount: 1,
      );
      final song = _song('sub-1', 's-pop', 'Blinding Lights', 'The Weeknd');
      final browse = _FakeLibraryBrowse(
        onArtist: (_, _) async => const Ok(
          CloudArtistDetail(
            artist: CloudArtistCard(
              accountUid: 'sub-1',
              id: 'ar-pop',
              name: 'The Weeknd',
            ),
            albums: [albumCard],
          ),
        ),
        onAlbum: (_, _) {
          fetchCount++;
          return gate.future;
        },
      );

      final env = await _pumpSubsonic(
        tester,
        adapters: {'sub-1': browse},
        initialLocation: cloudArtistPath('subsonic', 'sub-1', 'ar-pop'),
        useRealDetailRoutes: true,
      );

      await tester.ensureVisible(find.text('After Hours'));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('After Hours'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thêm vào thư viện'));
      await tester.pumpAndSettle();
      expect(fetchCount, 1);

      // Pop the pushed artist detail route before the album fetch completes.
      GoRouter.of(tester.element(find.text('After Hours'))).pop();
      await tester.pumpAndSettle();

      gate.complete(Ok(CloudAlbumDetail(album: albumCard, songs: [song])));
      await tester.pumpAndSettle();

      expect(await env.db.select(env.db.savedItems).get(), isEmpty);
      expect(await env.db.select(env.db.tracks).get(), isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  group('the bar of a cloud album card', () {
    const card = CloudAlbumCard(
      accountUid: 'sub-1',
      id: 'al-bar',
      title: 'After Hours',
      artist: 'The Weeknd',
      artistId: 'ar-1',
      songCount: 1,
    );

    Future<_Env> open(
      WidgetTester tester, {
      required Future<Result<CloudAlbumDetail, SourceError>> Function() album,
    }) async {
      final env = await _pumpSubsonic(
        tester,
        adapters: {
          'sub-1': _FakeLibraryBrowse(
            onNewest: (_) async => const Ok(BrowsePage(items: [card])),
            onAlbum: (_, _) => album(),
          ),
        },
      );
      await tester.longPress(find.text('After Hours'));
      await tester.pumpAndSettle();
      return env;
    }

    CloudAlbumDetail detail() => CloudAlbumDetail(
      album: card,
      songs: [_song('sub-1', 's-bar', 'Blinding Lights', 'The Weeknd')],
    );

    testWidgets('like all is dimmed and says why; copy and go to have no '
        'link', (tester) async {
      await open(tester, album: () async => Ok(detail()));
      expect(
        byIconButton('Thêm tất cả vào Yêu thích, Mở trang để thích từng bài'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Nâng cao'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nâng cao'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sao chép'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sao chép'));
      await tester.pumpAndSettle();
      expect(find.text('The Weeknd – After Hours'), findsOneWidget);
      expect(find.textContaining('Link'), findsNothing);
      // Copy, Advanced and the menu itself close one by one.
      for (var layer = 0; layer < 3; layer++) {
        await tester.tapAt(const Offset(2, 2));
        await tester.pumpAndSettle();
      }
      expect(find.byType(BottomSheet), findsNothing);
      await tester.longPress(find.text('After Hours'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Đi tới'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đi tới'));
      await tester.pumpAndSettle();
      expect(find.text('Album'), findsWidgets);
      expect(find.text('Nghệ sĩ'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets('the playlist slot opens no picker when the menu closed '
        'meanwhile', (tester) async {
      final gate = Completer<Result<CloudAlbumDetail, SourceError>>();
      var loads = 0;
      final env = await open(
        tester,
        album: () {
          loads++;
          return gate.future;
        },
      );
      await tester.tap(byMenuAction('Thêm vào playlist…'));
      await tester.pump();
      await tester.tapAt(const Offset(2, 2));
      await tester.pump(const Duration(seconds: 1));
      gate.complete(Ok(detail()));
      await tester.pumpAndSettle();
      expect(loads, 1);
      expect(await env.db.select(env.db.tracks).get(), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets('a failed load says it over the open menu', (tester) async {
      await open(
        tester,
        album: () async => const Err(SourceError(SourceErrorKind.authFailed)),
      );
      await tester.tap(byMenuAction('Thêm vào playlist…'));
      await tester.pumpAndSettle();
      expect(
        find.text('Không thêm được vào playlist').hitTestable(),
        findsOneWidget,
      );
      expect(byMenuAction('Thêm vào playlist…'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    });
  });

  testWidgets('an album tab stopped at the page limit says so and reads on', (
    tester,
  ) async {
    var calls = 0;
    final browse = _FakeLibraryBrowse(
      onNewest: (_) async =>
          Ok(BrowsePage(items: const [], nextPageToken: '${++calls}')),
    );
    await _pumpSubsonic(tester, adapters: {'sub-1': browse});
    expect(calls, 20);
    expect(find.textContaining('Chưa thấy gì'), findsOneWidget);
    expect(find.textContaining('Chưa có album nào'), findsNothing);

    await tester.tap(find.text('Tải tiếp'));
    await tester.pumpAndSettle();
    expect(calls, 40);
  });

  for (final kind in [SourceErrorKind.protocol, SourceErrorKind.rateLimited]) {
    testWidgets('an album tab reading on past the page limit is not empty, '
        'and reads on again after ${kind.name}', (tester) async {
      final asked = <String?>[];
      final next = Completer<Result<BrowsePage<CloudAlbumCard>, SourceError>>();
      final browse = _FakeLibraryBrowse(
        onNewest: (token) async {
          asked.add(token);
          if (asked.length == 21) return next.future;
          return Ok(
            BrowsePage(
              items: const [],
              nextPageToken: asked.length > 21 ? null : '${asked.length}',
            ),
          );
        },
      );
      await _pumpSubsonic(tester, adapters: {'sub-1': browse});
      await tester.tap(find.text('Tải tiếp'));
      await tester.pump();
      expect(asked.length, 21);
      expect(find.textContaining('Chưa có album nào'), findsNothing);
      expect(find.text('Đang tải thêm…'), findsOneWidget);

      next.complete(Err(SourceError(kind)));
      await tester.pumpAndSettle();
      // Past the delay after which a busy first page is asked for again.
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Không tải được trang tiếp theo.'), findsOneWidget);
      expect(asked.length, 21);

      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(asked.sublist(20), ['20', '20']);
      expect(find.textContaining('Chưa có album nào'), findsOneWidget);
    });
  }

  testWidgets('a search stopped at the page limit is not an empty result', (
    tester,
  ) async {
    var calls = 0;
    final browse = _FakeLibraryBrowse(
      onSearch: (query, token) async => Ok(
        CloudLibrarySearchResult(
          songs: BrowsePage(items: const [], nextPageToken: '${++calls}'),
          albums: const BrowsePage(items: []),
          artists: const BrowsePage(items: []),
        ),
      ),
    );
    await _pumpSubsonic(tester, adapters: {'sub-1': browse});
    await tester.enterText(find.byType(TextField), 'Halo');
    await tester.pump(CloudSearchController.debounceDuration);
    await tester.pumpAndSettle();
    expect(calls, 20);
    expect(find.textContaining('Chưa thấy gì'), findsOneWidget);
    expect(find.textContaining('Không có kết quả'), findsNothing);

    await tester.tap(find.text('Tải tiếp'));
    await tester.pumpAndSettle();
    expect(calls, 40);
  });
}
