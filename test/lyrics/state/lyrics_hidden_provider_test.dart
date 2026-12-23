import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/lyrics_hidden_provider.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../ui/lyrics_ui_host.dart' show syncedLyrics;

void main() {
  PlayingLyrics song(
    int id, {
    int track = 1,
    TrackLyrics lyrics = const LyricsNone(),
  }) => PlayingLyrics(entryId: id, trackId: TrackId(track), lyrics: lyrics);

  for (final (name, first, next, staysHidden) in [
    (
      'same entry replay',
      song(1),
      song(1, lyrics: const LyricsLoading()),
      true,
    ),
    ('another entry of the same track', song(1), song(2), false),
    ('provisional becomes real', song(-1), song(1), true),
    ('reused provisional id', song(-1), song(-1, track: 2), false),
    (
      'synced lyrics arrive',
      song(1),
      song(1, lyrics: LyricsShown(syncedLyrics(2))),
      false,
    ),
  ]) {
    test(name, () {
      final container = ProviderContainer.test(
        overrides: [playingLyricsProvider.overrideWithValue(first)],
      );
      final controller = container.read(lyricsHiddenProvider.notifier);
      bool hidden() => container.read(lyricsBlockHiddenProvider);
      expect(hidden(), isFalse);
      controller.hide(first);
      expect(hidden(), isTrue);
      container.updateOverrides([
        playingLyricsProvider.overrideWithValue(next),
      ]);
      expect(hidden(), staysHidden);
      container.updateOverrides([
        playingLyricsProvider.overrideWithValue(song(3)),
      ]);
      expect(hidden(), isFalse);
      container.updateOverrides([
        playingLyricsProvider.overrideWithValue(first),
      ]);
      expect(hidden(), isFalse);
      controller.hide(first);
      expect(hidden(), isTrue);
      controller.show();
      expect(hidden(), isFalse);
    });
  }

  test('hidden until the next entry: synced lyrics do not bring it back', () {
    final synced = LyricsShown(syncedLyrics(2));
    final container = ProviderContainer.test(
      overrides: [playingLyricsProvider.overrideWithValue(song(-1))],
    );
    final controller = container.read(lyricsHiddenProvider.notifier);
    bool hidden() => container.read(lyricsBlockHiddenProvider);
    void play(PlayingLyrics playing) => container.updateOverrides([
      playingLyricsProvider.overrideWithValue(playing),
    ]);
    expect(controller.hide(song(-1), untilNextEntry: true), isTrue);
    // Synced lyrics, the durable id and the same entry again leave it.
    play(song(-1, lyrics: synced));
    expect(hidden(), isTrue);
    play(song(7, lyrics: synced));
    expect(hidden(), isTrue);
    play(song(7, lyrics: const LyricsLoading()));
    expect(hidden(), isTrue);
    play(song(7, lyrics: synced));
    expect(hidden(), isTrue);
    play(song(8, lyrics: synced));
    expect(hidden(), isFalse);
    // Asked on synced lyrics, it hides them too.
    expect(
      controller.hide(song(8, lyrics: synced), untilNextEntry: true),
      isTrue,
    );
    expect(hidden(), isTrue);
  });
}
