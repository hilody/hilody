import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/media_kit_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/sleep_policies.dart';

import '../../support/async_settle.dart';
import '../support/controller_harness.dart';
import '../support/scripted_mpv.dart';

/// A stop at the end of a track loads the next entry paused, which would flush
/// the tail still being heard: it must wait for it like the queue's end does.
void main() {
  late ScriptedMpv mpv;
  late MediaKitEngine engine;
  late Harness h;

  setUp(() async {
    mpv = ScriptedMpv();
    engine = MediaKitEngine(mpv: mpv);
    h = await Harness.create(tracks: 3, playbackEngine: engine);
    addTearDown(h.close);
  });

  Iterable<List<String>> opened() =>
      mpv.commands.where((c) => c.first == 'loadfile' && c.last == 'replace');

  for (final (name, policy) in [
    ('a sleep timer to the end of the track', EndOfTrackPolicy.new),
    ('a stop after the last counted track', () => TracksPolicy(1)),
  ]) {
    test('$name waits for the tail before loading', () async {
      await h.play();
      await h.settle();
      await h.c.setSleepStopPolicy(policy());
      await h.settle();
      mpv
        ..endSeconds = 180
        ..eofReached = true;
      mpv.commands.clear();
      // No position was heard, so the whole limit is waited.
      final clock = Stopwatch()..start();
      await engine.poll();
      await h.settle();
      expect(opened(), isEmpty);

      await until(() => opened().isNotEmpty);
      await h.settle();

      expect(clock.elapsed, greaterThan(const Duration(milliseconds: 1900)));
      expect(h.c.queueState.current, 1);
      expect(h.c.intent, PlayIntent.paused);
    });
  }
}
