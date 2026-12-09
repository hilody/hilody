import 'lyrics_source.dart';
import 'source_prefs.dart';

/// The id of the list row "Nguồn đang phát". Install ids are `plugin-` plus
/// 32 hex characters, so this cannot name a plugin.
const playingSourceId = 'playing-source';

/// The placeholder of the row in the source list: on by default. Its name,
/// version and origin are never shown; it never reaches a lookup, which gets
/// the track's own source in its place.
const playingSourceRow = LyricsSource(
  id: playingSourceId,
  name: '',
  version: 0,
  origin: LyricsSourceOrigin.repo,
  enabled: true,
);

/// [saved] with the row in front, on, when the user never stored it. The
/// stored list is not touched: this is computed on every read.
List<SourcePref> withPlayingRow(List<SourcePref> saved) =>
    saved.any((p) => p.id == playingSourceId)
    ? saved
    : [const SourcePref(playingSourceId, on: true), ...saved];

/// [list] for a track: the row is replaced by the track's own source
/// ([playing], which takes the row's switch), or dropped when the track has
/// none. Other sources keep their place. [removed] stands in the row when the
/// track's own plugin was removed (a source that is never asked, kept only so
/// the lyrics it cached are read in the user's order).
List<LyricsSource> sourcesForTrack(
  List<LyricsSource> list,
  LyricsSource? playing, {
  LyricsSource? removed,
}) => [
  for (final s in list)
    if (s.id != playingSourceId)
      s
    else if (playing != null)
      playing.withEnabled(s.enabled)
    else
      ?removed,
];
