import 'package:flutter_test/flutter_test.dart';

import 'online_hls_fixture.dart';
import 'online_hls_harness.dart';
import 'online_hls_probe.dart';
import 'online_hls_strays.dart';

/// One far seek on [locator] to [target] seconds. The proof is the proxy's
/// own line `hls timing seek slot k ready` (not `(cached)`: a body that
/// started at slot k and waited for a fetch of k), the proxy GET at slot k's
/// start, where playback landed, and the old body's strays (`strayFetches`).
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
  // The old body keeps fetching around its own frontier until its socket
  // closes; the new body's fetches are the run from slot k. Anything else is
  // a stray, and there may be only a few (`maxStrayFetches`).
  await Future<void>.delayed(strayFetchSettle);
  final fetched = [
    for (final f in origin.segmentsAfter(locator, get!.atUs)) f.k,
  ];
  final strays = strayFetches(fetched, k);
  h.note(
    'step 3: slot $k: ${fetched.length} upstream fetches after the GET, '
    '${strays.length} stray (old body): $strays',
  );
  expect(
    strays.length,
    lessThanOrEqualTo(maxStrayFetches),
    reason: 'old body fetched $strays after the GET at slot $k',
  );
}
