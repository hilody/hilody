import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_layout_match.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_open.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';

import 'support/fmp4_builder.dart';
import 'support/hls_fixtures.dart';
import 'support/hls_upstream.dart';

void main() {
  late HlsUpstream up;
  setUp(() async => up = await HlsUpstream.start());
  tearDown(() => up.close());

  /// Serves a playlist under [dir] and opens it.
  Future<HlsFlat> open(
    String dir, {
    int segments = 4,
    List<int>? init,
    String Function(String text)? edit,
  }) async {
    final text = mediaText(segments: segments);
    up.text('$dir/media.m3u8', edit == null ? text : edit(text));
    up.put('$dir/init.mp4', init ?? buildInit());
    final result = await openHls(
      hlsAnswer('$dir/media.m3u8'),
      testView,
      client: up.client,
      limits: const ProxyLimits(),
      clock: () => DateTime.utc(2026, 12, 12),
      cancel: CancelToken(),
      left: () => const Duration(seconds: 5),
    );
    return okValue(result);
  }

  test('the same playlist behind other links matches', () async {
    final old = await open('/a');
    final fresh = await open('/b');
    expect(fresh.segmentUris.first.path, isNot(old.segmentUris.first.path));
    expect(sameFlatStream(old, fresh), isTrue);
  });

  test('one segment less does not match', () async {
    final old = await open('/a');
    expect(sameFlatStream(old, await open('/b', segments: 3)), isFalse);
  });

  test('an EXTINF longer by 1 ms does not match', () async {
    final old = await open('/a');
    final fresh = await open(
      '/b',
      edit: (t) => t.replaceFirst('#EXTINF:10.000', '#EXTINF:10.001'),
    );
    expect(sameFlatStream(old, fresh), isFalse);
  });

  test('another media sequence does not match', () async {
    final old = await open('/a');
    final fresh = await open(
      '/b',
      edit: (t) => t.replaceFirst('MEDIA-SEQUENCE:0', 'MEDIA-SEQUENCE:5'),
    );
    expect(fresh.mediaSequence, 5);
    expect(sameFlatStream(old, fresh), isFalse);
  });

  test('other init bytes do not match', () async {
    final old = await open('/a');
    final fresh = await open(
      '/b',
      init: buildInit(channels: 1, channelConfig: 1),
    );
    expect(sameFlatStream(old, fresh), isFalse);
  });
}
