import 'lyrics.dart';
import 'lyrics_status.dart';

/// One-word description of a track's lyrics, for subtitles and labels.
enum LyricsSummary {
  tagKaraoke,
  tagSynced,
  tagPlain,
  lrcKaraoke,
  lrcSynced,
  lrcPlain,
  onlineKaraoke,
  onlineSynced,
  onlinePlain,
  instrumental,
  searching,
  none,
  off,
  unavailable,
  loading,
}

LyricsSummary summaryOfLyrics(Lyrics lyrics) =>
    switch ((lyrics.origin, lyrics.kind)) {
      (LyricsOrigin.tag, LyricsKind.karaoke) => LyricsSummary.tagKaraoke,
      (LyricsOrigin.tag, LyricsKind.synced) => LyricsSummary.tagSynced,
      (LyricsOrigin.tag, LyricsKind.plain) => LyricsSummary.tagPlain,
      (LyricsOrigin.lrc, LyricsKind.karaoke) => LyricsSummary.lrcKaraoke,
      (LyricsOrigin.lrc, LyricsKind.synced) => LyricsSummary.lrcSynced,
      (LyricsOrigin.lrc, LyricsKind.plain) => LyricsSummary.lrcPlain,
      (LyricsOrigin.online, LyricsKind.karaoke) => LyricsSummary.onlineKaraoke,
      (LyricsOrigin.online, LyricsKind.synced) => LyricsSummary.onlineSynced,
      (LyricsOrigin.online, LyricsKind.plain) => LyricsSummary.onlinePlain,
    };

LyricsSummary summaryOf(TrackLyrics lyrics) => switch (lyrics) {
  LyricsLoading() => LyricsSummary.loading,
  LyricsShown(:final lyrics) => summaryOfLyrics(lyrics),
  LyricsInstrumental() => LyricsSummary.instrumental,
  LyricsSearching() => LyricsSummary.searching,
  LyricsNone() ||
  LyricsNotFound() ||
  LyricsNoSource() ||
  LyricsLookupFailed() ||
  LyricsLookupPaused() => LyricsSummary.none,
  LyricsOff() => LyricsSummary.off,
  LyricsUnavailable() => LyricsSummary.unavailable,
};
