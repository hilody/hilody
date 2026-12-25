import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/media_sniff.dart';

import '../../online/proxy/support/sniff_bytes.dart';

const _window = 64 * 1024;
const _big = 10 * 1024 * 1024;

SniffResult _sniff(List<int> head, {int total = _big}) =>
    sniffMedia(Uint8List.fromList(head), total: total);

Matcher _format(String f) =>
    isA<SniffFormat>().having((r) => r.format, 'format', f);

void main() {
  group('id3', () {
    Uint8List withTag(Uint8List tag, [List<int> pad = const []]) =>
        concat([tag, pad, mp3Stream(_window)]);

    test('tag then a frame', () {
      expect(_sniff(withTag(id3Tag(2000))), _format('mp3'));
    });

    test('footer flag adds ten bytes', () {
      expect(_sniff(withTag(id3Tag(2000, footer: true))), _format('mp3'));
      // Without the footer bytes the frame would sit inside the footer.
      final lying = concat([
        id3Tag(2000),
        mpegFrameHeader,
        Uint8List(_window)..fillRange(0, _window, 0x55),
      ]);
      lying[5] = 0x10;
      expect(_sniff(lying), isA<SniffRefused>());
    });

    test('1 KiB of padding is skipped', () {
      expect(_sniff(withTag(id3Tag(100), zeros(1024))), _format('mp3'));
    });

    test('padding past 64 KiB is refused', () {
      expect(
        _sniff(withTag(id3Tag(100), zeros(70 * 1024))),
        isA<SniffRefused>(),
      );
    });

    test('large covers: 1.5 MiB and 15 MiB tags are mp3', () {
      for (final size in [3 * 512 * 1024, 15 * 1024 * 1024]) {
        final song = concat([id3Tag(size), mp3Stream(_window)]);
        expect(_sniff(song, total: song.length), _format('mp3'));
      }
    });

    test('tag of exactly 16 MiB passes the cap, one more is refused', () {
      const limit = 16 * 1024 * 1024;
      const total = limit + _window * 2;
      final ok = id3Tag(limit - 10);
      expect(
        _sniff(concat([ok, mp3Stream(_window)]), total: total),
        _format('mp3'),
      );
      expect(
        _sniff(ok, total: total),
        isA<SniffNeedMore>().having((r) => r.atLeast, 'atLeast', limit + 4),
      );
      final over = id3Tag(limit - 9);
      expect(
        _sniff(concat([over, mp3Stream(_window)]), total: total),
        isA<SniffRefused>(),
      );
    });

    test('a playlist marker deep in a large tag is refused', () {
      final tag = id3Tag(3 * 1024 * 1024);
      tag.setRange(2 * 1024 * 1024, 2 * 1024 * 1024 + 7, text('#EXTM3U'));
      final song = concat([tag, mp3Stream(_window)]);
      expect(_sniff(song, total: song.length), isA<SniffRefused>());
    });

    test('a head that ends inside a large tag asks for the frame', () {
      final tag = id3Tag(200 * 1024);
      final r = _sniff(tag.sublist(0, _window));
      expect(r, isA<SniffNeedMore>());
      expect((r as SniffNeedMore).atLeast, tag.length + 4);
    });

    test('a playlist after the tag is refused (polyglot)', () {
      expect(
        _sniff(concat([id3Tag(10), m3uText(), zeros(_window)])),
        isA<SniffRefused>(),
      );
    });

    test(
      'a marker inside a TXXX frame is refused even before a valid frame',
      () {
        final tag = id3Tag(300, body: text('TXXX....#EXT-X-STREAM-INF'));
        expect(_sniff(withTag(tag)), isA<SniffRefused>());
      },
    );

    test('no frame after the tag is refused', () {
      expect(
        _sniff(concat([id3Tag(100), text('hello world'), zeros(_window)])),
        isA<SniffRefused>(),
      );
    });

    group('a size stated too small', () {
      // 128 kbps at 44.1 kHz: 417 bytes a frame, 418 when padded. MPEG-2,
      // 64 kbps at 22.05 kHz: 208. MPEG-2.5, 64 kbps at 11.025 kHz: 417.
      const frame1 = (header: [0xFF, 0xFB, 0x90, 0x00], length: 417);
      const padded = (header: [0xFF, 0xFB, 0x92, 0x00], length: 418);
      const frame2 = (header: [0xFF, 0xF3, 0x80, 0x00], length: 208);
      const frame25 = (header: [0xFF, 0xE3, 0x80, 0x00], length: 417);
      Uint8List frames(({List<int> header, int length}) f, int count) =>
          concat([
            for (var i = 0; i < count; i++) ...[
              f.header,
              Uint8List(f.length - 4)..fillRange(0, f.length - 4, 0x55),
            ],
          ]);
      Uint8List junk(int length) =>
          Uint8List(length)..fillRange(0, length, 0x43);
      final rest = junk(_window);

      test('the frames after the rest of the tag are found', () {
        for (final f in [frame1, padded, frame2, frame25]) {
          final head = concat([id3Tag(881), junk(575), frames(f, 3), rest]);
          expect(_sniff(head), _format('mp3'));
        }
      });

      test('at most 4 KiB on', () {
        Uint8List after(int length) =>
            concat([id3Tag(881), junk(length), frames(frame1, 3), rest]);
        expect(_sniff(after(4095)), _format('mp3'));
        expect(_sniff(after(4096)), isA<SniffRefused>());
      });

      test('two frames in a row are not enough', () {
        final head = concat([id3Tag(881), junk(575), frames(frame1, 2), rest]);
        expect(_sniff(head), isA<SniffRefused>());
      });

      test('a playlist marker before the frames is refused', () {
        final head = concat([id3Tag(881), m3uText(), frames(frame1, 3), rest]);
        expect(_sniff(head), isA<SniffRefused>());
        // Also past the first window, in the bytes read for the frames.
        final late = concat([
          id3Tag(_window),
          m3uText(),
          frames(frame1, 3),
          rest,
        ]);
        expect(_sniff(late), isA<SniffRefused>());
      });

      test('a head that ends too early asks for more, a whole body not', () {
        final head = concat([id3Tag(_window), junk(575)]);
        expect(
          _sniff(head),
          isA<SniffNeedMore>().having(
            (r) => r.atLeast,
            'atLeast',
            _window + 10 + 4096 + 3 * 1441,
          ),
        );
        expect(_sniff(head, total: head.length), isA<SniffRefused>());
        final song = concat([head, frames(frame1, 3)]);
        expect(_sniff(song, total: song.length), _format('mp3'));
      });
    });

    test('a marker cut by the end of the head before is still found', () {
      for (final marker in ['#EXTM3U', '#EXT-X-', 'ffconcat', '[PlayList]']) {
        final head = concat([id3Tag(_window, body: zeros(10)), mpegFrame()]);
        head.setRange(1000, 1000 + marker.length, text(marker));
        for (var cut = 1001; cut < 1000 + marker.length; cut++) {
          final scan = PlaylistScan();
          expect(scan.finds(head.sublist(0, cut)), isFalse, reason: marker);
          expect(scan.finds(head), isTrue, reason: '$marker cut at $cut');
        }
      }
    });

    test('padding cut by the head asks once for all of it', () {
      final head = concat([id3Tag(_window), zeros(100)]);
      expect(
        _sniff(head),
        isA<SniffNeedMore>().having(
          (r) => r.atLeast,
          'atLeast',
          10 + _window + 64 * 1024 + 4,
        ),
      );
    });

    test('non syncsafe size is refused', () {
      final tag = id3Tag(10)..[7] = 0x80;
      expect(_sniff(concat([tag, mp3Stream(_window)])), isA<SniffRefused>());
    });
  });
}
