import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/stream_proxy/media_sniff.dart';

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

    test('tag of exactly 1 MiB passes the cap, one more is refused', () {
      const limit = 1024 * 1024;
      final ok = id3Tag(limit - 10);
      expect(_sniff(concat([ok, mp3Stream(_window)])), _format('mp3'));
      expect(
        _sniff(ok),
        isA<SniffNeedMore>().having((r) => r.atLeast, 'atLeast', limit + 4),
      );
      final over = id3Tag(limit - 9);
      expect(_sniff(concat([over, mp3Stream(_window)])), isA<SniffRefused>());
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

    test('non syncsafe size is refused', () {
      final tag = id3Tag(10)..[7] = 0x80;
      expect(_sniff(concat([tag, mp3Stream(_window)])), isA<SniffRefused>());
    });
  });
}
