import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../media/domain/track_id.dart';
import '../domain/lyrics_status.dart';
import 'playing_lyrics_providers.dart';

/// [stays] keeps the block hidden when synced lyrics arrive.
typedef HiddenLyricsEntry = ({int entryId, TrackId trackId, bool stays});

final lyricsHiddenProvider =
    NotifierProvider<LyricsHiddenNotifier, HiddenLyricsEntry?>(
      LyricsHiddenNotifier.new,
    );

final lyricsBlockHiddenProvider = Provider<bool>(
  (ref) => ref.watch(lyricsHiddenProvider) != null,
);

/// Follow the entry even while the page is closed. Once another entry plays,
/// returning to this one must not revive an old Hide.
class LyricsHiddenNotifier extends Notifier<HiddenLyricsEntry?> {
  ProviderSubscription<PlayingLyrics>? _playing;

  @override
  HiddenLyricsEntry? build() => null;

  /// Hides the block until the next entry. Without [untilNextEntry] synced
  /// lyrics that arrive bring it back: the button of a status row says "there
  /// is nothing to show", which then stops being true.
  bool hide(PlayingLyrics playing, {bool untilNextEntry = false}) {
    final entryId = playing.entryId;
    final trackId = playing.trackId;
    if (entryId == null || trackId == null) return false;
    state = (entryId: entryId, trackId: trackId, stays: untilNextEntry);
    _playing ??= ref.listen(playingLyricsProvider, (_, next) => _update(next));
    _update(ref.read(playingLyricsProvider));
    return state != null;
  }

  void _update(PlayingLyrics next) {
    final hidden = state;
    if (hidden == null) return;
    final id = next.entryId;
    final lyrics = next.lyrics;
    if (id == null ||
        next.trackId != hidden.trackId ||
        (!hidden.stays && lyrics is LyricsShown && lyrics.lyrics.synced)) {
      show();
    } else if (id != hidden.entryId) {
      // Adopt the durable id once, so a later copy of the track reopens.
      if (hidden.entryId < 0 && id >= 0) {
        state = (entryId: id, trackId: hidden.trackId, stays: hidden.stays);
      } else {
        show();
      }
    }
  }

  void show() {
    _playing?.close();
    _playing = null;
    state = null;
  }
}
