import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/cloud/range_tags/range_planner.dart';
import 'package:kanaru/src/library/domain/cloud/range_tags/tag_budget.dart';

List<int> number(int n, {bool sync = false, int bytes = 4}) => [
  for (var i = bytes - 1; i >= 0; i--)
    (n >> (i * (sync ? 7 : 8))) & (sync ? 127 : 255),
];

List<RangeChunk> plan(String name, Uint8List original, {TagRange? picture}) {
  final chunks = <RangeChunk>[];
  const planner = RangePlanner();
  while (true) {
    final step = planner.plan(name, original.length, chunks);
    final next = step.next;
    if (next == null) {
      expect(step.picture, picture);
      break;
    }
    expect(chunks.length, lessThan(3));
    chunks.add((
      start: next.start,
      bytes: original.sublist(next.start, next.start + next.length),
    ));
  }
  expect(chunks.first.bytes.length, 32768);
  expect(
    chunks.fold<int>(0, (n, c) => n + c.bytes.length),
    lessThanOrEqualTo(262144),
  );
  return chunks;
}

void main() {
  for (final version in [3, 4]) {
    test('ID3v2.$version skips APIC and preserves text and first frame', () {
      final bytes = Uint8List(500000);
      final text = [
        ...'TIT2'.codeUnits,
        0,
        0,
        0,
        5,
        0,
        0,
        0,
        ...'Song'.codeUnits,
      ];
      bytes.setAll(0, [
        ...'ID3'.codeUnits,
        version,
        0,
        0,
        ...number(300010 + text.length, sync: true),
        ...'APIC'.codeUnits,
        ...number(300000, sync: version == 4),
        0,
        0,
      ]);
      bytes.setAll(300020, [...text, ...'Xing'.codeUnits]);
      final chunks = plan('a.mp3', bytes, picture: (start: 20, length: 300000));
      expect(chunks.last.start, 300020);
      expect(chunks.last.bytes.take(text.length + 4), [
        ...text,
        ...'Xing'.codeUnits,
      ]);
    });
  }
  test('without ID3v2 reads the ID3v1 footer', () {
    final bytes = Uint8List(300000)..setAll(299872, 'TAG'.codeUnits);
    expect(plan('a.mp3', bytes).last.bytes.take(3), 'TAG'.codeUnits);
  });
  test('FLAC skips picture to the Vorbis comment', () {
    final data = Uint8List(500000)
      ..setAll(0, [
        ...'fLaC'.codeUnits,
        0,
        0,
        0,
        34,
        ...List.filled(34, 0),
        6,
        ...number(300000, bytes: 3),
      ])
      ..setAll(300046, [132, 0, 0, 10, ...'TITLE=Song'.codeUnits]);
    final chunks = plan('a.flac', data, picture: (start: 46, length: 300000));
    expect(chunks.last.start, 300046);
    expect(chunks.last.bytes.skip(4).take(10), 'TITLE=Song'.codeUnits);
  });
  for (final wide in [true, false]) {
    test(
      'MP4 skips mdat using ${wide ? 64 : 32} bit length and refuses oversized moov',
      () {
        final data = Uint8List(5000000)
          ..setAll(0, [
            ...number(wide ? 1 : 300000),
            ...'mdat'.codeUnits,
            if (wide) ...number(300000, bytes: 8),
          ])
          ..setAll(300000, [...number(50000), ...'moov'.codeUnits])
          ..setAll(349996, 'Song'.codeUnits);
        final chunks = plan('a.m4a', data);
        expect(chunks[1].start, 300000);
        expect(
          chunks.last.bytes.sublist(chunks.last.bytes.length - 4),
          'Song'.codeUnits,
        );
        data.setAll(300000, number(4194305));
        expect(() => plan('a.m4a', data), throwsA(isA<TagBudgetExceeded>()));
      },
    );
  }
  for (final ext in ['ogg', 'opus']) {
    test('$ext follows comment lacing and reads final granule', () {
      List<int> page(List<int> segments) => [
        ...'OggS'.codeUnits,
        ...List.filled(22, 0),
        segments.length,
        ...segments,
      ];
      final data = Uint8List(400000)
        ..setAll(0, [
          ...page([8]),
          ...(ext == 'opus' ? 'OpusHead' : '\u0001vorbis!').codeUnits,
          ...page([...List.filled(160, 255), 4]),
        ])
        ..setAll(41024, 'Song'.codeUnits)
        ..setAll(399996, 'last'.codeUnits);
      final chunks = plan('a.$ext', data);
      expect(chunks.length, 3);
      expect(
        chunks[1].bytes.skip(41024 - chunks[1].start).take(4),
        'Song'.codeUnits,
      );
      expect(chunks.last.bytes.skip(65532), 'last'.codeUnits);
    });
  }
  for (final ext in ['wav', 'aiff', 'ape', 'wv', 'dsf']) {
    test('$ext uses common suffix', () {
      final bytes = Uint8List(500000)..setAll(499990, 'LIST title'.codeUnits);
      final chunks = plan('a.$ext', bytes);
      expect(chunks.length, 2);
      expect(chunks.last.start, 434464);
      expect(chunks.last.bytes.skip(65526), 'LIST title'.codeUnits);
    });
  }
  test('fourth required range is refused', () {
    final data = Uint8List(400000)..setAll(0, 'fLaC'.codeUnits);
    for (final i in [4, 100004, 200004]) {
      data.setAll(i, [1, ...number(99996, bytes: 3)]);
    }
    data.setAll(300004, [132, 0, 0, 1, 0]);
    expect(() => plan('a.flac', data), throwsA(isA<TagBudgetExceeded>()));
  });

  test('reads the APEv2 body referenced by a footer', () {
    final data = Uint8List(400000)
      ..setAll(399968, [...'APETAGEX'.codeUnits, 0, 0, 0, 0, 0, 4, 0, 0]);
    final chunks = plan('a.mp3', data);
    expect(chunks.last.start, 398976);
    expect(chunks.last.bytes.length, 896);
  });
  test('10k synthetic FLAC plans stay within one head read per track', () {
    final head = Uint8List(32768)
      ..setAll(0, [...'fLaC'.codeUnits, 128, 0, 0, 34]);
    const planner = RangePlanner();
    var total = 0;
    final timer = Stopwatch()..start();
    for (var i = 0; i < 10000; i++) {
      final first = planner.plan('a.flac', 4000000, []).next!;
      total += first.length;
      if (planner.plan('a.flac', 4000000, [
            (start: first.start, bytes: head),
          ]).next !=
          null) {
        fail('unexpected extra range');
      }
    }
    timer.stop();
    expect(total, 327680000);
    // ignore: avoid_print
    print('10k FLAC plans in ${timer.elapsedMilliseconds} ms');
  });
}
