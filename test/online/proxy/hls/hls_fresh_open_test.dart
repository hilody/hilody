import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../../playback/support/manual_open_clock.dart';
import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import 'support/hls_expiry_rig.dart';
import 'support/hls_pump_support.dart';
import 'support/hls_rig.dart';

/// A cached HLS answer whose playlist the origin refuses (403 / 410) is
/// resolved once more with `fresh` inside the same open.
void main() {
  late HlsRig rig;
  final logs = RigLogs();
  setUp(logs.start);
  tearDown(() async {
    await rig.close();
    await logs.stopAndCheckToken(rig.w.token.value);
  });

  bool isFresh(Object? input) => input is Map && input['fresh'] == true;
  int freshRuns() => rig.w.runner.calls.where((c) => isFresh(c.input)).length;

  /// The plugin's cache answers `/stale.m3u8` (refused by the origin) until
  /// a run asks `fresh`, then the good `/media.m3u8`.
  void cachedStale({int staleCode = 403}) {
    rig.up.answer('/stale.m3u8', staleCode);
    rig.w.runner.on(rig.w.installId, 'music.stream', (request, _) {
      final fresh = isFresh(request.input);
      return RunOk(
        jsonEncode({
          'url':
              'https://stream.example.test/${fresh ? 'media' : 'stale'}.m3u8',
          'mimeType': 'application/vnd.apple.mpegurl',
        }),
      );
    });
  }

  test('stale playlist 403: one fresh run, the tapped track plays', () async {
    rig = await HlsRig.start();
    cachedStale();
    final u = rig.url();
    final opened = await rig.w.open(u);
    expect(opened, isNotNull);
    expect(rig.w.playthroughs.lookup(rig.w.key(u))!.hls, isNotNull);
    expect(rig.w.runner.callsOf(rig.w.installId, 'music.stream'), 2);
    expect(freshRuns(), 1);
    expect(isFresh(rig.w.runner.calls.first.input), isFalse);
    expect(rig.up.hits('/stale.m3u8'), 1);
    expect(rig.up.hits('/media.m3u8'), 1);
  });

  test('stale playlist 410 is retried fresh too', () async {
    rig = await HlsRig.start();
    cachedStale(staleCode: 410);
    expect(await rig.w.open(rig.url()), isNotNull);
    expect(freshRuns(), 1);
  });

  test('the fresh playlist refused as well: http-403, one fresh run', () async {
    rig = await HlsRig.start();
    cachedStale();
    rig.up.answer('/media.m3u8', 403);
    final u = rig.url();
    expect(await rig.w.open(u), isNull);
    expect(rig.w.runner.callsOf(rig.w.installId, 'music.stream'), 2);
    expect(freshRuns(), 1);
    final f = rig.w.failureOf(u)!;
    expect(f.kind, RemoteFailureKind.track);
    expect(f.code, 'http-403');
  });

  test(
    'after the fresh retry: generation 1, a refresh, one refresh on a 403',
    () async {
      final clock = ManualOpenClock();
      rig = await HlsRig.start(limits: hlsManualLimits, clock: clock);
      rig.serveGeneration('/g2');
      rig.up.answer('/stale.m3u8', 403);
      var freshAsked = 0;
      rig.w.runner.on(rig.w.installId, 'music.stream', (request, _) {
        final fresh = isFresh(request.input);
        if (fresh) freshAsked++;
        // The stale answer, then the good links, then the refreshed ones.
        final path = !fresh
            ? '/stale.m3u8'
            : freshAsked == 1
            ? '/media.m3u8'
            : '/g2/media.m3u8';
        return RunOk(
          jsonEncode({
            'url': 'https://stream.example.test$path',
            'mimeType': 'application/vnd.apple.mpegurl',
          }),
        );
      });
      // Segment 0 is refused by the links of the open; its fetch is held until
      // the body has joined it.
      rig.up.answer('/seg/0.m4s', 403);
      final hold = rig.up.holds['/seg/0.m4s'] = Completer<void>();
      final u = rig.url();
      expect(await rig.w.open(u), isNotNull);
      final p = rig.w.playthroughs.lookup(rig.w.key(u))!;
      expect(p.answerGen, 1);
      expect(p.refresh, isNotNull);
      await until(() => rig.up.hits('/seg/0.m4s') == 1, what: 'the prefetch');
      final l = layoutFor(rig, u);
      final body = drainPump(pumpFor(rig, u, 0, l.slotStart(1) - 1));
      await pumpEventQueue(times: 100);
      hold.complete();
      final r = await body;
      expect(r.cut, isFalse);
      expect(
        rig.up.hits('/seg/0.m4s'),
        1,
        reason: 'the prefetch carried gen 1',
      );
      expect(rig.up.hits('/g2/seg/0.m4s'), 1);
      expect(freshAsked, 2, reason: 'the open\'s retry and one refresh');
      expect(p.answerGen, 2);
    },
  );

  test('a playlist that opens never runs fresh', () async {
    rig = await HlsRig.start();
    expect(await rig.w.open(rig.url()), isNotNull);
    expect(freshRuns(), 0);
  });
}
