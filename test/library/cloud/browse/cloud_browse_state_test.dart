import 'dart:async';
import 'dart:io';

import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_source_api/testing.dart';
import 'package:logging/logging.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor, Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/cloud/browse/account_browse_runner.dart';
import 'package:hilody/src/library/data/cloud/browse/folder_browse_service.dart';
import 'package:hilody/src/library/data/cloud/browse/library_browse_service.dart';
import 'package:hilody/src/library/data/cloud/cloud_accounts_query.dart';
import 'package:hilody/src/library/domain/cloud/browse/browse_result.dart';
import 'package:hilody/src/library/domain/cloud/browse/browse_search_filter.dart';
import 'package:hilody/src/library/domain/cloud/cloud_account_prefs.dart';
import 'package:hilody/src/library/domain/cloud/library_folder_cover.dart';
import 'package:hilody/src/library/domain/covers/cover_file_paths.dart';
import 'package:hilody/src/library/state/cloud/browse/browse_track_writer_provider.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_cover_providers.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_lookup.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_services.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_detail_controller.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_paged_list_controller.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_search_controller.dart';
import 'package:hilody/src/library/state/cloud/browse/folder_browse_controller.dart';
import 'package:hilody/src/library/state/cloud/browse/folder_session_entries.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart'
    show StorageProvider, cloudServicesProvider, cloudStorageProvider;
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/platform/domain/app_paths.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody_subsonic/testing.dart';

import '../../../support/browse_lookup.dart';
import '../../../support/cloud_lock.dart';
import '../../../database/support/test_db.dart';
import '../../../support/test_app_paths.dart';
import '../../../support/test_cloud_connections.dart';

final class _SelectCounter extends QueryInterceptor {
  int selects = 0;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    selects++;
    return super.runSelect(executor, statement, args);
  }
}

final class _GatedSelectCounter extends QueryInterceptor {
  _GatedSelectCounter({required this.gateOnSelect});

  final int gateOnSelect;
  int selects = 0;
  final reachedGate = Completer<void>();
  final releaseGate = Completer<void>();

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    selects++;
    if (selects == gateOnSelect) {
      if (!reachedGate.isCompleted) reachedGate.complete();
      await releaseGate.future;
    }
    return super.runSelect(executor, statement, args);
  }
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

CloudAccountView _account(
  String uid,
  String kind, {
  int addedAt = 1,
  String user = 'user',
  String root = 'https://example.test',
}) => (
  uid: uid,
  kind: kind,
  name: uid,
  account: user,
  root: root,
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
    FutureOr<Object?> Function(String uid, CancelToken cancel)? lookupOverride,
    bool useProductionLookup = false,
    CloudAccountPrefs initialPrefs = const CloudAccountPrefs(),
    Map<String, Set<String>> liveFolderKeys = const {},
    LiveLibraryFolderKeysLookup? liveFolderKeysLookup,
    List<String>? touchedUids,
    Set<String>? needsLoginUids,
    List<String>? reportedAuthFailed,
    AppPaths? appPaths,
    ValueNotifier<bool>? locked,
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
            browseLookup(lookupOverride ?? (uid, _) async => adapters[uid]),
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
        if (locked != null) cloudLockOverride(locked),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  List<String> warnings() {
    final messages = <String>[];
    final sub = Logger.root.onRecord
        .where((r) => r.level >= Level.WARNING)
        .listen((r) {
          messages.add('${r.message} ${r.error} ${r.stackTrace}');
        });
    addTearDown(sub.cancel);
    return messages;
  }

  test(
    'successful online browse clears only the unreachable account',
    () async {
      final container = createContainer(
        accounts: [_account('sub', SourceKind.subsonic)],
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();
      final sync = container.read(cloudSyncProvider);
      const down = SourceError(SourceErrorKind.unreachable);
      sync.reportError('sub', down);
      sync.reportError('other', down);
      final runner = container.read(
        accountBrowseRunnerProvider(SourceKind.subsonic),
      );
      await runner.run(
        'sub',
        (_) async => const Ok(1),
        cancel: CancelToken(),
        requireOnline: false,
      );
      expect(sync.status('sub').phase, SyncPhase.failed);
      await runner.run('sub', (_) async => const Ok(1), cancel: CancelToken());
      expect(sync.status('sub').phase, SyncPhase.idle);
      expect(sync.status('other').phase, SyncPhase.failed);
      sync.reportAuthFailed('sub');
      await runner.run('sub', (_) async => const Ok(1), cancel: CancelToken());
      expect(sync.status('sub').phase, SyncPhase.needsLogin);
    },
  );

  test('remote folder search clears stale connection failure', () async {
    final fake = FakeCloudBrowse(
      supportsServerSearch: true,
      onFolderSearch: (_, _, _) async =>
          const Ok(FolderBrowsePage(folders: [], files: [])),
    );
    final container = createContainer(
      accounts: [_account('dav', SourceKind.webdav)],
      adapters: {'dav': fake},
    );
    container.listen(cloudAccountsProvider, (_, _) {});
    await pumpEventQueue();
    final sync = container.read(cloudSyncProvider);
    sync.reportError('dav', const SourceError(SourceErrorKind.unreachable));
    final service = container.read(
      folderBrowseServiceProvider(SourceKind.webdav),
    );
    final response = await service.search(
      'dav',
      'song',
      filterLocal: () => const FolderSearchHits(folders: [], files: []),
      cancel: CancelToken(),
    );
    expect(response, isA<BrowseItems<FolderBrowseSearchResult>>());
    expect(sync.status('dav').phase, SyncPhase.idle);
  });

  test(
    'same UID edit drops old browse data and cancels pending work',
    () async {
      final stream = StreamController<List<CloudAccountView>>.broadcast();
      addTearDown(stream.close);
      final c = createContainer(accounts: [], accountsStream: stream.stream);
      c.listen(cloudAccountsProvider, (_, _) {});
      stream.add([_account('sub', SourceKind.subsonic)]);
      await pumpEventQueue();
      final runner = c.read(accountBrowseRunnerProvider(SourceKind.subsonic));
      final cache = c.read(browseSessionCacheProvider);
      final covers = c.read(browseCoverCacheProvider);
      final entries = c.read(folderSessionEntriesProvider);
      entries.replaceLevel(
        'sub',
        null,
        FolderBrowseLevel(
          folders: const [],
          files: [BrowsedFile(item: _song('sub', 'id', 'Old'), title: 'Old')],
        ),
      );
      expect(entries.filesOf('sub'), isNotEmpty);
      cache.put('library', 'sub', 'album', 'old');
      covers.markNoCover('sub', 'cover');
      final gate = Completer<Result<int, SourceError>>();
      final request = runner.run(
        'sub',
        (_) => gate.future,
        cancel: CancelToken(),
      );
      stream.add([_account('sub', SourceKind.subsonic, user: 'other')]);
      await pumpEventQueue();
      gate.complete(const Ok(1));
      expect(await request, isA<BrowseFailure<int>>());
      expect(cache.get<String>('library', 'sub', 'album'), isNull);
      expect(covers.hasNoCover('sub', 'cover'), isFalse);
      expect(entries.filesOf('sub'), isEmpty);
      cache.put('library', 'sub', 'album', 'new');
      stream.add([
        _account(
          'sub',
          SourceKind.subsonic,
          user: 'other',
          root: 'https://new.test',
        ),
      ]);
      await pumpEventQueue();
      expect(cache.get<String>('library', 'sub', 'album'), isNull);
    },
  );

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
      'disposing search at 100 ms cancels real pending debounce timer immediately with zero lookups through 300 ms',
      (tester) async {
        final realTimers = <Timer>[];
        await runZoned(
          () async {
            var lookups = 0;
            final container = createContainer(
              accounts: [_account('sub-1', SourceKind.subsonic)],
              lookupOverride: (uid, _) async {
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
            expect(realTimers.where((t) => t.isActive), hasLength(1));

            sub.close();
            await tester.pump(Duration.zero);
            expect(realTimers.where((t) => t.isActive), isEmpty);

            await tester.pump(const Duration(milliseconds: 300));
            expect(lookups, 0);
          },
          zoneSpecification: ZoneSpecification(
            createTimer: (self, parent, zone, duration, f) {
              final timer = parent.createTimer(zone, duration, f);
              realTimers.add(timer);
              return timer;
            },
          ),
        );
      },
    );

    testWidgets(
      'disposing search at 100 ms leaves no active pending timer at test end',
      (tester) async {
        final realTimers = <Timer>[];
        await runZoned(
          () async {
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
            expect(realTimers.where((t) => t.isActive), hasLength(1));

            sub.close();
            await tester.pump(Duration.zero);
            expect(realTimers.where((t) => t.isActive), isEmpty);
          },
          zoneSpecification: ZoneSpecification(
            createTimer: (self, parent, zone, duration, f) {
              final timer = parent.createTimer(zone, duration, f);
              realTimers.add(timer);
              return timer;
            },
          ),
        );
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
          lookupOverride: (uid, _) {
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
          lookupOverride: (uid, _) async {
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

    test('Library hits stay when the session lists more', () async {
      final sourceId = await addSource(
        db,
        kind: SourceKind.webdav,
        uid: 'dav-1',
        name: 'Dav',
      );
      await addMount(db, sourceId, root: 'https://dav.example/music');
      await db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              uid: 'quen',
              sourceId: sourceId,
              locator: 'Pop/Quen.mp3',
              relPath: 'Pop/Quen.mp3',
              title: 'Quen',
              titleSearch: const Value('quen'),
              addedAt: 1,
              updatedAt: 1,
            ),
          );
      final container = createContainer(
        accounts: [_account('dav-1', SourceKind.webdav)],
        adapters: {'dav-1': FakeCloudBrowse()},
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      final provider = cloudFolderSearchProvider(SourceKind.webdav);
      final results = Completer<void>();
      container.listen(provider, (_, next) {
        if (next is CloudSearchFolderResults && !results.isCompleted) {
          results.complete();
        }
      });
      await pumpEventQueue();
      container.read(provider.notifier).setQuery('quen');
      await results.future;
      List<String> shown() => [
        for (final f
            in (container.read(provider) as CloudSearchFolderResults).files)
          f.item.locator,
      ];
      expect(shown(), ['Pop/Quen.mp3']);

      container
          .read(folderSessionEntriesProvider)
          .appendPage(
            'dav-1',
            null,
            FolderBrowseLevel(
              folders: const [],
              files: [
                BrowsedFile(
                  item: _song('dav-1', 'Rock/Quen Nhau.mp3', 'Quen Nhau'),
                  title: 'Quen Nhau',
                ),
              ],
            ),
          );
      expect(shown(), ['Rock/Quen Nhau.mp3', 'Pop/Quen.mp3']);
    });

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
          lookupOverride: (uid, _) async {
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
          lookupOverride: (uid, _) {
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

    test('mounted list switch A -> B cancels A, renders B, and ignores A completing after B', () async {
      final aGate =
          Completer<Result<BrowsePage<CloudAlbumCard>, SourceError>>();
      CancelToken? aToken;
      var aCalls = 0;
      var bCalls = 0;

      final fakeA = FakeCloudBrowse(
        onAlbums: (_, cancel) {
          aCalls++;
          aToken = cancel;
          return aGate.future;
        },
      );
      final fakeB = FakeCloudBrowse(
        onAlbums: (_, _) async {
          bCalls++;
          return Ok(
            BrowsePage(items: [_album('sub-2', 'b-1', 'Account B Album')]),
          );
        },
      );

      final container = createContainer(
        accounts: [
          _account('sub-1', SourceKind.subsonic, addedAt: 2),
          _account('sub-2', SourceKind.subsonic, addedAt: 1),
        ],
        adapters: {'sub-1': fakeA, 'sub-2': fakeB},
        initialPrefs: const CloudAccountPrefs(
          view: {SourceKind.subsonic: 'sub-1'},
        ),
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();

      final listSub = container.listen(
        cloudAlbumsProvider(SourceKind.subsonic),
        (_, _) {},
      );
      addTearDown(listSub.close);
      await pumpEventQueue();

      expect(aCalls, 1);
      expect(bCalls, 0);
      expect(aToken?.isCancelled, isFalse);
      expect(
        container.read(cloudAlbumsProvider(SourceKind.subsonic)).loading,
        isTrue,
      );

      // Switch viewed account from A to B while the list is mounted and A is pending.
      await container
          .read(cloudAccountPrefsProvider.notifier)
          .select(SourceKind.subsonic, 'sub-2');
      await pumpEventQueue();

      expect(aToken?.isCancelled, isTrue);
      expect(bCalls, 1);
      var state = container.read(cloudAlbumsProvider(SourceKind.subsonic));
      expect(state.accountUid, 'sub-2');
      expect(state.loading, isFalse);
      expect(state.items.map((a) => a.id), ['b-1']);

      // Complete A AFTER B has already settled -> must not overwrite B or cache A.
      aGate.complete(
        Ok(BrowsePage(items: [_album('sub-1', 'a-stale', 'Stale A')])),
      );
      await pumpEventQueue();

      state = container.read(cloudAlbumsProvider(SourceKind.subsonic));
      expect(state.accountUid, 'sub-2');
      expect(state.items.map((a) => a.id), ['b-1']);
      expect(
        container.read(browseSessionCacheProvider).get<Object>(
          LibraryBrowseService.cacheKind,
          'sub-1',
          (listKind: 'albums', pageToken: null),
        ),
        isNull,
      );
    });
  });

  group('FolderBrowseController', () {
    test(
      'a refreshed root drops its cache and reads only when shown',
      () async {
        var names = <String>[];
        final asked = <String?>[];
        final fake = FakeCloudBrowse(
          onLevel: (folderId, pageToken, cancel) async {
            asked.add(folderId);
            return Ok(
              FolderBrowsePage(
                folders: [
                  if (folderId == null)
                    for (final name in names) CloudFolder(id: name, name: name),
                ],
                files: const [],
              ),
            );
          },
        );
        final container = createContainer(
          accounts: [_account('dav-1', SourceKind.webdav)],
          adapters: {'dav-1': fake},
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        await pumpEventQueue();
        final ref = container.read(Provider((ref) => ref));
        final browser = folderBrowseControllerProvider(SourceKind.webdav);
        List<String> shown() => [
          for (final entry in container.read(browser).folders) entry.folder.id,
        ];

        var sub = container.listen(browser, (_, _) {});
        await pumpEventQueue();
        expect(shown(), isEmpty);

        names = ['a'];
        refreshCloudRoot(ref, SourceKind.webdav, 'dav-1');
        await pumpEventQueue();
        expect(shown(), ['a']);

        asked.clear();
        refreshCloudRoot(ref, SourceKind.webdav, 'dav-2');
        await pumpEventQueue();
        expect(asked, isEmpty);

        await container
            .read(browser.notifier)
            .open(const CloudFolder(id: 'a', name: 'a'));
        asked.clear();
        names = ['a', 'b'];
        refreshCloudRoot(ref, SourceKind.webdav, 'dav-1');
        await pumpEventQueue();
        expect(asked, isEmpty);
        expect(container.read(browser).trailIds, ['a']);
        await container.read(browser.notifier).back();
        expect(shown(), ['a', 'b']);

        sub.close();
        await pumpEventQueue();
        asked.clear();
        names = ['c'];
        refreshCloudRoot(ref, SourceKind.webdav, 'dav-1');
        await pumpEventQueue();
        expect(container.read(browser.exists), isFalse);
        expect(asked, isEmpty);
        sub = container.listen(browser, (_, _) {});
        addTearDown(sub.close);
        await pumpEventQueue();
        expect(shown(), ['c']);
      },
    );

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

    test('tags read while a folder is open show on its rows, also with a '
        'page on the way, and the source is not asked', () async {
      final sourceId = await db
          .into(db.sources)
          .insert(
            SourcesCompanion.insert(
              uid: 'dav-1',
              kind: SourceKind.webdav,
              name: 'dav-1',
              addedAt: 1,
              updatedAt: 1,
            ),
          );
      await db
          .into(db.sourceMounts)
          .insert(
            SourceMountsCompanion.insert(sourceId: Value(sourceId), addedAt: 1),
          );
      for (final name in ['one', 'two']) {
        await db
            .into(db.tracks)
            .insert(
              TracksCompanion.insert(
                uid: name,
                sourceId: sourceId,
                locator: '$name.mp3',
                relPath: '$name.mp3',
                title: name,
                addedAt: 1,
                updatedAt: 1,
              ),
            );
      }
      final second = Completer<void>();
      final asked = <String?>[];
      final container = createContainer(
        accounts: [_account('dav-1', SourceKind.webdav)],
        adapters: {
          'dav-1': FakeCloudBrowse(
            onLevel: (_, pageToken, _) async {
              asked.add(pageToken);
              if (pageToken != null) await second.future;
              final name = pageToken == null ? 'one' : 'two';
              return Ok(
                FolderBrowsePage(
                  folders: const [],
                  files: [
                    CloudSongItem(
                      accountUid: 'dav-1',
                      locator: '$name.mp3',
                      relPath: '$name.mp3',
                    ),
                  ],
                  nextPageToken: pageToken == null ? 'two' : null,
                ),
              );
            },
          ),
        },
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();
      final browser = folderBrowseControllerProvider(SourceKind.webdav);
      final states = <FolderBrowseState>[];
      final sub = container.listen(browser, (_, next) => states.add(next));
      addTearDown(sub.close);
      await pumpEventQueue();
      List<String?> artists() => [
        for (final file in container.read(browser).files) file.artist,
      ];
      expect(artists(), [null]);

      final more = container.read(browser.notifier).loadMore();
      await pumpEventQueue();
      states.clear();
      await (db.update(db.tracks)..where((t) => t.uid.equals('one'))).write(
        const TracksCompanion(artist: Value('Band'), tagsVersion: Value(1)),
      );
      await until(() => artists().first != null);
      expect(artists(), ['Band']);
      expect(states.where((s) => s.loading), isEmpty);
      expect(container.read(browser).nextPageToken, 'two');

      second.complete();
      await more;
      expect(artists(), ['Band', null]);
      expect(asked, [null, 'two']);
    });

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

    test('cached Back navigation keeps accumulated multi-page FolderSessionEntries and refresh prunes real deletions', () async {
      var includePage2 = true;
      final fake = FakeCloudBrowse(
        supportsServerSearch: false,
        onLevel: (folderId, pageToken, cancel) async {
          if (folderId == null) {
            if (pageToken == null) {
              return Ok(
                FolderBrowsePage(
                  folders: const [CloudFolder(id: 'dir-a', name: 'Dir A')],
                  files: [_song('dav-1', 'p1.flac', 'Page One')],
                  nextPageToken: includePage2 ? 'p2' : null,
                ),
              );
            }
            return Ok(
              FolderBrowsePage(
                folders: const [CloudFolder(id: 'dir-b', name: 'Dir B')],
                files: [_song('dav-1', 'p2.flac', 'Page Two')],
              ),
            );
          }
          if (folderId == 'dir-a') {
            return Ok(
              FolderBrowsePage(
                folders: const [],
                files: [_song('dav-1', 'dir-a/inside.flac', 'Inside A')],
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
      await ctrl.loadMore();
      final session = container.read(folderSessionEntriesProvider);
      expect(
        session.foldersOf('dav-1').map((f) => f.folder.id),
        containsAll(['dir-a', 'dir-b']),
      );
      expect(
        session.filesOf('dav-1').map((f) => f.item.locator),
        containsAll(['p1.flac', 'p2.flac']),
      );

      // Open a page-1 child and navigate back (cached, non-refresh):
      // page-2 entries must remain indexed for local search.
      await ctrl.open(const CloudFolder(id: 'dir-a', name: 'Dir A'));
      await ctrl.back();
      expect(
        session.foldersOf('dav-1').map((f) => f.folder.id),
        containsAll(['dir-a', 'dir-b']),
      );
      expect(
        session.filesOf('dav-1').map((f) => f.item.locator),
        containsAll(['p1.flac', 'p2.flac', 'dir-a/inside.flac']),
      );

      // Real deletion on server followed by refresh prunes deleted entries.
      includePage2 = false;
      await ctrl.refresh();
      expect(session.foldersOf('dav-1').map((f) => f.folder.id).toList(), [
        'dir-a',
      ]);
      expect(
        session.filesOf('dav-1').map((f) => f.item.locator),
        isNot(contains('p2.flac')),
      );
      expect(
        session.filesOf('dav-1').map((f) => f.item.locator),
        contains('p1.flac'),
      );
    });

    test('refreshing a multi-page level keeps visited page-two folder subtrees until the final page prunes real deletions', () async {
      var includeGone = true;
      final fake = FakeCloudBrowse(
        supportsServerSearch: false,
        onLevel: (folderId, pageToken, cancel) async {
          if (folderId == null) {
            if (pageToken == null) {
              return Ok(
                FolderBrowsePage(
                  folders: [
                    const CloudFolder(id: 'dir-a', name: 'Pop'),
                    if (includeGone)
                      const CloudFolder(id: 'dir-gone', name: 'Old Mixes'),
                  ],
                  files: [_song('dav-1', 'p1.flac', 'Shape of You')],
                  nextPageToken: 'p2',
                ),
              );
            }
            return Ok(
              FolderBrowsePage(
                folders: const [CloudFolder(id: 'dir-b', name: 'Rock')],
                files: [_song('dav-1', 'p2.flac', 'Bohemian Rhapsody')],
              ),
            );
          }
          if (folderId == 'dir-b') {
            return Ok(
              FolderBrowsePage(
                folders: const [],
                files: [
                  _song('dav-1', 'dir-b/stairway.flac', 'Stairway to Heaven'),
                ],
              ),
            );
          }
          if (folderId == 'dir-gone') {
            return Ok(
              FolderBrowsePage(
                folders: const [],
                files: [_song('dav-1', 'dir-gone/demo.flac', 'Old Demo')],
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
      await ctrl.loadMore();
      // Visit both the page-two folder and the soon-to-be-deleted folder.
      await ctrl.open(const CloudFolder(id: 'dir-b', name: 'Rock'));
      await ctrl.back();
      await ctrl.open(const CloudFolder(id: 'dir-gone', name: 'Old Mixes'));
      await ctrl.back();

      final session = container.read(folderSessionEntriesProvider);
      expect(
        session.filesOf('dav-1').map((f) => f.item.locator),
        containsAll(['dir-b/stairway.flac', 'dir-gone/demo.flac']),
      );

      // Server removes dir-gone while dir-b still lives on page 2.
      includeGone = false;
      await ctrl.refresh();

      // After page 1 of the refresh (another page exists), dir-b's visited
      // subtree must still be indexed for local session search.
      expect(
        session.filesOf('dav-1').map((f) => f.item.locator),
        contains('dir-b/stairway.flac'),
      );

      // Once the final page succeeds, dir-b and its subtree survive while
      // dir-gone and its subtree are pruned.
      await ctrl.loadMore();
      final remainingFiles = session
          .filesOf('dav-1')
          .map((f) => f.item.locator)
          .toSet();
      expect(remainingFiles, contains('dir-b/stairway.flac'));
      expect(remainingFiles, isNot(contains('dir-gone/demo.flac')));
      expect(
        session.foldersOf('dav-1').map((f) => f.folder.id),
        isNot(contains('dir-gone')),
      );
      expect(session.trailFor('dav-1', 'dir-gone'), isNull);
      expect(session.trailFor('dav-1', 'dir-b')?.map((e) => e.id).toList(), [
        'dir-b',
      ]);
    });

    test('openFromSearch restores the recorded walked trail for a discovered folder', () async {
      final fake = FakeCloudBrowse(
        supportsServerSearch: false,
        onLevel: (folderId, pageToken, cancel) async => switch (folderId) {
          null => const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'id-music', name: 'Music')],
              files: [],
            ),
          ),
          'id-music' => const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'id-albums', name: 'Albums')],
              files: [],
            ),
          ),
          'id-albums' => Ok(
            FolderBrowsePage(
              folders: const [],
              files: [
                _song('dav-1', 'Blinding Lights.flac', 'Blinding Lights'),
              ],
            ),
          ),
          _ => const Ok(FolderBrowsePage(folders: [], files: [])),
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
      await ctrl.open(const CloudFolder(id: 'id-music', name: 'Music'));
      await ctrl.back();

      expect(ctrl.trailFor('id-albums')?.map((e) => e.name).toList(), [
        'Music',
        'Albums',
      ]);

      await ctrl.openFromSearch(
        const CloudFolder(id: 'id-albums', name: 'Albums'),
      );
      final state = container.read(
        folderBrowseControllerProvider(SourceKind.webdav),
      );
      expect(state.trail.map((e) => e.id).toList(), ['id-music', 'id-albums']);
      expect(state.files.map((f) => f.title).toList(), ['Blinding Lights']);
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
          cloudBrowseLookupProvider.overrideWithValue(
            browseLookup((uid, _) async => fake),
          ),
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
        lookupOverride: (uid, _) {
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
      final staleReq = CloudBrowseCoverRequest(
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
      final lookupReq = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        coverRef: 'delayed-lookup',
        cardPx: 120,
      );
      final bytesReq = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        coverRef: 'delayed-bytes',
        cardPx: 120,
      );
      final nullReq = CloudBrowseCoverRequest(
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

      final flakyReq = CloudBrowseCoverRequest(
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
      final dispReq = CloudBrowseCoverRequest(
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
      final authReq = CloudBrowseCoverRequest(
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
      final blockedReq = CloudBrowseCoverRequest(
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
      final paths = TestAppPaths.under(tempDir, create: false);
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

      // (a) Direct localCoverKey verified against sub-1 with blank coverRef.
      expect(
        await readCover(
          CloudBrowseCoverRequest(
            kind: SourceKind.subsonic,
            uid: 'sub-1',
            cardPx: 100,
            coverRef: null,
            localCoverKey: coverKey1,
          ),
        ),
        bytes1,
      );

      // (a2) Direct localCoverKey belonging only to sub-2 returns null under sub-1.
      expect(
        await readCover(
          CloudBrowseCoverRequest(
            kind: SourceKind.subsonic,
            uid: 'sub-1',
            cardPx: 200,
            coverRef: null,
            localCoverKey: coverKey2,
          ),
        ),
        isNull,
      );

      // (b) Known track locators with blank coverRef.
      expect(
        await readCover(
          CloudBrowseCoverRequest(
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
          CloudBrowseCoverRequest(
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
          CloudBrowseCoverRequest(
            kind: SourceKind.subsonic,
            uid: 'sub-1',
            cardPx: 100,
            albumTitle: 'Divide',
            albumArtist: 'Ed Sheeran',
          ),
        ),
        bytes1,
      );

      // (d2) Title-only album hint without artist must NOT match another album.
      expect(
        await readCover(
          CloudBrowseCoverRequest(
            kind: SourceKind.subsonic,
            uid: 'sub-1',
            cardPx: 100,
            albumTitle: 'Divide',
          ),
        ),
        isNull,
      );
      expect(remoteCalls, 0);

      // (e) Account isolation: sub-2's track does NOT match sub-1.
      expect(
        await readCover(
          CloudBrowseCoverRequest(
            kind: SourceKind.subsonic,
            uid: 'sub-1',
            cardPx: 200,
            trackLocators: ['other-account-loc'],
            albumTitle: 'Other Album',
            albumArtist: 'Other Artist',
          ),
        ),
        isNull,
      );
      expect(remoteCalls, 0);
    });

    test('second build of the same cover request runs zero DB queries for both local hit and local miss', () async {
      final tempDir = await Directory.systemTemp.createTemp('browse-cov-q-');
      addTearDown(() => tempDir.delete(recursive: true));
      final paths = TestAppPaths.under(tempDir, create: false);
      await paths.ensureCreated();

      final counter = _SelectCounter();
      final countedDb = AppDatabase(
        NativeDatabase.memory(setup: configureConnection)
            .interceptWith(counter),
      );
      addTearDown(countedDb.close);

      const coverKey = 'aa/0123456789abcdef0123456789abcdef';
      final localBytes = Uint8List.fromList([0xFF, 0xD8, 0x22, 0x33]);
      final thumb = songCoverThumb(paths.cacheDir.path, coverKey);
      await thumb.parent.create(recursive: true);
      await thumb.writeAsBytes(localBytes);

      final srcId = await addSource(
        countedDb,
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        name: 'Sub 1',
      );
      await addMount(countedDb, srcId, root: 'https://s1.example');
      final trackId = await countedDb
          .into(countedDb.tracks)
          .insert(
            TracksCompanion.insert(
              uid: 't-q-1',
              sourceId: srcId,
              locator: 'loc-q-1',
              relPath: '',
              title: 'Track Q',
              coverKey: const Value(coverKey),
              addedAt: 1000,
              updatedAt: 1000,
            ),
          );
      await countedDb
          .into(countedDb.trackDetails)
          .insert(
            TrackDetailsCompanion.insert(
              trackId: Value(trackId),
              coverSrc: const Value('ref-local-hit'),
            ),
          );

      final remoteBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      final fake = FakeCloudBrowse(
        onCover: (ref, _, _) async =>
            ref == 'ref-remote-hit' ? Ok(remoteBytes) : const Ok(null),
      );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(countedDb),
          networkCostProvider.overrideWithValue(networkCost),
          cloudAccountsProvider.overrideWith(
            (ref) => Stream.value([_account('sub-1', SourceKind.subsonic)]),
          ),
          cloudAccountPrefsProvider.overrideWith(_TestPrefsNotifier.new),
          cloudBrowseLookupProvider.overrideWithValue(
            browseLookup((uid, _) async => fake),
          ),
          cloudBrowseAuthProvider.overrideWithValue((
            isNeedsLogin: (_) => false,
            reportAuthFailed: (_) {},
          )),
          cloudBrowseTouchProvider.overrideWithValue((_) async {}),
          appPathsProvider.overrideWithValue(paths),
        ],
      );
      addTearDown(container.dispose);
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();

      Future<Uint8List?> buildOnce(CloudBrowseCoverRequest req) async {
        final sub = container.listen(cloudBrowseCoverProvider(req), (_, _) {});
        try {
          return await container.read(cloudBrowseCoverProvider(req).future);
        } finally {
          sub.close();
          await pumpEventQueue();
        }
      }

      // 1. Local-hit request: first build queries DB, second build hits memory cache with 0 queries.
      final localReq = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        cardPx: 100,
        coverRef: 'ref-local-hit',
      );
      counter.selects = 0;
      expect(await buildOnce(localReq), localBytes);
      expect(counter.selects, greaterThan(0));

      counter.selects = 0;
      expect(await buildOnce(localReq), localBytes);
      expect(counter.selects, 0);

      // 2. Local-miss + remote-hit request: first build queries DB, second build (even at new size 600) runs 0 queries.
      final remoteReq300 = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        cardPx: 100,
        coverRef: 'ref-remote-hit',
      );
      final remoteReq600 = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        cardPx: 200,
        coverRef: 'ref-remote-hit',
      );
      counter.selects = 0;
      expect(await buildOnce(remoteReq300), remoteBytes);
      expect(counter.selects, greaterThan(0));

      counter.selects = 0;
      expect(await buildOnce(remoteReq300), remoteBytes);
      expect(counter.selects, 0);

      counter.selects = 0;
      expect(await buildOnce(remoteReq600), remoteBytes);
      expect(counter.selects, 0);

      // 3. Local-miss + offline request: second build skips DB due to remembered local miss.
      networkCost.setLevel(NetworkCostLevel.offline);
      final offlineMissReq = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        cardPx: 100,
        coverRef: 'ref-offline-miss',
      );
      counter.selects = 0;
      expect(await buildOnce(offlineMissReq), isNull);
      expect(counter.selects, greaterThan(0));

      counter.selects = 0;
      expect(await buildOnce(offlineMissReq), isNull);
      expect(counter.selects, 0);
    });

    test('local miss remembered without hints does not hide local artwork for a later request with trackLocators on the same coverRef', () async {
      final tempDir = await Directory.systemTemp.createTemp('browse-cov-key-');
      addTearDown(() => tempDir.delete(recursive: true));
      final paths = TestAppPaths.under(tempDir, create: false);
      await paths.ensureCreated();

      const coverKey1 = 'cc/0123456789abcdef0123456789abcdef';
      final bytes1 = Uint8List.fromList([0xFF, 0xD8, 0x44, 0x55]);
      final thumb = songCoverThumb(paths.cacheDir.path, coverKey1);
      await thumb.parent.create(recursive: true);
      await thumb.writeAsBytes(bytes1);

      final srcId = await addSource(
        db,
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        name: 'Sub 1',
      );
      await addMount(db, srcId, root: 'https://s1.example');
      await db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              uid: 't-hint-1',
              sourceId: srcId,
              locator: 'song-loc-1',
              relPath: '',
              title: 'Hint Track',
              coverKey: const Value(coverKey1),
              addedAt: 1000,
              updatedAt: 1000,
            ),
          );

      var remoteCalls = 0;
      networkCost.setLevel(NetworkCostLevel.offline);
      final fake = FakeCloudBrowse(
        onCover: (_, _, _) async {
          remoteCalls++;
          return const Ok(null);
        },
      );
      final accountsCtrl = StreamController<List<CloudAccountView>>.broadcast();
      addTearDown(accountsCtrl.close);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          networkCostProvider.overrideWithValue(networkCost),
          cloudAccountsProvider.overrideWith((ref) => accountsCtrl.stream),
          cloudAccountPrefsProvider.overrideWith(_TestPrefsNotifier.new),
          cloudBrowseLookupProvider.overrideWithValue(
            browseLookup((uid, _) async => fake),
          ),
          cloudBrowseAuthProvider.overrideWithValue((
            isNeedsLogin: (_) => false,
            reportAuthFailed: (_) {},
          )),
          cloudBrowseTouchProvider.overrideWithValue((_) async {}),
          appPathsProvider.overrideWithValue(paths),
        ],
      );
      addTearDown(container.dispose);
      container.listen(cloudAccountsProvider, (_, _) {});
      accountsCtrl.add([_account('sub-1', SourceKind.subsonic)]);
      await pumpEventQueue();

      Future<Uint8List?> readCover(CloudBrowseCoverRequest req) async {
        final sub = container.listen(cloudBrowseCoverProvider(req), (_, _) {});
        try {
          return await container.read(cloudBrowseCoverProvider(req).future);
        } finally {
          sub.close();
          await pumpEventQueue();
        }
      }

      // Request 1: coverRef only, no hints -> local miss (offline => null).
      final hintlessReq = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        cardPx: 100,
        coverRef: 'al-unknown',
      );
      expect(await readCover(hintlessReq), isNull);
      expect(remoteCalls, 0);

      // Request 2: same coverRef plus scanned trackLocators -> finds local bytes
      // offline with zero remote requests.
      final detailedReq = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        cardPx: 100,
        coverRef: 'al-unknown',
        trackLocators: const ['song-loc-1'],
      );
      expect(await readCover(detailedReq), bytes1);
      expect(remoteCalls, 0);

      // Account removal prunes the keyed local-miss entry.
      final coverCache = container.read(browseCoverCacheProvider);
      expect(
        coverCache.hasLocalMiss('sub-1', hintlessReq.localLookupKey),
        isTrue,
      );
      accountsCtrl.add(const []);
      await pumpEventQueue();
      expect(
        coverCache.hasLocalMiss('sub-1', hintlessReq.localLookupKey),
        isFalse,
      );
    });

    test('remote no-cover marker suppresses network retries while still allowing unseen richer local hints to resolve locally', () async {
      final tempDir = await Directory.systemTemp.createTemp('browse-cov-nc-');
      addTearDown(() => tempDir.delete(recursive: true));
      final paths = TestAppPaths.under(tempDir, create: false);
      await paths.ensureCreated();

      final counter = _SelectCounter();
      final countedDb = AppDatabase(
        NativeDatabase.memory(setup: configureConnection)
            .interceptWith(counter),
      );
      addTearDown(countedDb.close);

      const coverKey1 = 'cd/0123456789abcdef0123456789abcdef';
      final bytes1 = Uint8List.fromList([0xFF, 0xD8, 0x66, 0x77]);
      final thumb = songCoverThumb(paths.cacheDir.path, coverKey1);
      await thumb.parent.create(recursive: true);
      await thumb.writeAsBytes(bytes1);

      final srcId = await addSource(
        countedDb,
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        name: 'Sub 1',
      );
      await addMount(countedDb, srcId, root: 'https://s1.example');
      await countedDb
          .into(countedDb.tracks)
          .insert(
            TracksCompanion.insert(
              uid: 't-nc-1',
              sourceId: srcId,
              locator: 'song-loc-1',
              relPath: '',
              title: 'Hint Track',
              coverKey: const Value(coverKey1),
              addedAt: 1000,
              updatedAt: 1000,
            ),
          );

      var remoteCalls = 0;
      networkCost.setLevel(NetworkCostLevel.unmetered);
      final fake = FakeCloudBrowse(
        onCover: (_, _, _) async {
          remoteCalls++;
          return const Ok(null);
        },
      );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(countedDb),
          networkCostProvider.overrideWithValue(networkCost),
          cloudAccountsProvider.overrideWith(
            (ref) => Stream.value([_account('sub-1', SourceKind.subsonic)]),
          ),
          cloudAccountPrefsProvider.overrideWith(_TestPrefsNotifier.new),
          cloudBrowseLookupProvider.overrideWithValue(
            browseLookup((uid, _) async => fake),
          ),
          cloudBrowseAuthProvider.overrideWithValue((
            isNeedsLogin: (_) => false,
            reportAuthFailed: (_) {},
          )),
          cloudBrowseTouchProvider.overrideWithValue((_) async {}),
          appPathsProvider.overrideWithValue(paths),
        ],
      );
      addTearDown(container.dispose);
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();

      Future<Uint8List?> readCover(CloudBrowseCoverRequest req) async {
        final sub = container.listen(cloudBrowseCoverProvider(req), (_, _) {});
        try {
          return await container.read(cloudBrowseCoverProvider(req).future);
        } finally {
          sub.close();
          await pumpEventQueue();
        }
      }

      // First online hintless request misses locally, queries remote once, and
      // records the remote no-cover marker.
      final hintlessReq = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        cardPx: 100,
        coverRef: 'al-unknown',
      );
      counter.selects = 0;
      expect(await readCover(hintlessReq), isNull);
      expect(counter.selects, greaterThan(0));
      expect(remoteCalls, 1);
      expect(
        container
            .read(browseCoverCacheProvider)
            .hasNoCover('sub-1', 'al-unknown'),
        isTrue,
      );

      // Identical repeat skips both SQL and network.
      counter.selects = 0;
      expect(await readCover(hintlessReq), isNull);
      expect(counter.selects, 0);
      expect(remoteCalls, 1);

      // Unseen richer hints that still miss locally run SQL once and suppress
      // any second remote call; repeating that miss runs zero SQL.
      final detailedMissReq = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        cardPx: 100,
        coverRef: 'al-unknown',
        trackLocators: const ['missing-loc'],
      );
      counter.selects = 0;
      expect(await readCover(detailedMissReq), isNull);
      expect(counter.selects, greaterThan(0));
      expect(remoteCalls, 1);

      counter.selects = 0;
      expect(await readCover(detailedMissReq), isNull);
      expect(counter.selects, 0);
      expect(remoteCalls, 1);

      // Unseen richer hints with the scanned locator find local artwork with
      // still only one total remote call.
      final detailedReq = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        cardPx: 100,
        coverRef: 'al-unknown',
        trackLocators: const ['song-loc-1'],
      );
      expect(await readCover(detailedReq), bytes1);
      expect(remoteCalls, 1);
    });

    test('local-only cover miss without coverRef does not block a later rebuild after artwork arrives', () async {
      final tempDir = await Directory.systemTemp.createTemp('browse-cov-lo-');
      addTearDown(() => tempDir.delete(recursive: true));
      final paths = TestAppPaths.under(tempDir, create: false);
      await paths.ensureCreated();

      const coverKeyArriving = 'ce/0123456789abcdef0123456789abcdef';
      final arrivedBytes = Uint8List.fromList([0xFF, 0xD8, 0x88, 0x99]);

      final srcId = await addSource(
        db,
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        name: 'Sub 1',
      );
      await addMount(db, srcId, root: 'https://s1.example');
      await db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              uid: 't-arrive-1',
              sourceId: srcId,
              locator: 'song-loc-arriving',
              relPath: '',
              title: 'Arriving Track',
              coverKey: const Value(coverKeyArriving),
              addedAt: 1000,
              updatedAt: 1000,
            ),
          );

      var remoteCalls = 0;
      networkCost.setLevel(NetworkCostLevel.offline);
      final fake = FakeCloudBrowse(
        onCover: (_, _, _) async {
          remoteCalls++;
          return const Ok(null);
        },
      );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          networkCostProvider.overrideWithValue(networkCost),
          cloudAccountsProvider.overrideWith(
            (ref) => Stream.value([_account('sub-1', SourceKind.subsonic)]),
          ),
          cloudAccountPrefsProvider.overrideWith(_TestPrefsNotifier.new),
          cloudBrowseLookupProvider.overrideWithValue(
            browseLookup((uid, _) async => fake),
          ),
          cloudBrowseAuthProvider.overrideWithValue((
            isNeedsLogin: (_) => false,
            reportAuthFailed: (_) {},
          )),
          cloudBrowseTouchProvider.overrideWithValue((_) async {}),
          appPathsProvider.overrideWithValue(paths),
        ],
      );
      addTearDown(container.dispose);
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();

      Future<Uint8List?> readCover(CloudBrowseCoverRequest req) async {
        final sub = container.listen(cloudBrowseCoverProvider(req), (_, _) {});
        try {
          return await container.read(cloudBrowseCoverProvider(req).future);
        } finally {
          sub.close();
          await pumpEventQueue();
        }
      }

      // First build: scanned locator has no thumbnail file yet and null coverRef.
      final localOnlyReq = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        cardPx: 100,
        trackLocators: const ['song-loc-arriving'],
      );
      expect(await readCover(localOnlyReq), isNull);
      expect(remoteCalls, 0);
      expect(
        container
            .read(browseCoverCacheProvider)
            .hasLocalMiss('sub-1', localOnlyReq.localLookupKey),
        isFalse,
      );

      // Artwork thumbnail arrives on disk between provider disposals (no account change).
      final thumb = songCoverThumb(paths.cacheDir.path, coverKeyArriving);
      await thumb.parent.create(recursive: true);
      await thumb.writeAsBytes(arrivedBytes);

      // Second build finds the newly arrived local bytes with zero remote calls.
      expect(await readCover(localOnlyReq), arrivedBytes);
      expect(remoteCalls, 0);
    });

    test('disposing a cover tile cancels local library cover lookup and stops remaining DB queries', () async {
      final tempDir = await Directory.systemTemp.createTemp('browse-cov-can-');
      addTearDown(() => tempDir.delete(recursive: true));
      final paths = TestAppPaths.under(tempDir, create: false);
      await paths.ensureCreated();

      final gated = _GatedSelectCounter(gateOnSelect: 1);
      final gatedDb = AppDatabase(
        NativeDatabase.memory(setup: configureConnection).interceptWith(gated),
      );
      addTearDown(gatedDb.close);

      final srcId = await addSource(
        gatedDb,
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        name: 'Sub 1',
      );
      await addMount(gatedDb, srcId, root: 'https://s1.example');

      networkCost.setLevel(NetworkCostLevel.offline);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(gatedDb),
          networkCostProvider.overrideWithValue(networkCost),
          cloudAccountsProvider.overrideWith(
            (ref) => Stream.value([_account('sub-1', SourceKind.subsonic)]),
          ),
          cloudAccountPrefsProvider.overrideWith(_TestPrefsNotifier.new),
          cloudBrowseLookupProvider.overrideWithValue(
            browseLookup((uid, _) async => FakeCloudBrowse()),
          ),
          cloudBrowseAuthProvider.overrideWithValue((
            isNeedsLogin: (_) => false,
            reportAuthFailed: (_) {},
          )),
          cloudBrowseTouchProvider.overrideWithValue((_) async {}),
          appPathsProvider.overrideWithValue(paths),
        ],
      );
      addTearDown(container.dispose);
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();

      // Keep localLibraryCoverLookupProvider alive so only the tile's
      // CancelToken triggers cancellation when the tile disposes.
      final lookupSub = container.listen(
        localLibraryCoverLookupProvider,
        (_, _) {},
      );
      addTearDown(lookupSub.close);

      gated.selects = 0;
      final req = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        cardPx: 100,
        coverRef: 'missing-ref',
        localCoverKey: 'dd/0123456789abcdef0123456789abcdef',
        albumTitle: 'Missing Album',
        albumArtist: 'Missing Artist',
        trackLocators: const ['missing-loc'],
      );
      final tileSub = container.listen(
        cloudBrowseCoverProvider(req),
        (_, _) {},
      );
      await gated.reachedGate.future;
      expect(gated.selects, 1);

      // Dispose the tile while the first DB query is still in flight.
      tileSub.close();
      await pumpEventQueue();

      // Release the first query; remaining direct-key, locator, cover_src and
      // album-pair queries must not run.
      gated.releaseGate.complete();
      await pumpEventQueue();
      expect(gated.selects, 1);
      expect(
        container
            .read(browseCoverCacheProvider)
            .hasLocalMiss('sub-1', req.localLookupKey),
        isFalse,
      );
    });

    test('CloudBrowseCoverRequest snapshots trackLocators so list mutation after listen keeps identity and reuse', () async {
      var coverCalls = 0;
      final fake = FakeCloudBrowse(
        onCover: (_, _, _) async {
          coverCalls++;
          return Ok(Uint8List.fromList([0xFF, 0xD8, 0xAB]));
        },
      );
      final container = createContainer(
        accounts: [_account('sub-1', SourceKind.subsonic)],
        adapters: {'sub-1': fake},
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();

      final locators = <String>['loc-1'];
      final req1 = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        cardPx: 100,
        coverRef: 'snap-ref',
        trackLocators: locators,
      );
      final initialHash = req1.hashCode;

      final sub1 = container.listen(cloudBrowseCoverProvider(req1), (_, _) {});
      // Mutate caller's list after subscribing.
      locators.add('loc-2');

      expect(req1.trackLocators, ['loc-1']);
      expect(req1.hashCode, initialHash);
      expect(() => req1.trackLocators.add('loc-3'), throwsUnsupportedError);

      final reqEquivalent = CloudBrowseCoverRequest(
        kind: SourceKind.subsonic,
        uid: 'sub-1',
        cardPx: 100,
        coverRef: 'snap-ref',
        trackLocators: const ['loc-1'],
      );
      expect(req1, reqEquivalent);
      expect(req1.hashCode, reqEquivalent.hashCode);

      final bytes1 = await container.read(
        cloudBrowseCoverProvider(req1).future,
      );
      final bytes2 = await container.read(
        cloudBrowseCoverProvider(reqEquivalent).future,
      );
      expect(bytes1, [0xFF, 0xD8, 0xAB]);
      expect(bytes2, bytes1);
      expect(coverCalls, 1);

      sub1.close();
      await pumpEventQueue();
    });
  });

  group('Detail refresh, controller error handling, disposal guards and pruning', () {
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
        (firstPlaylist as BrowseItems<CloudPlaylistDetail>).value.playlist.name,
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

    test('detail refresh while initial build is pending stays loading and late first build never overwrites fresh detail for album, artist and playlist', () async {
      // Test both gated fetch AND gated touch across album, artist and playlist.
      final albumV1Gate = Completer<Result<CloudAlbumDetail, SourceError>>();
      final albumV2Gate = Completer<Result<CloudAlbumDetail, SourceError>>();
      var albumCalls = 0;

      final artistV1Gate = Completer<Result<CloudArtistDetail, SourceError>>();
      final artistV2Gate = Completer<Result<CloudArtistDetail, SourceError>>();
      var artistCalls = 0;

      final playlistTouchGate = Completer<void>();
      var gateNextTouch = false;
      var playlistCalls = 0;
      final playlistV2Gate =
          Completer<Result<CloudPlaylistDetail, SourceError>>();

      final fake = FakeCloudBrowse(
        onAlbum: (id, cancel) {
          albumCalls++;
          return albumCalls == 1 ? albumV1Gate.future : albumV2Gate.future;
        },
        onArtist: (id, cancel) {
          artistCalls++;
          return artistCalls == 1 ? artistV1Gate.future : artistV2Gate.future;
        },
        onPlaylist: (id, cancel) async {
          playlistCalls++;
          if (playlistCalls == 1) {
            return Ok(
              CloudPlaylistDetail(
                playlist: CloudPlaylistCard(
                  accountUid: 'sub-1',
                  id: id,
                  name: 'Playlist v1',
                ),
                songs: const [],
              ),
            );
          }
          return playlistV2Gate.future;
        },
      );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          networkCostProvider.overrideWithValue(networkCost),
          cloudAccountsProvider.overrideWith(
            (ref) => Stream.value([_account('sub-1', SourceKind.subsonic)]),
          ),
          cloudAccountPrefsProvider.overrideWith(_TestPrefsNotifier.new),
          cloudBrowseLookupProvider.overrideWithValue(
            browseLookup((uid, _) async => fake),
          ),
          cloudBrowseAuthProvider.overrideWithValue((
            isNeedsLogin: (_) => false,
            reportAuthFailed: (_) {},
          )),
          cloudBrowseTouchProvider.overrideWithValue((uid) async {
            if (gateNextTouch) {
              gateNextTouch = false;
              await playlistTouchGate.future;
            }
          }),
        ],
      );
      addTearDown(container.dispose);
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();

      // 1. Album: refresh while build #1 is pending -> stays loading; completing #1 late never overwrites v2.
      const albumArg = (kind: SourceKind.subsonic, id: 'al-race');
      final albumStates = <AsyncValue<BrowseResult<CloudAlbumDetail>?>>[];
      final albumSub = container.listen(
        cloudAlbumDetailProvider(albumArg),
        (_, next) => albumStates.add(next),
        fireImmediately: true,
      );
      addTearDown(albumSub.close);
      await pumpEventQueue();
      expect(albumCalls, 1);

      final albumRefresh = container
          .read(cloudAlbumDetailProvider(albumArg).notifier)
          .refresh();
      await pumpEventQueue();
      expect(albumCalls, 2);
      expect(
        container.read(cloudAlbumDetailProvider(albumArg)).isLoading,
        isTrue,
      );

      // Complete v2 first, verify v2, then release stale v1 -> v2 stays intact.
      albumV2Gate.complete(
        Ok(
          CloudAlbumDetail(
            album: _album('sub-1', 'al-race', 'Album v2'),
            songs: const [],
          ),
        ),
      );
      await albumRefresh;
      expect(
        (container.read(cloudAlbumDetailProvider(albumArg)).requireValue
                as BrowseItems<CloudAlbumDetail>)
            .value
            .album
            .title,
        'Album v2',
      );
      albumV1Gate.complete(
        Ok(
          CloudAlbumDetail(
            album: _album('sub-1', 'al-race', 'Album v1'),
            songs: const [],
          ),
        ),
      );
      await pumpEventQueue();
      expect(
        (container.read(cloudAlbumDetailProvider(albumArg)).requireValue
                as BrowseItems<CloudAlbumDetail>)
            .value
            .album
            .title,
        'Album v2',
      );
      expect(
        albumStates.where((s) => s.value is BrowseFailure<CloudAlbumDetail>),
        isEmpty,
      );

      // 2. Artist: release stale v1 WHILE v2 is still loading -> stays loading (no cancelled flash), then resolves to v2.
      const artistArg = (kind: SourceKind.subsonic, id: 'ar-race');
      final artistStates = <AsyncValue<BrowseResult<CloudArtistDetail>?>>[];
      final artistSub = container.listen(
        cloudArtistDetailProvider(artistArg),
        (_, next) => artistStates.add(next),
        fireImmediately: true,
      );
      addTearDown(artistSub.close);
      await pumpEventQueue();
      expect(artistCalls, 1);

      final artistRefresh = container
          .read(cloudArtistDetailProvider(artistArg).notifier)
          .refresh();
      await pumpEventQueue();
      expect(artistCalls, 2);

      artistV1Gate.complete(
        Ok(
          CloudArtistDetail(
            artist: const CloudArtistCard(
              accountUid: 'sub-1',
              id: 'ar-race',
              name: 'Artist v1',
            ),
            albums: const [],
          ),
        ),
      );
      await pumpEventQueue();
      expect(
        container.read(cloudArtistDetailProvider(artistArg)).isLoading,
        isTrue,
      );
      expect(
        artistStates.where((s) => s.value is BrowseFailure<CloudArtistDetail>),
        isEmpty,
      );

      artistV2Gate.complete(
        Ok(
          CloudArtistDetail(
            artist: const CloudArtistCard(
              accountUid: 'sub-1',
              id: 'ar-race',
              name: 'Artist v2',
            ),
            albums: const [],
          ),
        ),
      );
      await artistRefresh;
      expect(
        (container.read(cloudArtistDetailProvider(artistArg)).requireValue
                as BrowseItems<CloudArtistDetail>)
            .value
            .artist
            .name,
        'Artist v2',
      );

      // 3. Playlist: gate touch after fetching v1, refresh to v2, then release original touch -> v2 stays intact.
      gateNextTouch = true;
      const playlistArg = (kind: SourceKind.subsonic, id: 'pl-race');
      final playlistStates = <AsyncValue<BrowseResult<CloudPlaylistDetail>?>>[];
      final playlistSub = container.listen(
        cloudPlaylistDetailProvider(playlistArg),
        (_, next) => playlistStates.add(next),
        fireImmediately: true,
      );
      addTearDown(playlistSub.close);
      await pumpEventQueue();
      expect(playlistCalls, 1);

      final playlistRefresh = container
          .read(cloudPlaylistDetailProvider(playlistArg).notifier)
          .refresh();
      await pumpEventQueue();
      expect(playlistCalls, 2);
      expect(
        container.read(cloudPlaylistDetailProvider(playlistArg)).isLoading,
        isTrue,
      );

      playlistV2Gate.complete(
        Ok(
          CloudPlaylistDetail(
            playlist: const CloudPlaylistCard(
              accountUid: 'sub-1',
              id: 'pl-race',
              name: 'Playlist v2',
            ),
            songs: const [],
          ),
        ),
      );
      await playlistRefresh;
      expect(
        (container.read(cloudPlaylistDetailProvider(playlistArg)).requireValue
                as BrowseItems<CloudPlaylistDetail>)
            .value
            .playlist
            .name,
        'Playlist v2',
      );

      playlistTouchGate.complete();
      await pumpEventQueue();
      expect(
        (container.read(cloudPlaylistDetailProvider(playlistArg)).requireValue
                as BrowseItems<CloudPlaylistDetail>)
            .value
            .playlist
            .name,
        'Playlist v2',
      );
      expect(
        playlistStates.where(
          (s) => s.value is BrowseFailure<CloudPlaylistDetail>,
        ),
        isEmpty,
      );
    });

    testWidgets(
      'production lookup closes storage subscription on 10 s timeout, cancel, page close, account switch and provider disposal',
      (tester) async {
        var storageDisposes = 0;
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            networkCostProvider.overrideWithValue(networkCost),
            cloudAccountsProvider.overrideWith(
              (ref) => Stream.value([
                _account('sub-hung', SourceKind.subsonic, addedAt: 2),
                _account('sub-other', SourceKind.subsonic, addedAt: 1),
              ]),
            ),
            cloudAccountPrefsProvider.overrideWith(
              () => _TestPrefsNotifier(
                const CloudAccountPrefs(
                  view: {SourceKind.subsonic: 'sub-hung'},
                ),
              ),
            ),
            cloudBrowseAuthProvider.overrideWithValue((
              isNeedsLogin: (_) => false,
              reportAuthFailed: (_) {},
            )),
            cloudBrowseTouchProvider.overrideWithValue((_) async {}),
            cloudStorageProvider('sub-hung').overrideWith((ref) {
              ref.onDispose(() => storageDisposes++);
              return Completer<StorageProvider>().future;
            }),
          ],
        );
        addTearDown(container.dispose);
        container.listen(cloudAccountsProvider, (_, _) {});
        await tester.pump();

        // 1. 10 s runner timeout disposes cloudStorageProvider(uid).
        final pageSub = container.listen(
          cloudAlbumsProvider(SourceKind.subsonic),
          (_, _) {},
        );
        await tester.pump(Duration.zero);
        expect(storageDisposes, 0);

        await tester.pump(const Duration(seconds: 11));
        expect(
          container.read(cloudAlbumsProvider(SourceKind.subsonic)).error?.kind,
          SourceErrorKind.timeout,
        );
        pageSub.close();
        await tester.pump(Duration.zero);
        await tester.pump(Duration.zero);
        expect(storageDisposes, 1);

        // 2. Closing page while restore is hung disposes cloudStorageProvider(uid).
        final pageSub2 = container.listen(
          cloudAlbumsProvider(SourceKind.subsonic),
          (_, _) {},
        );
        await tester.pump(Duration.zero);
        pageSub2.close();
        await tester.pump(Duration.zero);
        await tester.pump(Duration.zero);
        expect(storageDisposes, 2);

        // 3. Direct caller cancel disposes cloudStorageProvider(uid).
        final cancelToken = CancelToken();
        final lookup = container.read(cloudBrowseLookupProvider);
        final directFuture = lookup('sub-hung', cancelToken, (a) async => a);
        await tester.pump(Duration.zero);
        cancelToken.cancel();
        await expectLater(
          directFuture,
          throwsA(
            isA<SourceError>().having(
              (e) => e.kind,
              'kind',
              SourceErrorKind.cancelled,
            ),
          ),
        );
        await tester.pump(Duration.zero);
        await tester.pump(Duration.zero);
        expect(storageDisposes, 3);

        // 4. Invalidating cloudBrowseLookupProvider disposes active storage subscription.
        final lookupSub = container.listen(
          cloudBrowseLookupProvider,
          (_, _) {},
        );
        addTearDown(lookupSub.close);
        final pendingOnInvalidate = container.read(cloudBrowseLookupProvider)(
          'sub-hung',
          CancelToken(),
          (a) async => a,
        );
        await tester.pump(Duration.zero);
        container.invalidate(cloudBrowseLookupProvider);
        await expectLater(
          pendingOnInvalidate,
          throwsA(
            isA<SourceError>().having(
              (e) => e.kind,
              'kind',
              SourceErrorKind.cancelled,
            ),
          ),
        );
        await tester.pump(Duration.zero);
        await tester.pump(Duration.zero);
        expect(storageDisposes, 4);

        // 5. Account switch while hung disposes cloudStorageProvider(uid).
        final pageSub3 = container.listen(
          cloudAlbumsProvider(SourceKind.subsonic),
          (_, _) {},
        );
        await tester.pump(Duration.zero);
        await container
            .read(cloudAccountPrefsProvider.notifier)
            .select(SourceKind.subsonic, 'sub-other');
        await tester.pump(Duration.zero);
        await tester.pump(Duration.zero);
        expect(storageDisposes, 5);
        pageSub3.close();
        await tester.pump(Duration.zero);
        await tester.pump(Duration.zero);

        // 6. Background browseTrackWriterProvider clientFor settles on the 10 s
        // deadline and disposes cloudStorageProvider(uid) while writer and
        // container remain mounted.
        final writerTemp = Directory.systemTemp.createTempSync('writer-t-');
        addTearDown(() => writerTemp.deleteSync(recursive: true));
        var writerStorageDisposes = 0;
        final writerContainer = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appPathsProvider.overrideWithValue(TestAppPaths.single(writerTemp)),
            cloudStorageProvider('sub-hung').overrideWith((ref) {
              ref.onDispose(() => writerStorageDisposes++);
              return Completer<StorageProvider>().future;
            }),
          ],
        );
        addTearDown(writerContainer.dispose);
        final writerSub = writerContainer.listen(
          browseTrackWriterProvider,
          (_, _) {},
        );
        addTearDown(writerSub.close);

        Object? writerError;
        var writerSettled = false;
        unawaited(
          Future<void>.sync(
            () => writerContainer.read(browseTrackWriterProvider).providerFor!(
              'sub-hung',
            ),
          ).then(
            (_) => writerSettled = true,
            onError: (Object err) {
              writerSettled = true;
              writerError = err;
            },
          ),
        );
        await tester.pump(Duration.zero);
        expect(writerSettled, isFalse);
        expect(writerStorageDisposes, 0);

        await tester.pump(const Duration(seconds: 11));
        await tester.pump(Duration.zero);
        await tester.pump(Duration.zero);
        expect(writerSettled, isTrue);
        expect(
          writerError,
          isA<SourceError>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.timeout,
          ),
        );
        expect(writerStorageDisposes, 1);
      },
    );

    test('production lookup during AsyncLoading reload waits for new attempt and failing restore runs once with no retry timers', () async {
      final http = SourceHttpClient();
      addTearDown(http.close);
      final address =
          (SourceAddress.parse('https://reload.example.test') as Ok).value
              as SourceAddress;
      final connections = testCloudConnections(
        (_, _) => SubsonicProvider(
          SubsonicClient.login(http, address, 'alice', 'secret'),
        ),
        http: http,
      );
      final validProvider = connections.openAccount(
        const Source(
          id: 1,
          uid: 'sub-reload',
          kind: 'subsonic',
          name: 'Reload',
          account: 'alice',
          root: 'https://reload.example.test',
          configJson: '{"auth":{"mode":"token"}}',
          addedAt: 0,
          updatedAt: 0,
        ),
      );

      var attempts = 0;
      final secondAttemptGate = Completer<StorageProvider>();
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          networkCostProvider.overrideWithValue(networkCost),
          cloudServicesProvider.overrideWithValue((
            connections: connections,
            decode: (_, _) async => throw UnimplementedError(),
            saveCover: (_) async => throw UnimplementedError(),
            metered: () => false,
          )),
          cloudStorageProvider('sub-reload').overrideWith((ref) async {
            attempts++;
            if (attempts == 1) {
              throw const SourceError(SourceErrorKind.authFailed);
            }
            return secondAttemptGate.future;
          }),
        ],
      );
      addTearDown(container.dispose);

      // Keep cloudStorageProvider alive after an initial authFailed error so
      // invalidating it enters AsyncLoading while retaining hasError == true.
      final keepAliveSub = container.listen(
        cloudStorageProvider('sub-reload'),
        (_, _) {},
      );
      addTearDown(keepAliveSub.close);
      await pumpEventQueue();
      expect(attempts, 1);
      expect(
        container.read(cloudStorageProvider('sub-reload')).hasError,
        isTrue,
      );

      container.invalidate(cloudStorageProvider('sub-reload'));
      final reloadingState = container.read(cloudStorageProvider('sub-reload'));
      expect(reloadingState.isLoading, isTrue);
      expect(reloadingState.hasError, isTrue);

      var settled = false;
      final lookupFuture = container
          .read(cloudBrowseLookupProvider)(
            'sub-reload',
            CancelToken(),
            (a) async => a,
          )
          .then((adapter) {
            settled = true;
            return adapter;
          });
      await pumpEventQueue();
      expect(settled, isFalse);

      secondAttemptGate.complete(validProvider);
      final adapter = await lookupFuture;
      expect(settled, isTrue);
      expect(adapter, isA<LibraryCloudBrowse>());
      expect(attempts, 2);

      // Separate failing restore with no extra listener runs once with zero retry timers.
      final activeTimers = <Timer>[];
      await runZoned(
        () async {
          var failAttempts = 0;
          var failDisposes = 0;
          final failContainer = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              networkCostProvider.overrideWithValue(networkCost),
              cloudStorageProvider('sub-once').overrideWith((ref) async {
                failAttempts++;
                ref.onDispose(() => failDisposes++);
                throw const SourceError(SourceErrorKind.authFailed);
              }),
            ],
          );
          addTearDown(failContainer.dispose);

          await expectLater(
            failContainer.read(cloudBrowseLookupProvider)(
              'sub-once',
              CancelToken(),
              (a) async => a,
            ),
            throwsA(
              isA<SourceError>().having(
                (e) => e.kind,
                'kind',
                SourceErrorKind.authFailed,
              ),
            ),
          );
          await pumpEventQueue();
          expect(failAttempts, 1);
          expect(failDisposes, 1);
          expect(activeTimers.where((t) => t.isActive), isEmpty);
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, f) {
            final timer = parent.createTimer(zone, duration, f);
            activeTimers.add(timer);
            return timer;
          },
        ),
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
            (ref) => Stream.value([_account('sub-auth', SourceKind.subsonic)]),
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

      final state2 = container2.read(cloudAlbumsProvider(SourceKind.subsonic));
      expect(state2.loading, isFalse);
      expect(state2.error?.kind, SourceErrorKind.authFailed);
      expect(reported, ['sub-auth']);
    });

    test('thrown lookup and decoration errors before and after disposal never stick loading or throw uncaught', () async {
      final logs = warnings();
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
        lookupOverride: (uid, _) async {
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

      var listState = container.read(cloudAlbumsProvider(SourceKind.subsonic));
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

      expect(
        logs.where((m) => m.contains('paged') && m.contains('Exception')),
        hasLength(2),
      );
      expect(logs.join(), isNot(contains('exploded')));
      expect(logs.join(), isNot(contains('boom on')));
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
        lookupOverride: (_, _) => lateErrorGate.future,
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
        final logs = warnings();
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
          logs.where((m) => m.contains('search') && m.contains('Exception')),
          hasLength(2),
        );
        expect(logs.join(), isNot(contains('exploded')));
        final sMore = container.read(
          cloudLibrarySearchProvider(SourceKind.subsonic),
        );
        expect(
          sMore,
          isA<CloudSearchLibraryResults>()
              .having((r) => r.loadingMoreSongs, 'loadingMoreSongs', isFalse)
              .having(
                (r) => r.result.songs.items.map((s) => s.locator),
                'songs',
                ['s1'],
              )
              .having(
                (r) => r.result.songs.nextPageToken,
                'nextPageToken',
                'p2',
              )
              .having(
                (r) => r.loadMoreError?.kind,
                'loadMoreError',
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
        await tester.pump(Duration.zero);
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
      final tokenCalls = <String?, int>{};
      final fake = FakeCloudBrowse(
        onAlbums: (pageToken, cancel) async {
          tokenCalls[pageToken] = (tokenCalls[pageToken] ?? 0) + 1;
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
              items: [
                _album('sub-1', 'A', 'A'),
                _album('sub-1', 'B', 'B'),
                _album('sub-1', 'C', 'C'),
              ],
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
      expect(tokenCalls, {null: 1, 'p2': 1});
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
      expect(tokenCalls, {null: 2, 'p2': 2});
      expect(
        container
            .read(cloudAlbumsProvider(SourceKind.subsonic))
            .items
            .map((a) => a.id),
        ['X', 'A', 'B', 'C'],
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

    test('invalidating browse service providers disposes old service instances and releases tracked generations', () async {
      final fakeSub = FakeCloudBrowse(
        onAlbums: (_, _) async =>
            Ok(BrowsePage(items: [_album('sub-1', 'a1', 'Album 1')])),
      );
      final fakeDav = FakeCloudBrowse(
        onLevel: (_, _, _) async => const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'f1', name: 'Folder 1')],
            files: [],
          ),
        ),
      );
      final container = createContainer(
        accounts: [
          _account('sub-1', SourceKind.subsonic),
          _account('dav-1', SourceKind.webdav),
        ],
        adapters: {'sub-1': fakeSub, 'dav-1': fakeDav},
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      await pumpEventQueue();

      final sessionCache = container.read(browseSessionCacheProvider);
      final oldLib = container.read(
        libraryBrowseServiceProvider(SourceKind.subsonic),
      );
      final oldFolder = container.read(
        folderBrowseServiceProvider(SourceKind.webdav),
      );

      expect(
        await oldLib.albums('sub-1', cancel: CancelToken()),
        isA<BrowseItems<BrowsePage<CloudAlbumCard>>>(),
      );
      expect(
        await oldFolder.level('dav-1', folderId: 'F1', cancel: CancelToken()),
        isA<BrowseItems<FolderBrowseLevel>>(),
      );
      expect(oldLib.trackedGenerationCount, 1);
      expect(oldFolder.trackedGenerationCount, 1);

      container.invalidate(libraryBrowseServiceProvider(SourceKind.subsonic));
      container.invalidate(folderBrowseServiceProvider(SourceKind.webdav));

      final nextLib = container.read(
        libraryBrowseServiceProvider(SourceKind.subsonic),
      );
      final nextFolder = container.read(
        folderBrowseServiceProvider(SourceKind.webdav),
      );

      expect(identical(oldLib, nextLib), isFalse);
      expect(identical(oldFolder, nextFolder), isFalse);
      // Session cache entries remain live while disposed services dropped
      // their tracked generation maps and removal listeners.
      expect(sessionCache.lengthOf(LibraryBrowseService.cacheKind), 1);
      expect(sessionCache.lengthOf(FolderBrowseService.cacheKind), 1);
      expect(oldLib.trackedGenerationCount, 0);
      expect(oldFolder.trackedGenerationCount, 0);
    });

    testWidgets(
      'search loadMore keeps page 1 results and token on failure and offline, then retries',
      (tester) async {
        var libraryPage2Outcome = 'error';
        var folderPage2Outcome = 'error';
        final fakeSub = FakeCloudBrowse(
          onLibrarySearch: (query, pageToken, _) async {
            if (pageToken == null) {
              return const Ok(
                CloudLibrarySearchResult(
                  songs: BrowsePage(
                    items: [
                      CloudSongItem(
                        accountUid: 'sub-1',
                        locator: 'song-1',
                        relPath: '',
                        serverTags: CloudSongTags(title: 'Shape of You'),
                      ),
                    ],
                    nextPageToken: 'page-2',
                  ),
                  albums: BrowsePage(
                    items: [
                      CloudAlbumCard(
                        accountUid: 'sub-1',
                        id: 'alb-1',
                        title: 'Divide',
                        artist: 'Ed Sheeran',
                      ),
                    ],
                  ),
                  artists: BrowsePage(items: []),
                ),
              );
            }
            if (libraryPage2Outcome == 'error') {
              return const Err(SourceError(SourceErrorKind.unreachable));
            }
            if (libraryPage2Outcome == 'offline') {
              return const Err(SourceError(SourceErrorKind.offline));
            }
            return const Ok(
              CloudLibrarySearchResult(
                songs: BrowsePage(
                  items: [
                    CloudSongItem(
                      accountUid: 'sub-1',
                      locator: 'song-2',
                      relPath: '',
                      serverTags: CloudSongTags(title: 'Perfect'),
                    ),
                  ],
                ),
                albums: BrowsePage(items: []),
                artists: BrowsePage(items: []),
              ),
            );
          },
        );
        final fakeFolder = FakeCloudBrowse(
          supportsServerSearch: true,
          onFolderSearch: (query, pageToken, _) async {
            if (pageToken == null) {
              return const Ok(
                FolderBrowsePage(
                  folders: [CloudFolder(id: 'dir-1', name: 'Pop')],
                  files: [],
                  nextPageToken: 'fp-2',
                ),
              );
            }
            if (folderPage2Outcome == 'error') {
              return const Err(SourceError(SourceErrorKind.timeout));
            }
            if (folderPage2Outcome == 'offline') {
              return const Err(SourceError(SourceErrorKind.offline));
            }
            return const Ok(
              FolderBrowsePage(
                folders: [CloudFolder(id: 'dir-2', name: 'Rock')],
                files: [],
              ),
            );
          },
        );
        final container = createContainer(
          accounts: [
            _account('sub-1', SourceKind.subsonic),
            _account('dav-1', SourceKind.webdav),
          ],
          adapters: {'sub-1': fakeSub, 'dav-1': fakeFolder},
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        container.listen(
          cloudLibrarySearchProvider(SourceKind.subsonic),
          (_, _) {},
        );
        container.listen(
          cloudFolderSearchProvider(SourceKind.webdav),
          (_, _) {},
        );
        await tester.pump(Duration.zero);

        final libCtrl = container.read(
          cloudLibrarySearchProvider(SourceKind.subsonic).notifier,
        );
        libCtrl.setQuery('ed sheeran');
        await tester.pump(CloudSearchController.debounceDuration);
        await tester.pump(Duration.zero);

        // Library page 2 error preserves page 1 + token.
        await libCtrl.loadMore();
        final libErr = container.read(
          cloudLibrarySearchProvider(SourceKind.subsonic),
        ) as CloudSearchLibraryResults;
        expect(libErr.result.songs.items.map((s) => s.locator), ['song-1']);
        expect(libErr.result.albums.items.map((a) => a.id), ['alb-1']);
        expect(libErr.result.songs.nextPageToken, 'page-2');
        expect(libErr.loadMoreError?.kind, SourceErrorKind.unreachable);
        expect(libErr.loadMoreOffline, isFalse);

        // Library page 2 offline preserves page 1 + token.
        libraryPage2Outcome = 'offline';
        await libCtrl.loadMore();
        final libOff = container.read(
          cloudLibrarySearchProvider(SourceKind.subsonic),
        ) as CloudSearchLibraryResults;
        expect(libOff.result.songs.items.map((s) => s.locator), ['song-1']);
        expect(libOff.result.songs.nextPageToken, 'page-2');
        expect(libOff.loadMoreOffline, isTrue);
        expect(libOff.loadMoreError, isNull);

        // Retry succeeds and appends page 2.
        libraryPage2Outcome = 'ok';
        await libCtrl.loadMore();
        final libOk = container.read(
          cloudLibrarySearchProvider(SourceKind.subsonic),
        ) as CloudSearchLibraryResults;
        expect(libOk.result.songs.items.map((s) => s.locator), [
          'song-1',
          'song-2',
        ]);
        expect(libOk.loadMoreOffline, isFalse);
        expect(libOk.loadMoreError, isNull);
        expect(libOk.hasMoreSongs, isFalse);

        // Folder search page 2 failure & offline preserve page 1 + token.
        final folderCtrl = container.read(
          cloudFolderSearchProvider(SourceKind.webdav).notifier,
        );
        folderCtrl.setQuery('pop');
        await tester.pump(CloudSearchController.debounceDuration);
        await tester.pump(Duration.zero);

        await folderCtrl.loadMore();
        final folderErr = container.read(
          cloudFolderSearchProvider(SourceKind.webdav),
        ) as CloudSearchFolderResults;
        expect(folderErr.folders.map((f) => f.folder.id), ['dir-1']);
        expect(folderErr.nextPageToken, 'fp-2');
        expect(folderErr.loadMoreError?.kind, SourceErrorKind.timeout);
        expect(folderErr.loadMoreOffline, isFalse);

        folderPage2Outcome = 'offline';
        await folderCtrl.loadMore();
        final folderOff = container.read(
          cloudFolderSearchProvider(SourceKind.webdav),
        ) as CloudSearchFolderResults;
        expect(folderOff.folders.map((f) => f.folder.id), ['dir-1']);
        expect(folderOff.nextPageToken, 'fp-2');
        expect(folderOff.loadMoreOffline, isTrue);
        expect(folderOff.loadMoreError, isNull);

        folderPage2Outcome = 'ok';
        await folderCtrl.loadMore();
        final folderOk = container.read(
          cloudFolderSearchProvider(SourceKind.webdav),
        ) as CloudSearchFolderResults;
        expect(folderOk.folders.map((f) => f.folder.id), ['dir-1', 'dir-2']);
        expect(folderOk.loadMoreOffline, isFalse);
        expect(folderOk.loadMoreError, isNull);
        expect(folderOk.hasMore, isFalse);
      },
    );

    testWidgets(
      'local folder search re-filters when session listings land between filterLocal and response',
      (tester) async {
        late ProviderContainer container;
        final fake = _PostFilterListingBrowse(
          onSupportsCheck: () {
            scheduleMicrotask(() {
              container
                  .read(folderSessionEntriesProvider)
                  .replaceLevel(
                    'dav-1',
                    null,
                    FolderBrowseLevel(
                      folders: [
                        BrowsedFolder(
                          folder: const CloudFolder(
                            id: 'dir-music',
                            name: 'Music',
                          ),
                          cover: NoCover(),
                        ),
                      ],
                      files: const [],
                    ),
                  );
            });
          },
        );
        container = createContainer(
          accounts: [_account('dav-1', SourceKind.webdav)],
          adapters: {'dav-1': fake},
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        container.listen(
          cloudFolderSearchProvider(SourceKind.webdav),
          (_, _) {},
        );
        await tester.pump(Duration.zero);

        final ctrl = container.read(
          cloudFolderSearchProvider(SourceKind.webdav).notifier,
        );
        ctrl.setQuery('music');
        await tester.pump(CloudSearchController.debounceDuration);
        await tester.pump(Duration.zero);

        final result = container.read(
          cloudFolderSearchProvider(SourceKind.webdav),
        ) as CloudSearchFolderResults;
        expect(result.isLocalFilter, isTrue);
        expect(result.folders.map((f) => f.folder.name).toList(), ['Music']);
      },
    );
  });

  group('a page that brings nothing but a new token', () {
    CloudSongItem hit(String locator) => _song('a', locator, locator);

    /// Pages by token; a missing one fails.
    Future<Result<T, SourceError>> answer<T>(
      List<String?> asked,
      Map<String?, T> pages,
      String? token,
    ) async {
      asked.add(token);
      return switch (pages[token]) {
        final page? => Ok(page),
        null => const Err(SourceError(SourceErrorKind.protocol)),
      };
    }

    BrowsePage<CloudAlbumCard> albums(List<String> ids, [String? next]) =>
        BrowsePage(
          items: [for (final id in ids) _album('a', id, id)],
          nextPageToken: next,
        );

    Future<(ProviderContainer, List<String?>)> openAlbums(
      Map<String?, BrowsePage<CloudAlbumCard>> pages,
    ) async {
      final asked = <String?>[];
      final container = createContainer(
        accounts: [_account('a', SourceKind.subsonic)],
        adapters: {
          'a': FakeCloudBrowse(
            onAlbums: (token, _) => answer(asked, pages, token),
          ),
        },
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      container.listen(cloudAlbumsProvider(SourceKind.subsonic), (_, _) {});
      await pumpEventQueue();
      return (container, asked);
    }

    CloudPagedListState<CloudAlbumCard> shown(ProviderContainer container) =>
        container.read(cloudAlbumsProvider(SourceKind.subsonic));

    test('a list reads on until something shows', () async {
      final (container, asked) = await openAlbums({
        null: albums([], '1'),
        '1': albums([], '2'),
        '2': albums(['x'], '3'),
      });
      expect(asked, [null, '1', '2']);
      expect(shown(container).items.single.id, 'x');
      expect(shown(container).nextPageToken, '3');
    });

    test('a list is empty only after the last page', () async {
      final (container, asked) = await openAlbums({
        null: albums([], '1'),
        '1': albums([], '2'),
        '2': albums([]),
      });
      expect(asked, [null, '1', '2']);
      expect(shown(container).items, isEmpty);
      expect(shown(container).hasMore, isFalse);
      expect(shown(container).error, isNull);
    });

    test('a token handed back again ends the list', () async {
      final (container, asked) = await openAlbums({
        null: albums([], '1'),
        '1': albums([], '1'),
      });
      expect(asked, [null, '1']);
      expect(shown(container).hasMore, isFalse);
    });

    test('songs added between two pages do not cut the list', () async {
      final (container, asked) = await openAlbums({
        null: albums(['x'], '1'),
        '1': albums(['x'], '2'),
        '2': albums(['y']),
      });
      await container
          .read(cloudAlbumsProvider(SourceKind.subsonic).notifier)
          .loadMore();
      expect(asked, [null, '1', '2']);
      expect(shown(container).items.map((a) => a.id), ['x', 'y']);
      expect(shown(container).hasMore, isFalse);
    });

    test('a server that ignores the offset stops at the page limit', () async {
      final (container, asked) = await openAlbums({
        for (var i = 0; i < 100; i++)
          i == 0 ? null : '$i': albums(['x'], '${i + 1}'),
      });
      await container
          .read(cloudAlbumsProvider(SourceKind.subsonic).notifier)
          .loadMore();
      expect(asked, hasLength(1 + maxEmptyPages));
      expect(shown(container).items.single.id, 'x');
      expect(shown(container).stalled, isTrue);
    });

    test('a failure on the way is retried from the page that failed', () async {
      final pages = {
        null: albums(['x'], '1'),
        '1': albums([], '2'),
      };
      final (container, asked) = await openAlbums(pages);
      final list = container.read(
        cloudAlbumsProvider(SourceKind.subsonic).notifier,
      );
      await list.loadMore();
      expect(shown(container).loadMoreFailed, isTrue);
      expect(shown(container).nextPageToken, '2');
      pages['2'] = albums(['y']);
      await list.loadMore();
      expect(asked, [null, '1', '2', '2']);
      expect(shown(container).items.map((a) => a.id), ['x', 'y']);
    });

    test('a throw on the way is retried from the page that threw', () async {
      final asked = <String?>[];
      final container = createContainer(
        accounts: [_account('a', SourceKind.subsonic)],
        adapters: {
          'a': FakeCloudBrowse(
            onAlbums: (token, _) async {
              asked.add(token);
              if (token == '2') throw StateError('broken page');
              return Ok(token == null ? albums(['x'], '1') : albums([], '2'));
            },
          ),
        },
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      container.listen(cloudAlbumsProvider(SourceKind.subsonic), (_, _) {});
      await pumpEventQueue();
      await container
          .read(cloudAlbumsProvider(SourceKind.subsonic).notifier)
          .loadMore();
      expect(asked, [null, '1', '2']);
      expect(shown(container).loadMoreFailed, isTrue);
      expect(shown(container).nextPageToken, '2');
    });

    test('a list stops at the page limit and reads on when asked', () async {
      // Twenty pages with nothing each time, then a song.
      final pages = {
        for (var i = 0; i < 45; i++)
          i == 0 ? null : '$i': albums([], '${i + 1}'),
        '45': albums(['x']),
      };
      final (container, asked) = await openAlbums(pages);
      expect(asked, hasLength(maxEmptyPages));
      expect(shown(container).stalled, isTrue);
      expect(shown(container).nextPageToken, '20');

      final list = container.read(
        cloudAlbumsProvider(SourceKind.subsonic).notifier,
      );
      await list.loadMore();
      expect(asked, hasLength(maxEmptyPages * 2));
      expect(shown(container).stalled, isTrue);
      expect(shown(container).nextPageToken, '40');

      await list.loadMore();
      expect(asked, hasLength(46));
      expect(shown(container).stalled, isFalse);
      expect(shown(container).items.single.id, 'x');
    });

    testWidgets('unlocking reloads a list and a search the lock cut off', (
      tester,
    ) async {
      final locked = ValueNotifier(false);
      addTearDown(locked.dispose);
      const cut = SourceError(SourceErrorKind.protocol);
      final answer = Completer<void>();
      final container = createContainer(
        accounts: [_account('a', SourceKind.subsonic)],
        locked: locked,
        adapters: {
          'a': FakeCloudBrowse(
            onAlbums: (_, _) async {
              await answer.future;
              return locked.value ? const Err(cut) : Ok(albums(['x']));
            },
            onLibrarySearch: (_, _, _) async => locked.value
                ? const Err(cut)
                : Ok(
                    CloudLibrarySearchResult(
                      songs: BrowsePage(items: [_song('a', 's1', 'Halo')]),
                      albums: const BrowsePage(items: []),
                      artists: const BrowsePage(items: []),
                    ),
                  ),
          ),
        },
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      final search = cloudLibrarySearchProvider(SourceKind.subsonic);
      container.listen(cloudAlbumsProvider(SourceKind.subsonic), (_, _) {});
      container.listen(search, (_, _) {});
      await tester.pump();
      container.read(search.notifier).setQuery('Halo');
      locked.value = true;
      answer.complete();
      await tester.pump(CloudSearchController.debounceDuration);
      await tester.pump();
      expect(shown(container).error, isNotNull);
      expect(container.read(search), isA<CloudSearchFailure>());

      locked.value = false;
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(shown(container).error, isNull);
      expect(shown(container).items.single.id, 'x');
      expect(container.read(search), isA<CloudSearchLibraryResults>());
    });

    test('a folder and a folder search stop at the page limit too', () async {
      var levels = 0;
      var searches = 0;
      FolderBrowsePage nothing(int page) => FolderBrowsePage(
        folders: const [],
        files: const [],
        nextPageToken: '$page',
      );
      final container = createContainer(
        accounts: [_account('a', SourceKind.webdav)],
        adapters: {
          'a': FakeCloudBrowse(
            supportsServerSearch: true,
            onLevel: (_, _, _) async => Ok(nothing(++levels)),
            onFolderSearch: (_, _, _) async => Ok(nothing(++searches)),
          ),
        },
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      final folder = folderBrowseControllerProvider(SourceKind.webdav);
      final search = cloudFolderSearchProvider(SourceKind.webdav);
      container.listen(folder, (_, _) {});
      container.listen(search, (_, _) {});
      await pumpEventQueue();
      expect(levels, maxEmptyPages);
      expect(container.read(folder).stalled, isTrue);
      expect(container.read(folder).nextPageToken, '20');
      await container.read(folder.notifier).loadMore();
      expect(levels, maxEmptyPages * 2);
      expect(container.read(folder).stalled, isTrue);

      await container.read(search.notifier).refresh('q');
      expect(searches, maxEmptyPages);
      await container.read(search.notifier).loadMore();
      expect(searches, maxEmptyPages * 2);
      final found = container.read(search) as CloudSearchFolderResults;
      expect(found.stalled, isTrue);
      expect(found.nextPageToken, '40');
    });

    test('a list that is gone asks for no further page', () async {
      final asked = <String?>[];
      final gate = Completer<void>();
      final container = createContainer(
        accounts: [_account('a', SourceKind.subsonic)],
        adapters: {
          'a': FakeCloudBrowse(
            onAlbums: (token, _) async {
              asked.add(token);
              await gate.future;
              return Ok(albums([], '${asked.length}'));
            },
          ),
        },
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      final held = container.listen(
        cloudAlbumsProvider(SourceKind.subsonic),
        (_, _) {},
      );
      await pumpEventQueue();
      held.close();
      await pumpEventQueue();
      gate.complete();
      await pumpEventQueue();
      expect(asked, [null]);
    });

    test('a folder reads on, at first and further down', () async {
      FolderBrowsePage level(List<String> files, [String? next]) =>
          FolderBrowsePage(
            folders: const [],
            files: [for (final f in files) hit(f)],
            nextPageToken: next,
          );
      final asked = <String?>[];
      final pages = {
        null: level([], '1'),
        '1': level([], '2'),
        '2': level(['x.mp3'], '3'),
        // A page of what is listed already brings nothing either.
        '3': level(['x.mp3'], '4'),
        '4': level([], '5'),
      };
      final container = createContainer(
        accounts: [_account('a', SourceKind.webdav)],
        adapters: {
          'a': FakeCloudBrowse(
            onLevel: (_, token, _) => answer(asked, pages, token),
          ),
        },
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      final provider = folderBrowseControllerProvider(SourceKind.webdav);
      container.listen(provider, (_, _) {});
      await pumpEventQueue();
      expect(asked, [null, '1', '2']);
      expect(container.read(provider).files.single.item.locator, 'x.mp3');

      await container.read(provider.notifier).loadMore();
      expect(container.read(provider).nextPageToken, '5');
      expect(container.read(provider).loadMoreFailed, isTrue);
      pages['5'] = level(['y.mp3']);
      await container.read(provider.notifier).loadMore();
      expect(asked, [null, '1', '2', '3', '4', '5', '5']);
      expect(container.read(provider).files.map((f) => f.item.locator), [
        'x.mp3',
        'y.mp3',
      ]);
      expect(container.read(provider).hasMore, isFalse);
    });

    test('a folder with nothing to the last page is empty', () async {
      final asked = <String?>[];
      final pages = {
        null: const FolderBrowsePage(
          folders: [],
          files: [],
          nextPageToken: '1',
        ),
        '1': const FolderBrowsePage(folders: [], files: []),
      };
      final container = createContainer(
        accounts: [_account('a', SourceKind.webdav)],
        adapters: {
          'a': FakeCloudBrowse(
            onLevel: (_, token, _) => answer(asked, pages, token),
          ),
        },
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      final provider = folderBrowseControllerProvider(SourceKind.webdav);
      container.listen(provider, (_, _) {});
      await pumpEventQueue();
      expect(asked, [null, '1']);
      expect(container.read(provider).loading, isFalse);
      expect(container.read(provider).hasMore, isFalse);
    });

    test('a library search reads on, at first and further down', () async {
      CloudLibrarySearchResult found(List<String> songs, [String? next]) =>
          CloudLibrarySearchResult(
            songs: BrowsePage(
              items: [for (final s in songs) hit(s)],
              nextPageToken: next,
            ),
            albums: const BrowsePage(items: []),
            artists: const BrowsePage(items: []),
          );
      final asked = <String?>[];
      final container = createContainer(
        accounts: [_account('a', SourceKind.subsonic)],
        adapters: {
          'a': FakeCloudBrowse(
            onLibrarySearch: (_, token, _) => answer(asked, {
              null: found([], '1'),
              '1': found(['x'], '2'),
              '2': found([], '3'),
              '3': found(['y']),
            }, token),
          ),
        },
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      final provider = cloudLibrarySearchProvider(SourceKind.subsonic);
      container.listen(provider, (_, _) {});
      await pumpEventQueue();
      final search = container.read(provider.notifier);
      await search.refresh('q');
      await search.loadMore();
      expect(asked, [null, '1', '2', '3']);
      final state = container.read(provider) as CloudSearchLibraryResults;
      expect(state.result.songs.items.map((s) => s.locator), ['x', 'y']);
      expect(state.result.songs.nextPageToken, isNull);
    });

    test('a folder search reads on, at first and further down', () async {
      FolderBrowsePage found(List<String> files, [String? next]) =>
          FolderBrowsePage(
            folders: const [],
            files: [for (final f in files) hit(f)],
            nextPageToken: next,
          );
      final asked = <String?>[];
      final container = createContainer(
        accounts: [_account('a', SourceKind.webdav)],
        adapters: {
          'a': FakeCloudBrowse(
            supportsServerSearch: true,
            onFolderSearch: (_, token, _) => answer(asked, {
              null: found([], '1'),
              '1': found(['x.mp3'], '2'),
              '2': found([], '3'),
              '3': found(['y.mp3']),
            }, token),
          ),
        },
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      final provider = cloudFolderSearchProvider(SourceKind.webdav);
      container.listen(provider, (_, _) {});
      await pumpEventQueue();
      final search = container.read(provider.notifier);
      await search.refresh('q');
      await search.loadMore();
      expect(asked, [null, '1', '2', '3']);
      final state = container.read(provider) as CloudSearchFolderResults;
      expect(state.files.map((f) => f.item.locator), ['x.mp3', 'y.mp3']);
      expect(state.hasMore, isFalse);
    });
  });

  group('search of a folder', () {
    CloudSongItem item(String locator) =>
        CloudSongItem(accountUid: 'a', locator: locator, relPath: locator);

    test('stays in it on refresh and further pages, one row each', () async {
      final asked = <(String, String?)>[];
      final container = createContainer(
        accounts: [_account('a', SourceKind.webdav)],
        adapters: {
          'a': FakeCloudBrowse(
            supportsServerSearch: true,
            onSearchInFolder: (folderId, _, token, _) async {
              asked.add((folderId, token));
              return Ok(
                FolderBrowsePage(
                  folders: const [],
                  files: [
                    item('Pop/a.mp3'),
                    if (token != null) item('Pop/b.mp3'),
                  ],
                  nextPageToken: token == null ? '1' : null,
                ),
              );
            },
          ),
        },
      );
      container.listen(cloudAccountsProvider, (_, _) {});
      final provider = cloudFolderSearchProvider(SourceKind.webdav);
      container.listen(provider, (_, _) {});
      await pumpEventQueue();
      final search = container.read(provider.notifier);
      search.setQuery('q', folderId: 'Pop');
      await search.refresh();
      await search.loadMore();
      final state = container.read(provider) as CloudSearchFolderResults;
      expect(state.files.map((f) => f.item.locator), [
        'Pop/a.mp3',
        'Pop/b.mp3',
      ]);

      await search.refresh();
      expect(asked, [('Pop', null), ('Pop', '1'), ('Pop', null)]);
    });

    test(
      'offline keeps the error and the folder as the list changes',
      () async {
        final container = createContainer(
          accounts: [_account('a', SourceKind.webdav)],
          adapters: {'a': FakeCloudBrowse(supportsServerSearch: true)},
        );
        container.listen(cloudAccountsProvider, (_, _) {});
        final provider = cloudFolderSearchProvider(SourceKind.webdav);
        container.listen(provider, (_, _) {});
        await pumpEventQueue();
        final session = container.read(folderSessionEntriesProvider);
        void list(List<String> locators) => session.appendPage(
          'a',
          null,
          FolderBrowseLevel(
            folders: const [],
            files: [
              for (final locator in locators)
                BrowsedFile(item: item(locator), title: 'quen'),
            ],
          ),
        );
        list(['Pop/1.mp3', 'Rock/2.mp3']);
        networkCost.setLevel(NetworkCostLevel.offline);
        final search = container.read(provider.notifier);
        search.setQuery('quen', folderId: 'Pop');
        await search.refresh();
        list(['Pop/3.mp3', 'Rock/4.mp3']);
        await pumpEventQueue();

        final state = container.read(provider) as CloudSearchFolderResults;
        expect(state.files.map((f) => f.item.locator), [
          'Pop/1.mp3',
          'Pop/3.mp3',
        ]);
        expect(state.serverError, isNotNull);
      },
    );
  });
}

class _PostFilterListingBrowse extends Fake implements FolderCloudBrowse {
  _PostFilterListingBrowse({required this.onSupportsCheck});

  final void Function() onSupportsCheck;
  bool _fired = false;

  @override
  bool get supportsServerSearch {
    if (!_fired) {
      _fired = true;
      onSupportsCheck();
    }
    return false;
  }
}
