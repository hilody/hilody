import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/library/data/cloud/cloud_credentials.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_account_sessions.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_track_bytes.dart';
import 'package:hilody/src/playback/domain/track_bytes.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody_subsonic/testing.dart';
import 'package:hilody_webdav/testing.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_source_api/testing.dart';

import '../../../database/support/test_db.dart';
import '../../../support/test_cloud_connections.dart';

/// A provider that answers [result] without a server.
class _Provider extends Fake implements StorageProvider {
  _Provider(this.result);

  final Result<SourceStreamResponse, SourceError> result;
  SourcePriority? asked;

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) async {
    asked = priority;
    return result;
  }
}

/// A provider with a keep policy, whose reads all answer "not found".
class _Keeper extends Fake implements StorageProvider, KeepPolicyProvider {
  late Future<Result<bool, SourceError>> Function(String locator) answer;
  final asked = <String>[];
  final read = <String>[];
  CancelToken? cancel;

  @override
  Future<Result<bool, SourceError>> mayKeep(
    String locator, {
    required CancelToken cancel,
  }) {
    asked.add(locator);
    this.cancel = cancel;
    return answer(locator);
  }

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) async {
    read.add(locator);
    return const Err(SourceError(SourceErrorKind.notFound));
  }
}

/// Ready sessions that lend one provider and count what is still lent.
class _Sessions extends Fake implements CloudAccountSessions {
  _Sessions(this.provider);

  final StorageProvider provider;
  int lent = 0;

  @override
  bool get isReady => true;

  @override
  Result<StorageProvider, CloudProviderFailure> providerFor(String uid) =>
      Ok(provider);

  @override
  void Function() borrow(StorageProvider provider) {
    lent++;
    return () => lent--;
  }
}

/// Sessions whose account list is never read.
class _NeverReady extends Fake implements CloudAccountSessions {
  @override
  bool get isReady => false;

  @override
  Future<void> get ready => Completer<void>().future;
}

/// An accepted audio file: the FLAC magic and padding past the sniff window.
final _audio = <int>[...'fLaC'.codeUnits, ...List.filled(100000, 7)];

void main() {
  for (final kind in [SourceKind.subsonic, SourceKind.webdav]) {
    group(kind, () {
      late AppDatabase db;
      late SourceServer server;
      late SourceHttpClient http;
      late CloudAccountSessions sessions;
      late CloudTrackBytes bytes;
      late Set<String> needsLogin;
      late List<String> authFailed;
      late int track;
      late int other;

      Future<int> addAccount(String user, {String sourceKind = ''}) async {
        final of = sourceKind.isEmpty ? kind : sourceKind;
        final id = await addSource(
          db,
          kind: of,
          name: user,
          root: 'http://127.0.0.1:${server.port}/music',
        );
        await (db.update(db.sources)..where((s) => s.id.equals(id))).write(
          SourcesCompanion(
            account: Value(user),
            configJson: Value(cloudConfig('{}', {'password': 'pw'})),
          ),
        );
        await db
            .into(db.sourceMounts)
            .insert(
              SourceMountsCompanion.insert(sourceId: Value(id), addedAt: 1),
            );
        return id;
      }

      /// Answers each request with [status], [headers] and [body].
      void answer(
        int status, {
        Map<String, String> headers = const {},
        List<int> body = const [],
      }) {
        server.handler = (request, _) async {
          final response = request.response..statusCode = status;
          response.headers.set('content-type', 'audio/flac');
          headers.forEach(response.headers.set);
          response.contentLength = body.length;
          response.add(body);
          await response.close();
        };
      }

      /// Sends the first [sent] bytes of the file and then nothing.
      void stall(int sent) {
        server.handler = (request, _) async {
          final response = request.response
            ..statusCode = 206
            ..bufferOutput = false;
          response.headers
            ..set('content-type', 'audio/flac')
            ..set(
              'content-range',
              'bytes 0-${_audio.length - 1}/${_audio.length}',
            );
          response.contentLength = _audio.length;
          response.add(_audio.sublist(0, sent));
          await response.flush();
        };
      }

      Future<TrackBytesResult> open(
        int trackId, {
        int start = 0,
        CancelToken? cancel,
      }) => bytes
          .open(trackId, start: start, cancel: cancel ?? CancelToken())
          .timeout(const Duration(seconds: 5));

      Future<TrackBytesRefused> refused(int trackId, {int start = 0}) async =>
          await open(trackId, start: start) as TrackBytesRefused;

      Future<List<int>> read(TrackBody body) async => [
        for (final chunk in await body.bytes.toList()) ...chunk,
      ];

      setUp(() async {
        db = openTestDb();
        server = await SourceServer.start();
        // One scan slot: a connection that is not given back blocks the next.
        http = SourceHttpClient(limiter: HostLimiter(scanSlots: 1));
        needsLogin = {};
        authFailed = [];
        final account = await addAccount('alice');
        track = await addTrack(db, account, locator: 'a.flac');
        other = await addTrack(
          db,
          account,
          locator: 'b.flac',
          status: TrackStatus.remote,
        );
        sessions = CloudAccountSessions(
          db,
          testCloudConnections(http: http, (of, request) {
            final address = (SourceAddress.parse(
              request.root!,
            ) as Ok<SourceAddress, Object>).value;
            final user = request.user!;
            return of == SourceKind.subsonic
                ? SubsonicProvider(
                    SubsonicClient.login(http, address, user, 'pw'),
                  )
                : WebDavProvider(WebDavClient(http, address, user, 'pw'));
          }),
          isNeedsLogin: needsLogin.contains,
          onAuthFailed: authFailed.add,
        );
        bytes = CloudTrackBytes(
          db: db,
          sessions: sessions,
          usable: (of) =>
              of != SourceKind.local &&
              of != SourceKind.plugin &&
              of != 'fake-cloud',
        );
      });

      tearDown(() async {
        await sessions.close();
        http.close();
        await server.close();
        await db.close();
      });

      test('opens from the start with the size, validator and format', () async {
        answer(
          206,
          headers: {
            'content-range': 'bytes 0-${_audio.length - 1}/${_audio.length}',
            'etag': 'W/"v1"',
            'last-modified': 'Thu, 25 Dec 2025 00:00:00 GMT',
          },
          body: _audio,
        );
        // Asked right after the sessions are built, before any account is read.
        final body = await open(track) as TrackBody;
        expect(body.offset, 0);
        expect(body.totalBytes, _audio.length);
        expect(body.validator, 'W/"v1"');
        expect(body.format, 'flac');
        expect(await read(body), _audio);
        expect(server.requests.single.headers['range'], 'bytes=0-');
      });

      test('opens from the middle without sniffing', () async {
        final rest = _audio.sublist(10);
        answer(
          206,
          headers: {
            'content-range': 'bytes 10-${_audio.length - 1}/${_audio.length}',
          },
          body: rest,
        );
        final body = await open(track, start: 10) as TrackBody;
        expect(body.offset, 10);
        expect(body.totalBytes, _audio.length);
        expect(body.format, isNull);
        expect(body.validator, isNull);
        expect(await read(body), rest);
      });

      test('a 200 to a request from the middle starts at 0', () async {
        answer(200, body: _audio);
        final body = await open(track, start: 10) as TrackBody;
        expect(body.offset, 0);
        expect(body.format, 'flac');
        expect(body.totalBytes, _audio.length);
        expect(await read(body), _audio);
      });

      test('falls back to the library size', () async {
        await (db.update(db.tracks)..where((t) => t.id.equals(track))).write(
          const TracksCompanion(sizeBytes: Value(4321)),
        );
        answer(
          206,
          headers: {'content-range': 'bytes 10-19/*'},
          body: List.filled(10, 1),
        );
        final body = await open(track, start: 10) as TrackBody;
        expect(body.totalBytes, 4321);
        body.close();
      });

      test('past the end', () async {
        answer(416, headers: {'content-range': 'bytes */10'});
        expect(
          (await refused(track, start: 10)).kind,
          TrackBytesFailure.pastEnd,
        );
      });

      test('401 asks for a login without changing the account', () async {
        answer(401);
        expect((await refused(track)).kind, TrackBytesFailure.needsLogin);
        expect(authFailed, isEmpty);
        // The next open still reaches the server.
        expect((await refused(other)).kind, TrackBytesFailure.needsLogin);
        expect(server.requests, hasLength(2));
      });

      test('403 is about this file only', () async {
        answer(403);
        expect((await refused(track)).kind, TrackBytesFailure.denied);
        expect(authFailed, isEmpty);
        answer(200, body: _audio);
        (await open(other) as TrackBody).close();
      });

      test('404 is gone', () async {
        answer(404);
        expect((await refused(track)).kind, TrackBytesFailure.gone);
      });

      test('a silent server during the head read is unreachable', () async {
        stall(100);
        bytes = CloudTrackBytes(
          db: db,
          sessions: sessions,
          usable: (_) => true,
          limits: const ProxyLimits(openDeadline: Duration(milliseconds: 200)),
        );
        expect((await refused(track)).kind, TrackBytesFailure.unreachable);
        // Only the silent open runs on the short deadline.
        bytes = CloudTrackBytes(
          db: db,
          sessions: sessions,
          usable: (_) => true,
        );
        answer(200, body: _audio);
        (await open(other) as TrackBody).close();
      });

      test('a status about one file never reads as unreachable', () async {
        for (final (status, failure) in [
          (400, TrackBytesFailure.denied),
          (410, TrackBytesFailure.gone),
          (423, TrackBytesFailure.denied),
          (408, TrackBytesFailure.unreachable),
          (500, TrackBytesFailure.unreachable),
        ]) {
          answer(status);
          expect((await refused(track)).kind, failure, reason: '$status');
        }
      });

      if (kind == SourceKind.subsonic) {
        test('code 50 is about this file, not the login', () async {
          answer(
            200,
            headers: {'content-type': 'application/json'},
            body:
                '{"subsonic-response":{"status":"failed",'
                        '"error":{"code":50}}}'
                    .codeUnits,
          );
          final outcome = await refused(track);
          expect(outcome.kind, TrackBytesFailure.denied);
          expect(outcome.keepForbidden, isFalse);
          expect(authFailed, isEmpty);
        });
      }

      test('416 from byte 0 is an empty file, not past the end', () async {
        answer(416, headers: {'content-range': 'bytes */0'});
        expect((await refused(track)).kind, TrackBytesFailure.notAudio);
      });

      test('a hidden song is unsupported', () async {
        await (db.update(db.tracks)..where((t) => t.id.equals(track))).write(
          const TracksCompanion(status: Value(TrackStatus.hidden)),
        );
        expect((await refused(track)).kind, TrackBytesFailure.unsupported);
        expect(server.requests, isEmpty);
      });

      test('429 is busy with the wait the server asked for', () async {
        answer(429, headers: {'retry-after': '7'});
        final result = await refused(track);
        expect(result.kind, TrackBytesFailure.busy);
        expect(result.retryAfter, const Duration(seconds: 7));
      });

      test('a compressed body is not audio', () async {
        answer(200, headers: {'content-encoding': 'br'}, body: _audio);
        expect((await refused(track)).kind, TrackBytesFailure.notAudio);
      });

      test('a login page or a playlist is not audio', () async {
        for (final text in [
          '<!DOCTYPE html><html>Sign in to the Wi-Fi</html>',
          '#EXTM3U\n#EXT-X-VERSION:3\n',
          'ffconcat version 1.0\n',
        ]) {
          answer(200, body: text.codeUnits);
          expect(
            (await refused(track)).kind,
            TrackBytesFailure.notAudio,
            reason: text,
          );
        }
      });

      test('cancelling the body frees the host slot', () async {
        stall(80000);
        final first = await open(track) as TrackBody;
        final got = Completer<void>();
        final sub = first.bytes.listen((_) {
          if (!got.isCompleted) got.complete();
        });
        await got.future;
        unawaited(sub.cancel());
        answer(200, body: _audio);
        (await open(other) as TrackBody).close();
      });

      test('close frees the host slot without reading', () async {
        stall(80000);
        (await open(track) as TrackBody).close();
        answer(200, body: _audio);
        (await open(other) as TrackBody).close();
      });

      /// [bytes] on sessions that open accounts with [build].
      void use(StorageProvider Function() build, {bool Function()? isOffline}) {
        final fake = CloudAccountSessions(
          db,
          testCloudConnections((_, _) => build()),
          isNeedsLogin: needsLogin.contains,
          onAuthFailed: authFailed.add,
        );
        addTearDown(fake.close);
        bytes = CloudTrackBytes(
          db: db,
          sessions: fake,
          usable: (_) => true,
          isOffline: isOffline,
        );
      }

      _Provider streaming(StreamController<List<int>> source, int from) =>
          _Provider(
            Ok(
              SourceStreamResponse(
                status: 206,
                headers: {'content-range': 'bytes $from-99999/100000'},
                body: source.stream,
                close: () {},
              ),
            ),
          );

      test('cancel during the head read gives the connection up', () async {
        final cancel = CancelToken();
        var dropped = false;
        late final StreamController<List<int>> source;
        source = StreamController(
          // Listened to means the sniff is running.
          onListen: () => scheduleMicrotask(() {
            source.add(_audio.sublist(0, 2));
            scheduleMicrotask(cancel.cancel);
          }),
          onCancel: () => dropped = true,
        );
        use(() => streaming(source, 0));
        final result = await open(track, cancel: cancel) as TrackBytesRefused;
        expect(result.kind, TrackBytesFailure.unreachable);
        expect(dropped, isTrue);
      });

      test('a paused listener pauses the source', () async {
        final source = StreamController<List<int>>();
        use(() => streaming(source, 10));
        final body = await open(track, start: 10) as TrackBody;
        final sub = body.bytes.listen((_) {});
        addTearDown(sub.cancel);
        await until(() => source.hasListener);
        sub.pause();
        expect(source.isPaused, isTrue);
        sub.resume();
        await until(() => !source.isPaused, what: 'the source resumed');
      });

      test('asks for the lowest priority', () async {
        final provider = _Provider(
          const Err(SourceError(SourceErrorKind.notFound)),
        );
        use(() => provider);
        await refused(track);
        expect(provider.asked, SourcePriority.scan);
      });

      test('a failure without a network is offline', () async {
        use(
          () => _Provider(const Err(SourceError(SourceErrorKind.unreachable))),
          isOffline: () => true,
        );
        expect((await refused(track)).kind, TrackBytesFailure.offline);
      });

      test('an account list that is never read is unreachable', () async {
        bytes = CloudTrackBytes(
          db: db,
          sessions: _NeverReady(),
          usable: (_) => true,
          limits: const ProxyLimits(readyWait: Duration.zero),
        );
        expect((await refused(track)).kind, TrackBytesFailure.unreachable);
      });

      test('an account waiting for a login is not asked', () async {
        final uid = (await db.select(db.sources).getSingle()).uid;
        needsLogin.add(uid);
        expect((await refused(track)).kind, TrackBytesFailure.needsLogin);
        expect(server.requests, isEmpty);
      });

      test('an account that cannot be opened says why', () async {
        for (final (error, failure) in [
          (StateError('boom'), TrackBytesFailure.unreachable),
          (
            const SourceError(SourceErrorKind.authFailed),
            TrackBytesFailure.needsLogin,
          ),
        ]) {
          use(() => throw error);
          expect((await refused(track)).kind, failure);
        }
        final unknown = await addTrack(
          db,
          await addAccount('fake', sourceKind: 'fake-cloud'),
          locator: 'f',
        );
        use(() => throw StateError('not asked'));
        expect((await refused(unknown)).kind, TrackBytesFailure.unsupported);
      });

      test('a removed or missing song is gone', () async {
        await (db.update(db.tracks)..where((t) => t.id.equals(track))).write(
          const TracksCompanion(scanError: Value('cloud_gone')),
        );
        await (db.update(db.tracks)..where((t) => t.id.equals(other))).write(
          const TracksCompanion(
            status: Value(TrackStatus.missing),
            missingSince: Value(1),
          ),
        );
        for (final id in [track, other]) {
          expect((await refused(id)).kind, TrackBytesFailure.gone);
        }
        expect(server.requests, isEmpty);
      });

      test('a range that starts elsewhere is refused', () async {
        answer(
          206,
          headers: {'content-range': 'bytes 0-9/100'},
          body: List.filled(10, 1),
        );
        expect(
          (await refused(track, start: 10)).kind,
          TrackBytesFailure.unreachable,
        );
      });

      test('a plugin song, a removed source and an unusable kind', () async {
        final plugin = await addTrack(
          db,
          await addSource(db, kind: SourceKind.plugin, name: 'plugin'),
          locator: 'p',
        );
        final fake = await addTrack(
          db,
          await addAccount('fake', sourceKind: 'fake-cloud'),
          locator: 'f',
        );
        final goneSource = await addAccount('removed');
        final removed = await addTrack(db, goneSource, locator: 'r');
        await (db.update(db.sources)..where((s) => s.id.equals(goneSource)))
            .write(const SourcesCompanion(deletedAt: Value(1)));

        expect(await bytes.supported([track, plugin, fake, removed]), {track});
        for (final id in [plugin, fake, removed]) {
          expect((await refused(id)).kind, TrackBytesFailure.unsupported);
        }
        expect(server.requests, isEmpty);
      });
    });
  }

  group('a source that says what may be kept', () {
    late AppDatabase db;
    late _Sessions sessions;
    late _Keeper keeper;
    late CloudTrackBytes bytes;
    late int account;

    setUp(() async {
      db = openTestDb();
      account = await addSource(db, kind: SourceKind.webdav, name: 'a');
      keeper = _Keeper();
      sessions = _Sessions(keeper);
      bytes = CloudTrackBytes(
        db: db,
        sessions: sessions,
        usable: (_) => true,
        limits: const ProxyLimits(openDeadline: Duration(milliseconds: 20)),
      );
    });

    tearDown(() => db.close());

    Future<TrackBytesRefused> open(
      String locator, [
      CancelToken? cancel,
    ]) async {
      final id = await addTrack(db, account, locator: locator);
      return await bytes.open(id, start: 0, cancel: cancel ?? CancelToken())
          as TrackBytesRefused;
    }

    test('a song it forbids is denied and never read', () async {
      keeper.answer = (_) async => const Ok(false);
      final refused = await open('a.flac');
      expect(refused.kind, TrackBytesFailure.denied);
      expect(refused.keepForbidden, isTrue);
      expect(keeper.read, isEmpty);
      expect(sessions.lent, 0);
    });

    test('each song of a mixed folder is asked about', () async {
      keeper.answer = (locator) async => Ok(locator.startsWith('free'));
      await open('free.flac');
      expect((await open('paid.flac')).kind, TrackBytesFailure.denied);
      expect(keeper.asked, ['free.flac', 'paid.flac']);
      expect(keeper.read, ['free.flac']);
      expect(sessions.lent, 0);
    });

    test('an unreachable source is no refusal, whatever its number', () async {
      for (final status in [401, 404, 429, 503]) {
        keeper.answer = (_) async =>
            Err(SourceError(SourceErrorKind.unreachable, statusCode: status));
        final refused = await open('$status.flac');
        expect(refused.kind, TrackBytesFailure.unreachable, reason: '$status');
      }
    });

    test('a failed question keeps nothing and may be asked again', () async {
      keeper.answer = (_) async =>
          const Err(SourceError(SourceErrorKind.protocol));
      expect((await open('a.flac')).kind, TrackBytesFailure.unreachable);
      keeper.answer = (_) async => throw const SourceError(
        SourceErrorKind.rateLimited,
        retryAfter: Duration(seconds: 3),
      );
      final busy = await open('b.flac');
      expect(busy.kind, TrackBytesFailure.busy);
      expect(busy.retryAfter, const Duration(seconds: 3));
      expect(keeper.read, isEmpty);
      expect(sessions.lent, 0);
    });

    test('a silent source runs out of time and is told to stop', () async {
      final answer = Completer<Result<bool, SourceError>>();
      keeper.answer = (_) => answer.future;
      expect((await open('a.flac')).kind, TrackBytesFailure.unreachable);
      expect(keeper.cancel!.isCancelled, isTrue);
      expect(keeper.read, isEmpty);
      // The question still runs on the connection.
      expect(sessions.lent, 1);
      answer.complete(const Ok(true));
      await pumpEventQueue();
      expect(sessions.lent, 0);
    });

    test('a question that throws gives the connection back once', () async {
      keeper.answer = (_) async => throw StateError('broken policy');
      expect((await open('a.flac')).kind, TrackBytesFailure.unreachable);
      expect(sessions.lent, 0);
    });

    test('cancel ends the wait for a source that ignores it', () async {
      final cancel = CancelToken();
      final answer = Completer<Result<bool, SourceError>>();
      keeper.answer = (_) {
        scheduleMicrotask(cancel.cancel);
        return answer.future;
      };
      bytes = CloudTrackBytes(db: db, sessions: sessions, usable: (_) => true);
      final refused = await open(
        'a.flac',
        cancel,
      ).timeout(const Duration(seconds: 5));
      expect(refused.kind, TrackBytesFailure.unreachable);
      expect(keeper.cancel!.isCancelled, isTrue);
      expect(keeper.read, isEmpty);
      expect(sessions.lent, 1);
      answer.completeError(StateError('late'));
      await pumpEventQueue();
      expect(sessions.lent, 0);
    });
  });
}
