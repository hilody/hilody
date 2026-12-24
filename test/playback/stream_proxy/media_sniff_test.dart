import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/media_sniff.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';

import '../../online/proxy/support/sniff_bytes.dart';

const _window = 64 * 1024;
const _big = 10 * 1024 * 1024;

SniffResult _sniff(List<int> head, {int total = _big}) =>
    sniffMedia(Uint8List.fromList(head), total: total);

Matcher _format(String f) =>
    isA<SniffFormat>().having((r) => r.format, 'format', f);

void main() {
  group('window', () {
    test('a short head asks for the full window', () {
      final r = _sniff([0xFF, 0xFB, 0x90, 0x00]);
      expect(r, isA<SniffNeedMore>());
      expect((r as SniffNeedMore).atLeast, _window);
    });

    test('a total below the window decides on the whole body', () {
      final body = concat([mpegFrameHeader, zeros(100)]);
      expect(_sniff(body, total: body.length), _format('mp3'));
    });

    test('markers at 63 KiB after valid frames refuse', () {
      final body = concat([
        mp3Stream(63 * 1024),
        m3uText(),
        zeros(_window - 63 * 1024 - m3uText().length),
      ]);
      expect(body.length, _window);
      expect(_sniff(body), isA<SniffRefused>());
    });

    test('the same head one byte short is not decided', () {
      final body = mp3Stream(_window - 1);
      expect(_sniff(body), isA<SniffNeedMore>());
      expect(_sniff(mp3Stream(_window)), _format('mp3'));
    });

    test('a stream that opens with an Info frame is still mp3', () {
      final body = mp3Stream(_window, infoToc: true);
      expect(String.fromCharCodes(body.sublist(36, 40)), 'Info');
      expect(ByteData.sublistView(body).getUint32(48), _window);
      expect(_sniff(body), _format('mp3'));
    });

    test('small limits are honoured', () {
      const limits = ProxyLimits(markerScan: 8);
      expect(
        sniffMedia(mp3Stream(8), total: 1000, limits: limits),
        _format('mp3'),
      );
    });
  });

  group('mp3', () {
    test(
      'bare frame',
      () => expect(_sniff(mp3Stream(_window)), _format('mp3')),
    );

    test('invalid bitrate 15 or 0, sample rate 3, layer 0, version 1', () {
      for (final h in [
        [0xFF, 0xFB, 0xF0, 0x00],
        [0xFF, 0xFB, 0x00, 0x00],
        [0xFF, 0xFB, 0x9C, 0x00],
        [0xFF, 0xF1, 0x90, 0x00],
        [0xFF, 0xEB, 0x90, 0x00],
      ]) {
        expect(
          _sniff(concat([h, zeros(_window)])),
          isA<SniffRefused>(),
          reason: '$h',
        );
      }
    });

    test('ADTS is refused', () {
      expect(
        _sniff(
          concat([
            [0xFF, 0xF1, 0x50, 0x80],
            zeros(_window),
          ]),
        ),
        isA<SniffRefused>(),
      );
    });
  });

  group('containers', () {
    test('ftyp', () {
      expect(_sniff(concat([ftyp(32), zeros(_window)])), _format('mov'));
    });

    test('ftyp box bigger than the body is refused', () {
      final body = concat([ftyp(5000), zeros(100)]);
      expect(_sniff(body, total: 200), isA<SniffRefused>());
    });

    test('ftyp box under 8 is refused', () {
      expect(_sniff(concat([ftyp(4), zeros(_window)])), isA<SniffRefused>());
    });

    test('matroska', () {
      expect(_sniff(concat([ebml(), zeros(_window)])), _format('matroska'));
    });

    test('flac, bare and after an ID3 tag', () {
      expect(_sniff(concat([text('fLaC'), zeros(_window)])), _format('flac'));
      expect(
        _sniff(concat([id3Tag(64), text('fLaC'), zeros(_window)])),
        _format('flac'),
      );
    });

    test('ogg', () {
      expect(_sniff(concat([text('OggS'), zeros(_window)])), _format('ogg'));
    });

    test('a playlist behind a flac or ogg magic is refused', () {
      for (final magic in ['fLaC', 'OggS']) {
        expect(
          _sniff(concat([text(magic), m3uText(), zeros(_window)])),
          isA<SniffRefused>(),
          reason: magic,
        );
      }
    });
  });

  group('refused', () {
    final cases = <String, List<int>>{
      'RIFF WAVE': [...text('RIFF'), 0, 0, 0, 0, ...text('WAVE')],
      'html': text('<html><body>'),
      'json': text('{"a":1}'),
      'plain text': text('just some words here'),
      '[playlist]': text('[Playlist]\nFile1=x'),
      'ffconcat': text('ffconcat version 1.0\nfile a'),
      'extm3u': m3uText(),
    };
    cases.forEach((name, bytes) {
      test(name, () {
        expect(_sniff(concat([bytes, zeros(_window)])), isA<SniffRefused>());
      });
    });
  });

  test('contentTypeOf', () {
    expect(contentTypeOf('mp3'), 'audio/mpeg');
    expect(contentTypeOf('mov'), 'audio/mp4');
    expect(contentTypeOf('matroska'), 'audio/webm');
  });
}
