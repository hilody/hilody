import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'online_hls_fixture.dart';
import 'online_hls_harness.dart';
import 'online_hls_probe.dart';

/// One far seek on [locator] to [target] seconds, with the fetch assertion
/// of the phase: the first upstream segment fetched after the proxy GET at
/// slot k's start is k, and none below k - 1 follows.
Future<void> farSeek(
  HlsHarness h,
  PlayProbe probe,
  HlsOrigin origin,
  String locator,
  int target,
) async {
  final layout = h.layoutOf(locator)!;
  final k = hlsSlotOfSecond(target);
  final ranges = await h.seekableRanges();
  final cached =
      ranges != null && ranges.any((r) => target >= r.start && target <= r.end);
  final getsBefore = h.proxyGets.length;
  final timingsBefore = h.timings.length;
  final seek = await probe.seekSettled(Duration(seconds: target));
  await expectLanded(h, seek.timePos, target.toDouble(), late: 0.2);
  final latency = h.timings
      .skip(timingsBefore)
      .where((t) => t.contains('seek'));
  h.note(
    'step 3: seek to $target s (slot $k) -> time-pos ${seek.timePos} in '
    '${seek.ms} ms; ${latency.join(' | ')}',
  );
  if (ranges == null || cached) {
    h.note('target cached, fetch assertion skipped');
    return;
  }
  final get = h.proxyGets
      .skip(getsBefore)
      .where((g) => g.start == layout.slotStart(k))
      .firstOrNull;
  expect(get, isNotNull, reason: 'no proxy GET at slot $k start');
  // The proxy's own line: the body at slot k waited for a fetch of k (an
  // old body's read-ahead cannot write this line, and `(cached)` would mean
  // the segment was already there).
  final ready = h.timings
      .skip(timingsBefore)
      .where((t) => t.startsWith('hls timing seek slot $k ready'));
  expect(ready, isNotEmpty, reason: 'no "seek slot $k ready" line');
  expect(
    ready.any((t) => !t.contains('(cached)')),
    isTrue,
    reason: 'slot $k was served from memory after a far seek: $ready',
  );
  // The old body keeps reading ahead for a moment after the new GET: its
  // fetches continue from the frontier it had reached (a few slots on).
  // Anything below k - 1 that is not that continuation would be the new body
  // reading forward from the wrong place.
  final before = origin
      .segmentsAfter(locator, 0)
      .where((f) => f.atUs < get!.atUs)
      .map((f) => f.k);
  final frontier = before.isEmpty ? 0 : before.reduce(math.max);
  final stray = origin
      .segmentsAfter(locator, get!.atUs)
      .where((f) => f.k < k - 1 && (f.k < frontier - 1 || f.k > frontier + 5));
  expect(stray, isEmpty, reason: 'fetches not explained by the old body');
  h.note(
    'step 3: slot $k: old body frontier $frontier, '
    '${origin.segmentsAfter(locator, get.atUs).length} fetches after the GET',
  );
}
