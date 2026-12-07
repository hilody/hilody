import 'track_info.dart';

/// The artist line of a track: every artist of the tag in order, else the
/// single artist field. [unknown] stands in when the track has neither; rows
/// pass their "unknown artist" text, other callers keep the empty string.
String trackArtistLine(TrackInfo info, {String unknown = ''}) {
  if (info.artists.isNotEmpty) return info.artists.join(', ');
  final artist = info.artist;
  return artist == null || artist.isEmpty ? unknown : artist;
}

/// `album • year`, whichever parts exist.
String trackAlbumLine(TrackInfo info) {
  final album = info.album;
  final year = info.year;
  return [
    if (album != null && album.isNotEmpty) album,
    if (year != null) '$year',
  ].join(' • ');
}
