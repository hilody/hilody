import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/cloud/range_tags/range_planner.dart';
import 'package:hilody/src/library/domain/cloud/range_tags/tag_budget.dart';

List<int> number(int n, {bool sync = false, int bytes = 4}) => [
  for (var i = bytes - 1; i >= 0; i--)
    (n >> (i * (sync ? 7 : 8))) & (sync ? 127 : 255),
];

/// An MPEG-1 layer III stereo frame start, [magic] where a VBR header sits.
List<int> frame(String magic, {int flags = 3}) => [
  0xFF, 0xFB, 0x90, 0x00, //
  ...List.filled(32, 0),
  ...magic.padRight(4, '\x00').codeUnits,
  if (magic == 'VBRI') ...[
    ...List.filled(6, 0),
    ...number(1000),
    ...number(100),
  ] else ...[
    ...number(flags),
    ...number(100),
    ...number(1000),
  ],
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
      bytes.setAll(300020, [...text, ...frame('Info')]);
      final chunks = plan('a.mp3', bytes, picture: (start: 20, length: 300000));
      expect(chunks.last.start, 300020);
      expect(chunks.last.bytes.take(text.length + 52), [
        ...text,
        ...frame('Info'),
      ]);
    });
  }
  test('without ID3v2 reads the ID3v1 footer', () {
    final bytes = Uint8List(300000)..setAll(299872, 'TAG'.codeUnits);
    final tail = plan('a.mp3', bytes).last.bytes;
    expect(tail.skip(tail.length - 128).take(3), 'TAG'.codeUnits);
  });

  // Without the last frame the decoder takes the end of the head for the end
  // of the audio.
  for (final id3 in [true, false]) {
    for (final (name, first) in [
      ('no VBR header', frame('')),
      ('an Info header without a frame count', frame('Info', flags: 0)),
    ]) {
      test('MP3 ${id3 ? "with" : "without"} ID3v2, $name: the end is read', () {
        final start = id3 ? 10 + 50000 : 0;
        final data = Uint8List(400000)
          ..setAll(start, first)
          ..setAll(400000 - 128 - 1044, frame(''))
          ..setAll(400000 - 128, 'TAG'.codeUnits);
        if (id3) {
          // Zero padding up to the audio.
          data.setAll(0, [
            ...'ID3'.codeUnits,
            3,
            0,
            0,
            ...number(50000, sync: true),
          ]);
        }
        final chunks = plan('a.mp3', data);
        expect(chunks.last.start, 400000 - 4096);
        expect(chunks.last.bytes.length, 4096);
      });
    }
  }
  for (final magic in ['Xing', 'Info', 'VBRI']) {
    test('MP3 with ID3v2 and a $magic frame count reads no end', () {
      final data = Uint8List(400000)
        ..setAll(0, [...'ID3'.codeUnits, 3, 0, 0, 0, 0, 0, 0])
        ..setAll(10, frame(magic));
      expect(plan('a.mp3', data).length, 1);
    });
  }
  test('MP3 end is read after the three requests of a long ID3v2 tag', () {
    // APIC, then a text frame, then padding past what the second read holds.
    const tag = 100000 + 10 + 40000 + 10 + 100;
    final data = Uint8List(600000)
      ..setAll(0, [
        ...'ID3'.codeUnits,
        3,
        0,
        0,
        ...number(tag, sync: true),
        ...'APIC'.codeUnits,
        ...number(100000),
      ])
      ..setAll(100020, [...'TXXX'.codeUnits, ...number(40000)]);
    final chunks = <RangeChunk>[];
    while (true) {
      final next = const RangePlanner().plan('a.mp3', data.length, chunks).next;
      if (next == null) break;
      chunks.add((
        start: next.start,
        bytes: data.sublist(next.start, next.start + next.length),
      ));
    }
    expect(chunks.length, 4);
    expect(chunks.last.start, data.length - 4096);
  });
  for (final (name, size) in [
    ('too long to fetch', 350000),
    ('with a broken size', 5000000),
  ]) {
    test('an APEv2 tag $name leaves the ID3v2 tag readable', () {
      final data = Uint8List(400000)
        ..setAll(0, [...'ID3'.codeUnits, 3, 0, 0, 0, 0, 0, 0])
        ..setAll(10, frame(''))
        ..setAll(399968, [
          ...'APETAGEX'.codeUnits,
          ...number(2000),
          ...number(size).reversed,
        ]);
      final chunks = plan('a.mp3', data);
      expect(chunks.map((c) => c.start), [0, 400000 - 4096]);
    });
  }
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
    // The 4 KiB before the tag too: the last frame is there.
    expect(chunks.last.start, 394880);
    expect(chunks.last.bytes.length, 1024);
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

  List<int> mp4Box(String type, List<int> body, {bool wide = false}) => [
    ...number(wide ? 1 : 8 + body.length),
    ...type.codeUnits,
    if (wide) ...number(16 + body.length, bytes: 8),
    ...body,
  ];

  test('MP4 locates nested moov/udta/meta/ilst/covr picture box', () {
    final coverPayload = List<int>.filled(64, 0xAB);
    final covr = mp4Box('covr', coverPayload);
    final nam = mp4Box('©nam', List<int>.filled(12, 0x11));
    final ilst = mp4Box('ilst', [...nam, ...covr]);
    final hdlr = mp4Box('hdlr', List<int>.filled(16, 0x22));
    // meta is a FullBox: 4 zero bytes of version/flags before children.
    final meta = mp4Box('meta', [0, 0, 0, 0, ...hdlr, ...ilst]);
    final free = mp4Box('free', List<int>.filled(8, 0));
    final udta = mp4Box('udta', [...free, ...meta]);
    final mvhd = mp4Box('mvhd', List<int>.filled(24, 0));
    final moov = mp4Box('moov', [...mvhd, ...udta]);

    final data = Uint8List(65536)..setAll(0, moov);
    final expectedStart = moov.length - coverPayload.length;
    plan(
      'a.m4a',
      data,
      picture: (start: expectedStart, length: coverPayload.length),
    );
  });

  test('MP4 locates covr using 64-bit box sizes and extend-to-end boxes inside moov', () {
    final coverPayload = List<int>.filled(48, 0xCD);
    // covr uses 64-bit largesize (rawLen == 1); ilst uses rawLen == 0 (to parent end).
    final covr = mp4Box('covr', coverPayload, wide: true);
    final sibling64 = mp4Box('free', List<int>.filled(10, 0), wide: true);
    final ilst = [...number(0), ...'ilst'.codeUnits, ...sibling64, ...covr];
    final meta = mp4Box('meta', [0, 0, 0, 0, ...ilst], wide: true);
    final udta = mp4Box('udta', meta, wide: true);
    final moov = mp4Box('moov', udta);

    final data = Uint8List(65536)..setAll(0, moov);
    final expectedStart = moov.length - coverPayload.length;
    plan(
      'a.m4a',
      data,
      picture: (start: expectedStart, length: coverPayload.length),
    );
  });

  test('MP4 refuses truncated, oversized, and 64-bit overflowing child boxes without throwing', () {
    // Signed 64-bit overflow: at p=8, 8 + 0x7FFFFFFFFFFFFFFA wraps negative.
    final overflowingSibling = [
      ...number(1),
      ...'free'.codeUnits,
      0x7F,
      0xFF,
      0xFF,
      0xFF,
      0xFF,
      0xFF,
      0xFF,
      0xFA,
    ];
    final validCovr = mp4Box(
      'udta',
      mp4Box('meta', [
        0,
        0,
        0,
        0,
        ...mp4Box('ilst', mp4Box('covr', List<int>.filled(16, 0x55))),
      ]),
    );
    final cases = <List<int>>[
      // Signed 64-bit overflow on sibling box inside moov.
      mp4Box('moov', [...overflowingSibling, ...validCovr]),
      // Unsigned 64-bit size with MSB set (negative signed 64-bit).
      mp4Box('moov', [
        ...number(1),
        ...'free'.codeUnits,
        0xFF,
        0xFF,
        0xFF,
        0xFF,
        0xFF,
        0xFF,
        0xFF,
        0xFF,
        ...validCovr,
      ]),
      // Truncated 64-bit header (fewer than 16 bytes remain in parent).
      mp4Box('moov', [...number(1), ...'udta'.codeUnits, 0, 0, 0, 0]),
      // Oversized 32-bit child box extending past moov end.
      mp4Box('moov', [...number(99999), ...'udta'.codeUnits, 0, 0, 0, 0]),
      // Undersized 32-bit child box (< 8 header bytes).
      mp4Box('moov', [...number(4), ...'free'.codeUnits, ...validCovr]),
      // Truncated meta FullBox (< 4 version/flags bytes).
      mp4Box('moov', mp4Box('udta', mp4Box('meta', [0, 0]))),
      // Empty covr box (0 payload bytes).
      mp4Box(
        'moov',
        mp4Box(
          'udta',
          mp4Box('meta', [
            0,
            0,
            0,
            0,
            ...mp4Box('ilst', mp4Box('covr', const [])),
          ]),
        ),
      ),
    ];
    for (final moov in cases) {
      final data = Uint8List(65536)..setAll(0, moov);
      plan('a.m4a', data, picture: null);
    }
  });
}
