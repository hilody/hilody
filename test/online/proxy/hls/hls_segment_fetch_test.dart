import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_open.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_segment_fetch.dart';
import 'package:kanaru/src/online/data/proxy/proxy_limits.dart';
import 'package:kanaru/src/playback/data/remote_open_coordinator.dart';
import 'package:kanaru/src/plugins/domain/net/cancel_token.dart';

import '../support/rig_checks.dart';
import 'support/fmp4_builder.dart';
import 'support/hls_fixtures.dart';
import 'support/hls_rig.dart' show segmentBytes;
import 'support/hls_upstream.dart';

void main() {
  late HlsUpstream up;
  final logs = RigLogs();
  setUp(() async {
    up = await HlsUpstream.start();
    logs.start();
    up.text('/media.m3u8', mediaText(segments: 4));
    up.put('/init.mp4', buildInit());
    for (var k = 0; k < 4; k++) {
      up.put('/seg/$k.m4s', segmentBytes(k));
    }
  });
  tearDown(() async {
    await logs.stopAndCheckToken('no-token');
    await up.close();
  });

  Future<SegmentFetcher> fetcher([
    ProxyLimits limits = const ProxyLimits(),
  ]) async {
    final flat = okValue(
      await openHls(
        hlsAnswer('/media.m3u8', {'cookie': 'sid=1'}),
        testView,
        client: up.client,
        limits: limits,
        clock: () => DateTime.utc(2026, 12, 2),
        cancel: CancelToken(),
        left: () => const Duration(seconds: 5),
      ),
    );
    return SegmentFetcher(
      flat: flat,
      site: testView.site,
      client: up.client,
      limits: limits,
      clock: const SystemOpenClock(),
      retryDelay: const Duration(milliseconds: 20),
    );
  }

  String? codeOf(SegmentRead r) => (r as SegmentCut).failure?.code;

  test('a segment is fetched whole, checked and stripped', () async {
    final f = await fetcher();
    final r = await f.fetch(1, cancel: CancelToken());
    expect(r, isA<SegmentOk>());
    expect((r as SegmentOk).bytes, segmentBytes(1, strip: true));
    expect(up.requests.last.headers['cookie'], 'sid=1');
  });

  test('the expected tfdt is the one of that segment', () async {
    final f = await fetcher();
    // Segment 3 holds the timeline of segment 0: 30 s off, refused.
    up.put('/seg/3.m4s', segmentBytes(0));
    expect(codeOf(await f.fetch(3, cancel: CancelToken())), 'bad-answer');
    up.put('/seg/3.m4s', segmentBytes(3));
    expect(await f.fetch(3, cancel: CancelToken()), isA<SegmentOk>());
  });

  test('the cap is the slot size minus the free header', () async {
    final f = await fetcher(const ProxyLimits(maxSegmentBytes: 3000));
    // 4 frames of 1 500 B are over 3 000 B.
    expect(codeOf(await f.fetch(0, cancel: CancelToken())), 'bad-answer');
    up.put('/seg/0.m4s', segmentBytes(0, frames: 1));
    expect(await f.fetch(0, cancel: CancelToken()), isA<SegmentOk>());
  });

  test(
    'a refetch of another length is refused, the same length is not',
    () async {
      final f = await fetcher();
      expect(await f.fetch(2, cancel: CancelToken()), isA<SegmentOk>());
      expect(await f.fetch(2, cancel: CancelToken()), isA<SegmentOk>());
      up.put('/seg/2.m4s', segmentBytes(2, frames: 5));
      expect(codeOf(await f.fetch(2, cancel: CancelToken())), 'bad-answer');
      up.put('/seg/2.m4s', segmentBytes(2));
      expect(await f.fetch(2, cancel: CancelToken()), isA<SegmentOk>());
    },
  );

  test('playlist text, junk and a polyglot are bad answers', () async {
    final f = await fetcher();
    up.text('/seg/0.m4s', mediaText());
    expect(codeOf(await f.fetch(0, cancel: CancelToken())), 'bad-answer');
    up.put('/seg/0.m4s', utf8.encode('not an mp4 at all, just text'));
    expect(codeOf(await f.fetch(0, cancel: CancelToken())), 'bad-answer');
    up.put(
      '/seg/0.m4s',
      buildSegment(extra: [box('free', List.filled(16, 0))]),
    );
    expect(codeOf(await f.fetch(0, cancel: CancelToken())), 'bad-answer');
  });

  test('a 403 answers as the status failure and is not retried', () async {
    final f = await fetcher();
    up.answer('/seg/1.m4s', 403);
    expect(codeOf(await f.fetch(1, cancel: CancelToken())), 'http-403');
    expect(up.hits('/seg/1.m4s'), 1);
  });

  test('a 410 and a crafted segment are not retried', () async {
    final f = await fetcher();
    up.answer('/seg/1.m4s', 410);
    await f.fetch(1, cancel: CancelToken());
    expect(up.hits('/seg/1.m4s'), 1);
    up.text('/seg/2.m4s', mediaText());
    expect(codeOf(await f.fetch(2, cancel: CancelToken())), 'bad-answer');
    expect(up.hits('/seg/2.m4s'), 1);
  });

  test('one 503 is retried once and served, nothing recorded', () async {
    final f = await fetcher();
    up.failures['/seg/1.m4s'] = [503];
    var taken = 0;
    final r = await f.fetch(
      1,
      cancel: CancelToken(),
      takeRequest: () => ++taken > 0,
    );
    expect(r, isA<SegmentOk>());
    expect(up.hits('/seg/1.m4s'), 2);
    expect(taken, 2, reason: 'each attempt spends the body budget');
  });

  test('two 503 in a row cut after the single retry', () async {
    final f = await fetcher();
    up.failures['/seg/1.m4s'] = [503, 503, 503];
    expect(codeOf(await f.fetch(1, cancel: CancelToken())), 'http-503');
    expect(up.hits('/seg/1.m4s'), 2);
  });

  test('a stalled answer is retried once inside the demand budget', () async {
    final f = await fetcher(
      const ProxyLimits(
        stall: Duration(milliseconds: 200),
        demandBudget: Duration(seconds: 5),
      ),
    );
    up.stallAfter = 10;
    final r = await f.fetch(1, cancel: CancelToken());
    expect(codeOf(r), 'timeout');
    expect(up.hits('/seg/1.m4s'), 2);
  });

  test('the cap is the slot size less 8, not only maxSegmentBytes', () async {
    final f = await fetcher();
    up.put('/seg/0.m4s', segmentBytes(0, frames: 452));
    expect(codeOf(await f.fetch(0, cancel: CancelToken())), 'bad-answer');
    up.put('/seg/0.m4s', segmentBytes(0, frames: 440));
    expect(await f.fetch(0, cancel: CancelToken()), isA<SegmentOk>());
  });

  test('an index outside the playlist is a silent cut', () async {
    final f = await fetcher();
    final r = await f.fetch(4, cancel: CancelToken());
    expect((r as SegmentCut).failure, isNull);
    expect(up.hits('/seg/4.m4s'), 0);
  });

  test('a cancel is a silent cut', () async {
    final f = await fetcher();
    final cancel = CancelToken()..cancel();
    final r = await f.fetch(1, cancel: cancel);
    expect(r, isA<SegmentCut>());
    expect((r as SegmentCut).failure, isNull);
  });

  test('the request budget stops the fetch', () async {
    final f = await fetcher();
    final r = await f.fetch(1, cancel: CancelToken(), takeRequest: () => false);
    expect(r, isA<SegmentCut>());
    expect((r as SegmentCut).failure, isNotNull);
  });
}
