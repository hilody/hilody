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
    this.videoTitle = false,
  }) : cacheKey = onlineLyricsCacheKey(query);

  final TrackId trackId;
  final LyricsQuery query;

  /// The artists in tag order (the plugin gets them as `artists`).
  final List<String> artists;

  /// The track's own item of a streaming plugin, when it has a source with
  /// lyrics to ask; part of the identity, so a changed item is a new target.
  final SourceItem? item;

  /// The title is a streamed video's (`Artist - Song`, the channel stored as
  /// the artist), so [fallbackQuery] may search the artist the title names.
  /// Never set for local files: a tag `Love - Acoustic Session` is a title.
  final bool videoTitle;

  /// Names the job of this target: the tag key, the exact length of the track
  /// in milliseconds, plus the item's key when it has one (two items with the
  /// same tags are two jobs).
  ///
  /// The cache key rounds the length to a second, so two files of one song
  /// share their cache rows. A job judges every result by the length of the
  /// track it was made for; if two files whose lengths round to the same
  /// second shared a job, a result that fits only one of them would leave the
  /// other wanting a source the job never asks. Hence the exact length.
  String get jobKey {
    final ms = query.duration?.inMilliseconds;
    final base = '$cacheKey@${ms ?? ''}';
    return item == null ? base : '$base|${item!.cacheKey}';
  }

  /// Whether [jobKey] (see [jobKey]) belongs to a target with an item.
  static bool isItemJobKey(String jobKey) => jobKey.contains('|');

  /// Tracks of the same song share it, and so one lookup and one cache row.
  final String cacheKey;

  /// The tags as searched and ranked: title and artist cleaned of video and
  /// channel noise ([searchTitle], [searchArtist]). The cache key still uses
  /// the raw [query].
  LyricsQuery get searchQuery {
    final raw = query.title;
    final artist = query.artist;
    return LyricsQuery(
      title: raw == null
          ? null
          : searchTitle(raw, artist: artist, artists: artists),
      artist: artist == null ? null : searchArtist(artist),
      artists: [for (final a in artists) searchArtist(a)],
      album: query.album,
      duration: query.duration,
    );
  }

  /// A second query for a streamed video title `Artist - Song` whose channel
  /// is not the artist ([splitVideoTitle]): tried only after [searchQuery]
  /// found nothing, so a correct record is never judged against a split
  /// title. Null for local files and when the title does not split.
  LyricsQuery? get fallbackQuery {
    final raw = query.title;
    if (!videoTitle || raw == null) return null;
    final split = splitVideoTitle(raw, artist: query.artist, artists: artists);
    if (split == null) return null;
    return LyricsQuery(
      title: split.title,
      artist: split.artist,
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
      other.videoTitle == videoTitle &&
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
    videoTitle,
    query.title,
    query.artist,
    query.album,
    query.duration,
    Object.hashAll(artists),
  );
}
