import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/folder_exclusion.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/library/data/cloud/browse/account_browse_runner.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_session_cache.dart';
import 'package:hilody/src/library/data/cloud/browse/folder_browse_service.dart';
import 'package:hilody/src/library/data/cloud/browse/library_browse_service.dart';
import 'package:hilody/src/library/domain/cloud/browse/browse_result.dart';
import 'package:hilody/src/library/domain/cloud/browse/browse_search_filter.dart';
import 'package:hilody/src/library/domain/cloud/library_folder_cover.dart';
import 'package:hilody/src/media/domain/library_keys.dart';

import 'package:hilody_source_api/hilody_source_api.dart';

import 'package:hilody_source_api/testing.dart';

import '../../../database/support/test_db.dart';

class _FakeTimer implements Timer {
  _FakeTimer(this.duration, this._callback);

  final Duration duration;
  final void Function() _callback;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => _active ? 0 : 1;

  @override
  void cancel() {
    _active = false;
  }

  void fire() {
    if (!_active) return;
    _active = false;
    _callback();
  }
}

class _CountingInterceptor extends QueryInterceptor {
  int trackSelects = 0;
  void Function()? onTrackSelect;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final rows = await super.runSelect(executor, statement, args);
    if (statement.contains('FROM tracks')) {
      trackSelects++;
      onTrackSelect?.call();
    }
    return rows;
  }
}

CloudAlbumCard _album(String uid, String id, String title) =>
    CloudAlbumCard(accountUid: uid, id: id, title: title);

CloudArtistCard _artist(String uid, String id, String name) =>
    CloudArtistCard(accountUid: uid, id: id, name: name);

CloudPlaylistCard _playlist(String uid, String id, String name) =>
    CloudPlaylistCard(accountUid: uid, id: id, name: name);

CloudSongItem _davFile(String uid, String path) =>
    CloudSongItem(accountUid: uid, locator: path, relPath: path);

void main() {
  late AppDatabase db;
  late _CountingInterceptor queryCounter;

  setUp(() {
    queryCounter = _CountingInterceptor();
    db = AppDatabase(
      NativeDatabase.memory(setup: configureConnection)
          .interceptWith(queryCounter),
    );
  });

  tearDown(() => db.close());

  group('Shared runner contract across LibraryBrowseService and FolderBrowseService', () {
    for (final serviceKind in ['library', 'folder']) {
      group('$serviceKind service', () {
        late NetworkCostLevel network;
        late Set<String> needsLoginUids;
        late List<String> reportedAuthFailed;
        late List<String> touched;
        late List<_FakeTimer> timers;
        late AccountBrowseRunner runner;
        late BrowseSessionCache cache;
        late Map<String, FakeCloudBrowse> accounts;
        late LibraryBrowseService libraryService;
        late FolderBrowseService folderService;

        Future<BrowseResult<Object?>> invoke(
          String uid, {
          CancelToken? cancel,
        }) {
          final token = cancel ?? CancelToken();
          return serviceKind == 'library'
              ? libraryService.newest(uid, cancel: token)
              : folderService.openRoot(uid, cancel: token);
        }

        FakeCloudBrowse fakeFor({
          Future<Result<Object?, SourceError>> Function(CancelToken cancel)?
          onCall,
        }) => FakeCloudBrowse(
          onNewest: (pageToken, cancel) async {
            final res = await onCall!(cancel);
            return switch (res) {
              Ok() => const Ok(BrowsePage(items: [])),
              Err(:final error) => Err(error),
            };
          },
          onLevel: (folderId, pageToken, cancel) async {
            final res = await onCall!(cancel);
            return switch (res) {
              Ok() => const Ok(FolderBrowsePage(folders: [], files: [])),
              Err(:final error) => Err(error),
            };
          },
        );

        setUp(() {
          network = NetworkCostLevel.unmetered;
          needsLoginUids = <String>{};
          reportedAuthFailed = <String>[];
          touched = <String>[];
          timers = <_FakeTimer>[];
          accounts = <String, FakeCloudBrowse>{};
          runner = AccountBrowseRunner(
            networkCost: () => network,
            isNeedsLogin: needsLoginUids.contains,
            reportAuthFailed: (uid) {
              reportedAuthFailed.add(uid);
              needsLoginUids.add(uid);
            },
            createTimer: (duration, callback) {
              final timer = _FakeTimer(duration, callback);
              timers.add(timer);
              return timer;
            },
          );
          runner.setViewedAccount('acc-1');
          cache = BrowseSessionCache();
          libraryService = LibraryBrowseService(
            runner: runner,
            cache: cache,
            browseFor: (uid, _) => accounts[uid],
            touch: touched.add,
          );
          folderService = FolderBrowseService(
            runner: runner,
            cache: cache,
            db: db,
            browseFor: (uid, _) => accounts[uid],
            liveLibraryFolderKeys: (_) => const <String>{},
            touch: touched.add,
          );
        });

        tearDown(() => runner.dispose());

        test('viewed account failing returns BrowseFailure', () async {
          accounts['acc-1'] = fakeFor(
            onCall: (_) async =>
                const Err(SourceError(SourceErrorKind.unreachable)),
          );
          final res = await invoke('acc-1');
          expect(
            res,
            isA<BrowseFailure<Object?>>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.unreachable,
            ),
          );
        });

        test('timeout at 10 s returns timeout failure, cancels call, cleans up timers/listeners and ignores late auth/errors', () async {
          CancelToken? observedToken;
          final hung = Completer<Result<Object?, SourceError>>();
          accounts['acc-1'] = fakeFor(
            onCall: (token) {
              observedToken = token;
              return hung.future;
            },
          );

          final caller = CancelToken();
          BrowseResult<Object?>? outcome;
          final future = invoke(
            'acc-1',
            cancel: caller,
          ).then((value) => outcome = value);
          await Future<void>.delayed(Duration.zero);

          expect(timers, hasLength(1));
          expect(timers.single.duration, const Duration(seconds: 10));
          expect(timers.single.isActive, isTrue);
          expect(caller.listenerCount, 1);
          expect(outcome, isNull);
          expect(observedToken?.isCancelled, isFalse);

          timers.single.fire();
          await future;
          expect(
            outcome,
            isA<BrowseFailure<Object?>>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.timeout,
            ),
          );
          expect(observedToken?.isCancelled, isTrue);
          expect(timers.single.isActive, isFalse);
          expect(caller.listenerCount, 0);

          // Late 401 after timeout must not report authFailed.
          hung.complete(
            const Err(SourceError(SourceErrorKind.authFailed, statusCode: 401)),
          );
          await Future<void>.delayed(Duration.zero);
          expect(reportedAuthFailed, isEmpty);

          // Late thrown exception after timeout must not surface uncaught.
          final hungThrow = Completer<Result<Object?, SourceError>>();
          accounts['acc-1'] = fakeFor(onCall: (_) => hungThrow.future);
          final caller2 = CancelToken();
          final future2 = invoke('acc-1', cancel: caller2);
          await Future<void>.delayed(Duration.zero);
          timers.last.fire();
          final timedOut2 = await future2;
          expect(
            timedOut2,
            isA<BrowseFailure<Object?>>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.timeout,
            ),
          );
          expect(caller2.listenerCount, 0);
          hungThrow.completeError(StateError('late failure after timeout'));
          await Future<void>.delayed(Duration.zero);
          expect(reportedAuthFailed, isEmpty);
        });

        test('cleans up timer and caller listener after success, failure and cancellation', () async {
          // Success path.
          accounts['acc-1'] = fakeFor(onCall: (_) async => const Ok(null));
          final okToken = CancelToken();
          final okRes = await invoke('acc-1', cancel: okToken);
          expect(okRes, isA<BrowseItems<Object?>>());
          expect(timers.last.isActive, isFalse);
          expect(okToken.listenerCount, 0);

          // Failure path (use a fresh account to bypass cache).
          runner.setViewedAccount('acc-fail');
          accounts['acc-fail'] = fakeFor(
            onCall: (_) async =>
                const Err(SourceError(SourceErrorKind.unreachable)),
          );
          final failToken = CancelToken();
          final failRes = await invoke('acc-fail', cancel: failToken);
          expect(failRes, isA<BrowseFailure<Object?>>());
          expect(timers.last.isActive, isFalse);
          expect(failToken.listenerCount, 0);

          // Cancellation path.
          runner.setViewedAccount('acc-cancel');
          final pending = Completer<Result<Object?, SourceError>>();
          accounts['acc-cancel'] = fakeFor(onCall: (_) => pending.future);
          final cancelToken = CancelToken();
          final cancelFuture = invoke('acc-cancel', cancel: cancelToken);
          await Future<void>.delayed(Duration.zero);
          expect(timers.last.isActive, isTrue);
          expect(cancelToken.listenerCount, 1);

          cancelToken.cancel();
          final cancelRes = await cancelFuture;
          expect(
            cancelRes,
            isA<BrowseFailure<Object?>>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.cancelled,
            ),
          );
          expect(timers.last.isActive, isFalse);
          expect(cancelToken.listenerCount, 0);
        });

        test(
          'lookup that never resolves times out instead of hanging forever',
          () async {
            final hungLookup = Completer<FakeCloudBrowse?>();
            final localLibrary = LibraryBrowseService(
              runner: runner,
              cache: cache,
              browseFor: (_, _) => hungLookup.future,
              touch: touched.add,
            );
            final localFolder = FolderBrowseService(
              runner: runner,
              cache: cache,
              db: db,
              browseFor: (_, _) => hungLookup.future,
              liveLibraryFolderKeys: (_) => const <String>{},
              touch: touched.add,
            );
            final caller = CancelToken();
            final future = serviceKind == 'library'
                ? localLibrary.newest('acc-1', cancel: caller)
                : localFolder.openRoot('acc-1', cancel: caller);
            await Future<void>.delayed(Duration.zero);

            expect(timers, hasLength(1));
            timers.single.fire();
            final res = await future;
            expect(
              res,
              isA<BrowseFailure<Object?>>().having(
                (f) => f.error.kind,
                'kind',
                SourceErrorKind.timeout,
              ),
            );
            expect(timers.single.isActive, isFalse);
            expect(caller.listenerCount, 0);
          },
        );

        test('offline returns BrowseOffline with 0 network calls', () async {
          network = NetworkCostLevel.offline;
          var calls = 0;
          accounts['acc-1'] = fakeFor(
            onCall: (_) async {
              calls++;
              return const Ok(null);
            },
          );

          final res = await invoke('acc-1');
          expect(res, isA<BrowseOffline<Object?>>());
          expect(calls, 0);
        });

        test(
          '401 reports authFailed once and returns authFailed failure',
          () async {
            var calls = 0;
            accounts['acc-1'] = fakeFor(
              onCall: (_) async {
                calls++;
                return const Err(
                  SourceError(SourceErrorKind.authFailed, statusCode: 401),
                );
              },
            );

            final first = await invoke('acc-1');
            expect(
              first,
              isA<BrowseFailure<Object?>>().having(
                (f) => f.error.kind,
                'kind',
                SourceErrorKind.authFailed,
              ),
            );
            expect(reportedAuthFailed, ['acc-1']);
            expect(calls, 1);

            // Second call sees needsLogin and makes no network call or second report.
            final second = await invoke('acc-1');
            expect(
              second,
              isA<BrowseFailure<Object?>>().having(
                (f) => f.error.kind,
                'kind',
                SourceErrorKind.authFailed,
              ),
            );
            expect(reportedAuthFailed, ['acc-1']);
            expect(calls, 1);
          },
        );

        test('needsLogin account makes 0 calls even with warm cache', () async {
          var calls = 0;
          accounts['acc-1'] = fakeFor(
            onCall: (_) async {
              calls++;
              return const Ok(null);
            },
          );

          // Warm the session cache while logged in.
          final warm = await invoke('acc-1');
          expect(warm, isA<BrowseItems<Object?>>());
          expect(calls, 1);

          // Marking needsLogin must fail with authFailed instead of serving cache.
          needsLoginUids.add('acc-1');
          final res = await invoke('acc-1');
          expect(
            res,
            isA<BrowseFailure<Object?>>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.authFailed,
            ),
          );
          expect(calls, 1);
          expect(reportedAuthFailed, isEmpty);
        });

        test('switching viewed account cancels old call and rejects stale or unrelated accounts without cache hit or lookup', () async {
          var acc1Calls = 0;
          var acc2Calls = 0;
          var acc3Calls = 0;
          final lookedUp = <String>[];
          CancelToken? bToken;
          final bPending = Completer<Result<Object?, SourceError>>();

          accounts['acc-1'] = fakeFor(
            onCall: (_) async {
              acc1Calls++;
              return const Ok(null);
            },
          );
          accounts['acc-2'] = fakeFor(
            onCall: (token) {
              acc2Calls++;
              bToken = token;
              return bPending.future;
            },
          );
          accounts['acc-3'] = fakeFor(
            onCall: (_) async {
              acc3Calls++;
              return const Ok(null);
            },
          );

          final trackingLibrary = LibraryBrowseService(
            runner: runner,
            cache: cache,
            browseFor: (uid, _) {
              lookedUp.add(uid);
              return accounts[uid];
            },
            touch: touched.add,
          );
          final trackingFolder = FolderBrowseService(
            runner: runner,
            cache: cache,
            db: db,
            browseFor: (uid, _) {
              lookedUp.add(uid);
              return accounts[uid];
            },
            liveLibraryFolderKeys: (_) => const <String>{},
            touch: touched.add,
          );
          Future<BrowseResult<Object?>> callTracked(String uid) =>
              serviceKind == 'library'
              ? trackingLibrary.newest(uid, cancel: CancelToken())
              : trackingFolder.openRoot(uid, cancel: CancelToken());

          // Warm acc-1's cache while acc-1 is viewed.
          expect(await callTracked('acc-1'), isA<BrowseItems<Object?>>());
          expect(acc1Calls, 1);
          lookedUp.clear();

          // Independently bind acc-2 and start its pending call.
          runner.setViewedAccount('acc-2');
          final bFuture = callTracked('acc-2');
          await Future<void>.delayed(Duration.zero);
          expect(acc2Calls, 1);
          expect(bToken?.isCancelled, isFalse);

          // Stale acc-1 (even warmed) and unrelated acc-3 must be rejected
          // without lookup, without cancelling acc-2, and without cache hit.
          final staleA = await callTracked('acc-1');
          final unrelatedC = await callTracked('acc-3');
          expect(
            staleA,
            isA<BrowseFailure<Object?>>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.cancelled,
            ),
          );
          expect(
            unrelatedC,
            isA<BrowseFailure<Object?>>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.cancelled,
            ),
          );
          expect(lookedUp, ['acc-2']);
          expect(bToken?.isCancelled, isFalse);
          expect(acc1Calls, 1);
          expect(acc3Calls, 0);

          // Switching to acc-3 cancels acc-2's in-flight call.
          runner.setViewedAccount('acc-3');
          final bRes = await bFuture;
          expect(bToken?.isCancelled, isTrue);
          expect(
            bRes,
            isA<BrowseFailure<Object?>>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.cancelled,
            ),
          );

          // Null selection and disposed runner reject before cache or lookup.
          lookedUp.clear();
          runner.setViewedAccount(null);
          expect(
            await callTracked('acc-1'),
            isA<BrowseFailure<Object?>>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.cancelled,
            ),
          );
          expect(lookedUp, isEmpty);

          runner.dispose();
          runner.setViewedAccount('acc-1');
          expect(runner.viewedUid, isNull);
          expect(
            await callTracked('acc-1'),
            isA<BrowseFailure<Object?>>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.cancelled,
            ),
          );
          expect(lookedUp, isEmpty);
        });

        test('A -> B -> A generation change and slow lookup cancellation never dispatch adapter or cache stale results', () async {
          final lookupGate = Completer<FakeCloudBrowse?>();
          var adapterDispatches = 0;
          final slowAdapter = fakeFor(
            onCall: (_) async {
              adapterDispatches++;
              return const Ok(null);
            },
          );

          final localLibrary = LibraryBrowseService(
            runner: runner,
            cache: cache,
            browseFor: (_, _) => lookupGate.future,
            touch: touched.add,
          );
          final localFolder = FolderBrowseService(
            runner: runner,
            cache: cache,
            db: db,
            browseFor: (_, _) => lookupGate.future,
            liveLibraryFolderKeys: (_) => const <String>{},
            touch: touched.add,
          );

          final pending = serviceKind == 'library'
              ? localLibrary.newest('acc-1', cancel: CancelToken())
              : localFolder.openRoot('acc-1', cancel: CancelToken());
          await Future<void>.delayed(Duration.zero);

          // Bounce A -> B -> A while lookup is pending.
          runner.setViewedAccount('acc-2');
          runner.setViewedAccount('acc-1');

          lookupGate.complete(slowAdapter);
          final res = await pending;
          await pumpEventQueue();
          expect(
            res,
            isA<BrowseFailure<Object?>>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.cancelled,
            ),
          );
          expect(adapterDispatches, 0);
          expect(cache.lengthOf(serviceKind), 0);
        });

        test('rechecks offline and needsLogin after paused lookup with zero adapter calls', () async {
          var adapterCalls = 0;
          final adapter = FakeCloudBrowse(
            supportsServerSearch: true,
            onNewest: (_, _) async {
              adapterCalls++;
              return const Ok(BrowsePage(items: []));
            },
            onAlbum: (id, _) async {
              adapterCalls++;
              return Ok(
                CloudAlbumDetail(
                  album: _album('acc-1', id, 'Album'),
                  songs: const [],
                ),
              );
            },
            onLibrarySearch: (_, _, _) async {
              adapterCalls++;
              return const Ok(
                CloudLibrarySearchResult(
                  songs: BrowsePage(items: []),
                  albums: BrowsePage(items: []),
                  artists: BrowsePage(items: []),
                ),
              );
            },
            onLevel: (_, _, _) async {
              adapterCalls++;
              return const Ok(FolderBrowsePage(folders: [], files: []));
            },
            onFolderSearch: (_, _, _) async {
              adapterCalls++;
              return const Ok(FolderBrowsePage(folders: [], files: []));
            },
          );

          Future<BrowseResult<Object?>> runGated(
            Future<BrowseResult<Object?>> Function(
              LibraryBrowseService lib,
              FolderBrowseService folder,
            )
            action, {
            required void Function() whilePaused,
            FakeCloudBrowse? overrideAdapter,
          }) async {
            final gate = Completer<FakeCloudBrowse?>();
            final lib = LibraryBrowseService(
              runner: runner,
              cache: cache,
              browseFor: (_, _) => gate.future,
              touch: touched.add,
            );
            final folder = FolderBrowseService(
              runner: runner,
              cache: cache,
              db: db,
              browseFor: (_, _) => gate.future,
              liveLibraryFolderKeys: (_) => const <String>{},
              touch: touched.add,
            );
            final pending = action(lib, folder);
            await Future<void>.delayed(Duration.zero);
            whilePaused();
            gate.complete(overrideAdapter ?? adapter);
            final result = await pending;
            await pumpEventQueue();
            return result;
          }

          if (serviceKind == 'library') {
            for (final invokePath in [
              (LibraryBrowseService l, FolderBrowseService _) =>
                  l.newest('acc-1', cancel: CancelToken()),
              (LibraryBrowseService l, FolderBrowseService _) =>
                  l.album('acc-1', 'al-1', cancel: CancelToken()),
              (LibraryBrowseService l, FolderBrowseService _) =>
                  l.search('acc-1', 'jazz', cancel: CancelToken()),
            ]) {
              network = NetworkCostLevel.unmetered;
              needsLoginUids.clear();
              final off = await runGated(
                invokePath,
                whilePaused: () => network = NetworkCostLevel.offline,
              );
              expect(off, isA<BrowseOffline<Object?>>());

              network = NetworkCostLevel.unmetered;
              needsLoginUids.clear();
              final auth = await runGated(
                invokePath,
                whilePaused: () => needsLoginUids.add('acc-1'),
              );
              expect(
                auth,
                isA<BrowseFailure<Object?>>().having(
                  (f) => f.error.kind,
                  'kind',
                  SourceErrorKind.authFailed,
                ),
              );
            }
            expect(adapterCalls, 0);
            expect(reportedAuthFailed, isEmpty);
          } else {
            for (final invokePath in [
              (LibraryBrowseService _, FolderBrowseService f) =>
                  f.openRoot('acc-1', cancel: CancelToken()),
              (LibraryBrowseService _, FolderBrowseService f) => f.search(
                'acc-1',
                'rock',
                filterLocal: () =>
                    const FolderSearchHits(folders: [], files: []),
                cancel: CancelToken(),
              ),
              (LibraryBrowseService _, FolderBrowseService f) =>
                  f.searchServer('acc-1', 'rock', cancel: CancelToken()),
            ]) {
              network = NetworkCostLevel.unmetered;
              needsLoginUids.clear();
              final off = await runGated(
                invokePath,
                whilePaused: () => network = NetworkCostLevel.offline,
              );
              expect(off, isA<BrowseOffline<Object?>>());

              network = NetworkCostLevel.unmetered;
              needsLoginUids.clear();
              final auth = await runGated(
                invokePath,
                whilePaused: () => needsLoginUids.add('acc-1'),
              );
              expect(
                auth,
                isA<BrowseFailure<Object?>>().having(
                  (f) => f.error.kind,
                  'kind',
                  SourceErrorKind.authFailed,
                ),
              );
            }
            expect(adapterCalls, 0);
            expect(reportedAuthFailed, isEmpty);

            // Local folder filtering stays available when going offline during lookup.
            network = NetworkCostLevel.unmetered;
            needsLoginUids.clear();
            var localFilterCalls = 0;
            final localOnlyAdapter = FakeCloudBrowse(
              supportsServerSearch: false,
            );
            final localOk = await runGated(
              (_, f) => f.search(
                'acc-1',
                'jazz',
                filterLocal: () {
                  localFilterCalls++;
                  return FolderSearchHits(
                    folders: [
                      BrowsedFolder(
                        folder: const CloudFolder(id: 'f1', name: 'Jazz'),
                        cover: NoCover(),
                      ),
                    ],
                    files: const [],
                  );
                },
                cancel: CancelToken(),
              ),
              whilePaused: () => network = NetworkCostLevel.offline,
              overrideAdapter: localOnlyAdapter,
            );
            expect(
              localOk,
              isA<BrowseItems<FolderBrowseSearchResult>>()
                  .having((r) => r.value.isLocalFilter, 'isLocalFilter', isTrue)
                  .having((r) => r.value.folders.single.folder.id, 'id', 'f1'),
            );
            expect(localFilterCalls, 1);

            // Local folder filtering still blocks if account becomes needsLogin during lookup.
            network = NetworkCostLevel.unmetered;
            final localAuth = await runGated(
              (_, f) => f.search(
                'acc-1',
                'jazz',
                filterLocal: () {
                  localFilterCalls++;
                  return const FolderSearchHits(folders: [], files: []);
                },
                cancel: CancelToken(),
              ),
              whilePaused: () => needsLoginUids.add('acc-1'),
              overrideAdapter: localOnlyAdapter,
            );
            expect(
              localAuth,
              isA<BrowseFailure<FolderBrowseSearchResult>>().having(
                (f) => f.error.kind,
                'kind',
                SourceErrorKind.authFailed,
              ),
            );
            expect(localFilterCalls, 1);
          }
        });
      });
    }
  });

  group('LibraryBrowseService', () {
    late AccountBrowseRunner runner;
    late BrowseSessionCache cache;
    late List<String> touched;
    late Map<String, FakeCloudBrowse> accounts;
    late LibraryBrowseService service;

    setUp(() {
      touched = [];
      accounts = {};
      runner = AccountBrowseRunner(
        networkCost: () => NetworkCostLevel.unmetered,
        isNeedsLogin: (_) => false,
        reportAuthFailed: (_) {},
      );
      cache = BrowseSessionCache();
      runner.setViewedAccount('sub-1');
      service = LibraryBrowseService(
        runner: runner,
        cache: cache,
        browseFor: (uid, _) => accounts[uid],
        touch: touched.add,
      );
    });

    tearDown(() => runner.dispose());

    test(
      'preserves server order for newest, albums, artists, playlists',
      () async {
        accounts['sub-1'] = FakeCloudBrowse(
          onNewest: (_, _) async => Ok(
            BrowsePage(
              items: [
                _album('sub-1', 'z', 'Zebra'),
                _album('sub-1', 'a', 'Alpha'),
                _album('sub-1', 'm', 'Middle'),
              ],
            ),
          ),
          onAlbums: (_, _) async => Ok(
            BrowsePage(
              items: [
                _album('sub-1', 'b', 'Beta'),
                _album('sub-1', 'a', 'Alpha'),
              ],
            ),
          ),
          onArtists: (_, _) async => Ok(
            BrowsePage(
              items: [
                _artist('sub-1', '2', 'Second'),
                _artist('sub-1', '1', 'First'),
              ],
            ),
          ),
          onPlaylists: (_, _) async => Ok(
            BrowsePage(
              items: [
                _playlist('sub-1', 'p2', 'Late'),
                _playlist('sub-1', 'p1', 'Early'),
              ],
            ),
          ),
        );

        final newest = (await service.newest(
          'sub-1',
          cancel: CancelToken(),
        ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
        expect(newest.items.map((e) => e.id), ['z', 'a', 'm']);

        final albums = (await service.albums(
          'sub-1',
          cancel: CancelToken(),
        ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
        expect(albums.items.map((e) => e.id), ['b', 'a']);

        final artists = (await service.artists(
          'sub-1',
          cancel: CancelToken(),
        ) as BrowseItems<BrowsePage<CloudArtistCard>>).value;
        expect(artists.items.map((e) => e.id), ['2', '1']);

        final playlists = (await service.playlists(
          'sub-1',
          cancel: CancelToken(),
        ) as BrowseItems<BrowsePage<CloudPlaylistCard>>).value;
        expect(playlists.items.map((e) => e.id), ['p2', 'p1']);
      },
    );

    test('deduplicates cards by (uid, id) across pages within a traversal and caches raw pages', () async {
      var p2Calls = 0;
      accounts['sub-1'] = FakeCloudBrowse(
        onNewest: (token, _) async {
          if (token == null) {
            return Ok(
              BrowsePage(
                items: [
                  _album('sub-1', 'a1', 'One'),
                  _album('sub-1', 'a2', 'Two'),
                  _album('sub-1', 'a1', 'One Dup'),
                ],
                nextPageToken: 'p2',
              ),
            );
          }
          p2Calls++;
          return Ok(
            BrowsePage(
              items: [
                _album('sub-1', 'a2', 'Two Shifted'),
                _album('sub-1', 'a3', 'Three'),
              ],
            ),
          );
        },
      );
      accounts['sub-2'] = FakeCloudBrowse(
        onNewest: (_, _) async =>
            Ok(BrowsePage(items: [_album('sub-2', 'a1', 'Other Account One')])),
      );

      final traversal = <(String, String)>{};
      final p1 = (await service.newest(
        'sub-1',
        seen: traversal,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      expect(p1.items.map((e) => e.id), ['a1', 'a2']);
      expect(p1.nextPageToken, 'p2');

      final p2 = (await service.newest(
        'sub-1',
        pageToken: p1.nextPageToken,
        seen: traversal,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      expect(p2.items.map((e) => e.id), ['a3']);
      expect(p2.nextPageToken, isNull);
      expect(p2Calls, 1);

      // Replaying cached p2 without refresh under a fresh seen set returns both
      // original raw cards with zero new server calls.
      final p2Replayed = (await service.newest(
        'sub-1',
        pageToken: 'p2',
        seen: <(String, String)>{},
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      expect(p2Replayed.items.map((e) => e.id), ['a2', 'a3']);
      expect(p2Calls, 1);

      // Same id on another account is not dropped.
      runner.setViewedAccount('sub-2');
      final other = (await service.newest(
        'sub-2',
        seen: traversal,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      expect(other.items.map((e) => e.id), ['a1']);
    });

    test('LRU eviction of page 1 never pairs a fresh page 1 with an older cached page 2', () async {
      final tinyCache = BrowseSessionCache(capacityPerKind: 3);
      final tinyService = LibraryBrowseService(
        runner: runner,
        cache: tinyCache,
        browseFor: (uid, _) => accounts[uid],
        touch: touched.add,
      );
      var snapshot = 1;
      final albumTokenCalls = <String?, int>{};
      accounts['sub-1'] = FakeCloudBrowse(
        onAlbums: (token, _) async {
          albumTokenCalls[token] = (albumTokenCalls[token] ?? 0) + 1;
          if (snapshot == 1) {
            if (token == null) {
              return Ok(
                BrowsePage(
                  items: [_album('sub-1', 'A', 'A')],
                  nextPageToken: 'p2',
                ),
              );
            }
            return Ok(BrowsePage(items: [_album('sub-1', 'B', 'B')]));
          }
          if (token == null) {
            return Ok(
              BrowsePage(
                items: [_album('sub-1', 'X', 'X')],
                nextPageToken: 'p2',
              ),
            );
          }
          return Ok(
            BrowsePage(
              items: [_album('sub-1', 'A', 'A'), _album('sub-1', 'C', 'C')],
            ),
          );
        },
        onNewest: (_, _) async =>
            Ok(BrowsePage(items: [_album('sub-1', 'N1', 'Newest')])),
        onArtists: (_, _) async =>
            Ok(BrowsePage(items: [_artist('sub-1', 'AR1', 'Artist')])),
      );

      // Load albums p1, filler newest p1, then albums p2 -> cache order:
      // [albums:p1, newest:p1, albums:p2].
      await tinyService.albums('sub-1', cancel: CancelToken());
      await tinyService.newest('sub-1', cancel: CancelToken());
      await tinyService.albums('sub-1', pageToken: 'p2', cancel: CancelToken());
      expect(albumTokenCalls, {null: 1, 'p2': 1});

      // Insert artists p1 to evict albums:p1 (LRU) while newest:p1 is now LRU
      // and albums:p2 remains cached even after fresh albums:p1 is inserted.
      await tinyService.artists('sub-1', cancel: CancelToken());
      expect(tinyCache.lengthOf(LibraryBrowseService.cacheKind), 3);

      // Server advances to snapshot 2; reopening albums without refresh fetches
      // fresh p1 and must also fetch fresh p2 rather than serving snapshot-1 p2.
      snapshot = 2;
      final seen = <(String, String)>{};
      final p1 = (await tinyService.albums(
        'sub-1',
        seen: seen,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      final p2 = (await tinyService.albums(
        'sub-1',
        pageToken: p1.nextPageToken,
        seen: seen,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;

      expect([...p1.items, ...p2.items].map((e) => e.id), ['X', 'A', 'C']);
      expect(albumTokenCalls, {null: 2, 'p2': 2});
    });

    test('late first page and late continuation are rejected across refresh without mutating cache or seen set while unrelated keys stay warm', () async {
      final p1Gate =
          Completer<Result<BrowsePage<CloudAlbumCard>, SourceError>>();
      final p2Gate =
          Completer<Result<BrowsePage<CloudAlbumCard>, SourceError>>();
      var albumCalls = 0;
      var artistCalls = 0;
      var p2Calls = 0;
      accounts['sub-1'] = FakeCloudBrowse(
        onArtists: (_, _) async {
          artistCalls++;
          return Ok(BrowsePage(items: [_artist('sub-1', 'ar-warm', 'Warm')]));
        },
        onAlbums: (token, _) async {
          if (token == null) {
            albumCalls++;
            if (albumCalls == 1) return p1Gate.future;
            if (albumCalls == 2) {
              return Ok(
                BrowsePage(
                  items: [_album('sub-1', 'v2', 'V2')],
                  nextPageToken: 'p2',
                ),
              );
            }
            return Ok(
              BrowsePage(
                items: [_album('sub-1', 'v3', 'V3')],
                nextPageToken: 'p2',
              ),
            );
          }
          p2Calls++;
          if (p2Calls == 1) return p2Gate.future;
          return Ok(BrowsePage(items: [_album('sub-1', 'p2-v3', 'P2 V3')]));
        },
      );

      // Warm an unrelated list key to confirm it stays warm throughout.
      final artists1 = await service.artists('sub-1', cancel: CancelToken());
      expect(artists1, isA<BrowseItems<BrowsePage<CloudArtistCard>>>());
      expect(artistCalls, 1);

      // Case 1: gate first-page request, refresh with a separate token, then
      // release the older response.
      final seenOldP1 = <(String, String)>{};
      final oldP1Future = service.albums(
        'sub-1',
        seen: seenOldP1,
        cancel: CancelToken(),
      );
      await pumpEventQueue();
      expect(albumCalls, 1);

      final refreshedP1 = await service.albums(
        'sub-1',
        refresh: true,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>;
      expect(refreshedP1.value.items.map((e) => e.id), ['v2']);
      expect(albumCalls, 2);

      p1Gate.complete(Ok(BrowsePage(items: [_album('sub-1', 'v1', 'V1')])));
      final oldP1Result = await oldP1Future;
      expect(
        oldP1Result,
        isA<BrowseFailure<BrowsePage<CloudAlbumCard>>>().having(
          (f) => f.error.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      );
      expect(seenOldP1, isEmpty);

      // Next ordinary read hits warm v2 with zero extra server calls.
      final warmAfterOldP1 = await service.albums(
        'sub-1',
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>;
      expect(warmAfterOldP1.value.items.map((e) => e.id), ['v2']);
      expect(albumCalls, 2);

      // Case 2: gate p2 under v2, refresh p1 to v3, then release old p2.
      final seenOldP2 = <(String, String)>{};
      final oldP2Future = service.albums(
        'sub-1',
        pageToken: 'p2',
        seen: seenOldP2,
        cancel: CancelToken(),
      );
      await pumpEventQueue();
      expect(p2Calls, 1);

      final refreshedV3 = await service.albums(
        'sub-1',
        refresh: true,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>;
      expect(refreshedV3.value.items.map((e) => e.id), ['v3']);
      expect(albumCalls, 3);

      p2Gate.complete(
        Ok(BrowsePage(items: [_album('sub-1', 'p2-stale', 'Stale')])),
      );
      final oldP2Result = await oldP2Future;
      expect(
        oldP2Result,
        isA<BrowseFailure<BrowsePage<CloudAlbumCard>>>().having(
          (f) => f.error.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      );
      expect(seenOldP2, isEmpty);

      // Next ordinary read of p1 hits warm v3; p2 fetches fresh p2-v3.
      final warmV3 = await service.albums(
        'sub-1',
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>;
      expect(warmV3.value.items.map((e) => e.id), ['v3']);
      expect(albumCalls, 3);

      final freshP2 = await service.albums(
        'sub-1',
        pageToken: 'p2',
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>;
      expect(freshP2.value.items.map((e) => e.id), ['p2-v3']);
      expect(p2Calls, 2);

      // Unrelated key remained warm the entire time.
      final artists2 = await service.artists(
        'sub-1',
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudArtistCard>>;
      expect(artists2.value.items.map((e) => e.id), ['ar-warm']);
      expect(artistCalls, 1);
    });

    test('continuation started while first-page refresh is pending is rejected before dispatch without polluting cache or seen set', () async {
      final refreshGate =
          Completer<Result<BrowsePage<CloudAlbumCard>, SourceError>>();
      final staleP2Gate =
          Completer<Result<BrowsePage<CloudAlbumCard>, SourceError>>();
      var albumCalls = 0;
      var p2Calls = 0;
      accounts['sub-1'] = FakeCloudBrowse(
        onAlbums: (token, _) async {
          if (token == null) {
            albumCalls++;
            if (albumCalls == 1) {
              return Ok(
                BrowsePage(
                  items: [_album('sub-1', 'v1', 'V1')],
                  nextPageToken: 'p2',
                ),
              );
            }
            return refreshGate.future;
          }
          p2Calls++;
          if (!refreshGate.isCompleted) {
            return staleP2Gate.future;
          }
          return Ok(
            BrowsePage(items: [_album('sub-1', 'p2-fresh', 'P2 Fresh')]),
          );
        },
      );

      // Warm page 1 with token p2.
      final warmP1 = await service.albums(
        'sub-1',
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>;
      expect(warmP1.value.items.map((e) => e.id), ['v1']);
      expect(warmP1.value.nextPageToken, 'p2');
      expect(albumCalls, 1);

      // Gate refresh of page 1.
      final refreshFuture = service.albums(
        'sub-1',
        refresh: true,
        cancel: CancelToken(),
      );
      await pumpEventQueue();
      expect(albumCalls, 2);

      // Start an independent continuation while the refresh is still pending.
      final seenStaleP2 = <(String, String)>{};
      final staleP2Future = service.albums(
        'sub-1',
        pageToken: 'p2',
        seen: seenStaleP2,
        cancel: CancelToken(),
      );
      await pumpEventQueue();
      expect(p2Calls, 0);

      // Release refresh, then stale continuation gate if it ever dispatched.
      refreshGate.complete(
        Ok(
          BrowsePage(items: [_album('sub-1', 'v2', 'V2')], nextPageToken: 'p2'),
        ),
      );
      staleP2Gate.complete(
        Ok(BrowsePage(items: [_album('sub-1', 'p2-old', 'P2 Old')])),
      );

      final refreshedP1 =
          await refreshFuture as BrowseItems<BrowsePage<CloudAlbumCard>>;
      expect(refreshedP1.value.items.map((e) => e.id), ['v2']);

      final staleP2Result = await staleP2Future;
      expect(
        staleP2Result,
        isA<BrowseFailure<BrowsePage<CloudAlbumCard>>>().having(
          (f) => f.error.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      );
      expect(seenStaleP2, isEmpty);
      expect(p2Calls, 0);

      // Ordinary page-1 read stays warm on v2; ordinary p2 fetches fresh once.
      final warmV2 = await service.albums(
        'sub-1',
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>;
      expect(warmV2.value.items.map((e) => e.id), ['v2']);
      expect(albumCalls, 2);

      final freshSeen = <(String, String)>{};
      final freshP2 = await service.albums(
        'sub-1',
        pageToken: 'p2',
        seen: freshSeen,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>;
      expect(freshP2.value.items.map((e) => e.id), ['p2-fresh']);
      expect(p2Calls, 1);
    });

    test('keeps tracked page generation while a continuation is pending across LRU eviction of its list entries', () async {
      final tinyCache = BrowseSessionCache(capacityPerKind: 2);
      final tinyService = LibraryBrowseService(
        runner: runner,
        cache: tinyCache,
        browseFor: (uid, _) => accounts[uid],
        touch: touched.add,
      );
      final p2Gate =
          Completer<Result<BrowsePage<CloudAlbumCard>, SourceError>>();
      accounts['sub-1'] = FakeCloudBrowse(
        onAlbums: (token, _) async {
          if (token == null) {
            return Ok(
              BrowsePage(
                items: [_album('sub-1', 'a1', 'A1')],
                nextPageToken: 'p2',
              ),
            );
          }
          return p2Gate.future;
        },
        onNewest: (_, _) async =>
            Ok(BrowsePage(items: [_album('sub-1', 'n1', 'N1')])),
        onArtists: (_, _) async =>
            Ok(BrowsePage(items: [_artist('sub-1', 'ar1', 'AR1')])),
      );

      await tinyService.albums('sub-1', cancel: CancelToken());
      final pendingP2 = tinyService.albums(
        'sub-1',
        pageToken: 'p2',
        cancel: CancelToken(),
      );
      await pumpEventQueue();

      // Evict albums page 1 while albums p2 is still in flight.
      await tinyService.newest('sub-1', cancel: CancelToken());
      await tinyService.artists('sub-1', cancel: CancelToken());

      p2Gate.complete(Ok(BrowsePage(items: [_album('sub-1', 'a2', 'A2')])));
      final result = await pendingP2;
      expect(
        result,
        isA<BrowseItems<BrowsePage<CloudAlbumCard>>>().having(
          (r) => r.value.items.map((e) => e.id),
          'ids',
          ['a2'],
        ),
      );
    });

    test(
      'prunes page generation map entries on LRU eviction and account removal',
      () async {
        final tinyCache = BrowseSessionCache(capacityPerKind: 2);
        final tinyService = LibraryBrowseService(
          runner: runner,
          cache: tinyCache,
          browseFor: (uid, _) => accounts[uid],
          touch: touched.add,
        );
        accounts['sub-1'] = FakeCloudBrowse(
          onAlbums: (_, _) async =>
              Ok(BrowsePage(items: [_album('sub-1', 'a1', 'A1')])),
          onNewest: (_, _) async =>
              Ok(BrowsePage(items: [_album('sub-1', 'n1', 'N1')])),
          onArtists: (_, _) async =>
              Ok(BrowsePage(items: [_artist('sub-1', 'ar1', 'AR1')])),
        );
        accounts['sub-2'] = FakeCloudBrowse(
          onAlbums: (_, _) async =>
              Ok(BrowsePage(items: [_album('sub-2', 'b1', 'B1')])),
        );

        await tinyService.albums('sub-1', cancel: CancelToken());
        await tinyService.newest('sub-1', cancel: CancelToken());
        expect(tinyService.trackedGenerationCount, 2);

        // Third list evicts albums from LRU; generation map shrinks with it.
        await tinyService.artists('sub-1', cancel: CancelToken());
        expect(tinyService.trackedGenerationCount, 2);

        runner.setViewedAccount('sub-2');
        await tinyService.albums('sub-2', cancel: CancelToken());
        expect(tinyService.trackedGenerationCount, 2);

        // Removing sub-1 prunes its generation entries while keeping sub-2.
        tinyCache.retainAccounts({'sub-2'});
        expect(tinyService.trackedGenerationCount, 1);

        tinyCache.retainAccounts(const {});
        expect(tinyService.trackedGenerationCount, 0);
      },
    );

    test('account generation change cancels warm detail touch even when caller token is uncancelled', () async {
      Completer<void>? touchGate;
      final gatedService = LibraryBrowseService(
        runner: runner,
        cache: cache,
        browseFor: (uid, _) => accounts[uid],
        touch: (uid) async {
          touched.add(uid);
          if (touchGate != null) {
            await touchGate.future;
          }
        },
      );
      accounts['sub-1'] = FakeCloudBrowse(
        onAlbum: (id, _) async => Ok(
          CloudAlbumDetail(album: _album('sub-1', id, 'One'), songs: const []),
        ),
      );

      // Warm album detail cache first.
      expect(
        await gatedService.album('sub-1', 'a1', cancel: CancelToken()),
        isA<BrowseItems<CloudAlbumDetail>>(),
      );

      // Re-open from warm cache with touch gated; bounce A -> B -> A without
      // cancelling the caller token so only the account generation changes.
      touchGate = Completer<void>();
      final uncancelledCaller = CancelToken();
      final pending = gatedService.album(
        'sub-1',
        'a1',
        cancel: uncancelledCaller,
      );
      await Future<void>.delayed(Duration.zero);

      runner.setViewedAccount('sub-2');
      runner.setViewedAccount('sub-1');
      touchGate.complete();

      final result = await pending;
      expect(uncancelledCaller.isCancelled, isFalse);
      expect(
        result,
        isA<BrowseFailure<CloudAlbumDetail>>().having(
          (f) => f.error.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      );
    });

    test('first-page refresh discards downstream cached pages on shifted server snapshots', () async {
      final tokenCalls = <String?, int>{};
      var snapshot = 1;
      accounts['sub-1'] = FakeCloudBrowse(
        onAlbums: (token, _) async {
          tokenCalls[token] = (tokenCalls[token] ?? 0) + 1;
          if (snapshot == 1) {
            if (token == null) {
              return Ok(
                BrowsePage(
                  items: [_album('sub-1', 'A', 'A')],
                  nextPageToken: 'p2',
                ),
              );
            }
            return Ok(BrowsePage(items: [_album('sub-1', 'B', 'B')]));
          }
          if (snapshot == 2) {
            if (token == null) {
              return Ok(
                BrowsePage(
                  items: [_album('sub-1', 'X', 'X')],
                  nextPageToken: 'p2',
                ),
              );
            }
            return Ok(
              BrowsePage(
                items: [_album('sub-1', 'A', 'A'), _album('sub-1', 'B', 'B')],
              ),
            );
          }
          // Snapshot 3: overlap at page boundary (B on both p1 and p2).
          if (token == null) {
            return Ok(
              BrowsePage(
                items: [_album('sub-1', 'X', 'X'), _album('sub-1', 'B', 'B')],
                nextPageToken: 'p2',
              ),
            );
          }
          return Ok(
            BrowsePage(
              items: [_album('sub-1', 'B', 'B'), _album('sub-1', 'C', 'C')],
            ),
          );
        },
      );

      // Initial traversal: [A] then [B].
      final seen1 = <(String, String)>{};
      final p1a = (await service.albums(
        'sub-1',
        seen: seen1,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      final p2a = (await service.albums(
        'sub-1',
        pageToken: p1a.nextPageToken,
        seen: seen1,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      expect([...p1a.items, ...p2a.items].map((e) => e.id), ['A', 'B']);
      expect(tokenCalls, {null: 1, 'p2': 1});

      // Insert X at front -> refresh p1 must drop cached p2 so loading p2
      // fetches [A, B] instead of returning stale [B].
      snapshot = 2;
      final seen2 = <(String, String)>{};
      final p1b = (await service.albums(
        'sub-1',
        refresh: true,
        seen: seen2,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      final p2b = (await service.albums(
        'sub-1',
        pageToken: p1b.nextPageToken,
        seen: seen2,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      expect([...p1b.items, ...p2b.items].map((e) => e.id), ['X', 'A', 'B']);
      expect(tokenCalls, {null: 2, 'p2': 2});

      // Overlapping shift: [X, B] + [B, C] -> [X, B, C] with no duplicate B.
      snapshot = 3;
      final seen3 = <(String, String)>{};
      final p1c = (await service.albums(
        'sub-1',
        refresh: true,
        seen: seen3,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      final p2c = (await service.albums(
        'sub-1',
        pageToken: p1c.nextPageToken,
        seen: seen3,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      expect([...p1c.items, ...p2c.items].map((e) => e.id), ['X', 'B', 'C']);
      expect(tokenCalls, {null: 3, 'p2': 3});
    });

    test('touches account only on detail opens, never on list pages', () async {
      accounts['sub-1'] = FakeCloudBrowse(
        onNewest: (_, _) async =>
            Ok(BrowsePage(items: [_album('sub-1', 'a1', 'One')])),
        onAlbums: (_, _) async =>
            Ok(BrowsePage(items: [_album('sub-1', 'a1', 'One')])),
        onArtists: (_, _) async =>
            Ok(BrowsePage(items: [_artist('sub-1', 'ar1', 'Art')])),
        onPlaylists: (_, _) async =>
            Ok(BrowsePage(items: [_playlist('sub-1', 'pl1', 'Pl')])),
        onAlbum: (id, _) async => Ok(
          CloudAlbumDetail(album: _album('sub-1', id, 'One'), songs: const []),
        ),
        onArtist: (id, _) async => Ok(
          CloudArtistDetail(
            artist: _artist('sub-1', id, 'Art'),
            albums: const [],
          ),
        ),
        onPlaylist: (id, _) async => Ok(
          CloudPlaylistDetail(
            playlist: _playlist('sub-1', id, 'Pl'),
            songs: const [],
          ),
        ),
      );

      await service.newest('sub-1', cancel: CancelToken());
      await service.albums('sub-1', cancel: CancelToken());
      await service.artists('sub-1', cancel: CancelToken());
      await service.playlists('sub-1', cancel: CancelToken());
      expect(touched, isEmpty);

      await service.album('sub-1', 'a1', cancel: CancelToken());
      await service.artist('sub-1', 'ar1', cancel: CancelToken());
      await service.playlist('sub-1', 'pl1', cancel: CancelToken());
      expect(touched, ['sub-1', 'sub-1', 'sub-1']);
    });

    test('session cache hit makes 0 calls, refresh makes 1 call, switching accounts reuses cache', () async {
      var sub1Calls = 0;
      var sub2Calls = 0;
      accounts['sub-1'] = FakeCloudBrowse(
        onAlbums: (_, _) async {
          sub1Calls++;
          return Ok(
            BrowsePage(items: [_album('sub-1', 'a$sub1Calls', 'T$sub1Calls')]),
          );
        },
      );
      accounts['sub-2'] = FakeCloudBrowse(
        onAlbums: (_, _) async {
          sub2Calls++;
          return Ok(BrowsePage(items: [_album('sub-2', 'b1', 'B1')]));
        },
      );

      await service.albums('sub-1', cancel: CancelToken());
      expect(sub1Calls, 1);

      // Cache hit = 0 calls.
      await service.albums('sub-1', cancel: CancelToken());
      expect(sub1Calls, 1);

      // Switch to sub-2, then back to sub-1: sub-1 is still cached.
      runner.setViewedAccount('sub-2');
      await service.albums('sub-2', cancel: CancelToken());
      expect(sub2Calls, 1);
      runner.setViewedAccount('sub-1');
      await service.albums('sub-1', cancel: CancelToken());
      expect(sub1Calls, 1);

      // Refresh drops the key and makes 1 call.
      final refreshed = (await service.albums(
        'sub-1',
        refresh: true,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      expect(sub1Calls, 2);
      expect(refreshed.items.single.id, 'a2');
    });
  });

  group('FolderBrowseService', () {
    late AccountBrowseRunner runner;
    late BrowseSessionCache cache;
    late List<String> touched;
    late Map<String, FakeCloudBrowse> accounts;
    late Map<String, Set<String>> liveFolders;
    late FolderBrowseService service;
    late int davSourceId;

    setUp(() async {
      touched = [];
      accounts = {};
      liveFolders = {};
      runner = AccountBrowseRunner(
        networkCost: () => NetworkCostLevel.unmetered,
        isNeedsLogin: (_) => false,
        reportAuthFailed: (_) {},
      );
      cache = BrowseSessionCache();
      runner.setViewedAccount('dav-1');
      service = FolderBrowseService(
        runner: runner,
        cache: cache,
        db: db,
        browseFor: (uid, _) => accounts[uid],
        liveLibraryFolderKeys: (uid) => liveFolders[uid] ?? const {},
        touch: touched.add,
      );
      davSourceId = await addSource(
        db,
        kind: SourceKind.webdav,
        uid: 'dav-1',
        name: 'My WebDAV',
      );
      await addMount(db, davSourceId, root: 'https://dav.example/music');
    });

    tearDown(() => runner.dispose());

    test('a file without a row shows what its listing says, and a search '
        'finds it by that name', () async {
      accounts['dav-1'] = FakeCloudBrowse(
        onLevel: (_, _, _) async => const Ok(
          FolderBrowsePage(
            folders: [],
            files: [
              CloudSongItem(
                accountUid: 'dav-1',
                locator: 'Albums/07.mp3',
                relPath: '',
                listedTitle: 'Listed Title',
                listedArtist: 'Listed Artist',
                listedDuration: Duration(seconds: 61),
              ),
            ],
          ),
        ),
      );

      final level = (await service.level(
        'dav-1',
        folderId: 'Albums',
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>).value;

      final file = level.files.single;
      expect(
        (file.title, file.artist, file.durationMs, file.hasReadTags),
        ('Listed Title', 'Listed Artist', 61000, false),
      );
      expect(
        filterListedFolderEntries(
          folders: const [],
          files: level.files,
          query: 'listed tit',
        ).files,
        [file],
      );
    });

    test('a listed library folder takes its new name', () async {
      await addRemoteLibraryFolder(db, davSourceId, '100', 'Old', 1);
      liveFolders['dav-1'] = {'100'};
      accounts['dav-1'] = FakeCloudBrowse(
        onLevel: (folderId, pageToken, cancel) async => const Ok(
          FolderBrowsePage(
            folders: [
              CloudFolder(id: '100', name: 'New'),
              CloudFolder(id: '200', name: 'Other'),
            ],
            files: [],
          ),
        ),
      );
      Future<List<String>> names() async => [
        for (final f in await liveRemoteLibraryFolders(db, davSourceId))
          f.displayPath,
      ];

      // A source with real paths keeps its display path.
      await service.openRoot('dav-1', cancel: CancelToken());
      expect(await names(), ['Old']);

      final directly = FolderBrowseService(
        runner: runner,
        cache: BrowseSessionCache(),
        db: db,
        browseFor: (uid, _) => accounts[uid],
        liveLibraryFolderKeys: (uid) => liveFolders[uid]!,
        touch: touched.add,
        songsDirectlyInFolder: true,
      );
      await directly.openRoot('dav-1', cancel: CancelToken());
      expect(await names(), ['New']);
      directly.dispose();
    });

    test('opens the viewed account root directly with folderId null', () async {
      final requestedFolderIds = <String?>[];
      accounts['dav-1'] = FakeCloudBrowse(
        onLevel: (folderId, pageToken, cancel) async {
          requestedFolderIds.add(folderId);
          return const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'f-root-child', name: 'Albums')],
              files: [],
            ),
          );
        },
      );

      final res = await service.openRoot('dav-1', cancel: CancelToken());
      expect(requestedFolderIds, [null]);
      expect(
        (res as BrowseItems<FolderBrowseLevel>).value.folders.single.folder.id,
        'f-root-child',
      );
    });

    test('computes folder library state InLibrary, InLibraryVia via trailIds, and NoCover', () async {
      // Use opaque IDs without `/` to prove coverOf relies on trailIds, not path splitting.
      liveFolders['dav-1'] = {'opaque-direct', 'opaque-ancestor'};
      accounts['dav-1'] = FakeCloudBrowse(
        onLevel: (folderId, _, _) async => const Ok(
          FolderBrowsePage(
            folders: [
              CloudFolder(id: 'opaque-direct', name: 'Direct'),
              CloudFolder(id: 'opaque-child', name: 'Child'),
            ],
            files: [],
          ),
        ),
      );

      final underAncestor = (await service.level(
        'dav-1',
        folderId: 'opaque-parent',
        trailIds: const ['opaque-ancestor', 'opaque-parent'],
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>).value;
      expect(underAncestor.folders[0].cover, isA<InLibrary>());
      expect(
        underAncestor.folders[1].cover,
        isA<InLibraryVia>().having((c) => c.key, 'key', 'opaque-ancestor'),
      );

      final outside = (await service.level(
        'dav-1',
        folderId: 'opaque-other',
        trailIds: const ['opaque-other'],
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>).value;
      expect(outside.folders[0].cover, isA<InLibrary>());
      expect(outside.folders[1].cover, isA<NoCover>());

      // Whole-account library root ('') covers everything via ''.
      liveFolders['dav-1'] = {''};
      final wholeAccount = (await service.level(
        'dav-1',
        folderId: 'opaque-other',
        trailIds: const ['opaque-other'],
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>).value;
      expect(
        wholeAccount.folders[1].cover,
        isA<InLibraryVia>().having((c) => c.key, 'key', ''),
      );
    });

    test('paginates folder levels across 2 pages via nextPageToken', () async {
      final seenTokens = <String?>[];
      accounts['dav-1'] = FakeCloudBrowse(
        onLevel: (folderId, pageToken, _) async {
          seenTokens.add(pageToken);
          if (pageToken == null) {
            return Ok(
              FolderBrowsePage(
                folders: const [CloudFolder(id: 'f1', name: 'Folder 1')],
                files: [_davFile('dav-1', 'a.flac')],
                nextPageToken: 'page-2',
              ),
            );
          }
          return Ok(
            FolderBrowsePage(
              folders: const [CloudFolder(id: 'f2', name: 'Folder 2')],
              files: [_davFile('dav-1', 'b.flac')],
            ),
          );
        },
      );

      final p1 = (await service.level(
        'dav-1',
        folderId: 'root-sub',
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>).value;
      expect(p1.folders.map((f) => f.folder.id), ['f1']);
      expect(p1.files.map((f) => f.title), ['a']);
      expect(p1.nextPageToken, 'page-2');

      final p2 = (await service.level(
        'dav-1',
        folderId: 'root-sub',
        pageToken: p1.nextPageToken,
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>).value;
      expect(p2.folders.map((f) => f.folder.id), ['f2']);
      expect(p2.files.map((f) => f.title), ['b']);
      expect(p2.nextPageToken, isNull);
      expect(seenTokens, [null, 'page-2']);
    });

    test('shows what the row of a file says, read or not, else the file name stem', () async {
      // Track with tags_version > 0 (scanned tags available)
      await db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              uid: 'uid-scanned',
              sourceId: davSourceId,
              locator: 'Albums/01.flac',
              relPath: 'Albums/01.flac',
              title: 'Tagged Title',
              artist: const Value('Tagged Artist'),
              durationMs: const Value(215000),
              coverKey: const Value('cov-hash-1'),
              tagsVersion: const Value(2),
              addedAt: 1000,
              updatedAt: 1000,
            ),
          );
      // Tags not read yet: the names the source gave when it listed the file.
      await db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              uid: 'uid-untagged',
              sourceId: davSourceId,
              locator: 'Albums/02 - Raw Name.mp3',
              relPath: 'Albums/02 - Raw Name.mp3',
              title: 'Listed Title',
              artist: const Value('Listed Artist'),
              durationMs: const Value(61000),
              tagsVersion: const Value(0),
              addedAt: 1000,
              updatedAt: 1000,
            ),
          );
      // As a WebDAV scan leaves an unread row: the file name and nothing else.
      await db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              uid: 'uid-unread',
              sourceId: davSourceId,
              locator: 'Albums/04 - Unread.mp3',
              relPath: 'Albums/04 - Unread.mp3',
              title: '04 - Unread',
              addedAt: 1000,
              updatedAt: 1000,
            ),
          );

      accounts['dav-1'] = FakeCloudBrowse(
        onLevel: (_, _, _) async => Ok(
          FolderBrowsePage(
            folders: const [],
            files: [
              _davFile('dav-1', 'Albums/01.flac'),
              _davFile('dav-1', 'Albums/02 - Raw Name.mp3'),
              _davFile('dav-1', 'Albums/03.Brand.New.opus'),
              _davFile('dav-1', 'Albums/04 - Unread.mp3'),
            ],
          ),
        ),
      );

      final level = (await service.level(
        'dav-1',
        folderId: 'Albums',
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>).value;

      expect(level.files[0].hasReadTags, isTrue);
      expect(level.files[0].title, 'Tagged Title');
      expect(level.files[0].artist, 'Tagged Artist');
      expect(level.files[0].durationMs, 215000);
      expect(level.files[0].coverKey, 'cov-hash-1');

      expect(level.files[1].hasReadTags, isFalse);
      expect(level.files[1].title, 'Listed Title');
      expect(level.files[1].artist, 'Listed Artist');
      expect(level.files[1].durationMs, 61000);
      expect(level.files[1].coverKey, isNull);

      expect(level.files[2].hasReadTags, isFalse);
      expect(level.files[2].title, '03.Brand.New');
      expect(level.files[2].artist, isNull);

      expect(level.files[3].title, '04 - Unread');
      expect(level.files[3].artist, isNull);
      expect(level.files[3].durationMs, isNull);
    });

    test(
      'issues exactly 1 tracks DB query per level (batched at 500)',
      () async {
        accounts['dav-1'] = FakeCloudBrowse(
          onLevel: (folderId, _, _) async {
            final count = folderId == 'big' ? 600 : 25;
            return Ok(
              FolderBrowsePage(
                folders: const [],
                files: [
                  for (var i = 0; i < count; i++)
                    _davFile('dav-1', '$folderId/track-$i.flac'),
                ],
              ),
            );
          },
        );

        queryCounter.trackSelects = 0;
        await service.level('dav-1', folderId: 'small', cancel: CancelToken());
        expect(queryCounter.trackSelects, 1);

        queryCounter.trackSelects = 0;
        await service.level('dav-1', folderId: 'big', cancel: CancelToken());
        expect(queryCounter.trackSelects, 2);
      },
    );

    test(
      'touches account only when opening a folder, not root or next pages',
      () async {
        accounts['dav-1'] = FakeCloudBrowse(
          onLevel: (folderId, pageToken, _) async => Ok(
            FolderBrowsePage(
              folders: const [],
              files: const [],
              nextPageToken: pageToken == null ? 'p2' : null,
            ),
          ),
        );

        await service.openRoot('dav-1', cancel: CancelToken());
        expect(touched, isEmpty);

        await service.level('dav-1', folderId: 'Albums', cancel: CancelToken());
        expect(touched, ['dav-1']);

        // Next page of the same folder does not touch again.
        await service.level(
          'dav-1',
          folderId: 'Albums',
          pageToken: 'p2',
          cancel: CancelToken(),
        );
        expect(touched, ['dav-1']);
      },
    );

    test(
      'session cache hit makes 0 network calls and refresh makes 1 call',
      () async {
        var calls = 0;
        accounts['dav-1'] = FakeCloudBrowse(
          onLevel: (_, _, _) async {
            calls++;
            return const Ok(FolderBrowsePage(folders: [], files: []));
          },
        );

        await service.openRoot('dav-1', cancel: CancelToken());
        expect(calls, 1);

        await service.openRoot('dav-1', cancel: CancelToken());
        expect(calls, 1);

        await service.openRoot('dav-1', refresh: true, cancel: CancelToken());
        expect(calls, 2);
      },
    );

    test(
      'first-page folder refresh drops downstream cached continuation pages',
      () async {
        final tokenCalls = <String?, int>{};
        var snapshot = 1;
        accounts['dav-1'] = FakeCloudBrowse(
          onLevel: (folderId, pageToken, _) async {
            tokenCalls[pageToken] = (tokenCalls[pageToken] ?? 0) + 1;
            if (snapshot == 1) {
              if (pageToken == null) {
                return Ok(
                  FolderBrowsePage(
                    folders: const [CloudFolder(id: 'f1', name: 'One')],
                    files: [_davFile('dav-1', 'a.flac')],
                    nextPageToken: 'p2',
                  ),
                );
              }
              return Ok(
                FolderBrowsePage(
                  folders: const [CloudFolder(id: 'f2', name: 'Two')],
                  files: [_davFile('dav-1', 'b.flac')],
                ),
              );
            }
            if (pageToken == null) {
              return Ok(
                FolderBrowsePage(
                  folders: const [CloudFolder(id: 'f0', name: 'Zero')],
                  files: [_davFile('dav-1', 'x.flac')],
                  nextPageToken: 'p2',
                ),
              );
            }
            return Ok(
              FolderBrowsePage(
                folders: const [
                  CloudFolder(id: 'f1', name: 'One'),
                  CloudFolder(id: 'f2', name: 'Two'),
                ],
                files: [
                  _davFile('dav-1', 'a.flac'),
                  _davFile('dav-1', 'b.flac'),
                ],
              ),
            );
          },
        );

        await service.level('dav-1', folderId: 'Paged', cancel: CancelToken());
        await service.level(
          'dav-1',
          folderId: 'Paged',
          pageToken: 'p2',
          cancel: CancelToken(),
        );
        expect(tokenCalls, {null: 1, 'p2': 1});

        snapshot = 2;
        final p1 = (await service.level(
          'dav-1',
          folderId: 'Paged',
          refresh: true,
          cancel: CancelToken(),
        ) as BrowseItems<FolderBrowseLevel>).value;
        final p2 = (await service.level(
          'dav-1',
          folderId: 'Paged',
          pageToken: p1.nextPageToken,
          cancel: CancelToken(),
        ) as BrowseItems<FolderBrowseLevel>).value;

        expect([...p1.folders, ...p2.folders].map((f) => f.folder.id), [
          'f0',
          'f1',
          'f2',
        ]);
        expect([...p1.files, ...p2.files].map((f) => f.item.locator), [
          'x.flac',
          'a.flac',
          'b.flac',
        ]);
        expect(tokenCalls, {null: 2, 'p2': 2});
      },
    );

    test(
      'folder cache keys distinguish colons and null vs empty values',
      () async {
        final calls = <(String?, String?)>[];
        accounts['dav-1'] = FakeCloudBrowse(
          onLevel: (folderId, pageToken, _) async {
            calls.add((folderId, pageToken));
            final label = '${folderId ?? '<null>'}|${pageToken ?? '<null>'}';
            return Ok(
              FolderBrowsePage(
                folders: [CloudFolder(id: label, name: label)],
                files: const [],
              ),
            );
          },
        );

        final keys = <(String?, String?)>[
          ('a:b', 'c'),
          ('a', 'b:c'),
          (null, null),
          ('', null),
          (null, ''),
          ('', ''),
        ];

        for (final (folderId, pageToken) in keys) {
          final first = (await service.level(
            'dav-1',
            folderId: folderId,
            pageToken: pageToken,
            cancel: CancelToken(),
          ) as BrowseItems<FolderBrowseLevel>).value;
          final expected = '${folderId ?? '<null>'}|${pageToken ?? '<null>'}';
          expect(first.folders.single.folder.id, expected);
        }
        expect(calls, hasLength(keys.length));

        // Round-trip: every key hits its own distinct cached entry with 0 new calls.
        for (final (folderId, pageToken) in keys) {
          final cached = (await service.level(
            'dav-1',
            folderId: folderId,
            pageToken: pageToken,
            cancel: CancelToken(),
          ) as BrowseItems<FolderBrowseLevel>).value;
          final expected = '${folderId ?? '<null>'}|${pageToken ?? '<null>'}';
          expect(cached.folders.single.folder.id, expected);
        }
        expect(calls, hasLength(keys.length));
      },
    );

    test('cancellation during live-key decoration on a warmed folder skips touch and DB reads', () async {
      Completer<Set<String>>? gate;
      final gatedService = FolderBrowseService(
        runner: runner,
        cache: cache,
        db: db,
        browseFor: (uid, _) => accounts[uid],
        liveLibraryFolderKeys: (_) =>
            gate?.future ?? Future.value(const <String>{}),
        touch: touched.add,
      );
      accounts['dav-1'] = FakeCloudBrowse(
        onLevel: (_, _, _) async => Ok(
          FolderBrowsePage(
            folders: const [CloudFolder(id: 'sub', name: 'Sub')],
            files: [_davFile('dav-1', 'Albums/01.flac')],
          ),
        ),
      );

      // Warm folder 'Albums' in cache.
      final warm = await gatedService.level(
        'dav-1',
        folderId: 'Albums',
        cancel: CancelToken(),
      );
      expect(warm, isA<BrowseItems<FolderBrowseLevel>>());
      expect(touched, ['dav-1']);
      touched.clear();
      queryCounter.trackSelects = 0;

      // Re-open warmed folder with live-key lookup paused, then cancel.
      gate = Completer<Set<String>>();
      final cancel = CancelToken();
      final pending = gatedService.level(
        'dav-1',
        folderId: 'Albums',
        cancel: cancel,
      );
      await Future<void>.delayed(Duration.zero);

      cancel.cancel();
      gate.complete(const {'sub'});

      final res = await pending;
      expect(
        res,
        isA<BrowseFailure<FolderBrowseLevel>>().having(
          (f) => f.error.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      );
      expect(touched, isEmpty);
      expect(queryCounter.trackSelects, 0);
    });

    test(
      'cancellation stops subsequent DB chunk batches during file decoration',
      () async {
        final cancel = CancelToken();
        queryCounter.trackSelects = 0;
        queryCounter.onTrackSelect = cancel.cancel;
        addTearDown(() => queryCounter.onTrackSelect = null);

        accounts['dav-1'] = FakeCloudBrowse(
          onLevel: (_, _, _) async => Ok(
            FolderBrowsePage(
              folders: const [],
              files: [
                for (var i = 0; i < 600; i++)
                  _davFile('dav-1', 'big/track-$i.flac'),
              ],
            ),
          ),
        );

        final res = await service.level(
          'dav-1',
          folderId: 'big',
          cancel: cancel,
        );
        expect(
          res,
          isA<BrowseFailure<FolderBrowseLevel>>().having(
            (f) => f.error.kind,
            'kind',
            SourceErrorKind.cancelled,
          ),
        );
        expect(queryCounter.trackSelects, 1);
        expect(touched, isEmpty);
        expect(cache.lengthOf(FolderBrowseService.cacheKind), 0);
      },
    );

    test('account generation change cancels warm folder decoration without token cancellation', () async {
      Completer<Set<String>>? gate;
      final gatedService = FolderBrowseService(
        runner: runner,
        cache: cache,
        db: db,
        browseFor: (uid, _) => accounts[uid],
        liveLibraryFolderKeys: (_) =>
            gate?.future ?? Future.value(const <String>{}),
        touch: touched.add,
      );
      accounts['dav-1'] = FakeCloudBrowse(
        onLevel: (_, _, _) async => Ok(
          FolderBrowsePage(
            folders: const [CloudFolder(id: 'sub', name: 'Sub')],
            files: [_davFile('dav-1', 'Albums/01.flac')],
          ),
        ),
      );

      expect(
        await gatedService.level(
          'dav-1',
          folderId: 'Albums',
          cancel: CancelToken(),
        ),
        isA<BrowseItems<FolderBrowseLevel>>(),
      );
      touched.clear();
      queryCounter.trackSelects = 0;

      gate = Completer<Set<String>>();
      final uncancelledCaller = CancelToken();
      final pending = gatedService.level(
        'dav-1',
        folderId: 'Albums',
        cancel: uncancelledCaller,
      );
      await Future<void>.delayed(Duration.zero);

      runner.setViewedAccount('dav-2');
      runner.setViewedAccount('dav-1');
      gate.complete(const {'sub'});

      final res = await pending;
      expect(uncancelledCaller.isCancelled, isFalse);
      expect(
        res,
        isA<BrowseFailure<FolderBrowseLevel>>().having(
          (f) => f.error.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      );
      expect(touched, isEmpty);
      expect(queryCounter.trackSelects, 0);
    });

    test('LRU eviction of folder page 1 never pairs fresh page 1 with an older cached page 2', () async {
      final tinyCache = BrowseSessionCache(capacityPerKind: 3);
      final tinyService = FolderBrowseService(
        runner: runner,
        cache: tinyCache,
        db: db,
        browseFor: (uid, _) => accounts[uid],
        liveLibraryFolderKeys: (_) => const <String>{},
        touch: touched.add,
      );
      var snapshot = 1;
      final pagedCalls = <String?, int>{};
      accounts['dav-1'] = FakeCloudBrowse(
        onLevel: (folderId, pageToken, _) async {
          if (folderId == 'Other1' || folderId == 'Other2') {
            return const Ok(FolderBrowsePage(folders: [], files: []));
          }
          pagedCalls[pageToken] = (pagedCalls[pageToken] ?? 0) + 1;
          if (snapshot == 1) {
            if (pageToken == null) {
              return Ok(
                FolderBrowsePage(
                  folders: const [CloudFolder(id: 'f1', name: 'One')],
                  files: [_davFile('dav-1', 'a.flac')],
                  nextPageToken: 'p2',
                ),
              );
            }
            return Ok(
              FolderBrowsePage(
                folders: const [CloudFolder(id: 'f2', name: 'Two')],
                files: [_davFile('dav-1', 'b.flac')],
              ),
            );
          }
          if (pageToken == null) {
            return Ok(
              FolderBrowsePage(
                folders: const [CloudFolder(id: 'f0', name: 'Zero')],
                files: [_davFile('dav-1', 'x.flac')],
                nextPageToken: 'p2',
              ),
            );
          }
          return Ok(
            FolderBrowsePage(
              folders: const [CloudFolder(id: 'f3', name: 'Three')],
              files: [_davFile('dav-1', 'c.flac')],
            ),
          );
        },
      );

      // Cache order: [Paged:p1, Other1:p1, Paged:p2].
      await tinyService.level(
        'dav-1',
        folderId: 'Paged',
        cancel: CancelToken(),
      );
      await tinyService.level(
        'dav-1',
        folderId: 'Other1',
        cancel: CancelToken(),
      );
      await tinyService.level(
        'dav-1',
        folderId: 'Paged',
        pageToken: 'p2',
        cancel: CancelToken(),
      );
      expect(pagedCalls, {null: 1, 'p2': 1});

      // Evict Paged:p1 while Other1:p1 becomes LRU and Paged:p2 stays cached.
      await tinyService.level(
        'dav-1',
        folderId: 'Other2',
        cancel: CancelToken(),
      );

      snapshot = 2;
      final p1 = (await tinyService.level(
        'dav-1',
        folderId: 'Paged',
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>).value;
      final p2 = (await tinyService.level(
        'dav-1',
        folderId: 'Paged',
        pageToken: p1.nextPageToken,
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>).value;

      expect([...p1.folders, ...p2.folders].map((f) => f.folder.id), [
        'f0',
        'f3',
      ]);
      expect(pagedCalls, {null: 2, 'p2': 2});
    });

    test('late folder page 1, decoration-superseded page 1, and late continuation are rejected across refresh without cache or touch effects while unrelated folders stay warm', () async {
      final p1Gate = Completer<Result<FolderBrowsePage, SourceError>>();
      final p2Gate = Completer<Result<FolderBrowsePage, SourceError>>();
      Completer<Set<String>>? decorateGate;
      var targetCalls = 0;
      var keepWarmCalls = 0;
      var p2Calls = 0;
      final gatedService = FolderBrowseService(
        runner: runner,
        cache: cache,
        db: db,
        browseFor: (uid, _) => accounts[uid],
        liveLibraryFolderKeys: (_) async {
          final gate = decorateGate;
          if (gate != null) {
            decorateGate = null;
            return gate.future;
          }
          return const <String>{};
        },
        touch: touched.add,
      );
      accounts['dav-1'] = FakeCloudBrowse(
        onLevel: (folderId, pageToken, _) async {
          if (folderId == 'KeepWarm') {
            keepWarmCalls++;
            return const Ok(
              FolderBrowsePage(
                folders: [CloudFolder(id: 'kw', name: 'Warm')],
                files: [],
              ),
            );
          }
          if (pageToken == null) {
            targetCalls++;
            if (targetCalls == 1) return p1Gate.future;
            if (targetCalls == 2) {
              return const Ok(
                FolderBrowsePage(
                  folders: [CloudFolder(id: 'v2', name: 'V2')],
                  files: [],
                  nextPageToken: 'p2',
                ),
              );
            }
            if (targetCalls == 3) {
              return const Ok(
                FolderBrowsePage(
                  folders: [CloudFolder(id: 'v3', name: 'V3')],
                  files: [],
                  nextPageToken: 'p2',
                ),
              );
            }
            if (targetCalls == 4) {
              return const Ok(
                FolderBrowsePage(
                  folders: [CloudFolder(id: 'v4-old-dec', name: 'OldDec')],
                  files: [],
                ),
              );
            }
            return const Ok(
              FolderBrowsePage(
                folders: [CloudFolder(id: 'v5', name: 'V5')],
                files: [],
              ),
            );
          }
          p2Calls++;
          if (p2Calls == 1) return p2Gate.future;
          return const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'p2-v3', name: 'P2 V3')],
              files: [],
            ),
          );
        },
      );

      // Warm an unrelated folder first.
      expect(
        await gatedService.level(
          'dav-1',
          folderId: 'KeepWarm',
          cancel: CancelToken(),
        ),
        isA<BrowseItems<FolderBrowseLevel>>(),
      );
      expect(keepWarmCalls, 1);
      touched.clear();

      // Case 1: gate first-page request, refresh with another token, then
      // release the older response.
      final oldP1Future = gatedService.level(
        'dav-1',
        folderId: 'Target',
        cancel: CancelToken(),
      );
      await pumpEventQueue();
      expect(targetCalls, 1);

      final refreshedV2 = await gatedService.level(
        'dav-1',
        folderId: 'Target',
        refresh: true,
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>;
      expect(refreshedV2.value.folders.map((f) => f.folder.id), ['v2']);
      expect(touched, ['dav-1']);
      touched.clear();

      p1Gate.complete(
        const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'v1', name: 'V1')],
            files: [],
          ),
        ),
      );
      final oldP1Result = await oldP1Future;
      expect(
        oldP1Result,
        isA<BrowseFailure<FolderBrowseLevel>>().having(
          (f) => f.error.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      );
      expect(touched, isEmpty);

      // Next ordinary read hits warm v2 with zero extra server calls.
      final warmAfterOldP1 = await gatedService.level(
        'dav-1',
        folderId: 'Target',
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>;
      expect(warmAfterOldP1.value.folders.map((f) => f.folder.id), ['v2']);
      expect(targetCalls, 2);

      // Case 2: gate p2 across refresh, then release old p2.
      final oldP2Future = gatedService.level(
        'dav-1',
        folderId: 'Target',
        pageToken: 'p2',
        cancel: CancelToken(),
      );
      await pumpEventQueue();
      expect(p2Calls, 1);

      final refreshedV3 = await gatedService.level(
        'dav-1',
        folderId: 'Target',
        refresh: true,
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>;
      expect(refreshedV3.value.folders.map((f) => f.folder.id), ['v3']);
      expect(targetCalls, 3);
      touched.clear();

      p2Gate.complete(
        const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'p2-stale', name: 'Stale')],
            files: [],
          ),
        ),
      );
      final oldP2Result = await oldP2Future;
      expect(
        oldP2Result,
        isA<BrowseFailure<FolderBrowseLevel>>().having(
          (f) => f.error.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      );
      expect(touched, isEmpty);

      // Warm p1 stays v3; p2 fetches fresh p2-v3.
      final warmV3 = await gatedService.level(
        'dav-1',
        folderId: 'Target',
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>;
      expect(warmV3.value.folders.map((f) => f.folder.id), ['v3']);
      expect(targetCalls, 3);

      final freshP2 = await gatedService.level(
        'dav-1',
        folderId: 'Target',
        pageToken: 'p2',
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>;
      expect(freshP2.value.folders.map((f) => f.folder.id), ['p2-v3']);
      expect(p2Calls, 2);

      // Case 3: supersede during folder decoration; late completion must not
      // overwrite v5 or call touch.
      decorateGate = Completer<Set<String>>();
      final decGate = decorateGate!;
      final decOldFuture = gatedService.level(
        'dav-1',
        folderId: 'Target',
        refresh: true,
        cancel: CancelToken(),
      );
      await pumpEventQueue();
      expect(targetCalls, 4);

      final refreshedV5 = await gatedService.level(
        'dav-1',
        folderId: 'Target',
        refresh: true,
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>;
      expect(refreshedV5.value.folders.map((f) => f.folder.id), ['v5']);
      expect(targetCalls, 5);
      touched.clear();

      decGate.complete(const <String>{});
      final decOldResult = await decOldFuture;
      expect(
        decOldResult,
        isA<BrowseFailure<FolderBrowseLevel>>().having(
          (f) => f.error.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      );
      expect(touched, isEmpty);

      final warmV5 = await gatedService.level(
        'dav-1',
        folderId: 'Target',
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>;
      expect(warmV5.value.folders.map((f) => f.folder.id), ['v5']);
      expect(targetCalls, 5);

      // Unrelated folder remained warm throughout.
      final warmKeep = await gatedService.level(
        'dav-1',
        folderId: 'KeepWarm',
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>;
      expect(warmKeep.value.folders.map((f) => f.folder.id), ['kw']);
      expect(keepWarmCalls, 1);
    });

    test('folder continuation started while first-page refresh is pending is rejected before dispatch without polluting cache', () async {
      final refreshGate = Completer<Result<FolderBrowsePage, SourceError>>();
      final staleP2Gate = Completer<Result<FolderBrowsePage, SourceError>>();
      var targetCalls = 0;
      var p2Calls = 0;
      accounts['dav-1'] = FakeCloudBrowse(
        onLevel: (_, pageToken, _) async {
          if (pageToken == null) {
            targetCalls++;
            if (targetCalls == 1) {
              return const Ok(
                FolderBrowsePage(
                  folders: [CloudFolder(id: 'v1', name: 'V1')],
                  files: [],
                  nextPageToken: 'p2',
                ),
              );
            }
            return refreshGate.future;
          }
          p2Calls++;
          if (!refreshGate.isCompleted) {
            return staleP2Gate.future;
          }
          return const Ok(
            FolderBrowsePage(
              folders: [CloudFolder(id: 'p2-fresh', name: 'P2 Fresh')],
              files: [],
            ),
          );
        },
      );

      // Warm page 1 with token p2.
      final warmP1 = await service.level(
        'dav-1',
        folderId: 'Target',
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>;
      expect(warmP1.value.folders.map((f) => f.folder.id), ['v1']);
      expect(warmP1.value.nextPageToken, 'p2');
      expect(targetCalls, 1);
      touched.clear();

      // Gate refresh of page 1.
      final refreshFuture = service.level(
        'dav-1',
        folderId: 'Target',
        refresh: true,
        cancel: CancelToken(),
      );
      await pumpEventQueue();
      expect(targetCalls, 2);

      // Start an independent continuation while the refresh is still pending.
      final staleP2Future = service.level(
        'dav-1',
        folderId: 'Target',
        pageToken: 'p2',
        cancel: CancelToken(),
      );
      await pumpEventQueue();
      expect(p2Calls, 0);

      // Release refresh, then stale continuation gate if it ever dispatched.
      refreshGate.complete(
        const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'v2', name: 'V2')],
            files: [],
            nextPageToken: 'p2',
          ),
        ),
      );
      staleP2Gate.complete(
        const Ok(
          FolderBrowsePage(
            folders: [CloudFolder(id: 'p2-old', name: 'P2 Old')],
            files: [],
          ),
        ),
      );

      final refreshedP1 = await refreshFuture as BrowseItems<FolderBrowseLevel>;
      expect(refreshedP1.value.folders.map((f) => f.folder.id), ['v2']);

      final staleP2Result = await staleP2Future;
      expect(
        staleP2Result,
        isA<BrowseFailure<FolderBrowseLevel>>().having(
          (f) => f.error.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      );
      expect(p2Calls, 0);

      // Ordinary page-1 read stays warm on v2; ordinary p2 fetches fresh once.
      final warmV2 = await service.level(
        'dav-1',
        folderId: 'Target',
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>;
      expect(warmV2.value.folders.map((f) => f.folder.id), ['v2']);
      expect(targetCalls, 2);

      final freshP2 = await service.level(
        'dav-1',
        folderId: 'Target',
        pageToken: 'p2',
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>;
      expect(freshP2.value.folders.map((f) => f.folder.id), ['p2-fresh']);
      expect(p2Calls, 1);
    });

    test(
      'folder first page superseded during account touch returns cancelled',
      () async {
        Completer<void>? touchGate = Completer<void>();
        final gate = touchGate;
        var touchStarted = false;
        var targetCalls = 0;
        final gatedService = FolderBrowseService(
          runner: runner,
          cache: cache,
          db: db,
          browseFor: (uid, _) => accounts[uid],
          liveLibraryFolderKeys: (_) => const <String>{},
          touch: (uid) async {
            touched.add(uid);
            final activeGate = touchGate;
            if (activeGate != null) {
              touchGate = null;
              touchStarted = true;
              await activeGate.future;
            }
          },
        );
        accounts['dav-1'] = FakeCloudBrowse(
          onLevel: (_, _, _) async {
            targetCalls++;
            final id = targetCalls == 1 ? 'v1' : 'v2';
            return Ok(
              FolderBrowsePage(
                folders: [CloudFolder(id: id, name: id.toUpperCase())],
                files: [],
              ),
            );
          },
        );

        final firstFuture = gatedService.level(
          'dav-1',
          folderId: 'Target',
          cancel: CancelToken(),
        );
        await pumpEventQueue();
        expect(touchStarted, isTrue);

        final refreshed = await gatedService.level(
          'dav-1',
          folderId: 'Target',
          refresh: true,
          cancel: CancelToken(),
        ) as BrowseItems<FolderBrowseLevel>;
        expect(refreshed.value.folders.map((f) => f.folder.id), ['v2']);

        gate.complete();
        final firstResult = await firstFuture;
        expect(
          firstResult,
          isA<BrowseFailure<FolderBrowseLevel>>().having(
            (f) => f.error.kind,
            'kind',
            SourceErrorKind.cancelled,
          ),
        );
      },
    );

    test('prunes folder generation map entries on LRU eviction and account removal', () async {
      final tinyCache = BrowseSessionCache(capacityPerKind: 2);
      final tinyService = FolderBrowseService(
        runner: runner,
        cache: tinyCache,
        db: db,
        browseFor: (uid, _) => accounts[uid],
        liveLibraryFolderKeys: (_) => const <String>{},
        touch: touched.add,
      );
      accounts['dav-1'] = FakeCloudBrowse(
        onLevel: (_, _, _) async =>
            const Ok(FolderBrowsePage(folders: [], files: [])),
      );
      accounts['dav-2'] = FakeCloudBrowse(
        onLevel: (_, _, _) async =>
            const Ok(FolderBrowsePage(folders: [], files: [])),
      );

      await tinyService.level('dav-1', folderId: 'F1', cancel: CancelToken());
      await tinyService.level('dav-1', folderId: 'F2', cancel: CancelToken());
      expect(tinyService.trackedGenerationCount, 2);

      // Evict F1 from LRU; generation map shrinks with it.
      await tinyService.level('dav-1', folderId: 'F3', cancel: CancelToken());
      expect(tinyService.trackedGenerationCount, 2);

      runner.setViewedAccount('dav-2');
      await tinyService.level('dav-2', folderId: 'G1', cancel: CancelToken());
      expect(tinyService.trackedGenerationCount, 2);

      // Account removal drops dav-1 generations while retaining dav-2.
      tinyCache.retainAccounts({'dav-2'});
      expect(tinyService.trackedGenerationCount, 1);

      tinyCache.retainAccounts(const {});
      expect(tinyService.trackedGenerationCount, 0);
    });

    test('a song outside the Library with a broken length shows the listed '
        'one', () async {
      await db.customStatement(
        'INSERT INTO tracks (uid, source_id, locator, rel_path, title, status, '
        'tags_version, duration_ms, bitrate, added_at, updated_at) VALUES '
        "('a', ?, 'F1/a.mp3', 'F1/a.mp3', 'A', 'hidden', 5, 1000, 9000, 1, 1)",
        [davSourceId],
      );
      accounts['dav-1'] = FakeCloudBrowse(
        onLevel: (_, _, _) async => const Ok(
          FolderBrowsePage(
            folders: [],
            files: [
              CloudSongItem(
                accountUid: 'dav-1',
                locator: 'F1/a.mp3',
                relPath: 'F1/a.mp3',
                listedDuration: Duration(seconds: 200),
              ),
            ],
          ),
        ),
      );

      final level = await service.level(
        'dav-1',
        folderId: 'F1',
        cancel: CancelToken(),
      ) as BrowseItems<FolderBrowseLevel>;

      expect(level.value.files.single.durationMs, 200000);
    });

    group('search without server search', () {
      Future<void> song(
        int sourceId,
        String name, {
        String status = TrackStatus.present,
        String? title,
        String? artist,
        bool? tagsRead,
        int mtimeMs = 0,
      }) => db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              uid: '$sourceId-$name',
              sourceId: sourceId,
              locator: 'Pop/$name.mp3',
              relPath: 'Pop/$name.mp3',
              title: title ?? name,
              titleSearch: Value(searchForm(title ?? name)),
              artist: Value(artist),
              artistSearch: Value(artist == null ? null : searchForm(artist)),
              tagsVersion: Value(tagsRead ?? title != null ? 1 : 0),
              status: Value(status),
              missingSince: Value(status == TrackStatus.missing ? 1 : null),
              mtimeMs: Value(mtimeMs),
              addedAt: 1,
              updatedAt: 1,
            ),
          );

      Future<FolderBrowseSearchResult> find(
        String query, {
        List<BrowsedFile> session = const [],
      }) async {
        final res = await service.search(
          'dav-1',
          query,
          filterLocal: () => filterListedFolderEntries(
            folders: const [],
            files: session,
            query: query,
          ),
          cancel: CancelToken(),
        );
        return (res as BrowseItems<FolderBrowseSearchResult>).value;
      }

      List<String> names(List<BrowsedFile> files) => [
        for (final f in files) f.item.locator,
      ];

      setUp(() => accounts['dav-1'] = FakeCloudBrowse());

      test('finds a Library song no page has loaded', () async {
        for (var i = 0; i < 250; i++) {
          await song(davSourceId, 'Song $i', mtimeMs: 1000 - i);
        }
        await song(davSourceId, 'Người Quen', mtimeMs: 1);
        await song(davSourceId, '07', title: 'Đã Từng Quen', mtimeMs: 3);

        final hits = await find('quen');
        expect(names(hits.files), ['Pop/07.mp3', 'Pop/Người Quen.mp3']);
        expect(hits.files.first.title, 'Đã Từng Quen');
        expect(hits.files.first.hasReadTags, isTrue);
        expect(hits.files[1].title, 'Người Quen');
        expect(hits.files[1].hasReadTags, isFalse);
        expect(hits.files[1].item.accountUid, 'dav-1');
        expect(hits.files[1].item.relPath, isEmpty);
        expect(names(hits.libraryFiles), names(hits.files));
      });

      test('matches words of the title and artist, as song lists do', () async {
        await song(
          davSourceId,
          '01',
          title: 'Lạc Trôi',
          artist: 'Sơn Tùng M-TP',
        );
        await song(davSourceId, '02', title: 'Lạc', artist: 'Other');

        for (final query in ['son tung', 'Sơn Tùng', 'trôi sơn']) {
          expect(names((await find(query)).files), [
            'Pop/01.mp3',
          ], reason: query);
        }
      });

      test('finds a song by the name of its source before tags', () async {
        await song(davSourceId, '01', title: 'Người Quen', tagsRead: false);

        final file = (await find('quen')).files.single;
        expect(file.title, 'Người Quen');
        expect(file.hasReadTags, isFalse);
      });

      test('a folder name is no match', () async {
        await song(davSourceId, 'quen');
        expect((await find('pop')).files, isEmpty);
      });

      test('leaves out hidden, missing and other accounts', () async {
        final other = await addSource(
          db,
          kind: SourceKind.webdav,
          uid: 'dav-2',
          name: 'Other',
        );
        await addMount(db, other, root: 'https://other.example/music');
        await song(davSourceId, 'quen shown');
        await song(davSourceId, 'quen hidden', status: TrackStatus.hidden);
        await song(davSourceId, 'quen missing', status: TrackStatus.missing);
        await song(other, 'quen elsewhere');

        expect(names((await find('quen')).files), ['Pop/quen shown.mp3']);
      });

      test(
        'finds a known song outside the Library once its folder was listed',
        () async {
          SourceErrorKind? failure;
          accounts['dav-1'] = FakeCloudBrowse(
            onLevel: (_, _, _) async => failure == null
                ? const Ok(FolderBrowsePage(folders: [], files: []))
                : Err(SourceError(failure)),
          );
          await song(davSourceId, 'quen hidden', status: TrackStatus.hidden);
          await song(davSourceId, 'quen remote', status: TrackStatus.remote);
          await song(davSourceId, 'quen missing', status: TrackStatus.missing);
          await song(davSourceId, 'quen gone', status: TrackStatus.hidden);
          await song(davSourceId, 'quen excluded', status: TrackStatus.hidden);
          await db.customStatement(
            "UPDATE tracks SET scan_error = 'cloud_gone' "
            "WHERE locator = 'Pop/quen gone.mp3'",
          );
          await db.customStatement(
            'UPDATE tracks SET excluded_at = 1 '
            "WHERE locator = 'Pop/quen excluded.mp3'",
          );
          await song(davSourceId, 'Out/quen out', status: TrackStatus.hidden);
          await applyFolderExclusion(
            db,
            sourceId: davSourceId,
            folderKey: 'Pop/Out',
            displayPath: 'Out',
            now: 1,
          );
          // Not listed: the account may no longer see it.
          expect((await find('quen')).files, isEmpty);
          await db.customStatement(
            'UPDATE tracks SET tags_version = 5, bitrate = 9000, '
            "duration_ms = 700 WHERE locator = 'Pop/quen hidden.mp3'",
          );

          await service.level('dav-1', folderId: 'Pop', cancel: CancelToken());
          expect(
            names((await find('quen')).files),
            unorderedEquals(['Pop/quen hidden.mp3', 'Pop/quen remote.mp3']),
          );
          // A broken length is left out, never shown as 0:00.
          expect((await find('quen hidden')).files.single.durationMs, isNull);

          failure = SourceErrorKind.notFound;
          await service.level(
            'dav-1',
            folderId: 'Pop',
            refresh: true,
            cancel: CancelToken(),
          );
          expect((await find('quen')).files, isEmpty);
        },
      );

      test('a song both listed and in the Library shows once', () async {
        await song(davSourceId, 'quen', title: 'Quen');
        await song(davSourceId, '01', title: 'Quen Too', mtimeMs: -1);
        // Listed before its tags were read: the name does not match.
        final hits = await find(
          'quen',
          session: [
            BrowsedFile(item: _davFile('dav-1', 'Pop/quen.mp3'), title: 'quen'),
            BrowsedFile(item: _davFile('dav-1', 'Pop/01.mp3'), title: '01'),
          ],
        );
        expect(names(hits.files), ['Pop/quen.mp3', 'Pop/01.mp3']);
        expect(hits.files.first.item.relPath, 'Pop/quen.mp3');
      });

      test(
        'a server search adds what the device knows, one row each',
        () async {
          accounts['dav-1'] = FakeCloudBrowse(
            supportsServerSearch: true,
            onFolderSearch: (_, _, _) async => Ok(
              FolderBrowsePage(
                folders: const [
                  CloudFolder(id: 'quen-ch', name: 'Quen'),
                  CloudFolder(id: 'other', name: 'Other'),
                ],
                files: [
                  _davFile('dav-1', 'Pop/server.mp3'),
                  _davFile('dav-1', 'Pop/quen.mp3'),
                ],
              ),
            ),
          );
          await song(davSourceId, 'quen', title: 'Quen', mtimeMs: 2);
          await song(davSourceId, 'quen only', mtimeMs: 1);

          final hits = (await service.search(
            'dav-1',
            'quen',
            filterLocal: () => FolderSearchHits(
              folders: [
                BrowsedFolder(
                  folder: CloudFolder(id: 'quen-ch', name: 'Quen'),
                  cover: NoCover(),
                ),
              ],
              files: [],
            ),
            cancel: CancelToken(),
          ) as BrowseItems<FolderBrowseSearchResult>).value;

          expect(hits.isLocalFilter, isFalse);
          expect(hits.folders.map((f) => f.folder.id), ['quen-ch', 'other']);
          expect(names(hits.files), [
            'Pop/server.mp3',
            'Pop/quen.mp3',
            'Pop/quen only.mp3',
          ]);
          // The listed row takes the tags the Library read.
          expect(hits.files[1].title, 'Quen');
        },
      );

      test('a search of a folder asks that folder and knows only it', () async {
        final asked = <(String, String?)>[];
        accounts['dav-1'] = FakeCloudBrowse(
          supportsServerSearch: true,
          onSearchInFolder: (folderId, _, pageToken, _) async {
            asked.add((folderId, pageToken));
            return const Ok(FolderBrowsePage(folders: [], files: []));
          },
        );
        await song(davSourceId, 'Sub/quen in');
        await song(davSourceId, 'quen out');
        Future<FolderBrowseSearchResult> inSub([String? pageToken]) async =>
            (await service.search(
              'dav-1',
              'quen',
              folderId: 'Pop/Sub',
              pageToken: pageToken,
              filterLocal: () => FolderSearchHits(
                folders: [
                  BrowsedFolder(
                    folder: CloudFolder(id: 'Pop/Sub/q', name: 'Quen'),
                    cover: NoCover(),
                  ),
                ],
                files: [
                  BrowsedFile(
                    item: _davFile('dav-1', 'Pop/Subway/quen.mp3'),
                    title: 'quen',
                  ),
                ],
              ),
              cancel: CancelToken(),
            ) as BrowseItems<FolderBrowseSearchResult>).value;

        final hits = await inSub();
        expect(hits.folders, isEmpty);
        expect(names(hits.files), ['Pop/Sub/quen in.mp3']);
        // A further page is the server's alone.
        expect((await inSub('p2')).files, isEmpty);
        await service.searchServer(
          'dav-1',
          'quen',
          folderId: 'Pop/Sub',
          pageToken: 'p3',
          cancel: CancelToken(),
        );
        expect(asked, [
          ('Pop/Sub', null),
          ('Pop/Sub', 'p2'),
          ('Pop/Sub', 'p3'),
        ]);
      });

      test('a server that cannot be reached leaves what is known', () async {
        var kind = SourceErrorKind.unreachable;
        accounts['dav-1'] = FakeCloudBrowse(
          supportsServerSearch: true,
          onFolderSearch: (_, _, _) async => Err(SourceError(kind)),
        );
        await song(davSourceId, 'quen');
        Future<BrowseResult<FolderBrowseSearchResult>> ask(String query) =>
            service.search(
              'dav-1',
              query,
              filterLocal: () => const FolderSearchHits(folders: [], files: []),
              cancel: CancelToken(),
            );

        for (final down in [
          SourceErrorKind.unreachable,
          SourceErrorKind.timeout,
          SourceErrorKind.offline,
        ]) {
          kind = down;
          final hits = (await ask(
            'quen',
          ) as BrowseItems<FolderBrowseSearchResult>).value;
          expect(names(hits.files), ['Pop/quen.mp3'], reason: down.name);
          expect(hits.isLocalFilter, isTrue);
          expect(
            hits.serverError!.kind,
            down == SourceErrorKind.offline
                ? SourceErrorKind.unreachable
                : down,
          );
        }
        kind = SourceErrorKind.unreachable;
        expect(await ask('nothing'), isA<BrowseFailure<Object?>>());
        kind = SourceErrorKind.rateLimited;
        expect(await ask('quen'), isA<BrowseFailure<Object?>>());
      });

      for (final (name, error) in const [
        ('a refused sign-in', SourceError(SourceErrorKind.authFailed)),
        ('a limited server', SourceError(SourceErrorKind.rateLimited)),
        (
          'an unreadable key store',
          SourceError(SourceErrorKind.unreachable, loginStoreUnavailable: true),
        ),
      ]) {
        test('$name is not covered by what is known', () async {
          accounts['dav-1'] = FakeCloudBrowse(
            supportsServerSearch: true,
            onFolderSearch: (_, _, _) async => Err(error),
          );
          await song(davSourceId, 'quen');
          final result = await service.search(
            'dav-1',
            'quen',
            filterLocal: () => const FolderSearchHits(folders: [], files: []),
            cancel: CancelToken(),
          );
          expect(
            (result as BrowseFailure<FolderBrowseSearchResult>).error.kind,
            error.kind,
          );
        });
      }
    });
  });
}
