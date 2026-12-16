import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/library/data/cloud/browse/account_browse_runner.dart';
import 'package:kanaru/src/library/data/cloud/browse/folder_browse_service.dart';
import 'package:kanaru/src/library/data/cloud/browse/library_browse_service.dart';
import 'package:kanaru/src/library/data/cloud/cloud_accounts_query.dart';
import 'package:kanaru/src/library/domain/cloud/browse/browse_result.dart';
import 'package:kanaru/src/library/domain/cloud/cloud_account_prefs.dart';
import 'package:kanaru/src/library/domain/cloud/library_folder_cover.dart';
import 'package:kanaru/src/library/domain/covers/cover_file_paths.dart';
import 'package:kanaru/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:kanaru/src/library/state/cloud/browse/cloud_search_controller.dart';
import 'package:kanaru/src/library/state/cloud/browse/folder_browse_controller.dart';
import 'package:kanaru/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:kanaru/src/library/state/cloud/cloud_account_states_impl.dart'
    show StorageProvider, cloudStorageProvider;
import 'package:kanaru/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/platform/domain/app_paths.dart';
import 'package:kanaru/src/platform/domain/network_cost.dart';
import 'package:kanaru/src/platform/state/network_cost_provider.dart';
import 'package:kanaru/src/platform/state/platform_providers.dart';
import 'package:kanaru/src/storage/domain/cloud/browse/browse_page.dart';
import 'package:kanaru/src/storage/domain/cloud/browse/cloud_cards.dart';
import 'package:kanaru/src/storage/domain/cloud/cloud_folder.dart';
import 'package:kanaru/src/storage/domain/cloud/source_error.dart';

import '../../../database/support/test_db.dart';
import '../../../storage/subsonic/browse/fake_cloud_browse.dart';

final class _TestAppPaths implements AppPaths {
  _TestAppPaths(this.root);

  final Directory root;

  @override
  Directory get dataDir => Directory('${root.path}/data');

  @override
  Directory get cacheDir => Directory('${root.path}/cache');

  @override
  Directory get configDir => Directory('${root.path}/config');
}

final class _FakeNetworkCost implements NetworkCost {
  NetworkCostLevel _current = NetworkCostLevel.unmetered;
  final _changes = StreamController<NetworkCostLevel>.broadcast();

  @override
  NetworkCostLevel get current => _current;

  @override
  Stream<NetworkCostLevel> get changes => _changes.stream;

  void setLevel(NetworkCostLevel level) {
    _current = level;
    _changes.add(level);
  }

  @override
  Future<void> dispose() => _changes.close();
}

final class _TestPrefsNotifier extends CloudAccountPrefsNotifier {
  _TestPrefsNotifier([this._initial = const CloudAccountPrefs()]);

  final CloudAccountPrefs _initial;

  @override
  CloudAccountPrefs build() => _initial;

  @override
  Future<void> select(String kind, String uid) async {
    state = state.select(kind, uid, 100);
  }

  @override
  Future<void> touch(String uid) async {
    state = state.touch(uid, 100);
  }

  @override
  Future<void> prune(Set<String> live) async {
    state = state.prune(live);
  }
}

CloudAccountView _account(String uid, String kind, {int addedAt = 1}) => (
  uid: uid,
  kind: kind,
  name: uid,
  account: 'user',
  root: 'https://example.test',
  addedAt: addedAt,
  lastScanAt: null,
);

CloudAlbumCard _album(String uid, String id, String title) =>
    CloudAlbumCard(accountUid: uid, id: id, title: title);

CloudSongItem _song(String uid, String locator, String title) => CloudSongItem(
  accountUid: uid,
  locator: locator,
  relPath: locator,
  serverTags: CloudSongTags(title: title),
);

void main() {
  late AppDatabase db;
  late _FakeNetworkCost networkCost;

  setUp(() {
    db = openTestDb();
    networkCost = _FakeNetworkCost();
  });

  tearDown(() async {
    await networkCost.dispose();
    await db.close();
  });

  ProviderContainer createContainer({
    required List<CloudAccountView> accounts,
    Stream<List<CloudAccountView>>? accountsStream,
    Map<String, Object?> adapters = const {},
    CloudBrowseLookup? lookupOverride,
    bool useProductionLookup = false,
    CloudAccountPrefs initialPrefs = const CloudAccountPrefs(),
    Map<String, Set<String>> liveFolderKeys = const {},
    LiveLibraryFolderKeysLookup? liveFolderKeysLookup,
    List<String>? touchedUids,
    Set<String>? needsLoginUids,
    List<String>? reportedAuthFailed,
    AppPaths? appPaths,
  }) {
    final loginSet = needsLoginUids ?? <String>{};
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        networkCostProvider.overrideWithValue(networkCost),
        cloudAccountsProvider.overrideWith(
          (ref) => accountsStream ?? Stream.value(accounts),
        ),
        cloudAccountPrefsProvider.overrideWith(
          () => _TestPrefsNotifier(initialPrefs),
        ),
        if (!useProductionLookup)
          cloudBrowseLookupProvider.overrideWithValue(
            lookupOverride ?? (uid) async => adapters[uid],
          ),
        cloudBrowseAuthProvider.overrideWithValue((
          isNeedsLogin: loginSet.contains,
          reportAuthFailed: (uid) {
            reportedAuthFailed?.add(uid);
            loginSet.add(uid);
          },
        )),
        cloudBrowseTouchProvider.overrideWithValue((uid) async {
          touchedUids?.add(uid);
        }),
        liveLibraryFolderKeysProvider.overrideWithValue(
          liveFolderKeysLookup ??
              (uid) async => liveFolderKeys[uid] ?? const <String>{},
        ),
        if (appPaths != null) appPathsProvider.overrideWithValue(appPaths),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('CloudSearchController', () {
    testWidgets(
      'debounces 3 queries within 300 ms into 1 call with last query',
      (tester) async {
        final queries = <String>[];
        final fake = FakeCloudBrowse(
          onLibrarySearch: (query, pageToken, cancel) async {
            queries.add(query);
            return Ok(
              CloudLibrarySearchResult(
                songs: BrowsePage(items: [_song('sub-1', 's1', query)]),
                albums: BrowsePage(items: [_album('sub-1', 'a1', 'Alb')]),
                artists: const BrowsePage(items: []),
              ),
            );
          },
        );
        final container = createContainer(
          accounts: [_account('sub-1', SourceKind.subsonic)],
          adapters: {'sub-1': fake},
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        final sub = container.listen(
          cloudLibrarySearchProvider(SourceKind.subsonic),
          (_, _) {},
        );
        addTearDown(sub.close);
        await tester.pump();

        final ctrl = container.read(
          cloudLibrarySearchProvider(SourceKind.subsonic).notifier,
        );
        ctrl.setQuery('a');
        await tester.pump(const Duration(milliseconds: 100));
        ctrl.setQuery('ab');
        await tester.pump(const Duration(milliseconds: 100));
        ctrl.setQuery('abc');
        await tester.pump(const Duration(milliseconds: 299));

        expect(queries, isEmpty);

        await tester.pump(const Duration(milliseconds: 1));

        expect(queries, ['abc']);
        final state = container.read(
          cloudLibrarySearchProvider(SourceKind.subsonic),
        );
        expect(state, isA<CloudSearchLibraryResults>());
        final results = state as CloudSearchLibraryResults;
        expect(results.query, 'abc');
        expect(results.result.songs.items.single.locator, 's1');
        expect(results.result.albums.items.single.id, 'a1');
      },
    );

    testWidgets(
      'disposing search at 100 ms cancels debounce timer immediately with zero lookups through 300 ms',
      (tester) async {
        var lookups = 0;
        final container = createContainer(
          accounts: [_account('sub-1', SourceKind.subsonic)],
          lookupOverride: (uid) async {
            lookups++;
            return FakeCloudBrowse();
          },
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        final sub = container.listen(
          cloudLibrarySearchProvider(SourceKind.subsonic),
          (_, _) {},
        );
        await tester.pump();

        final ctrl = container.read(
          cloudLibrarySearchProvider(SourceKind.subsonic).notifier,
        );
        ctrl.setQuery('pending');
        await tester.pump(const Duration(milliseconds: 100));
        expect(ctrl.hasPendingDebounceTimer, isTrue);

        sub.close();
        await tester.pump(Duration.zero);
        expect(ctrl.hasPendingDebounceTimer, isFalse);

        await tester.pump(const Duration(milliseconds: 300));
        expect(lookups, 0);
      },
    );

    testWidgets(
      'disposing search at 100 ms leaves no pending timer at test end',
      (tester) async {
        final container = createContainer(
          accounts: [_account('sub-1', SourceKind.subsonic)],
          adapters: {'sub-1': FakeCloudBrowse()},
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        final sub = container.listen(
          cloudLibrarySearchProvider(SourceKind.subsonic),
          (_, _) {},
        );
        await tester.pump();

        final ctrl = container.read(
          cloudLibrarySearchProvider(SourceKind.subsonic).notifier,
        );
        ctrl.setQuery('pending');
        await tester.pump(const Duration(milliseconds: 100));
        expect(ctrl.hasPendingDebounceTimer, isTrue);

        sub.close();
        await tester.pump(Duration.zero);
        expect(ctrl.hasPendingDebounceTimer, isFalse);
      },
    );

    testWidgets(
      'a new query cancels in-flight search, gates obsolete lookup dispatch, and ignores late completion after second succeeds',
      (tester) async {
        final tokens = <CancelToken>[];
        final firstCall =
            Completer<Result<CloudLibrarySearchResult, SourceError>>();
        final queries = <String>[];
        var lookupCount = 0;
        Completer<Object?>? gatedLookup;

        final fake = FakeCloudBrowse(
          onLibrarySearch: (query, pageToken, cancel) {
            queries.add(query);
            tokens.add(cancel);
            if (query == 'first') return firstCall.future;
            return Future.value(
              Ok(
                CloudLibrarySearchResult(
                  songs: BrowsePage(items: [_song('sub-1', 's2', 'second')]),
                  albums: const BrowsePage(items: []),
                  artists: const BrowsePage(items: []),
                ),
              ),
            );
          },
        );
        final container = createContainer(
          accounts: [_account('sub-1', SourceKind.subsonic)],
          lookupOverride: (uid) {
            lookupCount++;
            final gate = gatedLookup;
            if (gate != null) {
              gatedLookup = null;
              return gate.future;
            }
            return Future.value(fake);
          },
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        final sub = container.listen(
          cloudLibrarySearchProvider(SourceKind.subsonic),
          (_, _) {},
        );
        addTearDown(sub.close);
        await tester.pump();

        final ctrl = container.read(
          cloudLibrarySearchProvider(SourceKind.subsonic).notifier,
        );

        // 1. Gate the initial lookup and cancel before lookup finishes:
        //    adapter search must never be dispatched for 'gated'.
        final lookupGate = Completer<Object?>();
        gatedLookup = lookupGate;
        ctrl.setQuery('gated');
        await tester.pump(const Duration(milliseconds: 300));
        expect(lookupCount, 1);
        expect(queries, isEmpty);

        ctrl.setQuery('first');
        await tester.pump();
        expect(
          container.read(cloudLibrarySearchProvider(SourceKind.subsonic)),
          isA<CloudSearchLoading>().having((s) => s.query, 'query', 'first'),
        );
        lookupGate.complete(fake);
        await tester.pump();
        expect(queries, isEmpty);

        // 2. Let 'first' fire once (single lookup!), then replace with 'second'.
        await tester.pump(const Duration(milliseconds: 300));
        expect(queries, ['first']);
        expect(lookupCount, 2);
        expect(tokens.single.isCancelled, isFalse);

        ctrl.setQuery('second');
        expect(tokens.first.isCancelled, isTrue);

        // Drain cancellation microtasks: state must remain loading('second').
        await tester.pump();
        expect(
          container.read(cloudLibrarySearchProvider(SourceKind.subsonic)),
          isA<CloudSearchLoading>().having((s) => s.query, 'query', 'second'),
        );

        // Let 'second' debounce fire and succeed BEFORE resolving 'first' late.
        await tester.pump(const Duration(milliseconds: 300));
        expect(queries, ['first', 'second']);
        expect(lookupCount, 3);
        var state = container.read(
          cloudLibrarySearchProvider(SourceKind.subsonic),
        ) as CloudSearchLibraryResults;
        expect(state.query, 'second');
        expect(state.result.songs.items.single.locator, 's2');

        // Late completion of 'first' after 'second' succeeded is ignored.
        firstCall.complete(
          Ok(
            CloudLibrarySearchResult(
              songs: BrowsePage(items: [_song('sub-1', 's1', 'stale')]),
              albums: const BrowsePage(items: []),
              artists: const BrowsePage(items: []),
            ),
          ),
        );
        await tester.pump();

        state = container.read(
          cloudLibrarySearchProvider(SourceKind.subsonic),
        ) as CloudSearchLibraryResults;
        expect(state.query, 'second');
        expect(state.result.songs.items.single.locator, 's2');
      },
    );

    testWidgets('empty or blank query stays idle and makes 0 calls', (
      tester,
    ) async {
      var calls = 0;
      final fake = FakeCloudBrowse(
        onLibrarySearch: (query, pageToken, cancel) async {
          calls++;
          return const Ok(
            CloudLibrarySearchResult(
              songs: BrowsePage(items: []),
              albums: BrowsePage(items: []),
              artists: BrowsePage(items: []),
            ),
          );
        },
      );
      final container = createContainer(
        accounts: [_account('sub-1', SourceKind.subsonic)],
        adapters: {'sub-1': fake},
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      final sub = container.listen(
        cloudLibrarySearchProvider(SourceKind.subsonic),
        (_, _) {},
      );
      addTearDown(sub.close);
      await tester.pump();

      final ctrl = container.read(
        cloudLibrarySearchProvider(SourceKind.subsonic).notifier,
      );
      ctrl.setQuery('');
      ctrl.setQuery('   ');
      await tester.pump(const Duration(seconds: 2));

      expect(calls, 0);
      expect(
        container.read(cloudLibrarySearchProvider(SourceKind.subsonic)),
        isA<CloudSearchIdle>(),
      );
    });

    testWidgets(
      'folder account without server search filters session entries locally offline with 1 lookup and 0 requests',
      (tester) async {
        var serverSearchCalls = 0;
        var levelCalls = 0;
        var lookupCalls = 0;
        final fake = FakeCloudBrowse(
          supportsServerSearch: false,
          onLevel: (folderId, pageToken, cancel) async {
            levelCalls++;
            return Ok(
              FolderBrowsePage(
                folders: const [
                  CloudFolder(id: 'f-jazz', name: 'Jazz Classics'),
                  CloudFolder(id: 'f-rock', name: 'Rock'),
                ],
                files: [
                  _song('dav-1', 'Jazz/Blue.flac', 'Blue in Green'),
                  _song('dav-1', 'Rock/Thunder.mp3', 'Thunder'),
                ],
              ),
            );
          },
          onFolderSearch: (query, pageToken, cancel) async {
            serverSearchCalls++;
            return const Ok(FolderBrowsePage(folders: [], files: []));
          },
        );
        final container = createContainer(
          accounts: [_account('dav-1', SourceKind.webdav)],
          lookupOverride: (uid) async {
            lookupCalls++;
            return uid == 'dav-1' ? fake : null;
          },
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        await tester.pump();
        final folderSub = container.listen(
          folderBrowseControllerProvider(SourceKind.webdav),
          (_, _) {},
        );
        final searchSub = container.listen(
          cloudFolderSearchProvider(SourceKind.webdav),
          (_, _) {},
        );
        addTearDown(folderSub.close);
        addTearDown(searchSub.close);
        await tester.pump();
        await tester.pump();

        expect(levelCalls, 1);
        lookupCalls = 0;

        // Go offline: local filtering must still succeed without network.
        networkCost.setLevel(NetworkCostLevel.offline);

        final search = container.read(
          cloudFolderSearchProvider(SourceKind.webdav).notifier,
        );
        search.setQuery('jazz');
        await tester.pump(const Duration(milliseconds: 300));

        expect(lookupCalls, 1);
        expect(serverSearchCalls, 0);
        expect(levelCalls, 1);
        final state = container.read(
          cloudFolderSearchProvider(SourceKind.webdav),
        );
        expect(state, isA<CloudSearchFolderResults>());
        final results = state as CloudSearchFolderResults;
        expect(results.isLocalFilter, isTrue);
        expect(results.folders.map((f) => f.folder.id), ['f-jazz']);
        expect(results.files, isEmpty);

        search.setQuery('blue');
        await tester.pump(const Duration(milliseconds: 300));

        expect(lookupCalls, 2);
        expect(serverSearchCalls, 0);
        final fileResults = container.read(
          cloudFolderSearchProvider(SourceKind.webdav),
        ) as CloudSearchFolderResults;
        expect(fileResults.files.map((f) => f.item.locator), [
          'Jazz/Blue.flac',
        ]);
      },
    );

    testWidgets(
      'folder account with server search resolves adapter once, reports 401 authFailed, and short-circuits offline',
      (tester) async {
        final serverQueries = <String>[];
        var lookupCalls = 0;
        var return401 = false;
        final reported = <String>[];
        final needsLogin = <String>{};

        final fake = FakeCloudBrowse(
          supportsServerSearch: true,
          onFolderSearch: (query, pageToken, cancel) async {
            serverQueries.add(query);
            if (return401) {
              return const Err(
                SourceError(SourceErrorKind.authFailed, statusCode: 401),
              );
            }
            return const Ok(
              FolderBrowsePage(
                folders: [CloudFolder(id: 'srv-1', name: 'Remote Hit')],
                files: [],
              ),
            );
          },
        );
        final container = createContainer(
          accounts: [_account('dav-1', SourceKind.webdav)],
          lookupOverride: (uid) async {
            lookupCalls++;
            return uid == 'dav-1' ? fake : null;
          },
          needsLoginUids: needsLogin,
          reportedAuthFailed: reported,
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        final sub = container.listen(
          cloudFolderSearchProvider(SourceKind.webdav),
          (_, _) {},
        );
        addTearDown(sub.close);
        await tester.pump();

        final ctrl = container.read(
          cloudFolderSearchProvider(SourceKind.webdav).notifier,
        );
        ctrl.setQuery('remote');
        await tester.pump(const Duration(milliseconds: 300));

        expect(lookupCalls, 1);
        expect(serverQueries, ['remote']);
        final state = container.read(
          cloudFolderSearchProvider(SourceKind.webdav),
        ) as CloudSearchFolderResults;
        expect(state.isLocalFilter, isFalse);
        expect(state.folders.map((f) => f.folder.id), ['srv-1']);

        // Server search offline returns CloudSearchOffline without calling server.
        networkCost.setLevel(NetworkCostLevel.offline);
        ctrl.setQuery('offline-q');
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          container.read(cloudFolderSearchProvider(SourceKind.webdav)),
          isA<CloudSearchOffline>(),
        );
        expect(serverQueries, ['remote']);

        // Back online, 401 reports authFailed once; next query makes 0 calls.
        networkCost.setLevel(NetworkCostLevel.unmetered);
        return401 = true;
        ctrl.setQuery('auth-err');
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          container.read(cloudFolderSearchProvider(SourceKind.webdav)),
          isA<CloudSearchFailure>().having(
            (f) => f.error.kind,
            'kind',
            SourceErrorKind.authFailed,
          ),
        );
        expect(reported, ['dav-1']);
        expect(serverQueries, ['remote', 'auth-err']);

        ctrl.setQuery('after-auth-err');
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          container.read(cloudFolderSearchProvider(SourceKind.webdav)),
          isA<CloudSearchFailure>().having(
            (f) => f.error.kind,
            'kind',
            SourceErrorKind.authFailed,
          ),
        );
        expect(serverQueries, ['remote', 'auth-err']);
      },
    );

    testWidgets(
      'library search reports 401 authFailed and times out on never-resolving lookup',
      (tester) async {
        final reported = <String>[];
        final needsLogin = <String>{};
        var searchCalls = 0;
        var hangLookup = false;

        final fake = FakeCloudBrowse(
          onLibrarySearch: (_, _, _) async {
            searchCalls++;
            return const Err(
              SourceError(SourceErrorKind.authFailed, statusCode: 401),
            );
          },
        );
        final container = createContainer(
          accounts: [_account('sub-1', SourceKind.subsonic)],
          lookupOverride: (uid) {
            if (hangLookup) return Completer<Object?>().future;
            return Future.value(fake);
          },
          needsLoginUids: needsLogin,
          reportedAuthFailed: reported,
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        final sub = container.listen(
          cloudLibrarySearchProvider(SourceKind.subsonic),
          (_, _) {},
        );
        addTearDown(sub.close);
        await tester.pump();

        final ctrl = container.read(
          cloudLibrarySearchProvider(SourceKind.subsonic).notifier,
        );

        // 1. Never-resolving lookup times out at 10 s instead of staying loading.
        hangLookup = true;
        ctrl.setQuery('hung');
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          container.read(cloudLibrarySearchProvider(SourceKind.subsonic)),
          isA<CloudSearchLoading>(),
        );
        await tester.pump(AccountBrowseRunner.defaultTimeout);
        expect(
          container.read(cloudLibrarySearchProvider(SourceKind.subsonic)),
          isA<CloudSearchFailure>().having(
            (f) => f.error.kind,
            'kind',
            SourceErrorKind.timeout,
          ),
        );

        // 2. 401 reports authFailed once and subsequent query makes 0 calls.
        hangLookup = false;
        ctrl.setQuery('auth');
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          container.read(cloudLibrarySearchProvider(SourceKind.subsonic)),
          isA<CloudSearchFailure>().having(
            (f) => f.error.kind,
            'kind',
            SourceErrorKind.authFailed,
          ),
        );
        expect(reported, ['sub-1']);
        expect(searchCalls, 1);

        ctrl.setQuery('auth-again');
        await tester.pump(const Duration(milliseconds: 300));
        expect(searchCalls, 1);
      },
    );
  });

  group('Page disposal and viewed-account switching', () {
    test(
      'disposing a page provider cancels its in-flight CancelToken',
      () async {
        final tokens = <CancelToken>[];
        final pending =
            Completer<Result<BrowsePage<CloudAlbumCard>, SourceError>>();
        final fake = FakeCloudBrowse(
          onAlbums: (pageToken, cancel) {
            tokens.add(cancel);
            return pending.future;
          },
        );
        final container = createContainer(
          accounts: [_account('sub-1', SourceKind.subsonic)],
          adapters: {'sub-1': fake},
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        await pumpEventQueue();

        final sub = container.listen(
          cloudAlbumsProvider(SourceKind.subsonic),
          (_, _) {},
        );
        await pumpEventQueue();

        expect(tokens, hasLength(1));
        expect(tokens.single.isCancelled, isFalse);

        // Closing the last listener disposes the autoDispose page provider.
        sub.close();
        await pumpEventQueue();

        expect(tokens.single.isCancelled, isTrue);
      },
    );

    test(
      'disposing an album detail provider cancels its in-flight CancelToken',
      () async {
        final tokens = <CancelToken>[];
        final pending = Completer<Result<CloudAlbumDetail, SourceError>>();
        final fake = FakeCloudBrowse(
          onAlbum: (id, cancel) {
            tokens.add(cancel);
            return pending.future;
          },
        );
        final container = createContainer(
          accounts: [_account('sub-1', SourceKind.subsonic)],
          adapters: {'sub-1': fake},
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        await pumpEventQueue();

        final sub = container.listen(
          cloudAlbumDetailProvider((kind: SourceKind.subsonic, id: 'alb-1')),
          (_, _) {},
        );
        await pumpEventQueue();

        expect(tokens, hasLength(1));
        expect(tokens.single.isCancelled, isFalse);

        sub.close();
        await pumpEventQueue();

        expect(tokens.single.isCancelled, isTrue);
      },
    );

    test('switching the viewed account cancels independent runner calls without loading B and writes no stale state or cache', () async {
      final oldTokens = <CancelToken>[];
      var oldCalls = 0;
      var newCalls = 0;
      final oldPending =
          Completer<Result<BrowsePage<CloudAlbumCard>, SourceError>>();
      final independentPending = Completer<Result<String, SourceError>>();
      CancelToken? independentToken;

      final fakeOld = FakeCloudBrowse(
        onAlbums: (pageToken, cancel) {
          oldCalls++;
          oldTokens.add(cancel);
          return oldPending.future;
        },
      );
      final fakeNew = FakeCloudBrowse(
        onAlbums: (pageToken, cancel) async {
          newCalls++;
          return Ok(
            BrowsePage(items: [_album('sub-2', 'a-new', 'New Account Album')]),
          );
        },
      );

      final container = createContainer(
        accounts: [
          _account('sub-1', SourceKind.subsonic, addedAt: 2),
          _account('sub-2', SourceKind.subsonic, addedAt: 1),
        ],
        adapters: {'sub-1': fakeOld, 'sub-2': fakeNew},
        initialPrefs: const CloudAccountPrefs(
          view: {SourceKind.subsonic: 'sub-1'},
        ),
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();

      // Keep an independent runner call open on sub-1 (no page controller
      // listener for B yet) to prove the runner's prefs listener itself
      // cancels sub-1 on account switch.
      final runnerSub = container.listen(
        accountBrowseRunnerProvider(SourceKind.subsonic),
        (_, _) {},
      );
      addTearDown(runnerSub.close);
      final runner = container.read(
        accountBrowseRunnerProvider(SourceKind.subsonic),
      );
      final independentFuture = runner.run<String>('sub-1', (token) {
        independentToken = token;
        return independentPending.future;
      }, cancel: CancelToken());
      final serviceFuture = container
          .read(libraryBrowseServiceProvider(SourceKind.subsonic))
          .albums('sub-1', cancel: CancelToken());
      await pumpEventQueue();

      expect(oldCalls, 1);
      expect(newCalls, 0);
      expect(oldTokens.single.isCancelled, isFalse);
      expect(independentToken?.isCancelled, isFalse);

      // Switch viewed account to sub-2 without loading B first.
      await container
          .read(cloudAccountPrefsProvider.notifier)
          .select(SourceKind.subsonic, 'sub-2');
      await pumpEventQueue();

      expect(independentToken?.isCancelled, isTrue);
      expect(oldTokens.single.isCancelled, isTrue);

      // Complete sub-1 late after switching to sub-2.
      independentPending.complete(const Ok('late-a'));
      oldPending.complete(
        Ok(BrowsePage(items: [_album('sub-1', 'stale', 'Stale')])),
      );
      expect(
        await independentFuture,
        isA<BrowseFailure<String>>().having(
          (f) => f.error.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      );
      expect(
        await serviceFuture,
        isA<BrowseFailure<BrowsePage<CloudAlbumCard>>>().having(
          (f) => f.error.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      );
      // No stale cache entry written for sub-1.
      expect(
        container
            .read(browseSessionCacheProvider)
            .lengthOf(LibraryBrowseService.cacheKind),
        0,
      );

      // Now subscribe to B's page: only B loads.
      final sub = container.listen(
        cloudAlbumsProvider(SourceKind.subsonic),
        (_, _) {},
      );
      addTearDown(sub.close);
      await pumpEventQueue();

      expect(oldCalls, 1);
      expect(newCalls, 1);
      final state = container.read(cloudAlbumsProvider(SourceKind.subsonic));
      expect(state.accountUid, 'sub-2');
      expect(state.items.map((a) => a.id), ['a-new']);
    });
  });

  group('FolderBrowseController', () {
    test(
      'trail open and back keeps folder ids, names and library cover state',
      () async {
        final fake = FakeCloudBrowse(
          onLevel: (folderId, pageToken, cancel) async {
            return switch (folderId) {
              null => const Ok(
                FolderBrowsePage(
                  folders: [
                    CloudFolder(id: 'id-albums', name: 'Albums'),
                    CloudFolder(id: 'id-misc', name: 'Misc'),
                  ],
                  files: [],
                ),
              ),
              'id-albums' => const Ok(
                FolderBrowsePage(
                  folders: [CloudFolder(id: 'id-rock', name: 'Rock')],
                  files: [],
                ),
              ),
              'id-rock' => Ok(
                FolderBrowsePage(
                  folders: const [],
                  files: [_song('dav-1', 'Albums/Rock/Track.flac', 'Track')],
                ),
              ),
              _ => const Ok(FolderBrowsePage(folders: [], files: [])),
            };
          },
        );
        final touched = <String>[];
        final container = createContainer(
          accounts: [_account('dav-1', SourceKind.webdav)],
          adapters: {'dav-1': fake},
          liveFolderKeys: {
            'dav-1': {'id-albums'},
          },
          touchedUids: touched,
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        await pumpEventQueue();

        final sub = container.listen(
          folderBrowseControllerProvider(SourceKind.webdav),
          (_, _) {},
        );
        addTearDown(sub.close);
        await pumpEventQueue();

        // Root opens directly without touching the account.
        var state = container.read(
          folderBrowseControllerProvider(SourceKind.webdav),
        );
        expect(state.trail, isEmpty);
        expect(state.canGoBack, isFalse);
        expect(state.folders.map((f) => f.folder.id), ['id-albums', 'id-misc']);
        expect(state.folders[0].cover, isA<InLibrary>());
        expect(state.folders[1].cover, isA<NoCover>());
        expect(touched, isEmpty);

        // Open Albums -> child Rock inherits library cover via trail id.
        final ctrl = container.read(
          folderBrowseControllerProvider(SourceKind.webdav).notifier,
        );
        await ctrl.open(state.folders[0].folder);
        state = container.read(
          folderBrowseControllerProvider(SourceKind.webdav),
        );
        expect(state.trail, const [
          FolderTrailEntry(id: 'id-albums', name: 'Albums'),
        ]);
        expect(state.canGoBack, isTrue);
        expect(state.folders.single.folder.id, 'id-rock');
        expect(state.folders.single.cover, isA<InLibraryVia>());
        expect((state.folders.single.cover as InLibraryVia).key, 'id-albums');
        expect(touched, ['dav-1']);

        // Open Rock -> trail has both ids and names.
        await ctrl.open(state.folders.single.folder);
        state = container.read(
          folderBrowseControllerProvider(SourceKind.webdav),
        );
        expect(state.trail, const [
          FolderTrailEntry(id: 'id-albums', name: 'Albums'),
          FolderTrailEntry(id: 'id-rock', name: 'Rock'),
        ]);
        expect(state.files.single.item.locator, 'Albums/Rock/Track.flac');

        // Back -> returns to Albums with preserved name & id.
        expect(await ctrl.back(), isTrue);
        state = container.read(
          folderBrowseControllerProvider(SourceKind.webdav),
        );
        expect(state.trail, const [
          FolderTrailEntry(id: 'id-albums', name: 'Albums'),
        ]);
        expect(state.folders.single.folder.id, 'id-rock');

        // Back again -> returns to root; another back returns false.
        expect(await ctrl.back(), isTrue);
        state = container.read(
          folderBrowseControllerProvider(SourceKind.webdav),
        );
        expect(state.trail, isEmpty);
        expect(await ctrl.back(), isFalse);
      },
    );

    test('loadMore appends next page folders and files', () async {
      final fake = FakeCloudBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          if (pageToken == null) {
            return Ok(
              FolderBrowsePage(
                folders: const [CloudFolder(id: 'f1', name: 'Folder 1')],
                files: [_song('dav-1', 'song1.mp3', 'Song 1')],
                nextPageToken: 'p2',
              ),
            );
          }
          if (pageToken == 'p2') {
            return Ok(
              FolderBrowsePage(
                folders: const [CloudFolder(id: 'f2', name: 'Folder 2')],
                files: [_song('dav-1', 'song2.mp3', 'Song 2')],
              ),
            );
          }
          return const Ok(FolderBrowsePage(folders: [], files: []));
        },
      );
      final container = createContainer(
        accounts: [_account('dav-1', SourceKind.webdav)],
        adapters: {'dav-1': fake},
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();

      final sub = container.listen(
        folderBrowseControllerProvider(SourceKind.webdav),
        (_, _) {},
      );
      addTearDown(sub.close);
      await pumpEventQueue();

      var state = container.read(
        folderBrowseControllerProvider(SourceKind.webdav),
      );
      expect(state.hasMore, isTrue);
      expect(state.folders.map((f) => f.folder.id), ['f1']);
      expect(state.files.map((f) => f.item.locator), ['song1.mp3']);

      await container
          .read(folderBrowseControllerProvider(SourceKind.webdav).notifier)
          .loadMore();

      state = container.read(folderBrowseControllerProvider(SourceKind.webdav));
      expect(state.hasMore, isFalse);
      expect(state.folders.map((f) => f.folder.id), ['f1', 'f2']);
      expect(state.files.map((f) => f.item.locator), [
        'song1.mp3',
        'song2.mp3',
      ]);
    });

    test('held folder loadMore cancelled by back or disposal writes no state, session index or cache', () async {
      final loadMoreGate = Completer<Result<FolderBrowsePage, SourceError>>();
      CancelToken? loadMoreToken;
      final fake = FakeCloudBrowse(
        onLevel: (folderId, pageToken, cancel) {
          if (folderId == null) {
            return Future.value(
              const Ok(
                FolderBrowsePage(
                  folders: [CloudFolder(id: 'sub-dir', name: 'Sub')],
                  files: [],
                ),
              ),
            );
          }
          if (pageToken == null) {
            return Future.value(
              Ok(
                FolderBrowsePage(
                  folders: const [CloudFolder(id: 'f1', name: 'First')],
                  files: [_song('dav-1', 'sub/1.flac', 'One')],
                  nextPageToken: 'p2',
                ),
              ),
            );
          }
          loadMoreToken = cancel;
          return loadMoreGate.future;
        },
      );
      final container = createContainer(
        accounts: [_account('dav-1', SourceKind.webdav)],
        adapters: {'dav-1': fake},
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();

      final sub = container.listen(
        folderBrowseControllerProvider(SourceKind.webdav),
        (_, _) {},
      );
      await pumpEventQueue();

      final ctrl = container.read(
        folderBrowseControllerProvider(SourceKind.webdav).notifier,
      );
      await ctrl.open(const CloudFolder(id: 'sub-dir', name: 'Sub'));
      final moreFuture = ctrl.loadMore();
      await pumpEventQueue();
      expect(loadMoreToken?.isCancelled, isFalse);

      // Navigate back while loadMore is pending.
      expect(await ctrl.back(), isTrue);
      expect(loadMoreToken?.isCancelled, isTrue);

      // Resolve loadMore late.
      loadMoreGate.complete(
        Ok(
          FolderBrowsePage(
            folders: const [CloudFolder(id: 'late-f', name: 'Late')],
            files: [_song('dav-1', 'sub/late.flac', 'Late')],
          ),
        ),
      );
      await moreFuture;
      await pumpEventQueue();

      // State stays at root, session index has no late entries, cache has no p2.
      final state = container.read(
        folderBrowseControllerProvider(SourceKind.webdav),
      );
      expect(state.trail, isEmpty);
      final session = container.read(folderSessionEntriesProvider);
      expect(
        session.foldersOf('dav-1').map((f) => f.folder.id),
        isNot(contains('late-f')),
      );
      expect(
        session.filesOf('dav-1').map((f) => f.item.locator),
        isNot(contains('sub/late.flac')),
      );
      expect(
        container.read(browseSessionCacheProvider).get<FolderBrowsePage>(
          FolderBrowseService.cacheKind,
          'dav-1',
          (folderId: 'sub-dir', pageToken: 'p2'),
        ),
        isNull,
      );

      // Repeat with last-listener disposal.
      final disposeGate = Completer<Result<FolderBrowsePage, SourceError>>();
      CancelToken? disposeToken;
      final fake2 = FakeCloudBrowse(
        onLevel: (folderId, pageToken, cancel) {
          if (pageToken == null) {
            return Future.value(
              Ok(
                FolderBrowsePage(
                  folders: const [CloudFolder(id: 'f1', name: 'First')],
                  files: const [],
                  nextPageToken: 'p2',
                ),
              ),
            );
          }
          disposeToken = cancel;
          return disposeGate.future;
        },
      );
      sub.close();
      final container2 = createContainer(
        accounts: [_account('dav-1', SourceKind.webdav)],
        adapters: {'dav-1': fake2},
      );
      container2.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();
      final sub2 = container2.listen(
        folderBrowseControllerProvider(SourceKind.webdav),
        (_, _) {},
      );
      await pumpEventQueue();
      final more2 = container2
          .read(folderBrowseControllerProvider(SourceKind.webdav).notifier)
          .loadMore();
      await pumpEventQueue();
      expect(disposeToken?.isCancelled, isFalse);

      sub2.close();
      await pumpEventQueue();
      expect(disposeToken?.isCancelled, isTrue);

      disposeGate.complete(
        Ok(
          FolderBrowsePage(
            folders: const [CloudFolder(id: 'late-2', name: 'Late 2')],
            files: [_song('dav-1', 'late-2.flac', 'Late 2')],
          ),
        ),
      );
      await more2;
      await pumpEventQueue();

      expect(
        container2
            .read(folderSessionEntriesProvider)
            .foldersOf('dav-1')
            .map((f) => f.folder.id),
        isNot(contains('late-2')),
      );
      expect(
        container2.read(browseSessionCacheProvider).get<FolderBrowsePage>(
          FolderBrowseService.cacheKind,
          'dav-1',
          (folderId: null, pageToken: 'p2'),
        ),
        isNull,
      );
    });

    test('refreshing a folder replaces its parent entries in FolderSessionEntries and drops removed files and subtrees', () async {
      var includeRemoved = true;
      final fake = FakeCloudBrowse(
        supportsServerSearch: false,
        onLevel: (folderId, pageToken, cancel) async {
          if (folderId == null) {
            return Ok(
              FolderBrowsePage(
                folders: [
                  const CloudFolder(id: 'keep-dir', name: 'KeepDir'),
                  if (includeRemoved)
                    const CloudFolder(id: 'gone-dir', name: 'GoneDir'),
                ],
                files: [
                  _song('dav-1', 'keep.flac', 'Keep Song'),
                  if (includeRemoved)
                    _song('dav-1', 'removed.flac', 'Removed Song'),
                ],
              ),
            );
          }
          if (folderId == 'gone-dir') {
            return Ok(
              FolderBrowsePage(
                folders: const [],
                files: [_song('dav-1', 'gone-dir/nested.flac', 'Nested')],
              ),
            );
          }
          return const Ok(FolderBrowsePage(folders: [], files: []));
        },
      );
      final container = createContainer(
        accounts: [_account('dav-1', SourceKind.webdav)],
        adapters: {'dav-1': fake},
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();
      final sub = container.listen(
        folderBrowseControllerProvider(SourceKind.webdav),
        (_, _) {},
      );
      addTearDown(sub.close);
      await pumpEventQueue();

      final ctrl = container.read(
        folderBrowseControllerProvider(SourceKind.webdav).notifier,
      );
      // Visit gone-dir so its nested file is indexed too.
      await ctrl.open(const CloudFolder(id: 'gone-dir', name: 'GoneDir'));
      await ctrl.back();

      final session = container.read(folderSessionEntriesProvider);
      expect(
        session.filesOf('dav-1').map((f) => f.item.locator),
        containsAll(['keep.flac', 'removed.flac', 'gone-dir/nested.flac']),
      );

      // Server removes removed.flac and gone-dir; refresh root.
      includeRemoved = false;
      await ctrl.refresh();

      expect(session.filesOf('dav-1').map((f) => f.item.locator).toList(), [
        'keep.flac',
      ]);
      expect(session.foldersOf('dav-1').map((f) => f.folder.id).toList(), [
        'keep-dir',
      ]);
    });

    test('gated live-key lookup on a warmed folder during container teardown performs zero late touches and throws no error', () async {
      Completer<Set<String>>? gate;
      final touched = <String>[];
      final fake = FakeCloudBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          if (folderId == null) {
            return const Ok(
              FolderBrowsePage(
                folders: [CloudFolder(id: 'Albums', name: 'Albums')],
                files: [],
              ),
            );
          }
          return const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'Rock', name: 'Rock')],
              files: [],
            ),
          );
        },
      );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          networkCostProvider.overrideWithValue(networkCost),
          cloudAccountsProvider.overrideWith(
            (ref) => Stream.value([_account('dav-1', SourceKind.webdav)]),
          ),
          cloudAccountPrefsProvider.overrideWith(_TestPrefsNotifier.new),
          cloudBrowseLookupProvider.overrideWithValue((uid) async => fake),
          cloudBrowseAuthProvider.overrideWithValue((
            isNeedsLogin: (_) => false,
            reportAuthFailed: (_) {},
          )),
          cloudBrowseTouchProvider.overrideWithValue((uid) async {
            touched.add(uid);
          }),
          liveLibraryFolderKeysProvider.overrideWithValue(
            (uid) => gate?.future ?? Future.value(const <String>{}),
          ),
        ],
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();
      final sub = container.listen(
        folderBrowseControllerProvider(SourceKind.webdav),
        (_, _) {},
      );
      await pumpEventQueue();

      final ctrl = container.read(
        folderBrowseControllerProvider(SourceKind.webdav).notifier,
      );
      // Warm 'Albums' folder in cache and return to root.
      await ctrl.open(const CloudFolder(id: 'Albums', name: 'Albums'));
      expect(touched, ['dav-1']);
      touched.clear();
      await ctrl.back();

      // Pause live-key lookup while reopening warmed 'Albums', then dispose container.
      gate = Completer<Set<String>>();
      final openFuture = ctrl.open(
        const CloudFolder(id: 'Albums', name: 'Albums'),
      );
      await pumpEventQueue();

      sub.close();
      container.dispose();
      gate.complete(const {'Albums'});
      await openFuture;
      await pumpEventQueue();

      expect(touched, isEmpty);
    });
  });

  group('CloudBrowseCoverProvider and local library artwork', () {
    test('rejects stale uid, cancels on account switch or disposal, never caches late bytes/null, and reports 401 while keeping transient errors retryable', () async {
      final bytesGate = Completer<Result<Uint8List?, SourceError>>();
      final nullGate = Completer<Result<Uint8List?, SourceError>>();
      final lookupGate = Completer<Object?>();
      final reported = <String>[];
      final needsLogin = <String>{};
      var coverCalls = 0;
      var transientCount = 0;
      CancelToken? activeCoverToken;

      final fakeA = FakeCloudBrowse(
        onCover: (ref, size, cancel) {
          coverCalls++;
          activeCoverToken = cancel;
          if (ref == 'delayed-bytes') return bytesGate.future;
          if (ref == 'delayed-null') return nullGate.future;
          if (ref == 'err-401') {
            return Future.value(
              const Err(
                SourceError(SourceErrorKind.authFailed, statusCode: 401),
              ),
            );
          }
          if (ref == 'err-500') {
            transientCount++;
            if (transientCount == 1) {
              return Future.value(
                const Err(
                  SourceError(SourceErrorKind.protocol, statusCode: 500),
                ),
              );
            }
            return Future.value(Ok(Uint8List.fromList([0xFF, 0xD8, 0xEE])));
          }
          return Future.value(Ok(Uint8List.fromList([0xFF, 0xD8, 0xAA])));
        },
      );
      final fakeB = FakeCloudBrowse(
        onCover: (_, _, _) async =>
            Ok(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47])),
      );

      var gateNextLookup = false;
      final container = createContainer(
        accounts: [
          _account('sub-1', SourceKind.subsonic, addedAt: 2),
          _account('sub-2', SourceKind.subsonic, addedAt: 1),
        ],
        lookupOverride: (uid) {
          if (gateNextLookup) {
            gateNextLookup = false;
            return lookupGate.future;
          }
          return Future.value(uid == 'sub-1' ? fakeA : fakeB);
        },
        initialPrefs: const CloudAccountPrefs(
          view: {SourceKind.subsonic: 'sub-1'},
        ),
        needsLoginUids: needsLogin,
        reportedAuthFailed: reported,
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();

      // 1. Stale uid ('sub-2' while 'sub-1' is viewed) returns null with 0 calls.
      final staleReq = const CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-2',
        coverRef: 'any',
        cardPx: 120,
      );
      expect(
        await container.read(cloudBrowseCoverProvider(staleReq).future),
        isNull,
      );
      expect(coverCalls, 0);

      // 2. Held subscription for A while switching to B:
      //    (a) delayed lookup does not start A's fetch after switch;
      //    (b) delayed bytes and delayed null do not write cache or no-cover.
      gateNextLookup = true;
      final lookupReq = const CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        coverRef: 'delayed-lookup',
        cardPx: 120,
      );
      final bytesReq = const CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        coverRef: 'delayed-bytes',
        cardPx: 120,
      );
      final nullReq = const CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        coverRef: 'delayed-null',
        cardPx: 120,
      );
      final sLookup = container.listen(
        cloudBrowseCoverProvider(lookupReq),
        (_, _) {},
      );
      final sBytes = container.listen(
        cloudBrowseCoverProvider(bytesReq),
        (_, _) {},
      );
      final sNull = container.listen(
        cloudBrowseCoverProvider(nullReq),
        (_, _) {},
      );
      addTearDown(sLookup.close);
      addTearDown(sBytes.close);
      addTearDown(sNull.close);
      await pumpEventQueue();
      expect(coverCalls, 2); // delayed-bytes + delayed-null only

      await container
          .read(cloudAccountPrefsProvider.notifier)
          .select(SourceKind.subsonic, 'sub-2');
      await pumpEventQueue();

      lookupGate.complete(fakeA);
      bytesGate.complete(Ok(Uint8List.fromList([0xFF, 0xD8, 0x01])));
      nullGate.complete(const Ok(null));
      await pumpEventQueue();

      // Delayed lookup did not invoke cover for A; cache has neither bytes nor no-cover.
      expect(coverCalls, 2);
      final coverCache = container.read(browseCoverCacheProvider);
      expect(coverCache.get('sub-1', 'delayed-bytes', 300), isNull);
      expect(coverCache.hasNoCover('sub-1', 'delayed-null'), isFalse);

      // Switch back to sub-1: transient 500 stays retryable.
      await container
          .read(cloudAccountPrefsProvider.notifier)
          .select(SourceKind.subsonic, 'sub-1');
      await pumpEventQueue();

      final flakyReq = const CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        coverRef: 'err-500',
        cardPx: 120,
      );
      expect(
        await container.read(cloudBrowseCoverProvider(flakyReq).future),
        isNull,
      );
      expect(coverCache.hasNoCover('sub-1', 'err-500'), isFalse);
      container.invalidate(cloudBrowseCoverProvider(flakyReq));
      expect(await container.read(cloudBrowseCoverProvider(flakyReq).future), [
        0xFF,
        0xD8,
        0xEE,
      ]);

      // 3. Disposing a cover subscription cancels its token and blocks late writes.
      final disposeBytesGate = Completer<Result<Uint8List?, SourceError>>();
      CancelToken? disposeToken;
      final fakeDispose = FakeCloudBrowse(
        onCover: (_, _, cancel) {
          disposeToken = cancel;
          return disposeBytesGate.future;
        },
      );
      final container2 = createContainer(
        accounts: [_account('sub-1', SourceKind.subsonic)],
        adapters: {'sub-1': fakeDispose},
      );
      container2.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();
      final dispReq = const CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        coverRef: 'disposed-ref',
        cardPx: 120,
      );
      final dispSub = container2.listen(
        cloudBrowseCoverProvider(dispReq),
        (_, _) {},
      );
      await pumpEventQueue();
      expect(disposeToken?.isCancelled, isFalse);
      dispSub.close();
      await pumpEventQueue();
      expect(disposeToken?.isCancelled, isTrue);
      disposeBytesGate.complete(Ok(Uint8List.fromList([0xFF, 0xD8, 0x77])));
      await pumpEventQueue();
      expect(
        container2
            .read(browseCoverCacheProvider)
            .get('sub-1', 'disposed-ref', 300),
        isNull,
      );

      // 4. 401 reports authFailed and blocks subsequent requests (needsLogin).
      final authReq = const CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        coverRef: 'err-401',
        cardPx: 120,
      );
      expect(
        await container.read(cloudBrowseCoverProvider(authReq).future),
        isNull,
      );
      expect(reported, ['sub-1']);
      expect(needsLogin, contains('sub-1'));
      expect(coverCache.hasNoCover('sub-1', 'err-401'), isFalse);

      final callsBefore = coverCalls;
      final blockedReq = const CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        coverRef: 'after-401',
        cardPx: 120,
      );
      expect(
        await container.read(cloudBrowseCoverProvider(blockedReq).future),
        isNull,
      );
      expect(coverCalls, callsBefore);
      expect(activeCoverToken, isNotNull);
    });

    test('uses account-scoped local library artwork before remote fallback with zero requests even offline', () async {
      final tempDir = await Directory.systemTemp.createTemp('browse-cov-');
      addTearDown(() => tempDir.delete(recursive: true));
      final paths = _TestAppPaths(tempDir);
      await paths.ensureCreated();

      const coverKey1 = 'aa/0123456789abcdef0123456789abcdef';
      const coverKey2 = 'bb/fedcba9876543210fedcba9876543210';
      final bytes1 = Uint8List.fromList([0xFF, 0xD8, 0x11, 0x22]);
      final bytes2 = Uint8List.fromList([0xFF, 0xD8, 0x33, 0x44]);

      final thumb1 = songCoverThumb(paths.cacheDir.path, coverKey1);
      await thumb1.parent.create(recursive: true);
      await thumb1.writeAsBytes(bytes1);
      final full2 = songCoverFull(paths.cacheDir.path, coverKey2);
      await full2.parent.create(recursive: true);
      await full2.writeAsBytes(bytes2);

      final src1 = await addSource(
        db,
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        name: 'Sub 1',
      );
      await addMount(db, src1, root: 'https://s1.example');
      final src2 = await addSource(
        db,
        kind: SourceKind.subsonic,
        uid: 'sub-2',
        name: 'Sub 2',
      );
      await addMount(db, src2, root: 'https://s2.example');

      // Seed track on sub-1 with cover_key + cover_src + album keys.
      final trackId1 = await db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              uid: 't-sub1-1',
              sourceId: src1,
              locator: 'song-loc-1',
              relPath: '',
              title: 'Track 1',
              album: const Value('Divide'),
              albumArtist: const Value('Ed Sheeran'),
              albumTitleKey: Value(groupKey('Divide')),
              albumArtistKey: Value(groupKey('Ed Sheeran')),
              coverKey: const Value(coverKey1),
              addedAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.trackDetails)
          .insert(
            TrackDetailsCompanion.insert(
              trackId: Value(trackId1),
              coverSrc: const Value('al-cover-1'),
            ),
          );

      // Seed track on sub-2 ONLY (must not satisfy sub-1 lookup).
      await db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              uid: 't-sub2-1',
              sourceId: src2,
              locator: 'other-account-loc',
              relPath: '',
              title: 'Other Track',
              album: const Value('Other Album'),
              albumTitleKey: Value(groupKey('Other Album')),
              coverKey: const Value(coverKey2),
              addedAt: 1000,
              updatedAt: 1000,
            ),
          );

      var remoteCalls = 0;
      final fake = FakeCloudBrowse(
        onCover: (_, _, _) async {
          remoteCalls++;
          return Ok(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]));
        },
      );
      final container = createContainer(
        accounts: [
          _account('sub-1', SourceKind.subsonic, addedAt: 2),
          _account('sub-2', SourceKind.subsonic, addedAt: 1),
        ],
        adapters: {'sub-1': fake, 'sub-2': fake},
        initialPrefs: const CloudAccountPrefs(
          view: {SourceKind.subsonic: 'sub-1'},
        ),
        appPaths: paths,
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();

      Future<Uint8List?> readCover(CloudBrowseCoverRequest request) async {
        final sub = container.listen(
          cloudBrowseCoverProvider(request),
          (_, _) {},
        );
        try {
          return await container.read(cloudBrowseCoverProvider(request).future);
        } finally {
          sub.close();
        }
      }

      // Go offline to prove local artwork works offline with 0 remote calls.
      networkCost.setLevel(NetworkCostLevel.offline);

      // (a) Direct localCoverKey with blank coverRef.
      expect(
        await readCover(
          const CloudBrowseCoverRequest(
            kind: SourceKind.subsonic,
            uid: 'sub-1',
            cardPx: 100,
            coverRef: null,
            localCoverKey: coverKey1,
          ),
        ),
        bytes1,
      );

      // (b) Known track locators with blank coverRef.
      expect(
        await readCover(
          const CloudBrowseCoverRequest(
            kind: SourceKind.subsonic,
            uid: 'sub-1',
            cardPx: 100,
            coverRef: '',
            trackLocators: ['song-loc-1'],
          ),
        ),
        bytes1,
      );

      // (c) Account-scoped coverRef matching track_details.cover_src.
      expect(
        await readCover(
          const CloudBrowseCoverRequest(
            kind: SourceKind.subsonic,
            uid: 'sub-1',
            cardPx: 100,
            coverRef: 'al-cover-1',
          ),
        ),
        bytes1,
      );

      // (d) Account-scoped album title + artist with blank coverRef.
      expect(
        await readCover(
          const CloudBrowseCoverRequest(
            kind: SourceKind.subsonic,
            uid: 'sub-1',
            cardPx: 100,
            albumTitle: 'Divide',
            albumArtist: 'Ed Sheeran',
          ),
        ),
        bytes1,
      );
      expect(remoteCalls, 0);

      // (e) Account isolation: sub-2's track does NOT match sub-1.
      expect(
        await readCover(
          const CloudBrowseCoverRequest(
            kind: SourceKind.subsonic,
            uid: 'sub-1',
            cardPx: 200,
            trackLocators: ['other-account-loc'],
            albumTitle: 'Other Album',
          ),
        ),
        isNull,
      );
      expect(remoteCalls, 0);
    });
  });

  group(
    'Detail refresh, controller error handling, disposal guards and pruning',
    () {
      test('detail providers refresh invalidates service cache key and fetches changed detail for same id', () async {
        var version = 1;
        final fake = FakeCloudBrowse(
          onAlbum: (id, cancel) async => Ok(
            CloudAlbumDetail(
              album: _album('sub-1', id, 'Album v$version'),
              songs: [_song('sub-1', 's-$version', 'Song v$version')],
            ),
          ),
          onArtist: (id, cancel) async => Ok(
            CloudArtistDetail(
              artist: CloudArtistCard(
                accountUid: 'sub-1',
                id: id,
                name: 'Artist v$version',
              ),
              albums: const [],
            ),
          ),
          onPlaylist: (id, cancel) async => Ok(
            CloudPlaylistDetail(
              playlist: CloudPlaylistCard(
                accountUid: 'sub-1',
                id: id,
                name: 'Playlist v$version',
              ),
              songs: const [],
            ),
          ),
        );
        final container = createContainer(
          accounts: [_account('sub-1', SourceKind.subsonic)],
          adapters: {'sub-1': fake},
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        await pumpEventQueue();

        const albumArg = (kind: SourceKind.subsonic, id: 'id-1');
        final albumSub = container.listen(
          cloudAlbumDetailProvider(albumArg),
          (_, _) {},
        );
        addTearDown(albumSub.close);
        final firstAlbum = await container.read(
          cloudAlbumDetailProvider(albumArg).future,
        );
        expect(
          (firstAlbum as BrowseItems<CloudAlbumDetail>).value.album.title,
          'Album v1',
        );

        version = 2;
        await container
            .read(cloudAlbumDetailProvider(albumArg).notifier)
            .refresh();
        final refreshedAlbum = container
            .read(cloudAlbumDetailProvider(albumArg))
            .requireValue;
        expect(
          (refreshedAlbum as BrowseItems<CloudAlbumDetail>).value.album.title,
          'Album v2',
        );

        const artistArg = (kind: SourceKind.subsonic, id: 'ar-1');
        final artistSub = container.listen(
          cloudArtistDetailProvider(artistArg),
          (_, _) {},
        );
        addTearDown(artistSub.close);
        final firstArtist = await container.read(
          cloudArtistDetailProvider(artistArg).future,
        );
        expect(
          (firstArtist as BrowseItems<CloudArtistDetail>).value.artist.name,
          'Artist v2',
        );

        version = 3;
        await container
            .read(cloudArtistDetailProvider(artistArg).notifier)
            .refresh();
        final refreshedArtist = container
            .read(cloudArtistDetailProvider(artistArg))
            .requireValue;
        expect(
          (refreshedArtist as BrowseItems<CloudArtistDetail>).value.artist.name,
          'Artist v3',
        );

        const playlistArg = (kind: SourceKind.subsonic, id: 'pl-1');
        final playlistSub = container.listen(
          cloudPlaylistDetailProvider(playlistArg),
          (_, _) {},
        );
        addTearDown(playlistSub.close);
        final firstPlaylist = await container.read(
          cloudPlaylistDetailProvider(playlistArg).future,
        );
        expect(
          (firstPlaylist as BrowseItems<CloudPlaylistDetail>)
              .value
              .playlist
              .name,
          'Playlist v3',
        );

        version = 4;
        await container
            .read(cloudPlaylistDetailProvider(playlistArg).notifier)
            .refresh();
        final refreshedPlaylist = container
            .read(cloudPlaylistDetailProvider(playlistArg))
            .requireValue;
        expect(
          (refreshedPlaylist as BrowseItems<CloudPlaylistDetail>)
              .value
              .playlist
              .name,
          'Playlist v4',
        );
      });

      test('production lookup maps removed account StateError to notFound and restore authFailed to authFailed', () async {
        // Account 'sub-missing' is in cloudAccountsProvider stream but absent
        // from DB so CloudAccountsQuery.live throws StateError.
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            networkCostProvider.overrideWithValue(networkCost),
            cloudAccountsProvider.overrideWith(
              (ref) =>
                  Stream.value([_account('sub-missing', SourceKind.subsonic)]),
            ),
            cloudAccountPrefsProvider.overrideWith(_TestPrefsNotifier.new),
            cloudBrowseAuthProvider.overrideWithValue((
              isNeedsLogin: (_) => false,
              reportAuthFailed: (_) {},
            )),
            cloudBrowseTouchProvider.overrideWithValue((_) async {}),
            cloudStorageProvider('sub-missing').overrideWith(
              (ref) => Future<StorageProvider>.error(
                StateError('Unknown cloud account'),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(cloudAccountsProvider, (_, _) {});
        await pumpEventQueue();

        final sub = container.listen(
          cloudAlbumsProvider(SourceKind.subsonic),
          (_, _) {},
        );
        addTearDown(sub.close);
        await pumpEventQueue();

        final state = container.read(cloudAlbumsProvider(SourceKind.subsonic));
        expect(state.loading, isFalse);
        expect(state.error?.kind, SourceErrorKind.notFound);

        // Restore throwing SourceError(authFailed) reports authFailed.
        final reported = <String>[];
        final container2 = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            networkCostProvider.overrideWithValue(networkCost),
            cloudAccountsProvider.overrideWith(
              (ref) =>
                  Stream.value([_account('sub-auth', SourceKind.subsonic)]),
            ),
            cloudAccountPrefsProvider.overrideWith(_TestPrefsNotifier.new),
            cloudBrowseAuthProvider.overrideWithValue((
              isNeedsLogin: (_) => false,
              reportAuthFailed: reported.add,
            )),
            cloudBrowseTouchProvider.overrideWithValue((_) async {}),
            cloudStorageProvider('sub-auth').overrideWith(
              (ref) => Future<StorageProvider>.error(
                const SourceError(SourceErrorKind.authFailed),
              ),
            ),
          ],
        );
        addTearDown(container2.dispose);
        container2.listen(cloudAccountsProvider, (_, _) {});
        await pumpEventQueue();

        final sub2 = container2.listen(
          cloudAlbumsProvider(SourceKind.subsonic),
          (_, _) {},
        );
        addTearDown(sub2.close);
        await pumpEventQueue();

        final state2 = container2.read(
          cloudAlbumsProvider(SourceKind.subsonic),
        );
        expect(state2.loading, isFalse);
        expect(state2.error?.kind, SourceErrorKind.authFailed);
        expect(reported, ['sub-auth']);
      });

      test('thrown lookup and decoration errors before and after disposal never stick loading or throw uncaught', () async {
        // 1. Paged list initial load throws, then recovers; loadMore throws.
        var failLookup = true;
        var failLoadMore = false;
        final fake = FakeCloudBrowse(
          onAlbums: (pageToken, cancel) async {
            if (pageToken == null) {
              return Ok(
                BrowsePage(
                  items: [_album('sub-1', 'a1', 'One')],
                  nextPageToken: 'p2',
                ),
              );
            }
            if (failLoadMore) throw Exception('boom on loadMore');
            return Ok(BrowsePage(items: [_album('sub-1', 'a2', 'Two')]));
          },
        );
        final container = createContainer(
          accounts: [_account('sub-1', SourceKind.subsonic)],
          lookupOverride: (uid) async {
            if (failLookup) throw Exception('lookup exploded');
            return fake;
          },
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        await pumpEventQueue();

        final listSub = container.listen(
          cloudAlbumsProvider(SourceKind.subsonic),
          (_, _) {},
        );
        addTearDown(listSub.close);
        await pumpEventQueue();

        var listState = container.read(
          cloudAlbumsProvider(SourceKind.subsonic),
        );
        expect(listState.loading, isFalse);
        expect(listState.error?.kind, SourceErrorKind.protocol);

        // Refresh succeeds once lookup recovers.
        failLookup = false;
        await container
            .read(cloudAlbumsProvider(SourceKind.subsonic).notifier)
            .refresh();
        listState = container.read(cloudAlbumsProvider(SourceKind.subsonic));
        expect(listState.loading, isFalse);
        expect(listState.items.map((a) => a.id), ['a1']);

        // loadMore throws -> clears loadingMore, preserves items, sets error.
        failLoadMore = true;
        await container
            .read(cloudAlbumsProvider(SourceKind.subsonic).notifier)
            .loadMore();
        listState = container.read(cloudAlbumsProvider(SourceKind.subsonic));
        expect(listState.loadingMore, isFalse);
        expect(listState.items.map((a) => a.id), ['a1']);
        expect(listState.error?.kind, SourceErrorKind.protocol);

        // 2. Folder decoration throwing liveLibraryFolderKeys clears loading.
        final davFake = FakeCloudBrowse(
          onLevel: (_, _, _) async => const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'f1', name: 'One')],
              files: [],
            ),
          ),
        );
        final folderContainer = createContainer(
          accounts: [_account('dav-1', SourceKind.webdav)],
          adapters: {'dav-1': davFake},
          liveFolderKeysLookup: (_) =>
              Future<Set<String>>.error(Exception('db error in decoration')),
        );
        folderContainer.listen(cloudAccountsProvider, (_, _) {});
        await pumpEventQueue();

        final folderSub = folderContainer.listen(
          folderBrowseControllerProvider(SourceKind.webdav),
          (_, _) {},
        );
        addTearDown(folderSub.close);
        await pumpEventQueue();

        final folderState = folderContainer.read(
          folderBrowseControllerProvider(SourceKind.webdav),
        );
        expect(folderState.loading, isFalse);
        expect(folderState.error?.kind, SourceErrorKind.protocol);

        // 3. Thrown error AFTER disposal is consumed silently with no state/ref touch.
        final lateErrorGate = Completer<Object?>();
        final disposeContainer = createContainer(
          accounts: [_account('sub-1', SourceKind.subsonic)],
          lookupOverride: (_) => lateErrorGate.future,
        );
        disposeContainer.listen(cloudAccountsProvider, (_, _) {});
        await pumpEventQueue();

        final dispSub = disposeContainer.listen(
          cloudAlbumsProvider(SourceKind.subsonic),
          (_, _) {},
        );
        await pumpEventQueue();
        dispSub.close();
        await pumpEventQueue();

        lateErrorGate.completeError(Exception('late error after dispose'));
        await pumpEventQueue();
      });

      testWidgets(
        'search initial and loadMore, folder loadMore, and detail refresh catch thrown errors without sticking loading',
        (tester) async {
          var throwSearch = true;
          var throwSearchMore = false;
          final fake = FakeCloudBrowse(
            onLibrarySearch: (query, pageToken, cancel) async {
              if (pageToken == null) {
                if (throwSearch) throw Exception('search exploded');
                return Ok(
                  CloudLibrarySearchResult(
                    songs: BrowsePage(
                      items: [_song('sub-1', 's1', 'One')],
                      nextPageToken: 'p2',
                    ),
                    albums: const BrowsePage(items: []),
                    artists: const BrowsePage(items: []),
                  ),
                );
              }
              if (throwSearchMore) throw Exception('search more exploded');
              return Ok(
                CloudLibrarySearchResult(
                  songs: BrowsePage(items: [_song('sub-1', 's2', 'Two')]),
                  albums: const BrowsePage(items: []),
                  artists: const BrowsePage(items: []),
                ),
              );
            },
            onLevel: (folderId, pageToken, cancel) async {
              if (pageToken == null) {
                return const Ok(
                  FolderBrowsePage(
                    folders: [CloudFolder(id: 'f1', name: 'One')],
                    files: [],
                    nextPageToken: 'p2',
                  ),
                );
              }
              throw Exception('folder loadMore exploded');
            },
            onAlbum: (id, cancel) async {
              if (throwSearchMore) throw Exception('detail refresh exploded');
              return Ok(
                CloudAlbumDetail(
                  album: _album('sub-1', id, 'Init'),
                  songs: const [],
                ),
              );
            },
          );
          final container = createContainer(
            accounts: [
              _account('sub-1', SourceKind.subsonic),
              _account('dav-1', SourceKind.webdav),
            ],
            adapters: {'sub-1': fake, 'dav-1': fake},
          );
          container.listen(cloudAccountsProvider, (_, _) {});
          final searchSub = container.listen(
            cloudLibrarySearchProvider(SourceKind.subsonic),
            (_, _) {},
          );
          final folderSub = container.listen(
            folderBrowseControllerProvider(SourceKind.webdav),
            (_, _) {},
          );
          const detailArg = (kind: SourceKind.subsonic, id: 'alb-err');
          final detailSub = container.listen(
            cloudAlbumDetailProvider(detailArg),
            (_, _) {},
          );
          addTearDown(searchSub.close);
          addTearDown(folderSub.close);
          addTearDown(detailSub.close);
          await tester.pump();
          await tester.pump();

          final searchCtrl = container.read(
            cloudLibrarySearchProvider(SourceKind.subsonic).notifier,
          );
          searchCtrl.setQuery('boom');
          await tester.pump(const Duration(milliseconds: 300));
          expect(
            container.read(cloudLibrarySearchProvider(SourceKind.subsonic)),
            isA<CloudSearchFailure>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.protocol,
            ),
          );

          // Recover search, then throw on search loadMore.
          throwSearch = false;
          throwSearchMore = true;
          searchCtrl.setQuery('ok');
          await tester.pump(const Duration(milliseconds: 300));
          expect(
            container.read(cloudLibrarySearchProvider(SourceKind.subsonic)),
            isA<CloudSearchLibraryResults>(),
          );
          await searchCtrl.loadMore();
          expect(
            container.read(cloudLibrarySearchProvider(SourceKind.subsonic)),
            isA<CloudSearchFailure>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.protocol,
            ),
          );

          // Folder loadMore throws -> clears loadingMore, preserves page 1.
          await container
              .read(folderBrowseControllerProvider(SourceKind.webdav).notifier)
              .loadMore();
          final fState = container.read(
            folderBrowseControllerProvider(SourceKind.webdav),
          );
          expect(fState.loadingMore, isFalse);
          expect(fState.folders.map((f) => f.folder.id), ['f1']);
          expect(fState.error?.kind, SourceErrorKind.protocol);

          // Detail refresh throws -> resolves to BrowseFailure(protocol), not loading.
          await container
              .read(cloudAlbumDetailProvider(detailArg).notifier)
              .refresh();
          final dState = container.read(cloudAlbumDetailProvider(detailArg));
          expect(dState.isLoading, isFalse);
          expect(
            dState.value,
            isA<BrowseFailure<CloudAlbumDetail>>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.protocol,
            ),
          );
        },
      );

      test('CloudPagedListController refresh drops downstream pages and deduplicates shifted page boundaries', () async {
        var snapshot = 1;
        final fake = FakeCloudBrowse(
          onAlbums: (pageToken, cancel) async {
            if (snapshot == 1) {
              if (pageToken == null) {
                return Ok(
                  BrowsePage(
                    items: [_album('sub-1', 'A', 'A')],
                    nextPageToken: 'p2',
                  ),
                );
              }
              return Ok(BrowsePage(items: [_album('sub-1', 'B', 'B')]));
            }
            if (pageToken == null) {
              return Ok(
                BrowsePage(
                  items: [_album('sub-1', 'X', 'X'), _album('sub-1', 'A', 'A')],
                  nextPageToken: 'p2',
                ),
              );
            }
            return Ok(
              BrowsePage(
                items: [_album('sub-1', 'A', 'A'), _album('sub-1', 'B', 'B')],
              ),
            );
          },
        );
        final container = createContainer(
          accounts: [_account('sub-1', SourceKind.subsonic)],
          adapters: {'sub-1': fake},
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        await pumpEventQueue();

        final sub = container.listen(
          cloudAlbumsProvider(SourceKind.subsonic),
          (_, _) {},
        );
        addTearDown(sub.close);
        await pumpEventQueue();

        final ctrl = container.read(
          cloudAlbumsProvider(SourceKind.subsonic).notifier,
        );
        await ctrl.loadMore();
        expect(
          container
              .read(cloudAlbumsProvider(SourceKind.subsonic))
              .items
              .map((a) => a.id),
          ['A', 'B'],
        );

        snapshot = 2;
        await ctrl.refresh();
        await ctrl.loadMore();
        expect(
          container
              .read(cloudAlbumsProvider(SourceKind.subsonic))
              .items
              .map((a) => a.id),
          ['X', 'A', 'B'],
        );
      });

      test('retained controller callbacks after autoDispose are safe no-ops without reading state or ref', () async {
        var calls = 0;
        final fake = FakeCloudBrowse(
          onAlbums: (_, _) async {
            calls++;
            return Ok(
              BrowsePage(
                items: [_album('sub-1', 'a1', 'One')],
                nextPageToken: 'p2',
              ),
            );
          },
          onAlbum: (id, _) async {
            calls++;
            return Ok(
              CloudAlbumDetail(
                album: _album('sub-1', id, 'One'),
                songs: const [],
              ),
            );
          },
          onLevel: (_, _, _) async {
            calls++;
            return const Ok(
              FolderBrowsePage(
                folders: [CloudFolder(id: 'f1', name: 'One')],
                files: [],
                nextPageToken: 'p2',
              ),
            );
          },
        );
        final container = createContainer(
          accounts: [
            _account('sub-1', SourceKind.subsonic),
            _account('dav-1', SourceKind.webdav),
          ],
          adapters: {'sub-1': fake, 'dav-1': fake},
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        await pumpEventQueue();

        final listSub = container.listen(
          cloudAlbumsProvider(SourceKind.subsonic),
          (_, _) {},
        );
        final folderSub = container.listen(
          folderBrowseControllerProvider(SourceKind.webdav),
          (_, _) {},
        );
        final searchSub = container.listen(
          cloudLibrarySearchProvider(SourceKind.subsonic),
          (_, _) {},
        );
        const detailArg = (kind: SourceKind.subsonic, id: 'alb-1');
        final detailSub = container.listen(
          cloudAlbumDetailProvider(detailArg),
          (_, _) {},
        );
        await pumpEventQueue();

        final listCtrl = container.read(
          cloudAlbumsProvider(SourceKind.subsonic).notifier,
        );
        final folderCtrl = container.read(
          folderBrowseControllerProvider(SourceKind.webdav).notifier,
        );
        final searchCtrl = container.read(
          cloudLibrarySearchProvider(SourceKind.subsonic).notifier,
        );
        final detailCtrl = container.read(
          cloudAlbumDetailProvider(detailArg).notifier,
        );

        // Close last listeners and pump disposal.
        listSub.close();
        folderSub.close();
        searchSub.close();
        detailSub.close();
        await pumpEventQueue();
        final callsBefore = calls;

        // Every public callback on disposed controllers must be a no-op and
        // never throw when state/ref are no longer usable.
        await listCtrl.refresh();
        await listCtrl.loadMore();
        await folderCtrl.open(const CloudFolder(id: 'f1', name: 'One'));
        expect(await folderCtrl.back(), isFalse);
        await folderCtrl.jumpTo(0);
        await folderCtrl.refresh();
        await folderCtrl.loadMore();
        searchCtrl.setQuery('hello');
        searchCtrl.clear();
        await searchCtrl.loadMore();
        await detailCtrl.refresh();

        expect(calls, callsBefore);
      });

      test('removing an account prunes FolderSessionEntries, BrowseSessionCache and BrowseCoverCache', () async {
        final accountsStream =
            StreamController<List<CloudAccountView>>.broadcast();
        addTearDown(accountsStream.close);

        final fakeDav = FakeCloudBrowse(
          onLevel: (_, _, _) async => Ok(
            FolderBrowsePage(
              folders: const [CloudFolder(id: 'f1', name: 'Folder 1')],
              files: [_song('dav-1', 'a.flac', 'A')],
            ),
          ),
        );
        final fakeSub = FakeCloudBrowse(
          onAlbums: (_, _) async =>
              Ok(BrowsePage(items: [_album('sub-1', 'a1', 'Album 1')])),
        );
        final container = createContainer(
          accounts: const [],
          accountsStream: accountsStream.stream,
          adapters: {'dav-1': fakeDav, 'sub-1': fakeSub, 'sub-2': fakeSub},
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        accountsStream.add([
          _account('dav-1', SourceKind.webdav),
          _account('sub-1', SourceKind.subsonic, addedAt: 2),
          _account('sub-2', SourceKind.subsonic, addedAt: 1),
        ]);
        await pumpEventQueue();

        // Populate all three caches for dav-1, sub-1, and sub-2.
        final folderSub = container.listen(
          folderBrowseControllerProvider(SourceKind.webdav),
          (_, _) {},
        );
        final listSub = container.listen(
          cloudAlbumsProvider(SourceKind.subsonic),
          (_, _) {},
        );
        addTearDown(folderSub.close);
        addTearDown(listSub.close);
        await pumpEventQueue();

        final coverCache = container.read(browseCoverCacheProvider);
        coverCache.put('sub-1', 'c1', 300, Uint8List.fromList([0xFF, 0xD8, 1]));
        coverCache.markNoCover('sub-1', 'missing-1');
        coverCache.put('sub-2', 'c2', 300, Uint8List.fromList([0xFF, 0xD8, 2]));

        final sessionCache = container.read(browseSessionCacheProvider);
        sessionCache.put('library', 'sub-2', ('albums', null), 'keep');

        final folderEntries = container.read(folderSessionEntriesProvider);
        expect(folderEntries.foldersOf('dav-1'), isNotEmpty);

        // Remove dav-1 and sub-1; keep sub-2.
        accountsStream.add([_account('sub-2', SourceKind.subsonic)]);
        await pumpEventQueue();

        expect(folderEntries.foldersOf('dav-1'), isEmpty);
        expect(folderEntries.filesOf('dav-1'), isEmpty);
        expect(
          sessionCache.get<Object>(LibraryBrowseService.cacheKind, 'sub-1', (
            listKind: 'albums',
            pageToken: null,
          )),
          isNull,
        );
        expect(
          sessionCache.get<Object>(FolderBrowseService.cacheKind, 'dav-1', (
            folderId: null,
            pageToken: null,
          )),
          isNull,
        );
        expect(
          sessionCache.get<String>('library', 'sub-2', ('albums', null)),
          'keep',
        );
        expect(coverCache.get('sub-1', 'c1', 300), isNull);
        expect(coverCache.hasNoCover('sub-1', 'missing-1'), isFalse);
        expect(coverCache.get('sub-2', 'c2', 300), [0xFF, 0xD8, 2]);
      });
    },
  );
}
