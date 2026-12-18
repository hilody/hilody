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
import 'package:hilody/src/library/state/cloud/browse/cloud_search_controller.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/online/data/lookup/online_library_locators.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_play.dart'
    show cloudLibraryLocatorsProvider;
import 'package:hilody/src/online/ui/cloud/page/cloud_page.dart';
import 'package:hilody/src/library/ui/menus/menu_page_presenter.dart'
    show menuLoadLimit;
import 'package:logging/logging.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/storage/domain/cloud/browse/browse_page.dart';
import 'package:hilody/src/storage/domain/cloud/browse/cloud_cards.dart';
import 'package:hilody/src/storage/domain/cloud/browse/library_cloud_browse.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/hilody_ui_finders.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/memory_settings_store.dart';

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

// reuse-ok: test-fake: forces a specific read failure or timeout for Subsonic menu tests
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
  }) async => const Err(SourceError(SourceErrorKind.notFound));

  @override
  Future<Result<CloudArtistDetail, SourceError>> artist(
    String id, {
    required CancelToken cancel,
  }) async => const Err(SourceError(SourceErrorKind.notFound));

  @override
  Future<Result<CloudPlaylistDetail, SourceError>> playlist(
    String id, {
    required CancelToken cancel,
  }) async => const Err(SourceError(SourceErrorKind.notFound));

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

Future<_Env> _pumpSubsonic(
  WidgetTester tester, {
  List<CloudAccountView>? accounts,
  Stream<List<CloudAccountView>>? accountsStream,
  required Map<String, _FakeLibraryBrowse> adapters,
  OnlineLibraryLocators? libraryLocators,
  double width = 412,
  double textScale = 1,
  Brightness brightness = Brightness.light,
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
      appDatabaseProvider.overrideWithValue(db),
      if (libraryLocators != null)
        cloudLibraryLocatorsProvider.overrideWithValue(libraryLocators),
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
        (uid, cancel) async => adapters[uid],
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

  final sourcesFocus = FocusNode();
  addTearDown(sourcesFocus.dispose);

  final router = GoRouter(
    initialLocation: '/online',
    routes: [
      GoRoute(
        path: '/online',
        builder: (_, _) => Scaffold(
          body: CloudPage(
            kind: CloudKind.subsonic,
            onSources: () {},
            sourcesFocus: sourcesFocus,
          ),
        ),
      ),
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
          child: child!,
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
      expect(find.text('Navidrome Home · 3:53'), findsOneWidget);
      expect(find.text('Thêm vào playlist…'), findsOneWidget);
      expect(find.text('Phát tiếp theo'), findsOneWidget);
      expect(find.text('Thêm vào hàng đợi'), findsOneWidget);
      expect(find.text('Sao chép liên kết'), findsNothing);
      expect(find.text('Phát radio từ bài này'), findsNothing);
      expect(find.text('Thêm vào thư viện'), findsNothing);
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

      // Reopen menu -> shows "Bỏ khỏi thư viện".
      await tester.tap(byIconButton('Tùy chọn khác'));
      await tester.pumpAndSettle();
      expect(find.text('Bỏ khỏi thư viện'), findsOneWidget);
      expect(find.text('Thêm vào thư viện'), findsNothing);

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
      await tester.tap(find.text('Bỏ khỏi Yêu thích'));
      await tester.pumpAndSettle();
      expect(find.text('Bỏ khỏi Yêu thích?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Bỏ khỏi Yêu thích'));
      await tester.pumpAndSettle();
      expect(find.text('Đã bỏ khỏi Yêu thích'), findsOneWidget);
      rows = await env.db.select(env.db.tracks).get();
      expect(rows.single.inLibrary, 1);

      // 5) Song menu ON when already in Library -> plain "Đã thêm vào Yêu thích" toast.
      await tester.tap(byIconButton('Tùy chọn khác'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thêm vào Yêu thích'));
      await tester.pumpAndSettle();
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

      expect(find.text('Thêm vào playlist…'), findsOneWidget);
      expect(find.text('Thêm vào thư viện'), findsNothing);
      expect(find.text('Bỏ khỏi thư viện'), findsNothing);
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

      expect(find.text('Thêm vào playlist…'), findsOneWidget);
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
    'browse and search rateLimited show server busy notice instead of unreachable',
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

      await tester.enterText(find.byType(TextField), 'Shape');
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pumpAndSettle();
      expect(find.text('Navidrome Home đang bận'), findsOneWidget);
      expect(find.text('Không kết nối được Navidrome Home.'), findsNothing);
    },
  );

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
    expect(find.text('Thử lại'), findsOneWidget);
  });
}
