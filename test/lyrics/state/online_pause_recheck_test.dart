import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';

import '../support/lyrics_harness.dart';

/// A rate limit pauses one plugin: the list of sources changes, and the
/// questions to the other sources must go on.
void main() {
  late LyricsHarness h;
  setUp(() => h = LyricsHarness());
  tearDown(() => h.dispose());

  for (final ownPaused in [false, true]) {
    final who = ownPaused ? 'the playing source' : 'a lyrics plugin';
    test('a pause of $who cancels no other question; each source is asked '
        'once', () async {
      final b = await h.installLyrics('b');
      final c = await h.installLyrics('c');
      final gates = <String, Completer<RunOutcome>>{};
      for (final id in [b, c]) {
        h.runner.on(
          id,
          'lyrics.search',
          (_, _) => (gates[id] = Completer()).future,
        );
      }
      final String a;
      if (ownPaused) {
        a = await h.installStreamingSource('a');
        h.sourceLyrics.block(a);
        final t = await h.addRemoteSong(a, 'item-1');
        h.container.listen(trackLyricsProvider(t), (_, _) {});
        h.play(t);
      } else {
        a = await h.installLyrics('a');
        h.runner.on(
          a,
          'lyrics.search',
          (_, _) => (gates[a] = Completer()).future,
        );
        final t = await h.addSongRow('a.flac');
        h.container.listen(trackLyricsProvider(t), (_, _) {});
        h.play(t);
      }
      await h.advance(const Duration(seconds: 3));
      h.container
          .read(pluginPausesProvider)
          .pause(a, const Duration(minutes: 2));
      await h.advance(const Duration(seconds: 3));
      expect(h.runner.cancelled, isEmpty);
      expect(h.sourceLyrics.cancelled, 0);
      expect(h.runner.callsOf(b, 'lyrics.search'), 1);
      expect(h.runner.callsOf(c, 'lyrics.search'), 1);
    });
  }
}
