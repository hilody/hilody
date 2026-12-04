import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_layout.dart';
import 'package:kanaru/src/online/data/proxy/proxy_paths.dart';

import 'online_hls_harness.dart';

export 'online_hls_seed.dart';

/// What the harness reads from the engine and the proxy.
extension HlsReads on HlsHarness {
  /// The flat layout of the playthrough that served the latest open of
  /// [locator], or null (not HLS, or already ended).
  FlatLayout? layoutOf(String locator) {
    final uri = spy.of(locator).lastOrNull?.uri;
    final key = uri == null ? null : canonicalProxyUrl('$uri');
    return key == null ? null : spy.impl.playthroughs.lookup(key)?.hls?.layout;
  }

  /// An mpv number property, or null when it is not set yet.
  Future<double?> number(String name) async {
    try {
      return double.tryParse(await native!.getProperty(name));
    } on Object {
      return null;
    }
  }

  Future<String> text(String name) async {
    try {
      return await native!.getProperty(name);
    } on Object catch (e) {
      return '<${e.runtimeType}>';
    }
  }

  /// `seekable-ranges` of `demuxer-cache-state` in seconds, or null when mpv
  /// does not give them in a form this can read.
  Future<List<({double start, double end})>?> seekableRanges() async {
    try {
      final state = jsonDecode(
        await native!.getProperty('demuxer-cache-state'),
      );
      final ranges = (state as Map)['seekable-ranges'] as List;
      return [
        for (final r in ranges)
          (
            start: ((r as Map)['start'] as num).toDouble(),
            end: (r['end'] as num).toDouble(),
          ),
      ];
    } on Object {
      return null;
    }
  }

  /// The `hls timing` numbers for report tables: `step -> ms`, latest each.
  Map<String, int> timingTable() {
    final out = <String, int>{};
    for (final line in timings) {
      final m = RegExp(r'^hls timing (.*?) (\d+) ms').firstMatch(line);
      if (m != null) out[m.group(1)!] = int.parse(m.group(2)!);
    }
    return out;
  }
}

/// Checks where a seek landed: no more than 0.1 s early, and no later than
/// [late] (phase 5: within 0.1 s; far seeks on a long mix allow more).
Future<void> expectLanded(
  HlsHarness h,
  double timePos,
  double want, {
  double late = 0.1,
}) async {
  final error = timePos - want;
  expect(
    error,
    inInclusiveRange(-0.1, late),
    reason:
        'landed $timePos for $want (error $error, '
        'current-ao=${await h.text('current-ao')})',
  );
}

/// What [PlayProbe.measureHandOver] saw. The wall time from A's last
/// sampled position to B's first position past 0.05 s holds three things: the
/// [tail] of A that mpv still had buffered and played out after the entry
/// switched (A's decoder reaches its end well before A's audio ends), the
/// [bFirst] seconds of B already played when the poll saw it, and the real
/// gap. The real gap is what is left: [residualMs], which gapless playback
/// keeps near 0 (phase 5: 50 ms at most on Linux).
class HandOver {
  const HandOver({
    required this.aLast,
    required this.aDuration,
    required this.gapMs,
    required this.bFirst,
  });

  /// B's first observed `time-pos` in seconds: B had already played this much
  /// when the poll saw it, so that much of the wall gap is B, not silence.
  final double bFirst;

  final double aLast;
  final double aDuration;

  /// From A's last observed position to B's first moving position.
  final int gapMs;

  /// A's duration not yet played at the last sample (buffered, played out).
  double get tail => aDuration - aLast;

  /// The silence between A's last sound and B's first, in ms.
  double get residualMs => gapMs - tail * 1000 - bFirst * 1000;

  @override
  String toString() =>
      'A last time-pos $aLast of duration $aDuration '
      '(tail ${tail.toStringAsFixed(3)} s); wall gap $gapMs ms; '
      'real gap (gap - tail - B first time-pos) '
      '${residualMs.toStringAsFixed(0)} ms; '
      'B first time-pos ${bFirst.toStringAsFixed(3)} s';
}

/// Gapless: the real gap between two entries is at most 50 ms (phase 5).
///
/// The tail is bounded too: it is what the buffers hold (0.416-0.419 s
/// observed: `audio-buffer` 0.2 + `ao-null-buffer` 0.2 + a frame), and a
/// longer one would mean A's duration overstates its audio and the
/// subtraction hides a real gap.
void expectGapless(HandOver handOver) {
  expect(handOver.tail, lessThan(0.6), reason: 'hand-over: $handOver');
  // A larger first position means the poll saw B late: the correction is no
  // longer trustworthy, so fail instead of subtracting it.
  expect(
    handOver.bFirst,
    lessThan(0.3),
    reason: 'hand-over: B was first seen too late to measure: $handOver',
  );
  expect(
    handOver.residualMs,
    lessThanOrEqualTo(50),
    reason: 'hand-over: $handOver',
  );
  // A negative residual beyond the sampling jitter means B did not start at
  // its beginning, or A was read late, which would hide a gap.
  expect(
    handOver.residualMs,
    greaterThan(-100),
    reason:
        'hand-over: B did not start at its beginning, or A was read late: '
        '$handOver',
  );
}

/// Skipped steps are never silent.
extension HlsSkips on HlsHarness {
  void skip(String step, String reason) {
    skipped.add('$step ($reason)');
    note('SKIPPED $step: $reason');
  }
}
