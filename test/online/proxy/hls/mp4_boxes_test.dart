import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_refusal.dart';
import 'package:kanaru/src/online/data/proxy/hls/mp4_boxes.dart';

import 'support/mp4_bytes.dart';

final throwsInvalid = throwsA(
  isA<FlatRefusal>().having((e) => e.kind, 'kind', FlatRefusalKind.invalid),
);

List<Mp4Box> walk(Uint8List b) => readBoxes(b, 0, b.length);

void main() {
  test('walks siblings and nested boxes', () {
    final b = cat([
      box('aaaa', box('bbbb', [1, 2, 3])),
      box('cccc'),
    ]);
    final top = walk(b);
    expect(top.map((x) => x.type), ['aaaa', 'cccc']);
    expect(top[1].start, top[0].size);
    final kids = childrenOf(b, top[0]);
    expect(kids.single.type, 'bbbb');
    expect(kids.single.size, 11);
  });

  test('a 64-bit size is read', () {
    final b = cat([
      u32(1),
      'big '.codeUnits,
      u64(18),
      [7, 7],
    ]);
    final box0 = walk(b).single;
    expect((box0.headerSize, box0.size), (16, 18));
  });

  test('a 64-bit size under 16 or past the end is refused', () {
    for (final size in [0x8000000000000000, 0xFFFFFFFFFFFFFFFF, 15, 0, 17]) {
      final b = cat([
        u32(1),
        'big '.codeUnits,
        u64(size),
        [0, 0],
      ]);
      expect(() => walk(b), throwsInvalid, reason: '$size');
    }
  });

  test('truncated header, size 7, size 0 and a box past the end', () {
    expect(() => walk(Uint8List.fromList([0, 0, 0])), throwsInvalid);
    expect(() => walk(cat([u32(1), 'big '.codeUnits])), throwsInvalid);
    expect(() => walk(rawBox(7, 'aaaa')), throwsInvalid);
    expect(() => walk(rawBox(0, 'aaaa', [1, 2, 3])), throwsInvalid);
    expect(() => walk(rawBox(9, 'aaaa')), throwsInvalid);
    expect(
      () => walk(
        cat([
          box('aaaa'),
          [0, 0, 0, 8],
        ]),
      ),
      throwsInvalid,
    );
  });

  test('bad ranges and short reads refuse', () {
    final b = box('aaaa');
    expect(() => readBoxes(b, 0, b.length + 1), throwsInvalid);
    expect(() => readBoxes(b, 4, 2), throwsInvalid);
    expect(() => b.u32(6), throwsInvalid);
    expect(() => b.u64(-1), throwsInvalid);
  });

  test('only / need refuse a duplicate and a missing box', () {
    final two = walk(cat([box('aaaa'), box('aaaa'), box('bbbb')]));
    expect(() => only(two, 'aaaa'), throwsInvalid);
    expect(only(two, 'bbbb')!.type, 'bbbb');
    expect(only(two, 'cccc'), isNull);
    expect(() => need(two, 'cccc'), throwsInvalid);
  });

  test('refusal text carries no bytes', () {
    expect(
      const FlatRefusal(FlatRefusalKind.invalid).toString(),
      contains('invalid'),
    );
  });
}
