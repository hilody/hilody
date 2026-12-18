import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/body_pump.dart'
    show BodyCut;

import '../../support/async_settle.dart';
import '../../online/proxy/support/pump_harness.dart';

/// A cut record is cleared only by a body that started after the cut: the
/// old connection mpv falls back to may still hold bytes past the cut, and
/// sending them proves nothing about the place that was cut.
void main() {
  final pr = PumpHarness();

  setUp(() => pr.start(limits: stallLimits));
  tearDown(pr.close);

  /// An older body held after its first piece (its first chunk is fetched),
  /// then a newer body from further on cut by the fixture; [recovered] says
  /// whether the upstream works again when the older body goes on.
  Future<
    ({
      Uri u,
      int Function() got,
      bool Function() cut,
      Future<void> ended,
      StreamSubscription<List<int>> sub,
    })
  >
  olderAfterCut({required bool recovered}) async {
    final u = await pr.opened();
    var older = 0;
    var cut = false;
    final ended = Completer<void>();
    final gotFirst = Completer<void>();
    void completeEnded() {
      if (!ended.isCompleted) ended.complete();
    }

    late final StreamSubscription<List<int>> sub;
    sub = pr
        .pumpOf(u)
        .stream
        .listen(
          (c) {
            older += c.length;
            if (!gotFirst.isCompleted) {
              sub.pause();
              gotFirst.complete();
            }
          },
          onError: (Object e) {
            if (e is BodyCut) cut = true;
            completeEnded();
          },
          onDone: completeEnded,
        );
    await gotFirst.future;
    expect(older, lessThan(3000), reason: 'held before the cut point');
    // A newer body from further on is cut after 200 bytes.
    pr.w.fixture.stallAfter = 200;
    final newer = await pr.drain(pr.pumpOf(u, from: 3000));
    expect(newer.cut, isTrue);
    expect(pr.w.failureOf(u), isNotNull);
    if (recovered) pr.w.fixture.stallAfter = null;
    sub.resume();
    return (
      u: u,
      got: () => older,
      cut: () => cut,
      ended: ended.future,
      sub: sub,
    );
  }

  test('offline: an older body that cannot fetch does not clear it', () async {
    final r = await olderAfterCut(recovered: false);
    // Its next request is stalled too: BodyPump cuts it once demandBudget runs
    // out, completing ended without clearing the recorded cut.
    await r.ended.timeout(
      stallLimits.demandBudget + const Duration(seconds: 3),
    );
    expect(r.cut(), isTrue);
    await r.sub.cancel();
    expect(pr.w.failureOf(r.u), isNotNull);
  });

  test('recovered: an older body that fetches again clears the cut', () async {
    final r = await olderAfterCut(recovered: true);
    // Into the second chunk, a request begun after the cut.
    await until(() => r.got() > 5300, what: 'the older body fetching again');
    await r.sub.cancel();
    expect(pr.w.failureOf(r.u), isNull);
  });

  test('a newer body that goes past the cut clears it', () async {
    final u = await pr.opened();
    pr.w.fixture.stallAfter = 100;
    final cutBody = await pr.drain(pr.pumpOf(u));
    expect(cutBody.cut, isTrue);
    expect(pr.w.failureOf(u), isNotNull);
    pr.w.fixture.stallAfter = null;
    final got = await pr.drain(pr.pumpOf(u, end: 2999));
    expect(got.cut, isFalse);
    expect(pr.w.failureOf(u), isNull);
  });
}
