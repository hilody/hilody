import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/library/data/cloud/cloud_accounts_query.dart';
import 'package:kanaru/src/library/domain/cloud/cloud_account_prefs.dart';
import 'package:kanaru/src/library/domain/cloud/library_folder_cover.dart';
import 'package:kanaru/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:kanaru/src/library/state/cloud/browse/cloud_search_controller.dart';
import 'package:kanaru/src/library/state/cloud/browse/folder_browse_controller.dart';
import 'package:kanaru/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:kanaru/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:kanaru/src/platform/domain/network_cost.dart';
import 'package:kanaru/src/platform/state/network_cost_provider.dart';
import 'package:kanaru/src/storage/domain/cloud/browse/browse_page.dart';
import 'package:kanaru/src/storage/domain/cloud/browse/cloud_cards.dart';
import 'package:kanaru/src/storage/domain/cloud/cloud_folder.dart';
import 'package:kanaru/src/storage/domain/cloud/source_error.dart';

import '../../../database/support/test_db.dart';
import '../../../storage/subsonic/browse/fake_cloud_browse.dart';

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
    required Map<String, Object?> adapters,
    CloudAccountPrefs initialPrefs = const CloudAccountPrefs(),
    Map<String, Set<String>> liveFolderKeys = const {},
    List<String>? touchedUids,
  }) {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        networkCostProvider.overrideWithValue(networkCost),
        cloudAccountsProvider.overrideWith((ref) => Stream.value(accounts)),
        cloudAccountPrefsProvider.overrideWith(
          () => _TestPrefsNotifier(initialPrefs),
        ),
        cloudBrowseLookupProvider.overrideWithValue(
          (uid) async => adapters[uid],
        ),
        cloudBrowseAuthProvider.overrideWithValue((
          isNeedsLogin: (_) => false,
          reportAuthFailed: (_) {},
        )),
        cloudBrowseTouchProvider.overrideWithValue((uid) async {
          touchedUids?.add(uid);
        }),
        liveLibraryFolderKeysProvider.overrideWithValue(
          (uid) async => liveFolderKeys[uid] ?? const <String>{},
        ),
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

    testWidgets('a new query cancels the in-flight call token', (tester) async {
      final tokens = <CancelToken>[];
      final firstCall =
          Completer<Result<CloudLibrarySearchResult, SourceError>>();
      final queries = <String>[];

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
      ctrl.setQuery('first');
      await tester.pump(const Duration(milliseconds: 300));

      expect(queries, ['first']);
      expect(tokens.single.isCancelled, isFalse);

      // Issuing a new query cancels the in-flight call immediately.
      ctrl.setQuery('second');
      expect(tokens.first.isCancelled, isTrue);

      // Late completion of the first call is ignored.
      firstCall.complete(
        Ok(
          CloudLibrarySearchResult(
            songs: BrowsePage(items: [_song('sub-1', 's1', 'stale')]),
            albums: const BrowsePage(items: []),
            artists: const BrowsePage(items: []),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(queries, ['first', 'second']);
      final state = container.read(
        cloudLibrarySearchProvider(SourceKind.subsonic),
      ) as CloudSearchLibraryResults;
      expect(state.query, 'second');
      expect(state.result.songs.items.single.locator, 's2');
    });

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
      'folder account without server search filters session entries locally with 0 requests',
      (tester) async {
        var serverSearchCalls = 0;
        var levelCalls = 0;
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
          adapters: {'dav-1': fake},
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

        final search = container.read(
          cloudFolderSearchProvider(SourceKind.webdav).notifier,
        );
        search.setQuery('jazz');
        await tester.pump(const Duration(milliseconds: 300));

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

        expect(serverSearchCalls, 0);
        final fileResults = container.read(
          cloudFolderSearchProvider(SourceKind.webdav),
        ) as CloudSearchFolderResults;
        expect(fileResults.files.map((f) => f.item.locator), [
          'Jazz/Blue.flac',
        ]);
      },
    );

    testWidgets('folder account with server search calls searchFolders', (
      tester,
    ) async {
      final serverQueries = <String>[];
      final fake = FakeCloudBrowse(
        supportsServerSearch: true,
        onFolderSearch: (query, pageToken, cancel) async {
          serverQueries.add(query);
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
        adapters: {'dav-1': fake},
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      final sub = container.listen(
        cloudFolderSearchProvider(SourceKind.webdav),
        (_, _) {},
      );
      addTearDown(sub.close);
      await tester.pump();

      container
          .read(cloudFolderSearchProvider(SourceKind.webdav).notifier)
          .setQuery('remote');
      await tester.pump(const Duration(milliseconds: 300));

      expect(serverQueries, ['remote']);
      final state = container.read(
        cloudFolderSearchProvider(SourceKind.webdav),
      ) as CloudSearchFolderResults;
      expect(state.isLocalFilter, isFalse);
      expect(state.folders.map((f) => f.folder.id), ['srv-1']);
    });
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

    test('switching the viewed account cancels the old call and calls only the new account', () async {
      final oldTokens = <CancelToken>[];
      var oldCalls = 0;
      var newCalls = 0;
      final oldPending =
          Completer<Result<BrowsePage<CloudAlbumCard>, SourceError>>();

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

      final sub = container.listen(
        cloudAlbumsProvider(SourceKind.subsonic),
        (_, _) {},
      );
      addTearDown(sub.close);
      await pumpEventQueue();

      expect(oldCalls, 1);
      expect(newCalls, 0);
      expect(oldTokens.single.isCancelled, isFalse);

      // Switch viewed account to sub-2.
      await container
          .read(cloudAccountPrefsProvider.notifier)
          .select(SourceKind.subsonic, 'sub-2');
      await pumpEventQueue();

      expect(oldTokens.single.isCancelled, isTrue);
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
  });
}
