import '../../../database/track_names_write.dart';
import '../../../library/domain/scan/artist_split.dart';
import '../../../media/domain/library_keys.dart';
import '../../domain/contract/online_card.dart';

// Each credit binds four variables, so one card must fit the 999-variable batch.
const _maxCardArtists = 50;

typedef CardLibraryNames = ({
  List<TrackName> names,
  AlbumKey? albumKey,
  List<TrackName> owners,
});

/// Structured artist names are already separate. Only the free-form credit
/// uses the user's separators. Sparse cards inherit the last known credit.
CardLibraryNames cardLibraryNames(
  OnlineCard card, {
  ArtistSplitRules? rules,
  List<TrackName> previous = const [],
  String? storedArtist,
  String? storedAlbum,
}) {
  final seen = <String>{};
  final structured = [
    for (final artist in card.artists.take(_maxCardArtists))
      if (groupKey(artist.name) case final key
          when key.isNotEmpty && seen.add(key))
        (key: key, name: artist.name.trim()),
  ];
  final credits = structured.isNotEmpty
      ? structured
      : card.artist == null && previous.isNotEmpty
      ? previous
      : artistsForRow([?card.artist ?? storedArtist], rules: rules);
  final names = credits.take(_maxCardArtists).toList();
  final key = albumKeyFor(
    album: card.album?.name ?? storedAlbum,
    artists: [for (final artist in names) artist.name],
  );
  return (
    names: names,
    albumKey: key,
    owners: key == null ? <TrackName>[] : names.take(1).toList(),
  );
}
