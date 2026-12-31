import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_upstream_opener.dart';
import 'package:hilody/src/playback/data/remote_open_coordinator.dart'
    show OpenClock, SystemOpenClock;
import 'package:hilody/src/playback/data/stream_proxy/body_pump.dart';
import 'package:hilody/src/playback/data/stream_proxy/failure_memory.dart';
import 'package:hilody/src/playback/data/stream_proxy/network_wake.dart';
import 'package:hilody/src/playback/data/stream_proxy/playthrough.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:hilody/src/playback/data/stream_proxy/stream_hub.dart';
import 'package:hilody/src/playback/data/stream_proxy/upstream_opener.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_webdav/testing.dart';
import 'package:logging/logging.dart';

class _FakeProvider implements StorageProvider {
  _FakeProvider(this.onOpenRange);

  final Future<Result<SourceStreamResponse, SourceError>> Function(
    String locator,
    int start,
    int? endInclusive,
    SourcePriority priority,
    CancelToken cancel,
  )
  onOpenRange;

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) => onOpenRange(locator, start, endInclusive, priority, cancel);

  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) async => const Ok(ConnectionResult(auth: {}));

  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) async => const Ok(null);

  @override
  Future<Result<String?, SourceError>> fetchLyrics(
    String locator, {
    required CancelToken cancel,
  }) async => const Ok(null);

  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) async => const Ok(CloudFolderPage(folders: []));
}

class _TestHub implements StreamHub {
  _TestHub(this.opener, {ProxyLimits? limits, OpenClock? clock})
    : limits =
          limits ??
          const ProxyLimits(
            chunkBytes: 8,
            readBytes: 4,
            markerScan: 4,
            minChunkProgress: 1,
            reconnectDelay: Duration(milliseconds: 5),
            reconnectDelayCap: Duration(milliseconds: 10),
          ),
      clock = clock ?? const SystemOpenClock();

  final UpstreamOpener opener;
  @override
  final ProxyLimits limits;
  @override
  final OpenClock clock;
  @override
  final memory = FailureMemory();
  @override
  NetworkWake? get wake => null;
  @override
  Future<bool> canServe(String url) async => true;
  @override
  String sourceName(RemoteOrigin origin) => 'Home NAS';
  @override
  StreamConnection connectionFor(Playthrough playthrough) =>
      (target: UpstreamTarget(Uri(), const {}), opener: opener);
}

class _FixedClock implements OpenClock {
  _FixedClock(this._now);
  final DateTime _now;
  @override
  DateTime now() => _now;
  @override
  Timer timer(Duration delay, void Function() callback) =>
      Timer(delay, callback);
}

void main() {
  const origin = CloudOrigin('src:nas1', kind: 'webdav');
  const limits = ProxyLimits(
    chunkBytes: 8,
    readBytes: 4,
    markerScan: 4,
    minChunkProgress: 1,
  );

  test(
    '206 range open uses playback priority and streams exact bytes',
    () async {
      final data = Uint8List.fromList(List.generate(20, (i) => i));
      final seenPriorities = <SourcePriority>[];
      final provider = _FakeProvider((
        locator,
        start,
        end,
        priority,
        cancel,
      ) async {
        seenPriorities.add(priority);
        final to = end != null && end < data.length ? end : data.length - 1;
        final slice = data.sublist(start, to + 1);
        return Ok(
          SourceStreamResponse(
            status: 206,
            headers: {
              'content-range': 'bytes $start-$to/${data.length}',
              'content-length': '${slice.length}',
            },
            body: Stream.value(slice),
            close: () {},
          ),
        );
      });

      final opener = CloudUpstreamOpener(
        provider: provider,
        locator: 'album/track.flac',
        origin: origin,
        sourceName: 'Home NAS',
        limits: limits,
        clock: const SystemOpenClock(),
        onAuthFailed: (_) {},
      );
      final opened = await opener.open(
        UpstreamTarget(Uri(), const {}),
        4,
        11,
        cancel: CancelToken(),
        deadline: const Duration(seconds: 5),
      );
      expect(seenPriorities, [SourcePriority.playback]);
      final chunk =
          (opened as Ok<ChunkResult, RemoteFailure?>).value as ChunkOpen;
      expect(chunk.handle.rangeHonoured, isTrue);
      expect(chunk.start, 4);
      expect(chunk.end, 11);
      expect(chunk.total, 20);
      final out = <int>[];
      while (true) {
        final r = await chunk.handle.read(
          maxBytes: 4,
          wait: const Duration(seconds: 1),
        );
        final v = (r as Ok<UpstreamRead, RemoteFailure?>).value;
        if (v.done) break;
        out.addAll(v.bytes);
      }
      await chunk.handle.close();
      expect(out, [4, 5, 6, 7, 8, 9, 10, 11]);
    },
  );

  test('200 full GET switches to sequential mode and supports seek', () async {
    final data = Uint8List.fromList(List.generate(16, (i) => 100 + i));
    var opens = 0;
    final provider = _FakeProvider((
      locator,
      start,
      end,
      priority,
      cancel,
    ) async {
      opens++;
      return Ok(
        SourceStreamResponse(
          status: 200,
          headers: {'content-length': '${data.length}'},
          body: Stream.fromIterable([data.sublist(0, 8), data.sublist(8)]),
          close: () {},
        ),
      );
    });

    final opener = CloudUpstreamOpener(
      provider: provider,
      locator: 'song.flac',
      origin: origin,
      sourceName: 'Home NAS',
      limits: limits,
      clock: const SystemOpenClock(),
      onAuthFailed: (_) {},
    );
    final hub = _TestHub(opener);
    final cuts = <RemoteFailure>[];
    final p = Playthrough(
      url: 'http://127.0.0.1:1/tok/source-cloud/src:nas1/1',
      origin: origin,
      gen: 1,
      itemId: '1',
      limits: hub.limits,
      clock: hub.clock,
      onCut: (_, _, f) => cuts.add(f),
      onEnded: (_) {},
    )..total = data.length;

    final full = await BodyPump(
      hub,
      p,
      from: 0,
      end: 15,
    ).stream.expand((b) => b).toList();
    expect(full, data);
    expect(p.sequential, isTrue);
    expect(opens, 1);

    final seeked = await BodyPump(
      hub,
      p,
      from: 10,
      end: 14,
    ).stream.expand((b) => b).toList();
    expect(seeked, data.sublist(10, 15));
    expect(opens, 2);
    expect(cuts, isEmpty);
  });

  test('401 reports authRequired and calls onAuthFailed', () async {
    final authFailed = <String>[];
    final provider = _FakeProvider(
      (_, _, _, _, _) async =>
          const Err(SourceError(SourceErrorKind.authFailed, statusCode: 401)),
    );
    final opener = CloudUpstreamOpener(
      provider: provider,
      locator: 'song.mp3',
      origin: origin,
      sourceName: 'Home NAS',
      limits: limits,
      clock: const SystemOpenClock(),
      onAuthFailed: authFailed.add,
    );
    final result = await opener.open(
      UpstreamTarget(Uri(), const {}),
      0,
      7,
      cancel: CancelToken(),
      deadline: const Duration(seconds: 5),
    );
    final failure = (result as Err<ChunkResult, RemoteFailure?>).error!;
    expect(failure.kind, RemoteFailureKind.authRequired);
    expect(failure.origin, origin);
    expect(failure.sourceName, 'Home NAS');
    expect(authFailed, ['src:nas1']);
  });

  test('404 returns track failure with gone cause', () async {
    final provider = _FakeProvider(
      (_, _, _, _, _) async =>
          const Err(SourceError(SourceErrorKind.notFound, statusCode: 404)),
    );
    final opener = CloudUpstreamOpener(
      provider: provider,
      locator: 'missing.mp3',
      origin: origin,
      sourceName: 'Home NAS',
      limits: limits,
      clock: const SystemOpenClock(),
      onAuthFailed: (_) {},
    );
    final result = await opener.open(
      UpstreamTarget(Uri(), const {}),
      0,
      7,
      cancel: CancelToken(),
      deadline: const Duration(seconds: 5),
    );
    final failure = (result as Err<ChunkResult, RemoteFailure?>).error!;
    expect(failure.kind, RemoteFailureKind.track);
    expect(failure.cause, RemoteFailureCause.gone);
    expect(failure.code, 'gone');
  });

  test('distinguishes server unreachable from device offline', () async {
    var offline = false;
    final provider = _FakeProvider(
      (_, _, _, _, _) async =>
          const Err(SourceError(SourceErrorKind.unreachable)),
    );
    final opener = CloudUpstreamOpener(
      provider: provider,
      locator: 'song.mp3',
      origin: origin,
      sourceName: 'Home NAS',
      limits: limits,
      clock: const SystemOpenClock(),
      onAuthFailed: (_) {},
      isOffline: () => offline,
    );

    final serverDown = await opener.open(
      UpstreamTarget(Uri(), const {}),
      0,
      7,
      cancel: CancelToken(),
      deadline: const Duration(seconds: 5),
    );
    final busyFailure = (serverDown as Err<ChunkResult, RemoteFailure?>).error!;
    expect(busyFailure.kind, RemoteFailureKind.busy);
    expect(busyFailure.failureClass, RemoteFailureClass.source);

    offline = true;
    final deviceOffline = await opener.open(
      UpstreamTarget(Uri(), const {}),
      0,
      7,
      cancel: CancelToken(),
      deadline: const Duration(seconds: 5),
    );
    final offFailure =
        (deviceOffline as Err<ChunkResult, RemoteFailure?>).error!;
    expect(offFailure.kind, RemoteFailureKind.offline);
    expect(offFailure.code, codeUnreachable);
  });

  test(
    'maps 429 and 503 to rateLimited with retry duration and 500 to busy',
    () async {
      final fixedNow = DateTime.utc(2026, 12, 17, 12, 0, 0);
      final clock = _FixedClock(fixedNow);
      late Future<Result<SourceStreamResponse, SourceError>> Function() reply;
      final provider = _FakeProvider((_, _, _, _, _) => reply());
      final opener = CloudUpstreamOpener(
        provider: provider,
        locator: 'song.flac',
        origin: origin,
        sourceName: 'Home NAS',
        limits: limits,
        clock: clock,
        onAuthFailed: (_) {},
      );

      // 429 error with explicit Retry-After -> rateLimited with exact pause & until.
      reply = () async => const Err(
        SourceError(
          SourceErrorKind.rateLimited,
          statusCode: 429,
          retryAfter: Duration(seconds: 45),
        ),
      );
      final r429 = await opener.open(
        UpstreamTarget(Uri(), const {}),
        0,
        7,
        cancel: CancelToken(),
        deadline: const Duration(seconds: 5),
      );
      final f429 = (r429 as Err<ChunkResult, RemoteFailure?>).error!;
      expect(f429.kind, RemoteFailureKind.rateLimited);
      expect(f429.failureClass, RemoteFailureClass.source);
      expect(f429.code, codeHttp(429));
      expect(f429.pauseLength, const Duration(seconds: 45));
      expect(f429.until, fixedNow.add(const Duration(seconds: 45)));

      // 503 raw response with Retry-After header -> rateLimited.
      reply = () async => Ok(
        SourceStreamResponse(
          status: 503,
          headers: const {'retry-after': '20'},
          body: const Stream.empty(),
          close: () {},
        ),
      );
      final r503Header = await opener.open(
        UpstreamTarget(Uri(), const {}),
        0,
        7,
        cancel: CancelToken(),
        deadline: const Duration(seconds: 5),
      );
      final f503Header =
          (r503Header as Err<ChunkResult, RemoteFailure?>).error!;
      expect(f503Header.kind, RemoteFailureKind.rateLimited);
      expect(f503Header.code, codeHttp(503));
      expect(f503Header.pauseLength, const Duration(seconds: 20));
      expect(f503Header.until, fixedNow.add(const Duration(seconds: 20)));

      // 503 without Retry-After -> rateLimited with 1-minute default wait.
      reply = () async => Err(SourceError.fromStatus(503));
      final r503Default = await opener.open(
        UpstreamTarget(Uri(), const {}),
        0,
        7,
        cancel: CancelToken(),
        deadline: const Duration(seconds: 5),
      );
      final f503Default =
          (r503Default as Err<ChunkResult, RemoteFailure?>).error!;
      expect(f503Default.kind, RemoteFailureKind.rateLimited);
      expect(f503Default.code, codeHttp(503));
      expect(f503Default.pauseLength, const Duration(minutes: 1));
      expect(f503Default.until, fixedNow.add(const Duration(minutes: 1)));

      // 500 server error -> busy (not rateLimited).
      reply = () async => Err(SourceError.fromStatus(500));
      final r500 = await opener.open(
        UpstreamTarget(Uri(), const {}),
        0,
        7,
        cancel: CancelToken(),
        deadline: const Duration(seconds: 5),
      );
      final f500 = (r500 as Err<ChunkResult, RemoteFailure?>).error!;
      expect(f500.kind, RemoteFailureKind.busy);
      expect(f500.code, codeTimeout);

      // 429 raw response with HTTP-date Retry-After -> exact delta via SourceRetryAfter.
      final futureDate = HttpDate.format(
        fixedNow.add(const Duration(seconds: 90)),
      );
      reply = () async => Ok(
        SourceStreamResponse(
          status: 429,
          headers: {'retry-after': futureDate},
          body: const Stream.empty(),
          close: () {},
        ),
      );
      final rDate = await opener.open(
        UpstreamTarget(Uri(), const {}),
        0,
        7,
        cancel: CancelToken(),
        deadline: const Duration(seconds: 5),
      );
      final fDate = (rDate as Err<ChunkResult, RemoteFailure?>).error!;
      expect(fDate.kind, RemoteFailureKind.rateLimited);
      expect(fDate.code, codeHttp(429));
      expect(fDate.pauseLength, const Duration(seconds: 90));
      expect(fDate.until, fixedNow.add(const Duration(seconds: 90)));

      // Past HTTP-date Retry-After falls back to the 1-minute default wait.
      final pastDate = HttpDate.format(
        fixedNow.subtract(const Duration(seconds: 30)),
      );
      reply = () async => Ok(
        SourceStreamResponse(
          status: 503,
          headers: {'retry-after': pastDate},
          body: const Stream.empty(),
          close: () {},
        ),
      );
      final rPast = await opener.open(
        UpstreamTarget(Uri(), const {}),
        0,
        7,
        cancel: CancelToken(),
        deadline: const Duration(seconds: 5),
      );
      final fPast = (rPast as Err<ChunkResult, RemoteFailure?>).error!;
      expect(fPast.kind, RemoteFailureKind.rateLimited);
      expect(fPast.pauseLength, const Duration(minutes: 1));
    },
  );

  test('hanging provider openRange that ignores cancel still fails within chunkHeadDeadline and closes late response', () async {
    final hang = Completer<Result<SourceStreamResponse, SourceError>>();
    var lateClosed = false;
    final provider = _FakeProvider((_, _, _, _, _) => hang.future);
    final opener = CloudUpstreamOpener(
      provider: provider,
      locator: 'hang.flac',
      origin: origin,
      sourceName: 'Home NAS',
      limits: const ProxyLimits(
        chunkBytes: 1024,
        readBytes: 256,
        minChunkProgress: 1,
        chunkHeadDeadline: Duration(milliseconds: 40),
      ),
      clock: const SystemOpenClock(),
      onAuthFailed: (_) {},
    );

    final result = await opener.open(
      UpstreamTarget(Uri(), const {}),
      0,
      255,
      cancel: CancelToken(),
      deadline: const Duration(seconds: 5),
    );
    final failure = (result as Err<ChunkResult, RemoteFailure?>).error!;
    expect(failure.kind, RemoteFailureKind.busy);
    expect(failure.code, codeTimeout);

    // A response arriving after timeout must be closed immediately.
    hang.complete(
      Ok(
        SourceStreamResponse(
          status: 206,
          headers: const {
            'content-range': 'bytes 0-3/4',
            'content-length': '4',
          },
          body: const Stream.empty(),
          close: () => lateClosed = true,
        ),
      ),
    );
    await pumpEventQueue();
    expect(lateClosed, isTrue);
  });

  test('late response close throwing after timeout is caught and logged by type without escaping', () async {
    final prevLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final logs = <String>[];
    final logSub = Logger.root.onRecord.listen(
      (r) => logs.add('${r.level.name} ${r.message}'),
    );
    addTearDown(() async {
      Logger.root.level = prevLevel;
      await logSub.cancel();
    });

    final hang = Completer<Result<SourceStreamResponse, SourceError>>();
    final provider = _FakeProvider((_, _, _, _, _) => hang.future);
    final opener = CloudUpstreamOpener(
      provider: provider,
      locator: 'hang-close.flac',
      origin: origin,
      sourceName: 'Home NAS',
      limits: const ProxyLimits(
        chunkBytes: 1024,
        readBytes: 256,
        minChunkProgress: 1,
        chunkHeadDeadline: Duration(milliseconds: 40),
      ),
      clock: const SystemOpenClock(),
      onAuthFailed: (_) {},
    );

    final uncaught = <Object>[];
    late BodyResult<ChunkResult> result;
    await runZonedGuarded(() async {
      result = await opener.open(
        UpstreamTarget(Uri(), const {}),
        0,
        255,
        cancel: CancelToken(),
        deadline: const Duration(seconds: 5),
      );
      hang.complete(
        Ok(
          SourceStreamResponse(
            status: 206,
            headers: const {
              'content-range': 'bytes 0-3/4',
              'content-length': '4',
            },
            body: const Stream.empty(),
            close: () => throw StateError('close boom secret-url'),
          ),
        ),
      );
      await pumpEventQueue();
    }, (error, _) => uncaught.add(error));

    final failure = (result as Err<ChunkResult, RemoteFailure?>).error!;
    expect(failure.kind, RemoteFailureKind.busy);
    expect(failure.code, codeTimeout);
    expect(uncaught, isEmpty);
    expect(
      logs.any((m) => m.contains('cloud open close failed (StateError)')),
      isTrue,
    );
    expect(logs.any((m) => m.contains('secret-url')), isFalse);
  });

  test('body cleanup releases stream once across done+close and logs cancel failure by type', () async {
    final prevLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final logs = <String>[];
    final logSub = Logger.root.onRecord.listen(
      (r) => logs.add('${r.level.name} ${r.message}'),
    );
    addTearDown(() async {
      Logger.root.level = prevLevel;
      await logSub.cancel();
    });

    var doneCloseCount = 0;
    final doneProvider = _FakeProvider((_, _, _, _, _) async {
      return Ok(
        SourceStreamResponse(
          status: 206,
          headers: const {
            'content-range': 'bytes 0-3/4',
            'content-length': '4',
          },
          body: Stream.value(const [1, 2, 3, 4]),
          close: () => doneCloseCount++,
        ),
      );
    });
    final doneOpener = CloudUpstreamOpener(
      provider: doneProvider,
      locator: 'done.flac',
      origin: origin,
      sourceName: 'Home NAS',
      limits: limits,
      clock: const SystemOpenClock(),
      onAuthFailed: (_) {},
    );
    final doneOpened = await doneOpener.open(
      UpstreamTarget(Uri(), const {}),
      0,
      3,
      cancel: CancelToken(),
      deadline: const Duration(seconds: 5),
    );
    final doneChunk =
        (doneOpened as Ok<ChunkResult, RemoteFailure?>).value as ChunkOpen;
    await doneChunk.handle.read(maxBytes: 4, wait: const Duration(seconds: 1));
    await doneChunk.handle.read(maxBytes: 4, wait: const Duration(seconds: 1));
    await doneChunk.handle.close();
    expect(doneCloseCount, 1);

    var closeCount = 0;
    final controller = StreamController<List<int>>(
      onCancel: () => Future<void>.error(StateError('cancel boom secret-url')),
    );
    final provider = _FakeProvider((_, _, _, _, _) async {
      return Ok(
        SourceStreamResponse(
          status: 206,
          headers: const {
            'content-range': 'bytes 0-3/4',
            'content-length': '4',
          },
          body: controller.stream,
          close: () => closeCount++,
        ),
      );
    });
    final opener = CloudUpstreamOpener(
      provider: provider,
      locator: 'song.flac',
      origin: origin,
      sourceName: 'Home NAS',
      limits: limits,
      clock: const SystemOpenClock(),
      onAuthFailed: (_) {},
    );
    final opened = await opener.open(
      UpstreamTarget(Uri(), const {}),
      0,
      3,
      cancel: CancelToken(),
      deadline: const Duration(seconds: 5),
    );
    final chunk =
        (opened as Ok<ChunkResult, RemoteFailure?>).value as ChunkOpen;
    await chunk.handle.close();
    await pumpEventQueue();

    expect(closeCount, 1);
    expect(
      logs.any((m) => m.contains('cloud body cancel failed (StateError)')),
      isTrue,
    );
    expect(logs.any((m) => m.contains('secret-url')), isFalse);
  });

  test('mid-body disconnect recovers at exact byte offset', () async {
    final data = Uint8List.fromList(List.generate(16, (i) => i + 1));
    final requestedStarts = <int>[];
    var callCount = 0;
    final provider = _FakeProvider((
      locator,
      start,
      end,
      priority,
      cancel,
    ) async {
      requestedStarts.add(start);
      callCount++;
      final to = end != null && end < data.length ? end : data.length - 1;
      if (callCount == 1) {
        final controller = StreamController<List<int>>();
        controller.add(data.sublist(start, start + 3));
        controller.addError(const SourceError(SourceErrorKind.unreachable));
        unawaited(controller.close());
        return Ok(
          SourceStreamResponse(
            status: 206,
            headers: {
              'content-range': 'bytes $start-$to/${data.length}',
              'content-length': '${to - start + 1}',
            },
            body: controller.stream,
            close: () => unawaited(controller.close()),
          ),
        );
      }
      final slice = data.sublist(start, to + 1);
      return Ok(
        SourceStreamResponse(
          status: 206,
          headers: {
            'content-range': 'bytes $start-$to/${data.length}',
            'content-length': '${slice.length}',
          },
          body: Stream.value(slice),
          close: () {},
        ),
      );
    });

    final opener = CloudUpstreamOpener(
      provider: provider,
      locator: 'song.flac',
      origin: origin,
      sourceName: 'Home NAS',
      limits: limits,
      clock: const SystemOpenClock(),
      onAuthFailed: (_) {},
    );
    final hub = _TestHub(opener);
    final cuts = <RemoteFailure>[];
    final p = Playthrough(
      url: 'http://127.0.0.1:1/tok/source-cloud/src:nas1/1',
      origin: origin,
      gen: 1,
      itemId: '1',
      limits: hub.limits,
      clock: hub.clock,
      onCut: (_, _, f) => cuts.add(f),
      onEnded: (_) {},
    )..total = data.length;

    final out = await BodyPump(
      hub,
      p,
      from: 0,
      end: 15,
    ).stream.expand((b) => b).toList();
    expect(out, data);
    expect(cuts, isEmpty);
    expect(requestedStarts, [0, 3, 11]);
  });

  test('playback opens first chunk under 1s while 4 scan requests hang on the same host', () async {
    final hung = <Completer<void>>[];
    final fourHung = Completer<void>();
    final payload = Uint8List.fromList([
      ...'fLaC'.codeUnits,
      ...List.filled(2048, 0x2A),
    ]);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      if (req.uri.path.endsWith('/scan-hang')) {
        final gate = Completer<void>();
        hung.add(gate);
        if (hung.length == 4 && !fourHung.isCompleted) fourHung.complete();
        await gate.future;
        req.response.statusCode = 200;
        await req.response.close();
        return;
      }
      req.response.statusCode = 206;
      req.response.headers.set(
        'content-range',
        'bytes 0-${payload.length - 1}/${payload.length}',
      );
      req.response.headers.set('content-length', '${payload.length}');
      req.response.add(payload);
      await req.response.close();
    });

    final prevLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final logs = <String>[];
    final logSub = Logger.root.onRecord.listen(
      (r) => logs.add('${r.message} ${r.error ?? ''}'),
    );
    addTearDown(() async {
      Logger.root.level = prevLevel;
      await logSub.cancel();
    });

    final limiter = HostLimiter(scanSlots: 4, playbackSlots: 2);
    addTearDown(limiter.dispose);
    final http = SourceHttpClient(
      limiter: limiter,
      defaultDeadline: const Duration(seconds: 20),
    );
    addTearDown(http.close);
    final parsed = SourceAddress.parse('http://127.0.0.1:${server.port}/dav');
    final address = (parsed as Ok<SourceAddress, Object>).value;
    final scanCancel = CancelToken();
    addTearDown(() {
      scanCancel.cancel();
      for (final g in hung) {
        if (!g.isCompleted) g.complete();
      }
    });

    // Saturate all 4 scan slots on the same host with hung requests.
    final scans = [
      for (var i = 0; i < 4; i++)
        http.send(
          SourceRequest(
            url: address.uri.replace(path: '/dav/scan-hang'),
            priority: SourcePriority.scan,
          ),
          cancel: scanCancel,
        ),
    ];
    // Wait until all 4 scan requests reach the server and occupy all slots.
    await fourHung.future.timeout(const Duration(seconds: 2));

    final provider = WebDavProvider(
      WebDavClient(http, address, 'alice', 'super-secret-pass'),
    );
    final opener = CloudUpstreamOpener(
      provider: provider,
      locator: 'track.flac',
      origin: origin,
      sourceName: 'Home NAS',
      limits: const ProxyLimits(minChunkProgress: 1),
      clock: const SystemOpenClock(),
      onAuthFailed: (_) {},
    );

    final sw = Stopwatch()..start();
    final opened = await opener.open(
      UpstreamTarget(Uri(), const {}),
      0,
      payload.length - 1,
      cancel: CancelToken(),
      deadline: const Duration(seconds: 5),
    );
    final chunk =
        (opened as Ok<ChunkResult, RemoteFailure?>).value as ChunkOpen;
    final read = await chunk.handle.read(
      maxBytes: 4096,
      wait: const Duration(seconds: 2),
    );
    sw.stop();
    await chunk.handle.close();

    expect(sw.elapsed, lessThan(const Duration(seconds: 1)));
    expect((read as Ok<UpstreamRead, RemoteFailure?>).value.bytes, payload);
    expect(
      logs.where(
        (m) =>
            m.contains('127.0.0.1:${server.port}') ||
            m.contains('super-secret-pass'),
      ),
      isEmpty,
    );

    scanCancel.cancel();
    for (final g in hung) {
      if (!g.isCompleted) g.complete();
    }
    await Future.wait(scans);
  });

  const sent = 'Mon, 06 Nov 2023 08:49:37 GMT';
  const minuteOld = 'Mon, 06 Nov 2023 08:48:37 GMT';
  for (final (name, headers, expected) in [
    (
      'its ETag before its date',
      {'etag': '"v1"', 'last-modified': minuteOld, 'date': sent},
      '"v1"',
    ),
    (
      'a date a minute old',
      {'last-modified': minuteOld, 'date': sent},
      minuteOld,
    ),
    (
      'no date under a minute old',
      {'last-modified': 'Mon, 06 Nov 2023 08:48:38 GMT', 'date': sent},
      null,
    ),
    ('no date of the answer', {'last-modified': sent, 'date': sent}, null),
    ('no date without a Date', {'last-modified': minuteOld}, null),
    ('no malformed date', {'last-modified': 'Mon', 'date': sent}, null),
    (
      'no date beside a malformed Date',
      {'last-modified': minuteOld, 'date': 'now'},
      null,
    ),
    ('nothing without either', <String, String>{}, null),
  ]) {
    for (final status in [206, 200]) {
      test('a $status answer is told apart by: $name', () async {
        final opener = CloudUpstreamOpener(
          provider: _FakeProvider(
            (_, _, _, _, _) async => Ok(
              SourceStreamResponse(
                status: status,
                headers: {
                  ...headers,
                  'content-length': '8',
                  if (status == 206) 'content-range': 'bytes 0-7/8',
                },
                body: Stream.value(Uint8List(8)),
                close: () {},
              ),
            ),
          ),
          locator: 'a',
          origin: origin,
          sourceName: 'Home NAS',
          limits: limits,
          clock: const SystemOpenClock(),
          onAuthFailed: (_) {},
        );
        final opened = await opener.open(
          UpstreamTarget(Uri(), const {}),
          0,
          7,
          cancel: CancelToken(),
          deadline: const Duration(seconds: 5),
        );
        final chunk =
            (opened as Ok<ChunkResult, RemoteFailure?>).value as ChunkOpen;
        expect(chunk.etag, expected);
        await chunk.handle.close();
      });
    }
  }

  test('a background opener asks below playback priority', () async {
    final asked = <SourcePriority>[];
    final opener = CloudUpstreamOpener(
      provider: _FakeProvider((_, _, _, priority, _) async {
        asked.add(priority);
        return const Err(SourceError(SourceErrorKind.unreachable));
      }),
      locator: 'a',
      origin: origin,
      sourceName: 'Home NAS',
      limits: limits,
      clock: const SystemOpenClock(),
      onAuthFailed: (_) {},
      priority: SourcePriority.scan,
    );
    await opener.open(
      UpstreamTarget(Uri(), const {}),
      0,
      7,
      cancel: CancelToken(),
      deadline: const Duration(seconds: 5),
    );
    expect(asked, [SourcePriority.scan]);
  });
}
