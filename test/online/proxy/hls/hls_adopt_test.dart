import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_adopt.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_open.dart';
import 'package:hilody/src/online/data/proxy/plugin_playthrough.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/online/domain/contract/stream_answer.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';

import '../../../playback/support/manual_open_clock.dart';
import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import 'support/fmp4_builder.dart';
import 'support/hls_fixtures.dart';
import 'support/hls_upstream.dart';

typedef _Adopted = Result<void Function(), RemoteFailure?>;

void main() {
  late HlsUpstream up;
  late ManualOpenClock clock;
  late Playthrough p;
  late CancelToken cancel;
  final logs = RigLogs();

  void serve(String dir, {int segments = 4}) {
    up.text('$dir/media.m3u8', mediaText(segments: segments));
    up.put('$dir/init.mp4', buildInit());
  }

  setUp(() async {
    up = await HlsUpstream.start();
    clock = ManualOpenClock();
    cancel = CancelToken();
    logs.start();
    serve('/a');
    p = Playthrough(
      url: 'u',
      installId: testView.installId,
      gen: 1,
      itemId: 'item',
      limits: const ProxyLimits(),
      clock: clock,
      onCut: (_, _, _) {},
      onEnded: (_) {},
    )..answerGen = 1;
    final first = await openHls(
      hlsAnswer('/a/media.m3u8', {'cookie': 'old'}),
      testView,
      client: up.client,
      limits: const ProxyLimits(),
      clock: clock.now,
      cancel: CancelToken(),
      left: () => const Duration(seconds: 5),
    );
    p.hls = okValue(first);
    p.answer = hlsAnswer('/a/media.m3u8', {'cookie': 'old'});
  });
  tearDown(() async {
    await logs.stopAndCheckToken('no-token');
    await up.close();
  });

  Future<_Adopted> adopt(
    StreamAnswer answer, {
    Duration within = const Duration(seconds: 40),
  }) async {
    final run = adoptHls(
      p,
      client: up.client,
      limits: const ProxyLimits(),
      clock: clock,
    );
    return await run(
      answer,
      view: testView,
      deadline: clock.now().add(within),
      cancel: cancel,
    );
  }

  StreamAnswer fresh([String dir = '/b']) => StreamAnswer(
    url: Uri.parse('https://stream.example.test$dir/media.m3u8'),
    headers: const {'cookie': 'new'},
    mimeType: 'application/vnd.apple.mpegurl',
    container: StreamContainer.hls,
  );

  String? codeOf(_Adopted r) =>
      (r as Err<void Function(), RemoteFailure?>).error?.code;

  /// Waits for the adopt to arm its backoff timer, then moves the clock by
  /// [wait]: the timer is armed before anything else can overtake it.
  Future<void> step(Duration wait) async {
    await until(
      () => clock.pendingTimers == 1,
      timeout: const Duration(seconds: 5),
      interval: const Duration(milliseconds: 5),
      what: 'the adopt to wait',
    );
    clock.advance(wait);
  }

  test('nothing changes until the swap runs', () async {
    serve('/b');
    final before = p.hls;
    final swap =
        (await adopt(fresh()) as Ok<void Function(), RemoteFailure?>).value;
    expect(p.hls, same(before));
    expect(p.answer!.url.path, '/a/media.m3u8');
    swap();
    final flat = p.hls!;
    expect(flat, isNot(same(before)));
    expect(flat.segmentUris[1].path, '/b/seg/1.m4s');
    expect(flat.origin.headers['cookie'], 'new');
    expect(flat.headerOrigin, 'https://stream.example.test');
    expect(p.answer!.url.path, '/b/media.m3u8');
  });

  test(
    'an answer that is not HLS is size-changed, nothing requested',
    () async {
      final mp3 = StreamAnswer(
        url: Uri.parse('https://stream.example.test/a.mp3'),
        mimeType: 'audio/mpeg',
        container: StreamContainer.mp3,
      );
      final requests = up.requests.length;
      expect(codeOf(await adopt(mp3)), 'size-changed');
      expect(up.requests.length, requests);
    },
  );

  test('another layout is size-changed, p.hls stays, no URL logged', () async {
    serve('/b', segments: 3);
    final before = p.hls;
    expect(codeOf(await adopt(fresh())), 'size-changed');
    expect(p.hls, same(before));
    final line = logs.messages.singleWhere(
      (m) => m.startsWith('hls refresh layout changed'),
    );
    expect(line, contains(testView.installId));
    expect(line, isNot(contains('example')));
  });

  test('a playlist 403 is http-403 after one request', () async {
    up.answer('/b/media.m3u8', 403);
    expect(codeOf(await adopt(fresh())), 'http-403');
    expect(up.hits('/b/media.m3u8'), 1);
    expect(clock.pendingTimers, 0);
  });

  test('a playlist 503 and then an init 503 are ridden out', () async {
    serve('/b');
    up.failures['/b/media.m3u8'] = [503];
    up.failures['/b/init.mp4'] = [503];
    final result = adopt(fresh());
    await step(const Duration(milliseconds: 500));
    await until(
      () => up.hits('/b/init.mp4') == 1 && clock.pendingTimers == 1,
      timeout: const Duration(seconds: 5),
      interval: const Duration(milliseconds: 5),
      what: 'the init to fail once',
    );
    clock.advance(const Duration(seconds: 1));
    expect(await result, isA<Ok<void Function(), RemoteFailure?>>());
    // A failed init reloads the whole chain again.
    expect(up.hits('/b/media.m3u8'), 3);
    expect(up.hits('/b/init.mp4'), 2);
    expect(clock.pendingTimers, 0);
  });

  test(
    'a playlist 503 for ever returns http-503 before the deadline',
    () async {
      serve('/b');
      up.answer('/b/media.m3u8', 503);
      final result = adopt(fresh(), within: const Duration(seconds: 3));
      await step(const Duration(milliseconds: 500));
      await until(
        () => up.hits('/b/media.m3u8') == 2 && clock.pendingTimers == 1,
        timeout: const Duration(seconds: 5),
        interval: const Duration(milliseconds: 5),
        what: 'the second try to fail',
      );
      clock.advance(const Duration(seconds: 1));
      // The next wait (2 s) no longer fits in the 1.5 s left.
      expect(codeOf(await result), 'http-503');
      expect(up.hits('/b/media.m3u8'), 3);
      expect(clock.pendingTimers, 0);
    },
  );

  test('cancel while the playlist is held ends it quietly', () async {
    serve('/b');
    up.holds['/b/media.m3u8'] = Completer<void>();
    final result = adopt(fresh());
    await until(
      () => up.hits('/b/media.m3u8') == 1,
      timeout: const Duration(seconds: 5),
      interval: const Duration(milliseconds: 5),
      what: 'the playlist request',
    );
    cancel.cancel();
    expect(await result, isA<Err<void Function(), RemoteFailure?>>());
    expect(codeOf(await result), isNull);
    up.holds['/b/media.m3u8']!.complete();
    expect(up.hits('/b/media.m3u8'), 1);
    expect(await up.settledSockets(), 0);
    expect(clock.pendingTimers, 0);
  });

  test('cancel during a wait ends it, no further request', () async {
    serve('/b');
    up.answer('/b/media.m3u8', 503);
    final result = adopt(fresh());
    await until(
      () => clock.pendingTimers == 1,
      timeout: const Duration(seconds: 5),
      interval: const Duration(milliseconds: 5),
      what: 'the adopt to wait',
    );
    cancel.cancel();
    expect(codeOf(await result), isNull);
    expect(up.hits('/b/media.m3u8'), 1);
    expect(await up.settledSockets(), 0);
    expect(clock.pendingTimers, 0);
  });
}
