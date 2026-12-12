import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'support/pump_harness.dart';

/// A cut record is cleared only by a body that started after the cut: the
/// old connection mpv falls back to may still hold bytes past the cut, and
/// sending them proves nothing about the place that was cut.
void main() {
  final pr = PumpHarness();

  setUp(() => pr.start(limits: stallLimits));
  tearDown(pr.close);

  test('an older body that still sends does not clear the cut', () async {
    final u = await pr.opened();
    // The older body, from the start, is read one piece and then held: mpv's
    // old connection, paused with its first chunk already fetched.
    var older = 0;
    final olderDone = Completer<void>();
    final gotFirst = Completer<void>();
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
          onError: (Object _) => olderDone.complete(),
          onDone: olderDone.complete,
        );
    await gotFirst.future;
    final heldAt = older;
    // A newer body from further on is cut after 200 bytes.
    pr.w.fixture.stallAfter = 200;
    final newer = await pr.drain(pr.pumpOf(u, from: 2000));
    expect(newer.cut, isTrue);
    expect(pr.w.failureOf(u), isNotNull);
    pr.w.fixture.stallAfter = null;
    // The older body goes on past the cut point: the record stays.
    sub.resume();
    await olderDone.future;
    expect(older, greaterThan(2200), reason: 'held at $heldAt');
    expect(pr.w.failureOf(u), isNotNull);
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
