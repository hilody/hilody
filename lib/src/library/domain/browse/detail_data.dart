import 'package:collection/collection.dart';

import 'browse_items.dart';

/// Artists and albums inside a genre or language, for the shelves of its
/// detail page. The page shows a shelf only from two items up, with every item.
class GroupShelves {
  const GroupShelves({required this.artists, required this.albums});

  /// Most tracks in the group first.
  final List<ArtistSummary> artists;

  /// Newest first.
  final List<AlbumSummary> albums;

  @override
  bool operator ==(Object other) =>
      other is GroupShelves &&
      const ListEquality<ArtistSummary>().equals(other.artists, artists) &&
      const ListEquality<AlbumSummary>().equals(other.albums, albums);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(artists), Object.hashAll(albums));
}

/// Songs and length of a scope: the banner of a genre or language, the third
/// line of an artist page.
class GroupTotals {
  const GroupTotals({required this.tracks, required this.durationMs});

  final int tracks;
  final int durationMs;

  @override
  bool operator ==(Object other) =>
      other is GroupTotals &&
      other.tracks == tracks &&
      other.durationMs == durationMs;

  @override
  int get hashCode => Object.hash(tracks, durationMs);
}
