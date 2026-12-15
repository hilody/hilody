import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/database/tables.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/library/data/cloud/browse/account_browse_runner.dart';
import 'package:kanaru/src/library/data/cloud/browse/browse_session_cache.dart';
import 'package:kanaru/src/library/data/cloud/browse/folder_browse_service.dart';
import 'package:kanaru/src/library/data/cloud/browse/library_browse_service.dart';
import 'package:kanaru/src/library/domain/cloud/browse/browse_result.dart';
import 'package:kanaru/src/library/domain/cloud/library_folder_cover.dart';
import 'package:kanaru/src/platform/domain/network_cost.dart';
import 'package:kanaru/src/storage/domain/cloud/browse/browse_page.dart';
import 'package:kanaru/src/storage/domain/cloud/browse/cloud_cards.dart';
import 'package:kanaru/src/storage/domain/cloud/cloud_folder.dart';
import 'package:kanaru/src/storage/domain/cloud/source_error.dart';

import '../../../database/support/test_db.dart';
import '../../../storage/subsonic/browse/fake_cloud_browse.dart';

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

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (statement.contains('FROM tracks')) {
      trackSelects++;
    }
    return super.runSelect(executor, statement, args);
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
          cache = BrowseSessionCache();
          libraryService = LibraryBrowseService(
            runner: runner,
            cache: cache,
            browseFor: (uid) => accounts[uid],
            touch: touched.add,
          );
          folderService = FolderBrowseService(
            runner: runner,
            cache: cache,
            db: db,
            browseFor: (uid) => accounts[uid],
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

        test(
          'timeout at 10 s returns timeout failure and cancels call',
          () async {
            CancelToken? observedToken;
            final hung = Completer<Result<Object?, SourceError>>();
            accounts['acc-1'] = fakeFor(
              onCall: (token) {
                observedToken = token;
                return hung.future;
              },
            );

            BrowseResult<Object?>? outcome;
            final future = invoke('acc-1').then((value) => outcome = value);
            await Future<void>.delayed(Duration.zero);

            expect(timers, hasLength(1));
            expect(timers.single.duration, const Duration(seconds: 10));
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

        test('needsLogin account makes 0 calls', () async {
          needsLoginUids.add('acc-1');
          var calls = 0;
          accounts['acc-1'] = fakeFor(
            onCall: (_) async {
              calls++;
              return const Ok(null);
            },
          );

          final res = await invoke('acc-1');
          expect(
            res,
            isA<BrowseFailure<Object?>>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.authFailed,
            ),
          );
          expect(calls, 0);
          expect(reportedAuthFailed, isEmpty);
        });

        test('switching viewed account cancels old call and never calls other account', () async {
          CancelToken? oldToken;
          final oldPending = Completer<Result<Object?, SourceError>>();
          var acc1Calls = 0;
          var acc2Calls = 0;
          var acc3Calls = 0;

          accounts['acc-1'] = fakeFor(
            onCall: (token) {
              acc1Calls++;
              oldToken = token;
              return oldPending.future;
            },
          );
          accounts['acc-2'] = fakeFor(
            onCall: (_) async {
              acc2Calls++;
              return const Ok(null);
            },
          );
          accounts['acc-3'] = fakeFor(
            onCall: (_) async {
              acc3Calls++;
              return const Ok(null);
            },
          );

          final firstFuture = invoke('acc-1');
          await Future<void>.delayed(Duration.zero);
          expect(acc1Calls, 1);
          expect(oldToken?.isCancelled, isFalse);

          final second = await invoke('acc-2');
          final first = await firstFuture;

          expect(oldToken?.isCancelled, isTrue);
          expect(
            first,
            isA<BrowseFailure<Object?>>().having(
              (f) => f.error.kind,
              'kind',
              SourceErrorKind.cancelled,
            ),
          );
          expect(second, isA<BrowseItems<Object?>>());
          expect(acc2Calls, 1);
          expect(acc3Calls, 0);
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
      service = LibraryBrowseService(
        runner: runner,
        cache: cache,
        browseFor: (uid) => accounts[uid],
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

    test('deduplicates cards by (uid, id) across pages', () async {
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

      final p1 = (await service.newest(
        'sub-1',
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      expect(p1.items.map((e) => e.id), ['a1', 'a2']);
      expect(p1.nextPageToken, 'p2');

      final p2 = (await service.newest(
        'sub-1',
        pageToken: p1.nextPageToken,
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      expect(p2.items.map((e) => e.id), ['a3']);
      expect(p2.nextPageToken, isNull);

      // Same id on another account is not dropped.
      final other = (await service.newest(
        'sub-2',
        cancel: CancelToken(),
      ) as BrowseItems<BrowsePage<CloudAlbumCard>>).value;
      expect(other.items.map((e) => e.id), ['a1']);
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
      await service.albums('sub-2', cancel: CancelToken());
      expect(sub2Calls, 1);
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
      service = FolderBrowseService(
        runner: runner,
        cache: cache,
        db: db,
        browseFor: (uid) => accounts[uid],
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

    test('displays scanned row tags when tags_version > 0 and falls back to filename stem otherwise', () async {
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
      // Track with tags_version == 0 (unscanned placeholder row)
      await db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              uid: 'uid-untagged',
              sourceId: davSourceId,
              locator: 'Albums/02 - Raw Name.mp3',
              relPath: 'Albums/02 - Raw Name.mp3',
              title: 'Should Not Use Untagged Title',
              artist: const Value('Should Not Use'),
              tagsVersion: const Value(0),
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
      expect(level.files[1].title, '02 - Raw Name');
      expect(level.files[1].artist, isNull);
      expect(level.files[1].durationMs, isNull);
      expect(level.files[1].coverKey, isNull);

      expect(level.files[2].hasReadTags, isFalse);
      expect(level.files[2].title, '03.Brand.New');
      expect(level.files[2].artist, isNull);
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
  });
}
