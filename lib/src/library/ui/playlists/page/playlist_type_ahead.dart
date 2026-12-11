import '../../../domain/browse/list_sort.dart';
import '../../../domain/browse/natural_compare.dart';
import '../../../domain/playlists/playlist_models.dart';

/// The text a playlist row is matched by when typing, folded exactly as the
/// page's sort compares it (so a jump lands where scrolling would): the
/// artist or album when the list is sorted by it, else the song title (also in
/// the playlist's own order, where titles are matched in display order).
String playlistTypeAheadKey(PlaylistEntryView entry, SortCriterion sort) {
  final text = switch (sort) {
    SortCriterion.artist => entry.info.artist,
    SortCriterion.album => entry.info.album,
    _ => entry.info.title,
  };
  return text == null ? '' : naturalKeyOf(text).folded;
}
