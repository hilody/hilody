import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_refusal.dart';
import 'package:kanaru/src/online/data/proxy/hls/fmp4_segment_check.dart';

import 'support/fmp4_builder.dart';

final invalid = throwsA(
  isA<FlatRefusal>().having((e) => e.kind, 'kind', FlatRefusalKind.invalid),
);

CheckedSegment check(Uint8List b, {int trackId = 1}) => checkSegment(
  b,
  maxBytes: 1 << 24,
  expectedTfdt: 0,
  timescale: 44100,
  extinfUs: 10000000,
  trackId: trackId,
);

void main() {
  test('a traf of another track refuses', () {
    expect(() => check(buildSegment(trackId: 2)), invalid);
    expect(() => check(buildSegment(trackId: 2), trackId: 1), invalid);
    check(buildSegment(trackId: 2), trackId: 2);
    expect(() => check(buildSegment(trafs: 2, trackId: 2)), invalid);
  });

  test('a tfdt of 2^63 or more (64-bit) refuses', () {
    expect(() => check(buildSegment(tfdtV1: true, tfdt: -1)), invalid);
    expect(() => check(buildSegment(tfdtV1: true, tfdt: 1 << 63)), invalid);
  });

  test('a box too short for its fields refuses, never reads a neighbour', () {
    final short = cat([
      box('moof', [
        ...fullBox('mfhd', 0, 0, u32(1)),
        ...box('traf', [
          ...fullBox('tfhd', 0, 0x020000, u32(1)),
          ...box('tfdt', [0, 0, 0, 0]), // 8-byte box: no decode time
          ...fullBox('trun', 0, 0x201, [...u32(0), ...u32(0)]),
        ]),
      ]),
      box('mdat'),
    ]);
    expect(() => check(short), invalid);
  });

  test('a run of tiny boxes is capped', () {
    final tiny = cat([for (var i = 0; i < 200; i++) box('prft')]);
    expect(() => check(cat([tiny, buildSegment()])), invalid);
  });
}
