import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_flat_rules.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_media_load.dart';
import 'package:hilody/src/online/domain/hls/hls_playlist_parser.dart';

import 'support/hls_fixtures.dart';

final _base = Uri.parse('https://stream.example.test/media.m3u8');

/// Parses [text] and applies the flat rules; the kind that refused it, or
/// null when it passes.
HlsRefusalKind? refusal(String text) {
  final out = parseHlsBody(Uint8List.fromList(text.codeUnits), _base);
  switch (out) {
    case ParseRefused(:final kind):
      return kind;
    case ParseOk(:final playlist, :final hasGap):
      try {
        checkFlatRules(playlist as HlsMediaPlaylist, hasGap: hasGap);
        return null;
      } on HlsRefusal catch (e) {
        return e.kind;
      }
  }
}

void main() {
  test('a flat VOD playlist passes and yields its init', () {
    final out = parseHlsBody(Uint8List.fromList(mediaText().codeUnits), _base);
    final playlist = (out as ParseOk).playlist as HlsMediaPlaylist;
    final (:init, :key) = checkFlatRules(playlist, hasGap: false);
    expect(init.uri.path, '/init.mp4');
    expect(key, isNull);
  });

  test('live is refused', () {
    expect(refusal(mediaText(endlist: false)), HlsRefusalKind.live);
  });

  test('BYTERANGE segments are refused', () {
    final text = mediaText(segmentTag: (_) => '#EXT-X-BYTERANGE:100@0\n');
    expect(refusal(text), HlsRefusalKind.invalid);
  });

  test('a MAP with BYTERANGE is refused', () {
    expect(
      refusal(mediaText(mapAttrs: ',BYTERANGE="100@0"')),
      HlsRefusalKind.invalid,
    );
  });

  test('two different MAPs are refused', () {
    final text = mediaText(
      segmentTag: (i) => i == 1 ? '#EXT-X-MAP:URI="other.mp4"\n' : '',
    );
    expect(refusal(text), HlsRefusalKind.invalid);
  });

  test('a playlist without MAP (TS-style) is refused', () {
    expect(refusal(mediaText(map: null)), HlsRefusalKind.invalid);
  });

  test('a DISCONTINUITY is refused', () {
    final text = mediaText(
      segmentTag: (i) => i == 1 ? '#EXT-X-DISCONTINUITY\n' : '',
    );
    expect(refusal(text), HlsRefusalKind.invalid);
  });

  test('a GAP is refused', () {
    expect(refusal(mediaText(extra: '#EXT-X-GAP\n')), HlsRefusalKind.invalid);
  });

  test('an EXTINF of 0 or over 60 s is refused', () {
    expect(refusal(mediaText(seconds: '0.000')), isNotNull);
    expect(refusal(mediaText(seconds: '61.000')), HlsRefusalKind.invalid);
    expect(refusal(mediaText(seconds: '60.000')), isNull);
  });

  test('one AES-128 key for all segments passes and returns the key', () {
    final text = mediaText(
      extra:
          '#EXT-X-KEY:METHOD=AES-128,URI="key",'
          'IV=0x00000000000000000000000000000001\n',
    );
    final out = parseHlsBody(Uint8List.fromList(text.codeUnits), _base);
    final playlist = (out as ParseOk).playlist as HlsMediaPlaylist;
    final (:init, :key) = checkFlatRules(playlist, hasGap: false);
    expect(init.uri.path, '/init.mp4');
    expect(key, isNotNull);
    expect(key!.uri.path, '/key');
    expect(key.iv, hasLength(16));
    expect(key.iv!.last, 1);
  });

  test('NONE then AES-128 (mixed) is refused', () {
    final text = mediaText(
      segmentTag: (i) => i == 1 ? '#EXT-X-KEY:METHOD=AES-128,URI="key"\n' : '',
    );
    expect(refusal(text), HlsRefusalKind.invalid);
  });

  test('two different key URIs are refused', () {
    final text = mediaText(
      extra: '#EXT-X-KEY:METHOD=AES-128,URI="key1"\n',
      segmentTag: (i) => i == 1 ? '#EXT-X-KEY:METHOD=AES-128,URI="key2"\n' : '',
    );
    expect(refusal(text), HlsRefusalKind.invalid);
  });

  test('a keyed init (KEY before MAP) is refused', () {
    const text =
        '#EXTM3U\n'
        '#EXT-X-VERSION:6\n'
        '#EXT-X-TARGETDURATION:60\n'
        '#EXT-X-PLAYLIST-TYPE:VOD\n'
        '#EXT-X-MEDIA-SEQUENCE:0\n'
        '#EXT-X-KEY:METHOD=AES-128,URI="key"\n'
        '#EXT-X-MAP:URI="init.mp4"\n'
        '#EXTINF:10.000,\nseg/0.m4s\n'
        '#EXT-X-ENDLIST\n';
    expect(refusal(text), HlsRefusalKind.invalid);
  });

  test('SAMPLE-AES is still protected', () {
    final text = mediaText(extra: '#EXT-X-KEY:METHOD=SAMPLE-AES,URI="key"\n');
    expect(refusal(text), HlsRefusalKind.protected);
  });

  test('more than 20 000 segments is too large', () {
    expect(refusal(mediaText(segments: 20001)), HlsRefusalKind.tooLarge);
  });
}
