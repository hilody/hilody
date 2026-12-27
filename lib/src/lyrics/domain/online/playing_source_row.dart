import 'lyrics_source.dart';

/// The id of the list row "Nguồn đang phát". Install ids are `plugin-` plus
/// 32 hex characters, so this cannot name a plugin.
const playingSourceId = 'playing-source';

/// The placeholder of the row in the source list, always first. Its name,
/// version and origin are never shown; it never reaches a lookup, which gets
/// the track's own source in its place.
const playingSourceRow = LyricsSource(
  id: playingSourceId,
  name: '',
  version: 0,
  origin: LyricsSourceOrigin.repo,
  enabled: true,
);

/// [list] for a track: the row is replaced by the track's own source
/// ([playing]), or dropped when the track has none. Other sources keep their
/// place. [removed] stands in the row when the track's own plugin was removed
/// (a source that is never asked, kept only so the lyrics it cached are read
/// in the same place).
List<LyricsSource> sourcesForTrack(
  List<LyricsSource> list,
  LyricsSource? playing, {
  LyricsSource? removed,
}) => [
  for (final s in list)
    if (s.id != playingSourceId) s else ?(playing ?? removed),
];
