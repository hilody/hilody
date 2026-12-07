import '../../../media/domain/track_id.dart';
import 'lyrics_candidate.dart';
import 'lyrics_match.dart';
import 'lyrics_match_keys.dart';
import 'source_item.dart';

/// What an automatic lookup is for: one track and its tags.
class LookupTarget {
  LookupTarget({
    required this.trackId,
    required this.query,
    this.artists = const [],
    this.item,
  }) : cacheKey = onlineLyricsCacheKey(query);

  final TrackId trackId;
  final LyricsQuery query;

  /// The artists in tag order (the plugin gets them as `artists`).
  final List<String> artists;

  /// The track's own item of a streaming plugin, when it has a source with
  /// lyrics to ask; part of the identity, so a changed item is a new target.
  final SourceItem? item;

  /// Names the job of this target: the tag key, plus the item's key when it
  /// has one (two items with the same tags are two jobs).
  String get jobKey => item == null ? cacheKey : '$cacheKey|${item!.cacheKey}';

  /// Whether [jobKey] (see [jobKey]) belongs to a target with an item.
  static bool isItemJobKey(String jobKey) => jobKey.contains('|');

  /// Tracks of the same song share it, and so one lookup and one cache row.
  final String cacheKey;

  /// The tags as searched and ranked: title and artist cleaned of video and
  /// channel noise ([searchTitle], [searchArtist]). The cache key still uses
  /// the raw [query].
  LyricsQuery get searchQuery {
    final title = query.title;
    final artist = query.artist;
    return LyricsQuery(
      title: title == null
          ? null
          : searchTitle(title, artist: artist, artists: artists),
      artist: artist == null ? null : searchArtist(artist),
      artists: [for (final a in artists) searchArtist(a)],
      album: query.album,
      duration: query.duration,
    );
  }

  /// Whether the tags are enough for an automatic lookup.
  bool get searchable => isAutoSearchable(query);

  @override
  bool operator ==(Object other) =>
      other is LookupTarget &&
      other.trackId == trackId &&
      other.cacheKey == cacheKey &&
      other.item == item &&
      other.query.title == query.title &&
      other.query.artist == query.artist &&
      other.query.album == query.album &&
      other.query.duration == query.duration &&
      other.artists.length == artists.length &&
      [for (var i = 0; i < artists.length; i++) other.artists[i] == artists[i]]
          .every((same) => same);

  @override
  int get hashCode => Object.hash(
    trackId,
    cacheKey,
    item,
    query.title,
    query.artist,
    query.album,
    query.duration,
    Object.hashAll(artists),
  );
}
