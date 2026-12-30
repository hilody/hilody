import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/cloud/browse/account_browse_runner.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_cover_cache.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_session_cache.dart';
import 'package:hilody/src/library/data/cloud/browse/local_library_cover_lookup.dart';
import 'package:hilody/src/library/domain/cloud/browse/browse_result.dart';
import 'package:hilody/src/library/domain/cloud/browse/browse_search_filter.dart';
import 'package:hilody/src/library/domain/cloud/library_folder_cover.dart';
import 'package:hilody/src/library/domain/covers/cover_file_paths.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_source_api/testing.dart';
import 'package:logging/logging.dart';
import 'package:hilody_subsonic/testing.dart';
import 'package:hilody_subsonic/hilody_subsonic.dart';
import 'package:hilody_webdav/testing.dart';
import 'package:hilody_webdav/hilody_webdav.dart';

import '../../../database/support/test_db.dart';

final class _CancellingOnCleanupTimer implements Timer {
  _CancellingOnCleanupTimer(this._onCancel);

  final void Function() _onCancel;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;

  @override
  void cancel() {
    if (!_active) return;
    _active = false;
    _onCancel();
  }
}

final class _UnsupportedProvider implements StorageProvider {
  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) => throw UnimplementedError();

  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) => throw UnimplementedError();

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) => throw UnimplementedError();

  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) => throw UnimplementedError();

  @override
  Future<Result<String?, SourceError>> fetchLyrics(
    String locator, {
    required CancelToken cancel,
  }) => throw UnimplementedError();
}

AccountBrowseRunner _makeRunner({
  String viewedUid = 'u1',
  NetworkCostLevel Function()? networkCost,
  bool Function(String uid)? isNeedsLogin,
  void Function(String uid)? reportAuthFailed,
}) {
  final runner = AccountBrowseRunner(
    networkCost: networkCost ?? () => NetworkCostLevel.unmetered,
    isNeedsLogin: isNeedsLogin ?? (_) => false,
    reportAuthFailed: reportAuthFailed ?? (_) {},
  );
  runner.setViewedAccount(viewedUid);
  return runner;
}

void main() {
  group('BrowseSessionCache', () {
    test('evicts least recently used entry on the 65th key per kind', () {
      final cache = BrowseSessionCache();
      for (var i = 1; i <= 64; i++) {
        cache.put('library', 'u1', 'call-$i', 'val-$i');
      }
      expect(cache.lengthOf('library'), 64);

      // Promote call-1 to MRU so call-2 becomes LRU.
      expect(cache.get<String>('library', 'u1', 'call-1'), 'val-1');

      // 65th insert evicts call-2, keeps call-1.
      cache.put('library', 'u1', 'call-65', 'val-65');
      expect(cache.lengthOf('library'), 64);
      expect(cache.get<String>('library', 'u1', 'call-2'), isNull);
      expect(cache.get<String>('library', 'u1', 'call-1'), 'val-1');
      expect(cache.get<String>('library', 'u1', 'call-65'), 'val-65');

      // Another kind has its own independent 64-key budget.
      cache.put('folder', 'u1', 'level:root', 'folder-val');
      expect(cache.lengthOf('library'), 64);
      expect(cache.lengthOf('folder'), 1);
    });

    test('invalidate drops only the targeted (uid, call) key', () {
      final cache = BrowseSessionCache();
      cache.put('library', 'u1', 'albums:', 'a');
      cache.put('library', 'u2', 'albums:', 'b');

      cache.invalidate('library', 'u1', 'albums:');
      expect(cache.get<String>('library', 'u1', 'albums:'), isNull);
      expect(cache.get<String>('library', 'u2', 'albums:'), 'b');
    });

    test('retainAccounts prunes removed accounts across all kinds', () {
      final cache = BrowseSessionCache();
      cache.put('library', 'u1', ('albums', null), 'a1');
      cache.put('library', 'u2', ('albums', null), 'a2');
      cache.put('folder', 'u1', (folderId: null, pageToken: null), 'f1');
      cache.put('folder', 'u2', (folderId: null, pageToken: null), 'f2');

      cache.retainAccounts({'u2'});

      expect(cache.get<String>('library', 'u1', ('albums', null)), isNull);
      expect(cache.get<String>('library', 'u2', ('albums', null)), 'a2');
      expect(
        cache.get<String>('folder', 'u1', (folderId: null, pageToken: null)),
        isNull,
      );
      expect(
        cache.get<String>('folder', 'u2', (folderId: null, pageToken: null)),
        'f2',
      );
    });
  });

  group('BrowseCoverCache', () {
    group('covers asked by file', () {
      late AccountBrowseRunner runner;
      late BrowseCoverCache cache;
      late DateTime now;
      late List<String> asked;
      final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF]);

      setUp(() {
        runner = _makeRunner();
        now = DateTime(2026);
        cache = BrowseCoverCache(now: () => now);
        asked = [];
      });

      tearDown(() => runner.dispose());

      Future<Uint8List?> ask(
        String file,
        Future<Result<Uint8List?, SourceError>> Function() answer, {
        CancelToken? cancel,
      }) => cache.fetchWithRunner(
        uid: 'u1',
        coverRef: file,
        cardPx: 120,
        runner: runner,
        browseFor: (_, _) => null,
        cancel: cancel ?? CancelToken(),
        fetchFile: (_) {
          asked.add(file);
          return answer();
        },
      );

      test('a few at a time, and none for a row that left', () async {
        final answers = Completer<Result<Uint8List?, SourceError>>();
        final leaving = CancelToken();
        final all = [
          for (var i = 0; i < 6; i++)
            ask('f$i', () => answers.future, cancel: i == 4 ? leaving : null),
        ];
        await pumpEventQueue();
        expect(asked, ['f0', 'f1', 'f2', 'f3']);

        leaving.cancel();
        answers.complete(Ok(jpeg));
        final covers = await Future.wait(all);
        expect(asked, ['f0', 'f1', 'f2', 'f3', 'f5']);
        expect(covers[4], isNull);
        expect(covers[5], jpeg);
      });

      test('a limit stops the account until its pause is over', () async {
        Future<Result<Uint8List?, SourceError>> limited() async => const Err(
          SourceError(
            SourceErrorKind.rateLimited,
            retryAfter: Duration(seconds: 30),
          ),
        );
        expect(await ask('a', limited), isNull);
        expect(await ask('b', () async => Ok(jpeg)), isNull);
        expect(asked, ['a']);

        now = now.add(const Duration(seconds: 31));
        expect(await ask('b', () async => Ok(jpeg)), jpeg);
        expect(asked, ['a', 'b']);
      });

      test('a row that left keeps its place until its request ends', () async {
        final answers = Completer<Result<Uint8List?, SourceError>>();
        final leaving = CancelToken();
        final left = [
          for (var i = 0; i < 4; i++)
            ask('f$i', () => answers.future, cancel: leaving),
        ];
        await pumpEventQueue();
        leaving.cancel();
        expect(await Future.wait(left), everyElement(isNull));

        final next = ask('f4', () async => Ok(jpeg));
        await pumpEventQueue();
        expect(asked, ['f0', 'f1', 'f2', 'f3']);

        answers.complete(Ok(jpeg));
        expect(await next, jpeg);
        expect(asked, ['f0', 'f1', 'f2', 'f3', 'f4']);
        expect(cache.get('u1', 'f0', 300), jpeg);
      });

      test('a limit answered after its row left still counts', () async {
        final answer = Completer<Result<Uint8List?, SourceError>>();
        final leaving = CancelToken();
        final left = ask('a', () => answer.future, cancel: leaving);
        await pumpEventQueue();
        leaving.cancel();
        expect(await left, isNull);

        answer.complete(const Err(SourceError(SourceErrorKind.rateLimited)));
        await pumpEventQueue();
        expect(await ask('b', () async => Ok(jpeg)), isNull);
        expect(asked, ['a']);
      });

      test('a request that throws gives its place back', () async {
        for (var i = 0; i <= BrowseCoverCache.maxFileFetches; i++) {
          final cover = await ask(
            'f$i',
            () async => throw const SourceError(SourceErrorKind.timeout),
          );
          expect(cover, isNull);
        }
        expect(asked, hasLength(BrowseCoverCache.maxFileFetches + 1));
      });

      test('no picture and a gone file are remembered', () async {
        Future<Result<Uint8List?, SourceError>> none() async => const Ok(null);
        Future<Result<Uint8List?, SourceError>> gone() async =>
            const Err(SourceError(SourceErrorKind.notFound));
        for (var i = 0; i < 2; i++) {
          expect(await ask('none', none), isNull);
          expect(await ask('gone', gone), isNull);
        }
        expect(asked, ['none', 'gone']);
      });
    });

    test('null or blank coverRef makes 0 requests', () async {
      var requests = 0;
      final browse = FakeCloudBrowse(
        onCover: (_, _, _) async {
          requests++;
          return Ok(Uint8List.fromList([0xFF, 0xD8, 0xFF]));
        },
      );
      final runner = _makeRunner();
      addTearDown(runner.dispose);
      final cache = BrowseCoverCache();

      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: null,
          cardPx: 120,
          runner: runner,
          browseFor: (_, _) => browse,
          cancel: CancelToken(),
        ),
        isNull,
      );
      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: '   ',
          cardPx: 120,
          runner: runner,
          browseFor: (_, _) => browse,
          cancel: CancelToken(),
        ),
        isNull,
      );
      expect(requests, 0);
    });

    test('non-image responses (null, XML, JSON) are remembered so second call makes 0 requests', () async {
      final counts = <String, int>{};
      final browse = FakeCloudBrowse(
        onCover: (ref, _, _) async {
          counts[ref] = (counts[ref] ?? 0) + 1;
          return switch (ref) {
            'null-ref' => const Ok(null),
            'xml-ref' => Ok(Uint8List.fromList(utf8.encode('<error/>'))),
            'json-ref' => Ok(
              Uint8List.fromList(utf8.encode('  {"status":"failed"}')),
            ),
            _ => Ok(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47])),
          };
        },
      );
      final runner = _makeRunner();
      addTearDown(runner.dispose);
      final cache = BrowseCoverCache();

      for (final ref in ['null-ref', 'xml-ref', 'json-ref']) {
        expect(
          await cache.fetchWithRunner(
            uid: 'u1',
            coverRef: ref,
            cardPx: 120,
            runner: runner,
            browseFor: (_, _) => browse,
            cancel: CancelToken(),
          ),
          isNull,
        );
        expect(
          await cache.fetchWithRunner(
            uid: 'u1',
            coverRef: ref,
            cardPx: 200,
            runner: runner,
            browseFor: (_, _) => browse,
            cancel: CancelToken(),
          ),
          isNull,
        );
        expect(counts[ref], 1, reason: 'second fetch for $ref must be skipped');
      }
    });

    test('rounds 2x card px up to 300 or 600', () async {
      expect(browseCoverSize(64), 300);
      expect(browseCoverSize(150), 300);
      expect(browseCoverSize(150.5), 600);
      expect(browseCoverSize(240), 600);
      expect(browseCoverSize(400), 600);

      final requestedSizes = <int?>[];
      final browse = FakeCloudBrowse(
        onCover: (_, size, _) async {
          requestedSizes.add(size);
          return Ok(Uint8List.fromList([0xFF, 0xD8, 0xFF]));
        },
      );
      final runner = _makeRunner();
      addTearDown(runner.dispose);
      final cache = BrowseCoverCache();

      await cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'c1',
        cardPx: 140,
        runner: runner,
        browseFor: (_, _) => browse,
        cancel: CancelToken(),
      );
      await cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'c1',
        cardPx: 160,
        runner: runner,
        browseFor: (_, _) => browse,
        cancel: CancelToken(),
      );
      expect(requestedSizes, [300, 600]);
    });

    test('evicts LRU image past 200 entries', () async {
      var requests = 0;
      final browse = FakeCloudBrowse(
        onCover: (ref, _, _) async {
          requests++;
          return Ok(Uint8List.fromList([0xFF, 0xD8, requests & 0xFF]));
        },
      );
      final runner = _makeRunner();
      addTearDown(runner.dispose);
      final cache = BrowseCoverCache();

      for (var i = 1; i <= 200; i++) {
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'c-$i',
          cardPx: 100,
          runner: runner,
          browseFor: (_, _) => browse,
          cancel: CancelToken(),
        );
      }
      expect(cache.length, 200);
      expect(requests, 200);

      // Hit c-1 to promote it to MRU so c-2 is LRU.
      await cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'c-1',
        cardPx: 100,
        runner: runner,
        browseFor: (_, _) => browse,
        cancel: CancelToken(),
      );
      expect(requests, 200);

      // 201st entry evicts c-2.
      await cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'c-201',
        cardPx: 100,
        runner: runner,
        browseFor: (_, _) => browse,
        cancel: CancelToken(),
      );
      expect(cache.length, 200);
      expect(requests, 201);

      // c-1 is still cached (0 new requests).
      await cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'c-1',
        cardPx: 100,
        runner: runner,
        browseFor: (_, _) => browse,
        cancel: CancelToken(),
      );
      expect(requests, 201);

      // c-2 was evicted and must re-fetch.
      await cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'c-2',
        cardPx: 100,
        runner: runner,
        browseFor: (_, _) => browse,
        cancel: CancelToken(),
      );
      expect(requests, 202);
    });

    test('fetches on metered networks and skips only when offline', () async {
      var network = NetworkCostLevel.metered;
      var requests = 0;
      final browse = FakeCloudBrowse(
        onCover: (_, _, _) async {
          requests++;
          return Ok(Uint8List.fromList([0xFF, 0xD8, 0xFF]));
        },
      );
      final runner = _makeRunner(networkCost: () => network);
      addTearDown(runner.dispose);
      final cache = BrowseCoverCache();

      // Metered network still fetches interactive browse covers.
      final meteredBytes = await cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'c-metered',
        cardPx: 100,
        runner: runner,
        browseFor: (_, _) => browse,
        cancel: CancelToken(),
      );
      expect(meteredBytes, isNotNull);
      expect(requests, 1);

      // Offline skips without poisoning the no-cover set.
      network = NetworkCostLevel.offline;
      final offlineBytes = await cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'c-offline',
        cardPx: 100,
        runner: runner,
        browseFor: (_, _) => browse,
        cancel: CancelToken(),
      );
      expect(offlineBytes, isNull);
      expect(requests, 1);

      // Once back online, c-offline can fetch.
      network = NetworkCostLevel.unmetered;
      final onlineBytes = await cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'c-offline',
        cardPx: 100,
        runner: runner,
        browseFor: (_, _) => browse,
        cancel: CancelToken(),
      );
      expect(onlineBytes, isNotNull);
      expect(requests, 2);
    });

    test('isolates cached bytes, no-cover and local-miss markers by account uid and prunes removed accounts', () async {
      final requests = <(String, String)>[];
      final u1Bytes = Uint8List.fromList([0xFF, 0xD8, 0x01]);
      final u2Bytes = Uint8List.fromList([0xFF, 0xD8, 0x02]);
      final u2NegHitBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);

      FakeCloudBrowse browseFor(String uid) => FakeCloudBrowse(
        onCover: (ref, _, _) async {
          requests.add((uid, ref));
          if (ref == 'shared') {
            return Ok(uid == 'u1' ? u1Bytes : u2Bytes);
          }
          if (ref == 'u1-missing') {
            return uid == 'u1' ? const Ok(null) : Ok(u2NegHitBytes);
          }
          return const Ok(null);
        },
      );

      final runner = _makeRunner(viewedUid: 'u1');
      addTearDown(runner.dispose);
      final cache = BrowseCoverCache();
      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'shared',
          cardPx: 100,
          runner: runner,
          browseFor: (uid, _) => browseFor(uid),
          cancel: CancelToken(),
        ),
        u1Bytes,
      );
      runner.setViewedAccount('u2');
      expect(
        await cache.fetchWithRunner(
          uid: 'u2',
          coverRef: 'shared',
          cardPx: 100,
          runner: runner,
          browseFor: (uid, _) => browseFor(uid),
          cancel: CancelToken(),
        ),
        u2Bytes,
      );
      // Second reads hit each account's distinct cached bytes.
      runner.setViewedAccount('u1');
      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'shared',
          cardPx: 100,
          runner: runner,
          browseFor: (uid, _) => browseFor(uid),
          cancel: CancelToken(),
        ),
        u1Bytes,
      );
      runner.setViewedAccount('u2');
      expect(
        await cache.fetchWithRunner(
          uid: 'u2',
          coverRef: 'shared',
          cardPx: 100,
          runner: runner,
          browseFor: (uid, _) => browseFor(uid),
          cancel: CancelToken(),
        ),
        u2Bytes,
      );
      expect(requests, [('u1', 'shared'), ('u2', 'shared')]);

      // Negative result and local miss on u1 must not poison u2 for the same ref.
      var localChecks = 0;
      runner.setViewedAccount('u1');
      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'u1-missing',
          cardPx: 100,
          runner: runner,
          browseFor: (uid, _) => browseFor(uid),
          loadLocal: () async {
            localChecks++;
            return null;
          },
          cancel: CancelToken(),
        ),
        isNull,
      );
      expect(localChecks, 1);
      expect(cache.hasNoCover('u1', 'u1-missing'), isTrue);
      expect(cache.hasLocalMiss('u1', 'u1-missing'), isTrue);
      expect(cache.hasNoCover('u2', 'u1-missing'), isFalse);
      expect(cache.hasLocalMiss('u2', 'u1-missing'), isFalse);

      runner.setViewedAccount('u2');
      expect(
        await cache.fetchWithRunner(
          uid: 'u2',
          coverRef: 'u1-missing',
          cardPx: 100,
          runner: runner,
          browseFor: (uid, _) => browseFor(uid),
          loadLocal: () async {
            localChecks++;
            return null;
          },
          cancel: CancelToken(),
        ),
        u2NegHitBytes,
      );
      expect(localChecks, 2);

      // Pruning u1 drops its cached images, negative markers and local misses, keeping u2.
      cache.retainAccounts({'u2'});
      expect(cache.get('u1', 'shared', 300), isNull);
      expect(cache.hasNoCover('u1', 'u1-missing'), isFalse);
      expect(cache.hasLocalMiss('u1', 'u1-missing'), isFalse);
      expect(cache.get('u2', 'shared', 300), u2Bytes);
      expect(cache.hasLocalMiss('u2', 'u1-missing'), isTrue);
    });

    test('memory cache and no-cover markers short-circuit before loadLocal and local misses are remembered per session', () async {
      final runner = _makeRunner();
      addTearDown(runner.dispose);
      final cache = BrowseCoverCache();
      var localChecks = 0;
      var remoteCalls = 0;
      final remoteBytes = Uint8List.fromList([0xFF, 0xD8, 0x77]);

      final browse = FakeCloudBrowse(
        onCover: (ref, _, _) async {
          remoteCalls++;
          if (ref == 'none') return const Ok(null);
          return Ok(remoteBytes);
        },
      );

      // First fetch misses locally and hits remotely -> caches bytes + local miss.
      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'cached-ref',
          cardPx: 100,
          runner: runner,
          browseFor: (_, _) => browse,
          loadLocal: () async {
            localChecks++;
            return null;
          },
          cancel: CancelToken(),
        ),
        remoteBytes,
      );
      expect(localChecks, 1);
      expect(remoteCalls, 1);

      // Second fetch at same size hits memory cache before loadLocal (0 local checks, 0 remote).
      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'cached-ref',
          cardPx: 100,
          runner: runner,
          browseFor: (_, _) => browse,
          loadLocal: () async {
            localChecks++;
            return null;
          },
          cancel: CancelToken(),
        ),
        remoteBytes,
      );
      expect(localChecks, 1);
      expect(remoteCalls, 1);

      // Fetch at larger size (600) skips loadLocal because local miss is remembered.
      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'cached-ref',
          cardPx: 200,
          runner: runner,
          browseFor: (_, _) => browse,
          loadLocal: () async {
            localChecks++;
            return null;
          },
          cancel: CancelToken(),
        ),
        remoteBytes,
      );
      expect(localChecks, 1);
      expect(remoteCalls, 2);

      // Pre-marked no-cover returns null before loadLocal.
      cache.markNoCover('u1', 'already-none');
      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'already-none',
          cardPx: 100,
          runner: runner,
          browseFor: (_, _) => browse,
          loadLocal: () async {
            localChecks++;
            return Uint8List.fromList([1, 2, 3]);
          },
          cancel: CancelToken(),
        ),
        isNull,
      );
      expect(localChecks, 1);

      // invalidateAccount clears local-miss markers so loadLocal runs again.
      cache.invalidateAccount('u1');
      expect(cache.hasLocalMiss('u1', 'cached-ref'), isFalse);
      await cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'cached-ref',
        cardPx: 100,
        runner: runner,
        browseFor: (_, _) => browse,
        loadLocal: () async {
          localChecks++;
          return null;
        },
        cancel: CancelToken(),
      );
      expect(localChecks, 2);
    });

    test('cancelled fetch writes neither bytes nor no-cover marker and transient errors remain retryable', () async {
      final bytesGate = Completer<Result<Uint8List?, SourceError>>();
      final nullGate = Completer<Result<Uint8List?, SourceError>>();
      var transientAttempts = 0;

      final browse = FakeCloudBrowse(
        onCover: (ref, _, _) {
          if (ref == 'late-bytes') return bytesGate.future;
          if (ref == 'late-null') return nullGate.future;
          transientAttempts++;
          if (transientAttempts == 1) {
            return Future.value(
              const Err(SourceError(SourceErrorKind.unreachable)),
            );
          }
          return Future.value(Ok(Uint8List.fromList([0xFF, 0xD8, 0xFF])));
        },
      );
      final runner = _makeRunner();
      addTearDown(runner.dispose);
      final cache = BrowseCoverCache();

      final c1 = CancelToken();
      final f1 = cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'late-bytes',
        cardPx: 100,
        runner: runner,
        browseFor: (_, _) => browse,
        cancel: c1,
      );
      await Future<void>.delayed(Duration.zero);
      c1.cancel();
      bytesGate.complete(Ok(Uint8List.fromList([0xFF, 0xD8, 0x09])));
      expect(await f1, isNull);
      expect(cache.get('u1', 'late-bytes', 300), isNull);

      final c2 = CancelToken();
      final f2 = cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'late-null',
        cardPx: 100,
        runner: runner,
        browseFor: (_, _) => browse,
        cancel: c2,
      );
      await Future<void>.delayed(Duration.zero);
      c2.cancel();
      nullGate.complete(const Ok(null));
      expect(await f2, isNull);
      expect(cache.hasNoCover('u1', 'late-null'), isFalse);

      // Transient error does not poison no-cover; retry succeeds.
      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'flaky',
          cardPx: 100,
          runner: runner,
          browseFor: (_, _) => browse,
          cancel: CancelToken(),
        ),
        isNull,
      );
      expect(cache.hasNoCover('u1', 'flaky'), isFalse);
      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'flaky',
          cardPx: 100,
          runner: runner,
          browseFor: (_, _) => browse,
          cancel: CancelToken(),
        ),
        [0xFF, 0xD8, 0xFF],
      );
      expect(transientAttempts, 2);
    });

    test('cancellation during runner cleanup prevents caching bytes or writing a no-cover marker', () async {
      late CancelToken activeToken;
      final runner = AccountBrowseRunner(
        networkCost: () => NetworkCostLevel.unmetered,
        isNeedsLogin: (_) => false,
        reportAuthFailed: (_) {},
        createTimer: (_, _) =>
            _CancellingOnCleanupTimer(() => activeToken.cancel()),
      )..setViewedAccount('u1');
      addTearDown(runner.dispose);

      final cache = BrowseCoverCache();
      final bytes = Uint8List.fromList([0xFF, 0xD8, 0x11, 0x22]);
      final browse = FakeCloudBrowse(
        onCover: (ref, _, _) async =>
            ref == 'cleanup-bytes' ? Ok(bytes) : const Ok(null),
      );

      // Bytes case: runner accepts bytes, then timer.cancel() cancels caller
      // token in runner cleanup -> final commit check must skip caching.
      activeToken = CancelToken();
      final bytesResult = await cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'cleanup-bytes',
        cardPx: 100,
        runner: runner,
        browseFor: (_, _) => browse,
        cancel: activeToken,
      );
      expect(activeToken.isCancelled, isTrue);
      expect(bytesResult, isNull);
      expect(cache.get('u1', 'cleanup-bytes', 300), isNull);
      expect(cache.length, 0);

      // Null case: runner accepts null, then timer.cancel() cancels caller
      // token in runner cleanup -> final commit check must skip no-cover mark.
      activeToken = CancelToken();
      final nullResult = await cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'cleanup-null',
        cardPx: 100,
        runner: runner,
        browseFor: (_, _) => browse,
        cancel: activeToken,
      );
      expect(activeToken.isCancelled, isTrue);
      expect(nullResult, isNull);
      expect(cache.hasNoCover('u1', 'cleanup-null'), isFalse);
    });

    test('rechecks offline and needsLogin after paused cover lookup with zero adapter calls', () async {
      var network = NetworkCostLevel.unmetered;
      final needsLogin = <String>{};
      final reported = <String>[];
      final runner = _makeRunner(
        networkCost: () => network,
        isNeedsLogin: needsLogin.contains,
        reportAuthFailed: (uid) {
          reported.add(uid);
          needsLogin.add(uid);
        },
      );
      addTearDown(runner.dispose);

      var coverCalls = 0;
      final browse = FakeCloudBrowse(
        onCover: (_, _, _) async {
          coverCalls++;
          return Ok(Uint8List.fromList([0xFF, 0xD8, 0x11]));
        },
      );
      final cache = BrowseCoverCache();

      // Pause lookup, go offline, release -> returns null with 0 adapter calls.
      final offlineGate = Completer<LibraryCloudBrowse?>();
      final offlineFuture = cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'ref-offline',
        cardPx: 100,
        runner: runner,
        browseFor: (_, _) => offlineGate.future,
        cancel: CancelToken(),
      );
      await Future<void>.delayed(Duration.zero);
      network = NetworkCostLevel.offline;
      offlineGate.complete(browse);
      expect(await offlineFuture, isNull);
      expect(coverCalls, 0);
      expect(cache.hasNoCover('u1', 'ref-offline'), isFalse);

      // Pause lookup while online, mark needsLogin, release -> returns null with 0 adapter calls.
      network = NetworkCostLevel.unmetered;
      final loginGate = Completer<LibraryCloudBrowse?>();
      final loginFuture = cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'ref-login',
        cardPx: 100,
        runner: runner,
        browseFor: (_, _) => loginGate.future,
        cancel: CancelToken(),
      );
      await Future<void>.delayed(Duration.zero);
      needsLogin.add('u1');
      loginGate.complete(browse);
      expect(await loginFuture, isNull);
      expect(coverCalls, 0);
      expect(reported, isEmpty);
      expect(cache.hasNoCover('u1', 'ref-login'), isFalse);
    });

    test('fetchWithRunner enforces viewed account, needsLogin, 401 reporting, generation guard and local-first offline hit', () async {
      var network = NetworkCostLevel.unmetered;
      final needsLogin = <String>{};
      final reported = <String>[];
      final runner = AccountBrowseRunner(
        networkCost: () => network,
        isNeedsLogin: needsLogin.contains,
        reportAuthFailed: (uid) {
          reported.add(uid);
          needsLogin.add(uid);
        },
      );
      addTearDown(runner.dispose);

      final cache = BrowseCoverCache();
      var coverCalls = 0;
      var lookupCalls = 0;
      final localBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);

      // Unviewed account is rejected before lookup.
      runner.setViewedAccount('u2');
      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'c1',
          cardPx: 100,
          runner: runner,
          browseFor: (_, _) {
            lookupCalls++;
            return FakeCloudBrowse();
          },
          cancel: CancelToken(),
        ),
        isNull,
      );
      expect(lookupCalls, 0);

      // Local artwork wins offline with 0 remote calls even when coverRef is null.
      runner.setViewedAccount('u1');
      network = NetworkCostLevel.offline;
      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: null,
          cardPx: 100,
          runner: runner,
          browseFor: (_, _) {
            lookupCalls++;
            return FakeCloudBrowse();
          },
          loadLocal: () async => localBytes,
          cancel: CancelToken(),
        ),
        localBytes,
      );
      expect(lookupCalls, 0);

      // 401 reports authFailed and keeps no-cover unset.
      network = NetworkCostLevel.unmetered;
      final authBrowse = FakeCloudBrowse(
        onCover: (_, _, _) async {
          coverCalls++;
          return const Err(
            SourceError(SourceErrorKind.authFailed, statusCode: 401),
          );
        },
      );
      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'auth-ref',
          cardPx: 100,
          runner: runner,
          browseFor: (_, _) => authBrowse,
          cancel: CancelToken(),
        ),
        isNull,
      );
      expect(reported, ['u1']);
      expect(coverCalls, 1);
      expect(cache.hasNoCover('u1', 'auth-ref'), isFalse);

      // Warm image is not returned once account is marked needsLogin.
      cache.put('u1', 'warm-ref', 300, Uint8List.fromList([0xFF, 0xD8, 0xFF]));
      expect(
        await cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'warm-ref',
          cardPx: 100,
          runner: runner,
          browseFor: (_, _) => authBrowse,
          cancel: CancelToken(),
        ),
        isNull,
      );
      expect(coverCalls, 1);

      // 10 s timeout on hung cover lookup/fetch cancels call and stays retryable;
      // A -> B -> A generation change blocks late bytes from mutating cache.
      final timers = <_CoverFakeTimer>[];
      final timedRunner = AccountBrowseRunner(
        networkCost: () => NetworkCostLevel.unmetered,
        isNeedsLogin: (_) => false,
        reportAuthFailed: (_) {},
        createTimer: (d, cb) {
          final t = _CoverFakeTimer(d, cb);
          timers.add(t);
          return t;
        },
      );
      addTearDown(timedRunner.dispose);
      timedRunner.setViewedAccount('u1');

      final hungLookup = Completer<LibraryCloudBrowse?>();
      CancelToken? lookupCancel;
      final timedOutFuture = cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'timeout-ref',
        cardPx: 100,
        runner: timedRunner,
        browseFor: (_, cancel) {
          lookupCancel = cancel;
          return hungLookup.future;
        },
        cancel: CancelToken(),
      );
      await Future<void>.delayed(Duration.zero);
      expect(timers.single.duration, const Duration(seconds: 10));
      expect(lookupCancel?.isCancelled, isFalse);
      timers.single.fire();
      expect(await timedOutFuture, isNull);
      expect(lookupCancel?.isCancelled, isTrue);
      expect(cache.hasNoCover('u1', 'timeout-ref'), isFalse);

      final bounceGate = Completer<Result<Uint8List?, SourceError>>();
      final bounceFuture = cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'bounce-ref',
        cardPx: 100,
        runner: timedRunner,
        browseFor: (_, _) =>
            FakeCloudBrowse(onCover: (_, _, _) => bounceGate.future),
        cancel: CancelToken(),
      );
      await Future<void>.delayed(Duration.zero);
      timedRunner.setViewedAccount('u2');
      timedRunner.setViewedAccount('u1');
      bounceGate.complete(Ok(Uint8List.fromList([0xFF, 0xD8, 0x55])));
      expect(await bounceFuture, isNull);
      expect(cache.get('u1', 'bounce-ref', 300), isNull);
    });

    test('BrowseCoverCache logs operational fallback exceptions by type and rethrows Errors', () async {
      final previousLevel = Logger.root.level;
      Logger.root.level = Level.ALL;
      final logs = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(logs.add);
      addTearDown(() async {
        await sub.cancel();
        Logger.root.level = previousLevel;
      });

      final runner = _makeRunner();
      addTearDown(runner.dispose);
      final cache = BrowseCoverCache();

      final remoteBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      final got = await cache.fetchWithRunner(
        uid: 'u1',
        coverRef: 'c-fallback',
        cardPx: 100,
        runner: runner,
        loadLocal: () async => throw const FileSystemException('secret-local'),
        browseFor: (_, _) =>
            FakeCloudBrowse(onCover: (_, _, _) async => Ok(remoteBytes)),
        cancel: CancelToken(),
      );
      expect(got, remoteBytes);
      expect(
        logs.any(
          (r) =>
              r.message.contains('FileSystemException') &&
              !r.message.contains('secret-local'),
        ),
        isTrue,
      );

      await expectLater(
        cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'c-local-err',
          cardPx: 100,
          runner: runner,
          loadLocal: () async => throw StateError('local-bug'),
          browseFor: (_, _) => FakeCloudBrowse(),
          cancel: CancelToken(),
        ),
        throwsStateError,
      );

      await expectLater(
        cache.fetchWithRunner(
          uid: 'u1',
          coverRef: 'c-remote-err',
          cardPx: 100,
          runner: runner,
          browseFor: (_, _) => throw StateError('remote-bug'),
          cancel: CancelToken(),
        ),
        throwsStateError,
      );
    });

    test(
      'LocalLibraryCoverReader logs IO exceptions by type and rethrows Errors',
      () async {
        final previousLevel = Logger.root.level;
        Logger.root.level = Level.ALL;
        final logs = <LogRecord>[];
        final sub = Logger.root.onRecord.listen(logs.add);
        addTearDown(() async {
          await sub.cancel();
          Logger.root.level = previousLevel;
        });

        final db = openTestDb();
        addTearDown(db.close);
        final cacheDir = await Directory.systemTemp.createTemp('local-cover-');
        addTearDown(() => cacheDir.delete(recursive: true));

        const key = 'aa/0123456789abcdef0123456789abcdef';
        final src = await addSource(db, kind: SourceKind.subsonic, uid: 'u1');
        await db
            .into(db.sourceMounts)
            .insert(
              SourceMountsCompanion.insert(sourceId: Value(src), addedAt: 1000),
            );
        final tid = await addTrack(
          db,
          src,
          locator: 's1',
          status: TrackStatus.remote,
        );
        await db.customStatement(
          'UPDATE tracks SET cover_key = ? WHERE id = ?',
          [key, tid],
        );

        final thumb = songCoverThumb(cacheDir.path, key);
        await thumb.parent.create(recursive: true);
        await thumb.writeAsBytes([1, 2, 3]);
        Process.runSync('chmod', ['000', thumb.path]);
        addTearDown(() => Process.runSync('chmod', ['644', thumb.path]));
        final reader = LocalLibraryCoverReader(db, cacheDir.path);
        expect(
          await reader.read(uid: 'u1', cardPx: 100, localCoverKey: key),
          isNull,
        );
        expect(
          logs.any(
            (r) =>
                (r.message.contains('PathAccessException') ||
                    r.message.contains('FileSystemException')) &&
                !r.message.contains(cacheDir.path),
          ),
          isTrue,
        );

        Process.runSync('chmod', ['644', thumb.path]);
        var calls = 0;
        await expectLater(
          reader.read(
            uid: 'u1',
            cardPx: 100,
            localCoverKey: key,
            isCancelled: () {
              calls++;
              if (calls >= 5) throw StateError('cancel-bug');
              return false;
            },
          ),
          throwsStateError,
        );
      },
    );
  });

  group('browse', () {
    late SourceHttpClient http;

    setUp(() {
      http = SourceHttpClient(limiter: HostLimiter());
    });

    tearDown(() => http.close());

    test('returns right capability carrying the accountUid', () {
      final address = (SourceAddress.parse(
        'https://music.example.com',
      ) as Ok<SourceAddress, SourceAddressError>).value;
      final subsonic = SubsonicProvider(
        SubsonicClient.login(http, address, 'alice', 'secret'),
      );
      final webdav = WebDavProvider(
        WebDavClient(http, address, 'alice', 'secret'),
      );

      final subBrowse = const SubsonicSource().browse(subsonic, 'sub-uid-1');
      expect(subBrowse, isA<LibraryCloudBrowse>());
      expect(subBrowse, isA<SubsonicLibraryBrowse>());
      expect((subBrowse as SubsonicLibraryBrowse).accountUid, 'sub-uid-1');

      final davBrowse = const WebDavSource().browse(webdav, 'dav-uid-1');
      expect(davBrowse, isA<FolderCloudBrowse>());
      expect(davBrowse, isA<WebDavFolderBrowse>());
      expect((davBrowse as WebDavFolderBrowse).accountUid, 'dav-uid-1');

      expect(
        const SubsonicSource().browse(_UnsupportedProvider(), 'other-uid'),
        isNull,
      );
      expect(
        const WebDavSource().browse(_UnsupportedProvider(), 'other-uid'),
        isNull,
      );
      expect(
        () => const SubsonicSource().browse(subsonic, ''),
        throwsArgumentError,
      );
      expect(
        () => const WebDavSource().browse(webdav, ''),
        throwsArgumentError,
      );
    });
  });

  group('filterListedFolderEntries', () {
    test('filters folders and files case- and diacritic-insensitively', () {
      final folders = [
        BrowsedFolder(
          folder: const CloudFolder(id: 'f1', name: 'Nhạc Việt Nam'),
          cover: NoCover(),
        ),
        BrowsedFolder(
          folder: const CloudFolder(id: 'f2', name: 'Classical'),
          cover: NoCover(),
        ),
        BrowsedFolder(
          folder: const CloudFolder(id: 'f1', name: 'Nhạc Việt Nam'),
          cover: NoCover(),
        ),
      ];
      final files = [
        BrowsedFile(
          item: const CloudSongItem(
            accountUid: 'dav-1',
            locator: 'f1/01.flac',
            relPath: 'f1/01.flac',
          ),
          title: 'Đêm Trắng',
          hasReadTags: true,
        ),
        BrowsedFile(
          item: const CloudSongItem(
            accountUid: 'dav-1',
            locator: 'f2/Violin Concerto.flac',
            relPath: 'f2/Violin Concerto.flac',
          ),
          title: 'Violin Concerto',
        ),
      ];

      final vietHits = filterListedFolderEntries(
        folders: folders,
        files: files,
        query: 'nhac viet',
      );
      expect(vietHits.folders.map((f) => f.folder.id), ['f1']);
      expect(vietHits.files, isEmpty);

      final songHits = filterListedFolderEntries(
        folders: folders,
        files: files,
        query: 'DEM TRANG',
      );
      expect(songHits.folders, isEmpty);
      expect(songHits.files.map((f) => f.item.locator), ['f1/01.flac']);

      final emptyHits = filterListedFolderEntries(
        folders: folders,
        files: files,
        query: '   ',
      );
      expect(emptyHits.folders, isEmpty);
      expect(emptyHits.files, isEmpty);
    });
  });

  test('a file listed before its tags were read shows those of its Library '
      'row, one listed with its tags stays', () {
    BrowsedFile file(String locator, String title, {String? artist}) =>
        BrowsedFile(
          item: CloudSongItem(
            accountUid: 'f',
            locator: locator,
            relPath: artist == null ? 'Pop/$locator' : '',
          ),
          title: title,
          artist: artist,
          hasReadTags: artist != null,
        );
    final hits = withLibraryHits(
      [file('Moon.mp3', 'Moon'), file('b.mp3', 'Moon b', artist: 'New')],
      [
        file('c.mp3', 'Moon c', artist: 'C'),
        file('b.mp3', 'Moon b', artist: 'Old'),
        file('Moon.mp3', 'Moon', artist: 'Fixture'),
      ],
    );
    expect(hits.map((f) => (f.item.locator, f.artist)), [
      ('Moon.mp3', 'Fixture'),
      ('b.mp3', 'New'),
      ('c.mp3', 'C'),
    ]);
    expect(hits.first.item.relPath, 'Pop/Moon.mp3');
  });
}

class _CoverFakeTimer implements Timer {
  _CoverFakeTimer(this.duration, this._callback);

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
