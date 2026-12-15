/// User-controlled rules that decide how tracks are grouped into albums.
///
/// Changing these never re-reads tags from disk: `albumResolvePass` recomputes
/// `album_artist_key` and `album_title_key` from the stored base keys and
/// columns.
class AlbumGrouping {
  const AlbumGrouping({this.byAlbumArtist = true, this.byYear = false});

  static const AlbumGrouping defaults = AlbumGrouping();

  /// When true, albums are separated by album artist (with folder-based VA/owner
  /// resolution). When false, tracks with the same album title share one album
  /// (`album_artist_key = ''`).
  final bool byAlbumArtist;

  /// When true, tracks with different years (or no year) form separate albums.
  final bool byYear;

  @override
  bool operator ==(Object other) =>
      other is AlbumGrouping &&
      other.byAlbumArtist == byAlbumArtist &&
      other.byYear == byYear;

  @override
  int get hashCode => Object.hash(byAlbumArtist, byYear);
}
