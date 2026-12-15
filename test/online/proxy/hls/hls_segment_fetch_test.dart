import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_open.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_segment_fetch.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:kanaru/src/online/data/proxy/upstream_judge.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/playback/data/remote_open_coordinator.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';

import '../../../support/async_settle.dart';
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

  Future<HlsOpenResult> openFlat(
    ProxyLimits limits,
    String path,
    String cookie,
  ) => openHls(
    hlsAnswer(path, {'cookie': cookie}),
    testView,
    client: up.client,
    limits: limits,
    clock: () => DateTime.utc(2026, 12, 2),
    cancel: CancelToken(),
    left: () => const Duration(seconds: 5),
  );

  /// What the fetcher reads at the start of a fetch; a test moves them.
  late HlsFlat flat;
  late int gen;
  UpstreamSite? site;

  Future<SegmentFetcher> fetcher([
    ProxyLimits limits = const ProxyLimits(),
  ]) async {
    flat = okValue(await openFlat(limits, '/media.m3u8', 'sid=1'));
    gen = 1;
    site = testView.site;
    return SegmentFetcher(
      current: () => (flat: flat, gen: gen, site: site),
      refusal: (why) => failureOfRefusal(
        why,
        installId: testView.installId,
        sourceName: testView.name,
      ),
      client: up.client,
      limits: limits,
      clock: const SystemOpenClock(),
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

  test('503, a stall and a dial error are one request each', () async {
    final f = await fetcher(
      const ProxyLimits(
        stall: Duration(milliseconds: 200),
        demandBudget: Duration(seconds: 5),
      ),
    );
    gen = 3;
    up.failures['/seg/1.m4s'] = [503, 503];
    var taken = 0;
    final r503 = await f.fetch(
      1,
      cancel: CancelToken(),
      takeRequest: () => ++taken > 0,
    ) as SegmentCut;
    expect(r503.failure!.code, 'http-503');
    expect(r503.gen, 3);
    expect(up.hits('/seg/1.m4s'), 1);
    expect(taken, 1);
    up.failures.clear();
    up.stallAfter = 10;
    final stalled = await f.fetch(2, cancel: CancelToken()) as SegmentCut;
    expect(stalled.failure!.code, 'timeout');
    expect(stalled.gen, 3);
    expect(up.hits('/seg/2.m4s'), 1);
    up.stallAfter = null;
    up.sockets.refuseConnect = true;
    final dial = await f.fetch(0, cancel: CancelToken()) as SegmentCut;
    expect(dial.failure!.kind, RemoteFailureKind.offline);
    expect(dial.gen, 3);
    expect(up.sockets.refused, 1);
  });

  test('a fetch held across a swap keeps its generation and links', () async {
    final f = await fetcher();
    up.text('/g2/media.m3u8', mediaText(segments: 4));
    up.put('/g2/init.mp4', buildInit());
    for (var k = 0; k < 4; k++) {
      up.put('/g2/seg/$k.m4s', segmentBytes(k));
    }
    final old = flat;
    up.holds['/seg/1.m4s'] = Completer<void>();
    final held = f.fetch(1, cancel: CancelToken());
    await until(() => up.hits('/seg/1.m4s') == 1, what: 'the old request');
    // The swap: new links, new cookie, next generation.
    flat = okValue(
      await openFlat(const ProxyLimits(), '/g2/media.m3u8', 'new'),
    );
    gen = 2;
    up.answer('/seg/1.m4s', 403);
    up.holds['/seg/1.m4s']!.complete();
    final cut = await held as SegmentCut;
    expect(cut.gen, 1, reason: 'the generation it started with');
    expect(old, isNot(same(flat)));
    // The next fetch uses the new URI and the new cookie.
    expect(await f.fetch(1, cancel: CancelToken()), isA<SegmentOk>());
    expect(up.requests.last.path, '/g2/seg/1.m4s');
    expect(up.requests.last.headers['cookie'], 'new');
  });

  test(
    'a plugin update applies from the next fetch; a removal stops',
    () async {
      final f = await fetcher();
      expect(await f.fetch(0, cancel: CancelToken()), isA<SegmentOk>());
      site = streamOnlyView.site;
      up.put('/seg/1.m4s', segmentBytes(1));
      // The origin host is still allowed, so the update changes nothing here;
      // a segment on a host the install no longer declares is refused.
      flat = HlsFlat(
        layout: flat.layout,
        segmentUris: [
          for (var k = 0; k < 4; k++)
            Uri.parse('https://cdn.example.test/seg/$k.m4s'),
        ],
        origin: flat.origin,
        originHost: flat.originHost,
        mediaSequence: flat.mediaSequence,
      );
      final blocked = await f.fetch(1, cancel: CancelToken()) as SegmentCut;
      expect(blocked.failure!.code, 'blocked-host');
      final requests = up.requests.length;
      site = null;
      final gone = await f.fetch(2, cancel: CancelToken()) as SegmentCut;
      expect(gone.failure!.kind, RemoteFailureKind.sourceRemoved);
      expect(up.requests.length, requests, reason: 'no request without a site');
    },
  );

  test(
    'a held segment ends at the head limit, not the demand budget',
    () async {
      final f = await fetcher(
        const ProxyLimits(
          chunkHeadDeadline: Duration(milliseconds: 300),
          demandBudget: Duration(seconds: 30),
        ),
      );
      up.holds['/seg/1.m4s'] = Completer<void>();
      final took = Stopwatch()..start();
      expect(codeOf(await f.fetch(1, cancel: CancelToken())), 'timeout');
      expect(took.elapsed, lessThan(const Duration(seconds: 5)));
    },
  );

  test(
    'a refetch of another length is bad-answer, then size-changed',
    () async {
      final f = await fetcher();
      expect(await f.fetch(2, cancel: CancelToken()), isA<SegmentOk>());
      up.put('/seg/2.m4s', segmentBytes(2, frames: 5));
      expect(codeOf(await f.fetch(2, cancel: CancelToken())), 'bad-answer');
      gen = 2;
      expect(codeOf(await f.fetch(2, cancel: CancelToken())), 'size-changed');
      // The same length passes in both generations.
      up.put('/seg/2.m4s', segmentBytes(2));
      expect(await f.fetch(2, cancel: CancelToken()), isA<SegmentOk>());
    },
  );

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
