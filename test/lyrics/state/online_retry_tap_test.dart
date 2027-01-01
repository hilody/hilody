import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';

void main() {
  late LyricsHarness h;
  late String source;

  setUp(() async {
    h = LyricsHarness();
    source = await h.installLyrics('lrclib');
    h.runner.answer(
      source,
      'lyrics.search',
      const RunFailed(RunFailReason.timeout),
    );
  });
  tearDown(() => h.dispose());

  TrackLyrics shown() => h.container.read(playingLyricsProvider).lyrics;

  test(
    'retrying a song that never had a lookup of its own searches for it',
    () async {
      final first = await h.addSongRow('a.mp3', title: 'Shape of You');
      final second = await h.addSongRow('b.mp3', title: 'Blinding Lights');
      final states = <TrackLyrics>[];
      h.container.listen(
        playingLyricsProvider,
        (_, next) => states.add(next.lyrics),
        fireImmediately: true,
      );
      h.play(first);
      await h.until(() => shown() is LyricsLookupFailed);
      final asked = h.runner.callsOf(source);
      expect(asked, greaterThan(0));

      // The source waits after that failure, so the next song fails unasked.
      h.play(second, entryId: 2);
      await h.until(
        () =>
            h.container.read(playingLyricsProvider).trackId == second &&
            shown() is LyricsLookupFailed,
      );
      expect((shown() as LyricsLookupFailed).reason, LookupFailReason.network);
      expect(h.runner.callsOf(source), asked);

      h.runner.answer(source, 'lyrics.search', searchAnswer([]));
      states.clear();
      h.container.read(lyricsRetryProvider)(second);
      await h.until(() => shown() is LyricsNotFound);
      expect(states.first, isA<LyricsSearching>());
      expect(h.runner.callsOf(source), asked + 1);
    },
  );

  test(
    'retrying a song whose own lookup failed asks its source once',
    () async {
      final song = await h.addSongRow('a.mp3', title: 'Shape of You');
      h.container.listen(playingLyricsProvider, (_, _) {});
      h.play(song);
      await h.until(() => shown() is LyricsLookupFailed);
      final asked = h.runner.callsOf(source);

      h.runner.answer(source, 'lyrics.search', searchAnswer([]));
      h.container.read(lyricsRetryProvider)(song);
      await h.until(() => shown() is LyricsNotFound);
      await h.advance(const Duration(seconds: 5));
      expect(h.runner.callsOf(source), asked + 1);
    },
  );
}
