import '../lyrics.dart';
import '../../../library/domain/duration_delta.dart';
import '../lyrics_content_hash.dart';
import '../lyrics_status.dart';
import '../reading/lyrics_reading.dart';
import 'lyrics_source.dart';
import 'online_lyrics_ref.dart';
import 'online_resolution.dart' show notFoundTtl;
import 'online_rows.dart';
import 'online_text.dart';

/// Results the user refused for the track: by id and by text hash.
class RejectedResults {
  const RejectedResults({this.refs = const {}, this.hashes = const {}});

  final Set<({String providerId, String remoteId})> refs;
  final Set<String> hashes;

  bool get isEmpty => refs.isEmpty && hashes.isEmpty;

  /// Whether the found [e] is a result this track refused.
  bool refuses(OnlineCacheEntry e) {
    if (!e.found || isEmpty) return false;
    final id = e.remoteId;
    if (id != null && refs.contains((providerId: e.providerId, remoteId: id))) {
      return true;
    }
    final text = e.text;
    return text != null && hashes.contains(lyricsContentHash(text.lines));
  }
}

/// Whether a result of [remoteMs] fits a track of [trackDuration]: within
/// [maxDurationDelta], or one of them unknown.
bool durationFits(int? remoteMs, Duration? trackDuration) {
  if (remoteMs == null || trackDuration == null) return true;
  final diff = Duration(milliseconds: remoteMs) - trackDuration;
  return (diff.isNegative ? -diff : diff) <= maxDurationDelta;
}

/// Whether a result of [remoteMs] was made for this very recording: less than
/// a second off the track, both lengths known. Word times of another cut drift.
bool durationExact(int? remoteMs, Duration? trackDuration) {
  if (remoteMs == null || trackDuration == null) return false;
  final diff = Duration(milliseconds: remoteMs) - trackDuration;
  return diff.abs() < const Duration(seconds: 1);
}

/// The cached answer of a source that is still a miss: a fresh "not found",
/// or a result with neither lyrics nor the instrumental flag (a miss whatever
/// its age, so it never causes a new lookup).
bool isCacheMiss(OnlineCacheEntry e, DateTime now) =>
    e.found ? !e.hasResult : now.difference(e.fetchedAt) < notFoundTtl;

/// Whether the row of a lyrics plugin needs no new question for this track: a
/// still valid miss, or a found row.
///
/// With nothing on screen ([lyricsShown] false) a found row the track
/// [rejected] does not close it (the next candidate is still to be reached);
/// a found row that is not refused does (a usable one would be on screen, so
/// this one cannot be used: its duration does not fit). While lyrics show, any
/// found row closes the plugin, refused or not: the source gave an answer and
/// is not asked again at every later play.
bool isSourceClosed(
  Iterable<OnlineCacheEntry> cache,
  String providerId,
  DateTime now,
  RejectedResults rejected, {
  required bool lyricsShown,
}) => cache.any(
  (e) =>
      e.providerId == providerId &&
      (isCacheMiss(e, now) ||
          (e.hasResult && (lyricsShown || !rejected.refuses(e)))),
);

/// Whether the track's own source needs no new question: the track refused
/// its lyrics (same install and item), or its row holds a result (any found
/// row, also one the track cannot show) or a fresh miss.
bool isPlayingSourceClosed(
  Iterable<OnlineCacheEntry> cache,
  LyricsSource source,
  DateTime now,
  RejectedResults rejected,
) {
  final item = source.item;
  if (item == null) return false;
  if (rejected.refs.contains((providerId: source.id, remoteId: item.itemId))) {
    return true;
  }
  return cache.any(
    (e) => e.providerId == source.id && (e.found || isCacheMiss(e, now)),
  );
}

/// Where in [sources] the result [cached] came from, or null.
int? shownSourceIndex(TrackLyrics? cached, List<LyricsSource> sources) {
  final providerId = switch (cached) {
    LyricsShown(:final lyrics) => lyrics.online?.providerId,
    LyricsInstrumental(:final ref) => ref.providerId,
    _ => null,
  };
  if (providerId == null) return null;
  final at = sources.indexWhere((s) => s.id == providerId);
  return at < 0 ? null : at;
}

/// The state a cached result of a known source gives, or null: the first
/// usable result with word times of this very recording ([durationExact];
/// not when it would drop the plugin reading of the result chosen by the rest
/// of this rule), else the first usable result with synced text, else the first with any text, else the
/// first instrumental, each in the order of [sources]. "Synced" is what the
/// parsed text says, not the column it was stored in. A duration further than
/// [maxDurationDelta] from [trackDuration] and a result the track refused are
/// ignored.
TrackLyrics? lyricsFromCache(
  List<OnlineCacheEntry> cache,
  List<LyricsSource> sources,
  Duration? trackDuration,
  RejectedResults rejected,
) {
  OnlineLyricsRef refOf(
    OnlineCacheEntry e,
    LyricsSource s, {
    bool withReading = false,
  }) => OnlineLyricsRef(
    providerId: s.id,
    providerName: s.name,
    remoteId: e.remoteId ?? '',
    remoteDurationMs: e.remoteDurationMs,
    how: OnlineHow.auto,
    fromPlaying: s.item != null,
    reading: withReading ? withPluginReadingName(e.reading, s.name) : null,
  );
  final usable = <(OnlineCacheEntry, LyricsSource)>[
    for (final s in sources)
      for (final e in cache)
        if (e.providerId == s.id &&
            e.hasResult &&
            !rejected.refuses(e) &&
            durationFits(e.remoteDurationMs, trackDuration))
          (e, s),
  ];
  LyricsShown shown(OnlineCacheEntry e, LyricsSource s) =>
      LyricsShown(onlineLyricsOf(e.text!, refOf(e, s, withReading: true)));
  final withText = [
    for (final r in usable)
      if (r.$1.text != null) r,
  ];
  final plain =
      withText.where((r) => r.$1.text!.synced).firstOrNull ??
      withText.firstOrNull;
  if (plain != null) {
    final worded = withText
        .where(
          (r) =>
              r.$1.text!.synced &&
              r.$1.text!.wordTimed &&
              durationExact(r.$1.remoteDurationMs, trackDuration) &&
              (plain.$1.reading == null || r.$1.reading != null),
        )
        .firstOrNull;
    final (e, s) = worded ?? plain;
    return shown(e, s);
  }
  for (final (e, s) in usable) {
    if (e.instrumental) return LyricsInstrumental(refOf(e, s));
  }
  return null;
}

/// Ensures [reading]'s [PluginReadingSource] carries [pluginName] when known.
LyricsReading? withPluginReadingName(
  LyricsReading? reading,
  String pluginName,
) {
  if (reading == null) return null;
  final source = reading.source;
  if (source is! PluginReadingSource || source.pluginName == pluginName) {
    return reading;
  }
  return LyricsReading(
    source: PluginReadingSource(
      installId: source.installId,
      pluginName: pluginName,
      pluginVersion: source.pluginVersion,
    ),
    language: reading.language,
    byText: reading.byText,
  );
}

/// The lyrics of [text] with their online [ref] (preserving any plugin reading
/// carried by [ref] or [text]).
Lyrics onlineLyricsOf(OnlineText text, OnlineLyricsRef ref) {
  final effectiveRef = ref.reading != null || text.reading == null
      ? ref
      : OnlineLyricsRef(
          providerId: ref.providerId,
          providerName: ref.providerName,
          remoteId: ref.remoteId,
          remoteDurationMs: ref.remoteDurationMs,
          how: ref.how,
          fromPlaying: ref.fromPlaying,
          reading: withPluginReadingName(text.reading, ref.providerName),
        );
  return Lyrics(
    lines: text.lines,
    synced: text.synced,
    origin: LyricsOrigin.online,
    online: effectiveRef,
  );
}
