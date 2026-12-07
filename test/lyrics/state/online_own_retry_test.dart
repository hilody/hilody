import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_status.dart';
import 'package:kanaru/src/lyrics/domain/online/playing_run.dart';
import 'package:kanaru/src/lyrics/domain/online/playing_source_info.dart';
import 'package:kanaru/src/lyrics/state/online/online_lookup_providers.dart';
import 'package:kanaru/src/lyrics/state/online/playing_source_info_provider.dart';
import 'package:kanaru/src/lyrics/state/track_lyrics_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';

void main() {
  late LyricsHarness h;
  late String lrclib;
  late String src;
  late TrackId track;

  setUp(() async {
    h = LyricsHarness();
    lrclib = await h.installLyrics('lrclib');
    src = await h.installStreamingSource('Tube');
    track = await h.addRemoteSong(src, 'vid1');
    h.runner.answer(lrclib, 'search', searchAnswer([]));
    h.sourceLyrics.answer(src, const RunFailed(RunFailReason.timeout));
  });
  tearDown(() => h.dispose());

  test('LRCLIB missed, the source failing for good: never searching again, the '
      'source is still asked at each retry', () async {
    final states = <TrackLyrics>[];
    h.container.listen(
      trackLyricsProvider(track),
      (_, next) => states.add(next),
      fireImmediately: true,
    );
    h.play(track);
    await h.advance(const Duration(seconds: 10));
    final firstEnd = states.indexWhere(
      (s) => s is! LyricsSearching && s is! LyricsLoading && s is! LyricsNone,
    );
    expect(firstEnd, isNonNegative);
    final callsAtEnd = h.sourceLyrics.callsOf(src);
    final mark = states.length;
    await h.advance(const Duration(minutes: 5));
    expect(
      states.skip(firstEnd).whereType<LyricsSearching>(),
      isEmpty,
      reason: 'the state flipped back to searching: $states',
    );
    expect(states.length, greaterThanOrEqualTo(mark));
    // The source is asked again at every retry (a minute apart, at least).
    expect(h.sourceLyrics.callsOf(src) - callsAtEnd, greaterThanOrEqualTo(3));
    // And LRCLIB (a fresh miss) is not asked again.
    expect(h.runner.callsOf(lrclib), 1);
  });

  test('the runs and the info follow the failure', () async {
    final info = h.container.listen(
      playingSourceInfoProvider(track),
      (_, _) {},
    );
    h.container.listen(trackLyricsProvider(track), (_, _) {});
    h.play(track);
    await h.advance(const Duration(seconds: 10));
    final key = h.container.read(playingRunsProvider).keys.single;
    expect(
      h.container.read(playingRunsProvider)[key],
      const PlayingRun(failure: PlayingRunFailure.network),
    );
    expect(info.read()!.state, PlayingRowState.failed);
    expect(info.read()!.failure, PlayingRunFailure.network);
  });
}
