import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_layout.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_refusal.dart';
import 'package:kanaru/src/online/data/proxy/hls/fmp4_init_check.dart';

InitFacts facts({int sr = 44100, int ch = 2, int ts = 44100, int id = 1}) =>
    InitFacts(
      trackId: id,
      timescale: ts,
      sampleRate: sr,
      channels: ch,
      header: Uint8List.fromList([1, 2, 3, 4]),
    );

Matcher refusedWith(FlatRefusalKind kind) =>
    throwsA(isA<FlatRefusal>().having((e) => e.kind, 'kind', kind));

void main() {
  test('slot formula: 10.0078 s stereo 44.1 kHz = 676 112 (spike)', () {
    expect(FlatLayout.slotSize(10007800, 44100, 2), 676112);
  });

  test('slot formula: mono, 48 kHz, 6 s', () {
    // ceil(6 x 48000 / 1024) = 282; (282 + 2) x 784 + 4096
    expect(FlatLayout.slotSize(6000000, 48000, 1), 226752);
  });

  test('sidx bytes for 3 segments match a hand-computed string', () {
    // 8 kHz mono: 1.024 s = 8 frames, 2.048 s = 16, 0.512 s = 4.
    final l = FlatLayout.build(facts(sr: 8000, ch: 1, ts: 8000), [
      1024000,
      2048000,
      512000,
    ]);
    const sidx = [
      0, 0, 0, 0x44, 0x73, 0x69, 0x64, 0x78, // size 68, 'sidx'
      0, 0, 0, 0, // version 0, flags 0
      0, 0, 0, 1, // reference_ID
      0, 0, 0x1F, 0x40, // timescale 8000
      0, 0, 0, 0, // earliest_presentation_time
      0, 0, 0, 0, // first_offset
      0, 0, 0, 3, // reserved, reference_count
      0, 0, 0x2E, 0xA0, 0, 0, 0x20, 0, 0x90, 0, 0, 0,
      0, 0, 0x47, 0x20, 0, 0, 0x40, 0, 0x90, 0, 0, 0,
      0, 0, 0x22, 0x60, 0, 0, 0x10, 0, 0x90, 0, 0, 0,
    ];
    expect(l.header, [1, 2, 3, 4, ...sidx]);
    expect(l.initLength, 72);
    expect([for (var i = 0; i < 3; i++) l.slotSizeOf(i)], [11936, 18208, 8800]);
    expect(l.total, 72 + 11936 + 18208 + 8800);
    expect(l.segmentCount, 3);
  });

  test('slotAt maps offsets and refuses the header and the end', () {
    final l = FlatLayout.build(facts(), [10007800, 10007800, 10007800]);
    final h = l.initLength;
    final s = l.slotSizeOf(0);
    expect(l.slotAt(0), isNull);
    expect(l.slotAt(h - 1), isNull);
    expect(l.slotAt(h), 0);
    expect(l.slotAt(h + s ~/ 2), 0);
    expect(l.slotAt(h + s - 1), 0);
    expect(l.slotAt(h + s), 1);
    expect(l.slotAt(l.slotStart(2)), 2);
    expect(l.slotAt(l.total - 1), 2);
    expect(l.slotAt(l.total), isNull);
    expect(l.slotAt(-1), isNull);
  });

  test('20 000 segments: Int64 sums, sidx holds, lookups agree', () {
    final l = FlatLayout.build(facts(), List.filled(20000, 10007800));
    expect(l.segmentCount, 20000);
    expect(l.total, l.initLength + 20000 * 676112);
    expect(l.total, greaterThan(1 << 33));
    expect(l.slotAt(l.slotStart(19999)), 19999);
    expect(l.slotAt(l.slotStart(12345) - 1), 12344);
    expect(l.initLength, 4 + 32 + 12 * 20000);
  });

  test('more segments than a sidx can reference refuse', () {
    expect(
      () => FlatLayout.build(facts(), List.filled(65536, 1000000)),
      refusedWith(FlatRefusalKind.tooLarge),
    );
    FlatLayout.build(facts(), List.filled(65535, 1000000));
    expect(
      () => FlatLayout.build(facts(), const []),
      refusedWith(FlatRefusalKind.tooLarge),
    );
    expect(
      () => FlatLayout.build(facts(), const [0]),
      refusedWith(FlatRefusalKind.invalid),
    );
  });

  test('a slot over 31 bits refuses', () {
    expect(
      () => FlatLayout.build(facts(), const [100000000000]),
      refusedWith(FlatRefusalKind.tooLarge),
    );
    // A duration that would overflow the slot multiplication.
    expect(
      () => FlatLayout.build(facts(), [1 << 50]),
      refusedWith(FlatRefusalKind.tooLarge),
    );
    expect(
      () => FlatLayout.build(facts(), [maxSegmentUs + 1]),
      refusedWith(FlatRefusalKind.tooLarge),
    );
  });

  test('free header pads to the slot; slot - 8 fits, slot - 7 does not', () {
    final l = FlatLayout.build(facts(), [10007800]);
    final slot = l.slotSizeOf(0);
    final h = l.freeHeader(0, 1000);
    expect(ByteData.sublistView(h).getUint32(0), slot - 1000);
    expect(String.fromCharCodes(h, 4), 'free');
    expect(ByteData.sublistView(l.freeHeader(0, slot - 8)).getUint32(0), 8);
    expect(
      () => l.freeHeader(0, slot - 7),
      refusedWith(FlatRefusalKind.tooLarge),
    );
  });

  test('expectedTfdt is the EXTINF sum in timescale units', () {
    final l = FlatLayout.build(facts(), [10000000, 5500000, 1000000]);
    expect(l.expectedTfdt(0), 0);
    expect(l.expectedTfdt(1), 441000);
    expect(l.expectedTfdt(2), 15500000 * 44100 ~/ 1000000);
    expect(l.durationUs(1), 5500000);
  });
}
