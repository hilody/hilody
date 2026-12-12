import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:kanaru/src/lyrics/domain/lyrics_status.dart';
import 'package:kanaru/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:kanaru/src/lyrics/state/track_lyrics_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart' show syncedLyrics;

/// The playing song has synced lyrics, so a tap on the lyrics card opens the
/// lyrics screen (without lyrics it may search or leave the page instead).
List<Override> songWithLyrics() {
  final lyrics = LyricsShown(syncedLyrics(40));
  return [
    playingLyricsProvider.overrideWithValue(
      PlayingLyrics(entryId: 1, trackId: const TrackId(1), lyrics: lyrics),
    ),
    trackLyricsProvider.overrideWith((ref, id) => lyrics),
  ];
}
