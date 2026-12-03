import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/hls/hls_playlist_parser.dart';

import 'hls_test_support.dart';

void main() {
  group('TARGETDURATION and PLAYLIST-TYPE are not trusted', () {
    test(
      'a malformed TARGETDURATION is ignored: longest EXTINF rounded up',
      () {
        for (final value in [
          '0',
          '10.0',
          '4.5',
          '3601',
          '999999999999999',
          '',
        ]) {
          final playlist = parseMedia(
            '#EXTM3U\n#EXT-X-TARGETDURATION:$value\n#EXTINF:4.2,\ns.ts\n'
            '#EXT-X-ENDLIST',
          );
          expect(
            playlist.targetDuration,
            const Duration(seconds: 5),
            reason: value,
          );
        }
      },
    );

    test('a valid TARGETDURATION is still read', () {
      expect(
        parseMedia(media(['#EXTINF:4,', 's.ts'])).targetDuration,
        const Duration(seconds: 10),
      );
    });

    test('an unknown PLAYLIST-TYPE is ignored; ENDLIST still decides', () {
      final body = media(['#EXT-X-PLAYLIST-TYPE:LIVE', '#EXTINF:4,', 's.ts']);
      expect(parseMedia(body).segments, hasLength(1));
      expectRefused(
        () => parseText(
          media(['#EXT-X-PLAYLIST-TYPE:VOD', '#EXTINF:4,', 's.ts'], end: false),
        ),
        HlsRefusalKind.live,
      );
    });
  });

  group('blank lines before #EXTM3U', () {
    const body =
        '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4,\ns.ts\n#EXT-X-ENDLIST';

    test('blank lines and whitespace are skipped, with and without a BOM', () {
      for (final prefix in ['\n', '\r\n\r\n', '  \n\t\n', '\n\n\n']) {
        expect(parseMedia('$prefix$body').segments, hasLength(1));
        expect(
          (parseHlsPlaylist([
            0xEF,
            0xBB,
            0xBF,
            ...utf8.encode('$prefix$body'),
          ], testBase) as HlsMediaPlaylist).segments,
          hasLength(1),
        );
      }
    });

    test('another line before #EXTM3U, or only blank lines, is invalid', () {
      for (final text in ['#EXT-X-VERSION:3\n$body', '\n\n', '']) {
        expectRefused(() => parseText(text), HlsRefusalKind.invalid);
      }
    });
  });

  group('a bad non-audio rendition in a master', () {
    const variant = ['#EXT-X-STREAM-INF:BANDWIDTH=1,AUDIO="aud"', 'v.m3u8'];
    final tooLong = 'x' * 9000;

    test('is skipped; audio and variants stay', () {
      final playlist = parseMaster(
        master([
          '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",URI=""',
          '#EXT-X-MEDIA:TYPE=VIDEO,GROUP-ID="v",URI="$tooLong"',
          '#EXT-X-MEDIA:TYPE=CLOSED-CAPTIONS,GROUP-ID="c",URI="http://[bad"',
          '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",URI="a.m3u8"',
          '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",URI="ok.m3u8"',
          ...variant,
        ]),
      );
      expect(playlist.renditions.map((r) => r.type), ['AUDIO', 'SUBTITLES']);
      expect(playlist.variants, hasLength(1));
    });

    test('an AUDIO rendition with a bad URI is still refused', () {
      expectRefused(
        () => parseText(
          master(['#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",URI=""', ...variant]),
        ),
        HlsRefusalKind.invalid,
      );
      expectRefused(
        () => parseText(
          master([
            '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",URI="$tooLong"',
            ...variant,
          ]),
        ),
        HlsRefusalKind.tooLarge,
      );
    });

    test('a stray URI line without STREAM-INF is still refused', () {
      expectRefused(
        () => parseText(master(['stray.m3u8', ...variant])),
        HlsRefusalKind.invalid,
      );
    });
  });
}
