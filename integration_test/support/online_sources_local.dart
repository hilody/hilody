import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';

import 'online_hls_harness.dart';
import 'online_hls_probe.dart';
import 'online_sources_logs.dart';
import 'online_sources_plan.dart';

/// The local file check (the seek hold touched the engine): play a fixture
/// track, seek to 50 % (landing within 0.1 s), press next (sound). The
/// fixtures are 3 s long, so the seek goes to 1.5 s.
Future<SourceResult> runLocalCheck(HlsHarness h, PlayProbe probe) async {
  final r = SourceResult('local')..install = 'n/a';
  try {
    final ids = await h.app.trackIdsByTitle();
    final titles = ['IT Sylt Tag', 'IT Uslt Tag', 'IT Flac Lrc Tag'];
    final tracks = [
      for (final t in titles)
        if (ids[t] != null) TrackId(ids[t]!),
    ];
    if (tracks.length < 2) {
      r.failures.add('open: fixture tracks missing from the library');
      return r;
    }
    final before = probe.entry();
    final pathBefore = await h.text('path');
    final clock = Stopwatch()..start();
    await h.c
        .read(playbackCommandsProvider)
        .playTracks(tracks, context: const PlayContext(PlayContextKind.songs));
    await probe.waitSound(before, const Duration(milliseconds: 200), 'local');
    r.openMs = clock.elapsedMilliseconds;
    await probe.waitLoaded(changedFrom: pathBefore);
    final span = await h.number('duration') ?? 0;
    if (span <= 0) {
      r.failures.add('seek: no duration');
    } else {
      final want = span / 2;
      final seek = await probe.seekSettled(
        Duration(milliseconds: (want * 1000).round()),
      );
      r.seek = (seek.timePos - want).toStringAsFixed(3);
      await expectLanded(h, seek.timePos, want);
    }
    final first = probe.entry();
    await probe.controller.next();
    await probe.waitSound(first, const Duration(milliseconds: 200), 'next');
    r.extra = ' next=sound';
    await probe.controller.pause();
  } on TestFailure catch (e) {
    r.failures.add('local: ${e.message}');
  }
  say('local check done');
  return r;
}
