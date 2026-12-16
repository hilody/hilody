import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_adopt.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_open.dart';
import 'package:hilody/src/playback/data/stream_proxy/network_wake.dart';
import 'package:hilody/src/online/data/proxy/plugin_playthrough.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/online/domain/contract/stream_answer.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';

import '../../../playback/support/manual_open_clock.dart';
import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import '../support/scripted_network_cost.dart';
import 'support/fmp4_builder.dart';
import 'support/hls_fixtures.dart';
import 'support/hls_upstream.dart';

typedef _Adopted = Result<void Function(), RemoteFailure?>;

/// The reload of a refreshed HLS answer waits like a body does, and a network
/// event ends that wait early too.
void main() {
  late HlsUpstream up;
  late ManualOpenClock clock;
  late ScriptedCost cost;
  late NetworkWake wake;
  late Playthrough p;
  late CancelToken cancel;
  final logs = RigLogs();

  void serve(String dir) {
    up.text('$dir/media.m3u8', mediaText(segments: 4));
    up.put('$dir/init.mp4', buildInit());
  }

  setUp(() async {
    up = await HlsUpstream.start();
    clock = ManualOpenClock();
    cost = ScriptedCost();
    wake = NetworkWake(cost);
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
    wake.close();
    await logs.stopAndCheckToken('no-token');
    await up.close();
  });

  Future<_Adopted> adopt({
    Duration within = const Duration(seconds: 40),
  }) async =>
      await adoptHls(
        p,
        client: up.client,
        limits: const ProxyLimits(),
        clock: clock,
        wake: wake,
      )(
        StreamAnswer(
          url: Uri.parse('https://stream.example.test/b/media.m3u8'),
          headers: const {'cookie': 'new'},
          mimeType: 'application/vnd.apple.mpegurl',
          container: StreamContainer.hls,
        ),
        view: testView,
        deadline: clock.now().add(within),
        cancel: cancel,
      );

  Future<void> hits(int n) => until(
    () => up.hits('/b/media.m3u8') == n && clock.pendingTimers == 1,
    timeout: const Duration(seconds: 5),
    interval: const Duration(milliseconds: 5),
    what: 'try $n to fail and the adopt to wait',
  );

  test('an up in a 2 s reload wait reloads now, the due time stays', () async {
    serve('/b');
    up.answer('/b/media.m3u8', 503);
    final result = adopt();
    await hits(1);
    clock.advance(const Duration(milliseconds: 500));
    await hits(2);
    clock.advance(const Duration(seconds: 1));
    await hits(3);
    // Now in the wait of 2 s: the event reloads at once.
    cost.emit(NetworkCostLevel.unmetered);
    await hits(4);
    expect(wake.listenerCount, 1, reason: 'the rest of the old wait listens');
    // The failed extra reload waits only the rest of the old 2 s.
    clock.advance(const Duration(seconds: 2));
    await hits(5);
    up.answer('/b/media.m3u8', 200);
    cancel.cancel();
    expect(await result, isA<Err<void Function(), RemoteFailure?>>());
  });

  test('no time left for another try: the real failure, not a wake', () async {
    serve('/b');
    up.answer('/b/media.m3u8', 503);
    final result = adopt(within: const Duration(seconds: 3));
    await hits(1);
    clock.advance(const Duration(milliseconds: 500));
    await hits(2);
    clock.advance(const Duration(seconds: 1));
    // The third try failed; 2 s of wait do not fit in the 1.5 s left.
    await until(() => up.hits('/b/media.m3u8') == 3, what: 'the third try');
    cost.emit(NetworkCostLevel.unmetered);
    final r = await result;
    expect((r as Err<void Function(), RemoteFailure?>).error?.code, 'http-503');
    expect(up.hits('/b/media.m3u8'), 3, reason: 'no extra reload');
  });

  test('cancel in a wait leaves no timer and no listener', () async {
    serve('/b');
    up.answer('/b/media.m3u8', 503);
    final result = adopt();
    await hits(1);
    clock.advance(const Duration(milliseconds: 500));
    await hits(2);
    clock.advance(const Duration(seconds: 1));
    await hits(3);
    expect(wake.listenerCount, 1);
    cancel.cancel();
    final r = await result;
    expect((r as Err<void Function(), RemoteFailure?>).error, isNull);
    expect(wake.listenerCount, 0);
    expect(clock.pendingTimers, 0);
    expect(up.hits('/b/media.m3u8'), 3);
  });

  test('the adopt ends in success after a woken reload', () async {
    serve('/b');
    up.failures['/b/media.m3u8'] = [503, 503, 503];
    final result = adopt();
    await hits(1);
    clock.advance(const Duration(milliseconds: 500));
    await hits(2);
    clock.advance(const Duration(seconds: 1));
    await hits(3);
    cost.emit(NetworkCostLevel.unmetered);
    expect(await result, isA<Ok<void Function(), RemoteFailure?>>());
    expect(clock.pendingTimers, 0);
    expect(wake.listenerCount, 0);
  });
}
