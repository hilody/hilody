import '../lyrics.dart';

import 'package:collection/collection.dart';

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

/// Whether the online result of [ref] was made for the recording that plays:
/// the playing source's own answer, or [durationExact].
bool sameRecording(OnlineLyricsRef ref, Duration? trackDuration) =>
    ref.fromPlaying || durationExact(ref.remoteDurationMs, trackDuration);

/// The cached answer of a source that is still a miss: a fresh "not found",
/// or a result with neither lyrics nor the instrumental flag (a miss whatever
/// its age, so it never causes a new lookup).
bool isCacheMiss(OnlineCacheEntry e, DateTime now) =>
    e.found ? !e.hasResult : now.difference(e.fetchedAt) < notFoundTtl;

/// Whether the row of a lyrics plugin needs no new question for this track: a
/// still valid miss (any miss with [missesStay]), or a found row.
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
  bool missesStay = false,
}) => cache.any(
  (e) =>
      e.providerId == providerId &&
      ((missesStay && !e.found) ||
          isCacheMiss(e, now) ||
          (e.hasResult && (lyricsShown || !rejected.refuses(e)))),
);

/// Whether the track's own source needs no new question: the track refused
/// its lyrics (same install and item), or its row holds a result (any found
/// row, also one the track cannot show) or a fresh miss (any miss with
/// [missesStay]).
bool isPlayingSourceClosed(
  Iterable<OnlineCacheEntry> cache,
  LyricsSource source,
  DateTime now,
  RejectedResults rejected, {
  bool missesStay = false,
}) {
  final item = source.item;
  if (item == null) return false;
  if (rejected.refs.contains((providerId: source.id, remoteId: item.itemId))) {
    return true;
  }
  return cache.any(
    (e) =>
        e.providerId == source.id &&
        (e.found || missesStay || isCacheMiss(e, now)),
  );
}

/// The state a cached result of a known source gives, or null. The best rank
/// wins: synced text of this recording (the playing source's own, or
/// [durationExact]), else other synced text, else any text, else the
/// instrumental flag (of this recording first). Within a rank the result saved
/// first wins, then the order of [sources], so what shows only gives way to a
/// better rank. Word times of this recording stand above all of these; among
/// results of the first rank they do not drop a plugin reading. "Synced" is
/// what the parsed text says, not the column it was stored in. A duration
/// further than [maxDurationDelta] from [trackDuration] and a result the track
/// refused are ignored.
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
  int rankOf((OnlineCacheEntry, LyricsSource) r) {
    final (e, s) = r;
    final same =
        s.item != null || durationExact(e.remoteDurationMs, trackDuration);
    final text = e.text;
    if (text == null) return same ? 3 : 4;
    if (!text.synced) return 2;
    return same ? 0 : 1;
  }

  // Stable: equal results keep the order of the sources.
  mergeSort<(OnlineCacheEntry, LyricsSource)>(
    usable,
    compare: (a, b) {
      final rank = rankOf(a).compareTo(rankOf(b));
      return rank != 0 ? rank : a.$1.fetchedAt.compareTo(b.$1.fetchedAt);
    },
  );
  final best = usable.firstOrNull;
  if (best == null) return null;
  if (best.$1.text == null) {
    return LyricsInstrumental(refOf(best.$1, best.$2));
  }
  bool worded((OnlineCacheEntry, LyricsSource) r) =>
      rankOf(r) == 0 && r.$1.text!.wordTimed;
  final (e, s) = worded(best)
      ? best
      : usable
                .where(
                  (r) =>
                      worded(r) &&
                      (rankOf(best) != 0 ||
                          best.$1.reading == null ||
                          r.$1.reading != null),
                )
                .firstOrNull ??
            best;
  return LyricsShown(onlineLyricsOf(e.text!, refOf(e, s, withReading: true)));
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
