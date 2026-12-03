import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_refusal.dart';
import 'package:kanaru/src/online/data/proxy/hls/fmp4_segment_check.dart';
import 'package:kanaru/src/online/data/proxy/hls/mp4_boxes.dart';

import 'support/fmp4_builder.dart';

const _ts = 44100;
const _tenUs = 10000000;

Matcher refusedWith(FlatRefusalKind kind) =>
    throwsA(isA<FlatRefusal>().having((e) => e.kind, 'kind', kind));

CheckedSegment check(
  Uint8List b, {
  int maxBytes = 1 << 24,
  int expected = 0,
  int extinfUs = _tenUs,
  int trackId = 1,
}) => checkSegment(
  b,
  maxBytes: maxBytes,
  expectedTfdt: expected,
  timescale: _ts,
  extinfUs: extinfUs,
  trackId: trackId,
);

List<String> typesOf(Uint8List b) =>
    readBoxes(b, 0, b.length).map((x) => x.type).toList();

void main() {
  final invalid = refusedWith(FlatRefusalKind.invalid);

  test('SoundCloud shape: styp and sidx are stripped', () {
    final seg = buildSegment(tfdt: 4410);
    final r = check(seg, expected: 4410);
    expect(r.bytes, buildSegment(tfdt: 4410, styp: false, sidx: false));
    expect(typesOf(r.bytes), ['moof', 'mdat']);
    expect(r.firstTfdt, 4410);
    expect(r.driftMs, 0);
  });

  test('Niconico shape: bare moof mdat with a 64-bit tfdt', () {
    final seg = buildSegment(
      styp: false,
      sidx: false,
      tfdtV1: true,
      tfdt: 1 << 33,
    );
    expect(check(seg, expected: 1 << 33).firstTfdt, 1 << 33);
  });

  test('several moof / mdat pairs and prft are kept', () {
    final seg = buildSegment(
      moofCount: 2,
      prft: true,
      frames: 2,
      frameBytes: 9,
    );
    expect(typesOf(check(seg).bytes), ['prft', 'moof', 'mdat', 'moof', 'mdat']);
  });

  test('more than 64 moofs refuse; 64 pass', () {
    expect(
      () => check(buildSegment(moofCount: 65, frames: 1, frameBytes: 9)),
      invalid,
    );
    check(buildSegment(moofCount: 64, frames: 1, frameBytes: 9));
  });

  test('tfhd base data offset refuses; default-base-is-moof passes', () {
    expect(() => check(buildSegment(tfhdFlags: 0x000001)), invalid);
    expect(() => check(buildSegment(tfhdFlags: 0x020001)), invalid);
    check(buildSegment(tfhdFlags: 0x020000));
    check(buildSegment(tfhdFlags: 0));
  });

  test('two trafs need a data offset in every trun', () {
    expect(() => check(buildSegment(trafs: 2, trunDataOffset: false)), invalid);
    check(buildSegment(trafs: 2));
    check(buildSegment(trunDataOffset: false)); // one traf: offset optional
  });

  test('moof without traf or tfdt, mdat first, mdat missing refuse', () {
    expect(() => check(buildSegment(withTfdt: false)), invalid);
    expect(() => check(buildSegment(mdatFirst: true)), invalid);
    expect(() => check(box('moof', fullBox('mfhd', 0, 0, u32(1)))), invalid);
    final seg = buildSegment(styp: false, sidx: false);
    expect(
      () => check(
        seg.sublist(0, seg.length - readBoxes(seg, 0, seg.length).last.size),
      ),
      invalid,
    );
    expect(() => check(box('styp')), invalid);
  });

  test('timeline: 0.5 s off is fine, a whole segment off is refused', () {
    final seg = buildSegment(tfdt: 441000 + 22050);
    expect(check(seg, expected: 441000).driftMs, 500);
    final wrong = buildSegment(tfdt: 441000);
    expect(
      () => check(wrong, expected: 882000),
      refusedWith(FlatRefusalKind.timeline),
    );
  });

  test('integer EXTINF 10 over 371 segments of 10.0078 s never refuses', () {
    const real = 431 * 1024; // 441 344 ticks per segment
    var worst = 0;
    for (var k = 0; k < 371; k++) {
      final r = check(
        buildSegment(tfdt: k * real, frames: 1, frameBytes: 9),
        expected: k * 441000,
      );
      worst = r.driftMs > worst ? r.driftMs : worst;
    }
    expect(worst, 370 * 344 * 1000 ~/ _ts); // reported for the caller to log
  });

  test('segment 300 carrying the tfdt of segment 0 is refused', () {
    expect(
      () => check(buildSegment(tfdt: 0), expected: 300 * 441000),
      refusedWith(FlatRefusalKind.timeline),
    );
  });

  test('playlists, polyglots and foreign containers refuse', () {
    final seg = buildSegment();
    final evil =
        '#EXTM3U\n#EXT-X-TARGETDURATION:10\n#EXT-X-ENDLIST\n'.codeUnits;
    expect(
      () => check(Uint8List.fromList(evil)),
      refusedWith(FlatRefusalKind.playlistMarker),
    );
    expect(() => check(cat([seg, box('free', evil)])), invalid);
    expect(
      () => check(cat([seg, box('prft', evil)])),
      refusedWith(FlatRefusalKind.playlistMarker),
    );
    expect(
      () => check(
        cat([
          seg,
          [1, 2, 3],
        ]),
      ),
      invalid,
    );
    expect(
      () => check(
        Uint8List.fromList([0x47, 0x40, 0, 0x10, ...List.filled(184, 0xFF)]),
      ),
      invalid,
    );
    expect(
      () => check(Uint8List.fromList([0xFF, 0xF1, 0x50, 0x80, 0, 0x1F, 0xFC])),
      invalid,
    );
    expect(
      () => check(
        Uint8List.fromList('ID3\x04\x00\x00\x00\x00\x00\x00abcdef'.codeUnits),
      ),
      invalid,
    );
    expect(() => check(Uint8List(0)), invalid);
  });

  test('a playlist marker inside the mdat payload is accepted', () {
    final seg = buildSegment(styp: false, sidx: false);
    seg.setAll(seg.length - 100, '#EXT-X-'.codeUnits);
    check(seg);
  });

  test('stripped length: fits at maxBytes, too large one byte below', () {
    final seg = buildSegment();
    final len = check(seg).bytes.length;
    check(seg, maxBytes: len);
    expect(
      () => check(seg, maxBytes: len - 1),
      refusedWith(FlatRefusalKind.tooLarge),
    );
  });
}
