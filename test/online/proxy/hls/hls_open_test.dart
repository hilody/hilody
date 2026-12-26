import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_open.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';

import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import 'support/fmp4_builder.dart';
import 'support/hls_fixtures.dart';
import 'support/hls_upstream.dart';

const secret = 'SeKrEt0123456789';

void main() {
  late HlsUpstream up;
  final logs = RigLogs();
  setUp(() async {
    up = await HlsUpstream.start();
    logs.start();
  });
  tearDown(() async {
    await logs.stopAndCheckToken(secret);
    await up.close();
  });

  Future<HlsOpenResult> open({
    ProxyLimits limits = const ProxyLimits(),
    CancelToken? cancel,
    Duration Function()? left,
    String path = '/media.m3u8',
  }) => openHls(
    hlsAnswer('$path?sig=$secret', {'cookie': 'sid=$secret'}),
    testView,
    client: up.client,
    limits: limits,
    clock: () => DateTime.utc(2026, 12, 2),
    cancel: cancel ?? CancelToken(),
    left: left ?? () => const Duration(seconds: 5),
  );

  void serve({int segments = 4, List<int>? init}) {
    up.text('/media.m3u8', mediaText(segments: segments));
    up.put('/init.mp4', init ?? buildInit());
  }

  test('a flat stream opens into a layout', () async {
    serve(segments: 4);
    final flat = okValue(await open());
    final layout = flat.layout;
    expect(layout.segmentCount, 4);
    expect(flat.segmentUris, hasLength(4));
    expect(flat.segmentUris[3].path, '/seg/3.m4s');
    var slots = 0;
    for (var i = 0; i < 4; i++) {
      slots += layout.slotSizeOf(i);
    }
    expect(layout.total, layout.initLength + slots);
    expect(flat.headerOrigin, 'https://stream.example.test');
    expect(flat.mediaSequence, 0);
    expect(flat.toString(), isNot(contains('example')));
    expect(flat.toString(), isNot(contains('m4s')));
    expect(await up.settledSockets(), 0);
  });

  test('a master chain opens through the audio rendition', () async {
    up.text('/media.m3u8', masterText());
    up.text('/audio.m3u8', mediaText());
    up.put('/init.mp4', buildInit());
    expect(okValue(await open()).segmentUris, hasLength(3));
  });

  test('an init that is not AAC is an unsupported format', () async {
    serve(init: buildInit(codec: 'fLaC'));
    expect(failureCode(await open()), 'format-unsupported');
  });

  test('a garbage init is an unsupported format, not a crash', () async {
    serve(init: List.filled(64, 0xAB));
    expect(failureCode(await open()), 'format-unsupported');
  });

  test('an init answered 403 is http-403', () async {
    serve();
    up.answer('/init.mp4', 403);
    expect(failureCode(await open()), 'http-403');
  });

  test('an init over the cap is an unsupported format', () async {
    serve();
    const small = ProxyLimits(maxInitBytes: 100);
    expect(failureCode(await open(limits: small)), 'format-unsupported');
  });

  test('a SAMPLE-AES key refuses the stream before any init request', () async {
    up.text(
      '/media.m3u8',
      mediaText(extra: '#EXT-X-KEY:METHOD=SAMPLE-AES,URI="key"\n'),
    );
    expect(failureCode(await open()), 'format-unsupported');
    expect(up.hits('/init.mp4'), 0);
  });

  test('an AES-128 stream opens with its key and hides the key URI', () async {
    up.text(
      '/media.m3u8',
      mediaText(extra: '#EXT-X-KEY:METHOD=AES-128,URI="key?sig=$secret"\n'),
    );
    up.put('/init.mp4', buildInit());
    final flat = okValue(await open());
    expect(flat.key, isNotNull);
    expect(flat.key!.uri.path, '/key');
    expect(flat.toString(), isNot(contains('key')));
    expect(flat.toString(), isNot(contains(secret)));
  });

  test('a key over plain http is refused as blocked-host', () async {
    up.text(
      '/media.m3u8',
      mediaText(
        extra:
            '#EXT-X-KEY:METHOD=AES-128,'
            'URI="http://evil.example.org/key"\n',
      ),
    );
    expect(failureCode(await open()), 'blocked-host');
    expect(up.hits('/init.mp4'), 0);
  });

  test('Niconico-shaped master opens audio rendition with AES-128 key', () async {
    final key = Uint8List.fromList(List.generate(16, (i) => i + 1));
    final iv = Uint8List.fromList(List.generate(16, (i) => 16 - i));
    mountEncryptedWorld(
      up,
      key: key,
      init: buildInit(),
      plainSegment: (_) => const [0],
      cookie: 'sid=$secret',
      explicitIv: iv,
    );
    final flat = okValue(await open(path: '/master.m3u8'));
    expect(flat.segmentUris, hasLength(4));
    expect(flat.segmentUris.first.host, 'cdn.example.test');
    expect(flat.key, isNotNull);
    expect(flat.key!.uri.host, 'stream.example.test');
    expect(flat.key!.iv, iv);
    // Init is on cdn.example.test so it must not carry the answer host cookie.
    final initReq = up.requests.firstWhere((r) => r.path == '/init.mp4');
    expect(initReq.headers['cookie'], isNull);
  });

  test('a deadline spent between steps is a timeout', () async {
    serve();
    var calls = 0;
    final r = await open(
      left: () => calls++ < 1 ? const Duration(seconds: 5) : Duration.zero,
    );
    expect(failureCode(r), 'timeout');
    expect(up.hits('/init.mp4'), 0);
  });

  test(
    'a cancel mid-chain gives a null failure and no more requests',
    () async {
      up.text('/media.m3u8', masterText());
      up.text('/audio.m3u8', mediaText());
      up.put('/init.mp4', buildInit());
      up.holds['/audio.m3u8'] = Completer<void>();
      final cancel = CancelToken();
      // Cancel once the chain reached the held playlist request.
      expect(up.hits('/audio.m3u8'), 0);
      final reached = until(
        () => up.hits('/audio.m3u8') > 0,
        what: 'the chain reached the audio playlist',
      ).then((_) => cancel.cancel());
      final r = await open(cancel: cancel);
      await reached;
      expect(failureCode(r), isNull);
      up.holds['/audio.m3u8']!.complete();
      // reuse-ok: test-real-sleep: negative-wait: a request after the cancel would need time to be sent; nothing positive to wait for
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(up.hits('/init.mp4'), 0);
      expect(await up.settledSockets(), 0);
    },
  );

  test('log lines never hold a URL, host or header', () async {
    serve();
    up.answer('/init.mp4', 403);
    await open();
    up.text(
      '/media.m3u8',
      mediaText(
        segmentTag: (i) => i == 1
            ? '#EXTINF:10.000,\nhttp://evil.example.org/seg/x.m4s\n'
            : '',
      ),
    );
    await open();
    up.text('/media.m3u8', mediaText(endlist: false));
    await open();
    final lines = logs.messages.where((m) => m.startsWith('hls'));
    expect(lines, contains(startsWith('hls init http-403')));
    expect(lines, contains(startsWith('hls refused playlist blockedHost')));
    expect(lines, contains(startsWith('hls refused playlist live')));
    for (final m in logs.messages) {
      for (final s in [
        secret,
        'sig=',
        'example',
        'm3u8',
        'm4s',
        'cookie',
        'https',
      ]) {
        expect(m, isNot(contains(s)), reason: 'log line leaks $s');
      }
    }
  });
}
