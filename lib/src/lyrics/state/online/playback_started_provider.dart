import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_id.dart';
import '../../../playback/domain/now_playing.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/state/player_ready.dart';

/// The track whose playback has started in this session, or null.
///
/// Latched for as long as that track stays the loaded one: a later pause does
/// not close it. Loading another track while paused starts nothing (it is
/// held until the play intent is seen), so a track restored paused at app
/// start asks its own source nothing until the user plays. The id is stored,
/// not a flag, so a missed event can never make another track count as
/// started. The player is never created for this: before it exists the value
/// stays null. While nothing watches this provider Riverpod pauses it; the
/// next play is then seen again, which is acceptable.
class PlaybackStarted extends Notifier<TrackId?> {
  @override
  TrackId? build() {
    if (!ref.watch(playerCreatedProvider)) return null;
    ref.listen(nowPlayingProvider, (_, next) {
      final now = next.value;
      if (now != null) _see(now);
    });
    final now = ref.read(nowPlayingProvider).value;
    return now != null && now.playing ? now.trackId : null;
  }

  void _see(NowPlaying now) {
    final id = now.trackId;
    if (id == null) {
      state = null;
    } else if (now.playing) {
      state = id;
    } else if (state != id) {
      state = null;
    }
  }
}

final playbackStartedProvider = NotifierProvider<PlaybackStarted, TrackId?>(
  PlaybackStarted.new,
);
