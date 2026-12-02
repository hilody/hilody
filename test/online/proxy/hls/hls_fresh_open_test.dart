import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../support/rig_checks.dart';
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
    rig.w.runner.on(rig.w.installId, 'stream', (request, _) {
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
    expect(rig.w.runner.callsOf(rig.w.installId, 'stream'), 2);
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
    expect(rig.w.runner.callsOf(rig.w.installId, 'stream'), 2);
    expect(freshRuns(), 1);
    final f = rig.w.failureOf(u)!;
    expect(f.kind, RemoteFailureKind.track);
    expect(f.code, 'http-403');
  });

  test('a playlist that opens never runs fresh', () async {
    rig = await HlsRig.start();
    expect(await rig.w.open(rig.url()), isNotNull);
    expect(freshRuns(), 0);
  });
}
