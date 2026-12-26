import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_media_load.dart';
import 'package:hilody/src/online/data/proxy/install_view.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/online/data/proxy/upstream_fetch.dart'
    show UpstreamResult;
import 'package:hilody/src/online/domain/hls/hls_playlist_parser.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';

import '../../search/search_test_support.dart' show captureLogs;
import 'support/hls_fixtures.dart';
import 'support/hls_upstream.dart';

void main() {
  late HlsUpstream up;
  setUp(() async => up = await HlsUpstream.start());
  tearDown(() => up.close());

  Future<UpstreamResult<LoadedMedia>> load(
    String path, {
    ProxyLimits limits = const ProxyLimits(),
    Duration left = const Duration(seconds: 5),
    InstallView? view,
  }) => loadHlsMedia(
    hlsAnswer(path),
    view ?? testView,
    client: up.client,
    limits: limits,
    clock: () => DateTime.utc(2026, 12, 2),
    cancel: CancelToken(),
    left: () => left,
  );

  test('a SoundCloud-shaped media playlist loads', () async {
    up.text('/media.m3u8', mediaText(segments: 5));
    final r = await load('/media.m3u8');
    final media = okValue(r);
    expect(media.media.segments, hasLength(5));
    expect(media.media.segments.first.uri.path, '/seg/0.m4s');
    expect(media.hasGap, isFalse);
  });

  test('a master picks the audio rendition and loads its playlist', () async {
    up.text('/media.m3u8', masterText());
    up.text('/audio.m3u8', mediaText());
    final r = await load('/media.m3u8');
    expect(okValue(r).url.path, '/audio.m3u8');
    expect(up.hits('/video.m3u8'), 0);
  });

  test('a large master is not lexed again for the raw-URI log', () async {
    final logs = captureLogs();
    up.text('/audio.m3u8', mediaText());
    for (final padding in ['', '# ${'x' * 100}\n' * 700]) {
      up.text('/media.m3u8', '${masterText()}$padding');
      okValue(await load('/media.m3u8'));
    }
    final lines = [
      for (final r in logs)
        if (r.message.startsWith('hls uri raw-equal')) r.message,
    ];
    expect(lines.first, contains('media=true'));
    expect(lines.last, contains('media=n/a'));
  });

  test('a master behind a master is refused', () async {
    up.text('/media.m3u8', masterText());
    up.text('/audio.m3u8', masterText());
    expect(failureCode(await load('/media.m3u8')), 'format-unsupported');
  });

  test('a segment on an undeclared host is blocked', () async {
    up.text('/media.m3u8', mediaText(host: 'evil.example.org'));
    expect(failureCode(await load('/media.m3u8')), 'blocked-host');
  });

  test('a playlist redirected to an undeclared host is blocked', () async {
    // Its segments are on a declared host: the playlist's own host decides.
    up.text('/moved.m3u8', mediaText(host: 'stream.example.test'));
    up.answer('/media.m3u8', 302, {
      'location': 'https://cdn.example.test/moved.m3u8',
    });
    final r = await load('/media.m3u8', view: streamOnlyView);
    expect(failureCode(r), 'blocked-host');
    expect(up.hits('/moved.m3u8'), 1);
    expect(okValue(await load('/media.m3u8')).media.segments, isNotEmpty);
  });

  test('a variant on an undeclared host is blocked', () async {
    up.text('/media.m3u8', masterText(host: 'evil.example.org'));
    expect(failureCode(await load('/media.m3u8')), 'blocked-host');
    expect(up.hits('/audio.m3u8'), 0);
  });

  test('a variant on another declared host gets no plugin cookie', () async {
    up.text('/media.m3u8', masterText(host: 'cdn.example.test'));
    up.text('/audio.m3u8', mediaText(host: 'cdn.example.test'));
    final r = await loadHlsMedia(
      hlsAnswer('/media.m3u8', {'cookie': 'sid=1', 'authorization': 'x'}),
      testView,
      client: up.client,
      limits: const ProxyLimits(),
      clock: () => DateTime.utc(2026, 12, 2),
      cancel: CancelToken(),
      left: () => const Duration(seconds: 5),
    );
    expect(okValue(r).url.path, '/audio.m3u8');
    final first = up.requests.firstWhere((q) => q.path == '/media.m3u8');
    final second = up.requests.firstWhere((q) => q.path == '/audio.m3u8');
    expect(first.headers['cookie'], 'sid=1');
    expect(second.headers.containsKey('cookie'), isFalse);
    expect(second.headers.containsKey('authorization'), isFalse);
  });

  test('an init on an undeclared host is blocked', () async {
    up.text('/media.m3u8', mediaText(map: 'https://evil.example.org/init.mp4'));
    expect(failureCode(await load('/media.m3u8')), 'blocked-host');
  });

  test('a key on an undeclared host is blocked', () async {
    up.text(
      '/media.m3u8',
      mediaText(
        extra: '#EXT-X-KEY:METHOD=AES-128,URI="https://evil.example.org/k"\n',
      ),
    );
    expect(failureCode(await load('/media.m3u8')), 'blocked-host');
  });

  test('a segment with userinfo is blocked', () async {
    up.text(
      '/media.m3u8',
      mediaText(
        segments: 2,
        segmentTag: (i) => i == 1
            ? '#EXTINF:10.000,\nhttps://u:p@stream.example.test/seg/x.m4s\n'
            : '',
      ),
    );
    expect(failureCode(await load('/media.m3u8')), 'blocked-host');
  });

  test('a segment on a non-443 port is blocked', () async {
    up.text(
      '/media.m3u8',
      mediaText(
        segments: 2,
        segmentTag: (i) => i == 1
            ? '#EXTINF:10.000,\nhttps://stream.example.test:8443/seg/x.m4s\n'
            : '',
      ),
    );
    expect(failureCode(await load('/media.m3u8')), 'blocked-host');
  });

  test('a body without #EXTM3U is an unsupported format', () async {
    up.put('/media.m3u8', [0xFF, 0xFB, 0x90, 0x00, 1, 2, 3]);
    expect(failureCode(await load('/media.m3u8')), 'format-unsupported');
  });

  test('a playlist over the cap is an unsupported format', () async {
    up.text('/media.m3u8', mediaText(segments: 200));
    const small = ProxyLimits(maxPlaylistBytes: 1024);
    expect(
      failureCode(await load('/media.m3u8', limits: small)),
      'format-unsupported',
    );
  });

  test('a 403 on the playlist is http-403', () async {
    up.answer('/media.m3u8', 403);
    expect(failureCode(await load('/media.m3u8')), 'http-403');
  });

  test('no time left is a timeout', () async {
    up.text('/media.m3u8', mediaText());
    final r = await load('/media.m3u8', left: Duration.zero);
    expect(failureCode(r), 'timeout');
    expect(up.requests, isEmpty);
  });

  group('off-thread parse', () {
    final base = Uri.parse('https://stream.example.test/media.m3u8');

    test('a 200 KiB playlist parses like the inline path', () async {
      final text = mediaText(segments: 8000);
      final bytes = Uint8List.fromList(text.codeUnits);
      expect(bytes.length, greaterThan(200 * 1024));
      final inline = parseHlsBody(bytes, base) as ParseOk;
      final off = await parseHlsBodyOffThread(bytes, base) as ParseOk;
      final a = inline.playlist as HlsMediaPlaylist;
      final b = off.playlist as HlsMediaPlaylist;
      expect(b.segments.length, a.segments.length);
      expect(b.segments.last.uri, a.segments.last.uri);
      expect(b.totalDuration, a.totalDuration);
    });

    test('a refused big playlist gives the same kind', () async {
      final text = mediaText(segments: 8000, endlist: false);
      final bytes = Uint8List.fromList(text.codeUnits);
      final inline = parseHlsBody(bytes, base) as ParseRefused;
      final off = await parseHlsBodyOffThread(bytes, base) as ParseRefused;
      expect(inline.kind, HlsRefusalKind.live);
      expect(off.kind, inline.kind);
    });

    test('EXT-X-GAP is reported', () {
      final bytes = Uint8List.fromList(
        mediaText(extra: '#EXT-X-GAP\n').codeUnits,
      );
      expect((parseHlsBody(bytes, base) as ParseOk).hasGap, isTrue);
    });
  });
}
