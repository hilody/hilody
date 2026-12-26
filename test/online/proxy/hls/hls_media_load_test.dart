import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_media_load.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_open.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_segment_fetch.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/online/data/proxy/upstream_fetch.dart'
    show UpstreamResult;
import 'package:hilody/src/online/domain/hls/hls_playlist_parser.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';

import '../../../playback/support/manual_open_clock.dart';
import 'support/fmp4_builder.dart';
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
  }) => loadHlsMedia(
    hlsAnswer(path),
    testView,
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

  test('a segment on any host loads', () async {
    up.text('/media.m3u8', mediaText(host: 'evil.example.org'));
    expect(okValue(await load('/media.m3u8')).media.segments, isNotEmpty);
  });

  test('a playlist may not send a segment back to plain http', () async {
    up.text(
      '/media.m3u8',
      mediaText(
        segments: 2,
        segmentTag: (i) => i == 1
            ? '#EXTINF:10.000,\nhttp://cdn.example.test/seg/x.m4s\n'
            : '',
      ),
    );
    expect(failureCode(await load('/media.m3u8')), 'blocked-host');
  });

  test('a variant, an init and a key over plain http are blocked', () async {
    up.text(
      '/media.m3u8',
      masterText().replaceAll('URI="', 'URI="http://cdn.example.test/'),
    );
    expect(failureCode(await load('/media.m3u8')), 'blocked-host');
    expect(up.hits('/audio.m3u8'), 0);
    up.text('/i.m3u8', mediaText(map: 'http://cdn.example.test/init.mp4'));
    expect(failureCode(await load('/i.m3u8')), 'blocked-host');
    up.text(
      '/k.m3u8',
      mediaText(
        extra: '#EXT-X-KEY:METHOD=AES-128,URI="http://cdn.example.test/k"\n',
      ),
    );
    expect(failureCode(await load('/k.m3u8')), 'blocked-host');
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

  const keys = {'cookie': 'sid=1', 'authorization': 'x', 'accept': 'audio/*'};

  Future<UpstreamResult<HlsFlat>> openWithKeys() => openHls(
    hlsAnswer('/media.m3u8', keys),
    testView,
    client: up.client,
    limits: const ProxyLimits(),
    clock: () => DateTime.utc(2026, 12, 2),
    cancel: CancelToken(),
    left: () => const Duration(seconds: 5),
  );

  test('a playlist from another origin never gets the keys back', () async {
    // A redirects to B; B's playlist names the init, the segments and the key
    // back on A, at paths B picked.
    up.answer('/media.m3u8', 302, {
      'location': 'https://cdn.example.test/b.m3u8',
    });
    up.text(
      '/b.m3u8',
      mediaText(
        host: 'stream.example.test',
        extra:
            '#EXT-X-KEY:METHOD=AES-128,'
            'URI="https://stream.example.test/key"\n',
      ),
    );
    up.put('/init.mp4', buildInit());
    up.put('/seg/0.m4s', List.filled(32, 0));
    up.put('/key', List.filled(16, 1));
    final flat = okValue(await openWithKeys());
    final fetcher = SegmentFetcher(
      current: () => (flat: flat, gen: 1, site: testView.site),
      refusal: (why) => failureOfRefusal(
        why,
        installId: testView.installId,
        sourceName: testView.name,
      ),
      client: up.client,
      limits: const ProxyLimits(),
      clock: ManualOpenClock(),
    );
    await fetcher.fetch(0, cancel: CancelToken());
    for (final path in ['/init.mp4', '/seg/0.m4s', '/key']) {
      final sent = up.requests.singleWhere((r) => r.path == path).headers;
      expect(sent.containsKey('cookie'), isFalse, reason: path);
      expect(sent.containsKey('authorization'), isFalse, reason: path);
      expect(sent['accept'], 'audio/*', reason: path);
    }
  });

  test('a redirect back to the first origin stays crossed', () async {
    // A redirects to B, B redirects back to A.
    up.answer('/media.m3u8', 302, {'location': 'https://cdn.example.test/hop'});
    up.answer('/hop', 302, {
      'location': 'https://stream.example.test/back.m3u8',
    });
    up.text('/back.m3u8', mediaText());
    up.put('/init.mp4', buildInit());
    okValue(await openWithKeys());
    // The init is on A again: the whole chain counts, not only its last hop.
    for (final path in ['/back.m3u8', '/init.mp4']) {
      final sent = up.requests.singleWhere((r) => r.path == path).headers;
      expect(sent.containsKey('cookie'), isFalse, reason: path);
      expect(sent.containsKey('authorization'), isFalse, reason: path);
      expect(sent['accept'], 'audio/*', reason: path);
    }
  });

  test('segments back on A after a variant on B get no keys', () async {
    up.text('/media.m3u8', masterText(host: 'cdn.example.test'));
    up.text('/audio.m3u8', mediaText(host: 'stream.example.test'));
    final media = okValue(
      await loadHlsMedia(
        hlsAnswer('/media.m3u8', keys),
        testView,
        client: up.client,
        limits: const ProxyLimits(),
        clock: () => DateTime.utc(2026, 12, 2),
        cancel: CancelToken(),
        left: () => const Duration(seconds: 5),
      ),
    );
    final variant = up.requests.singleWhere((r) => r.path == '/audio.m3u8');
    expect(variant.headers.containsKey('cookie'), isFalse);
    expect(media.headers.containsKey('cookie'), isFalse);
    expect(media.headers.containsKey('authorization'), isFalse);
    expect(media.headers['accept'], 'audio/*');
  });

  test('a playlist on the answer origin keeps the keys', () async {
    up.text('/media.m3u8', mediaText());
    up.put('/init.mp4', buildInit());
    okValue(await openWithKeys());
    final sent = up.requests.singleWhere((r) => r.path == '/init.mp4').headers;
    expect(sent['cookie'], 'sid=1');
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
