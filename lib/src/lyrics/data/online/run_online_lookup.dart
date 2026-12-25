import 'dart:async';

import '../../../library/domain/scan/artist_split.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/online/lookup_target.dart';
import '../../domain/online/candidate_reader.dart' show SearchRead;
import '../../domain/online/lyrics_candidate.dart';
import '../../domain/online/lyrics_match.dart';
import '../../domain/online/lyrics_match_keys.dart';
import '../../domain/online/online_cache_pick.dart';
import 'lyrics_run_client.dart';
import 'source_run.dart';

/// Most `lyrics` calls one source's lookup makes for good matches that came
/// without lyrics.
const maxLookupFetches = 3;

/// How one source's automatic lookup ended.
sealed class SourceLookup {
  const SourceLookup();
}

/// A good match with lyrics (or the instrumental flag).
final class LookupFound extends SourceLookup {
  const LookupFound(this.chosen);

  final LyricsCandidate chosen;
}

/// What the track's own source answered: its lyrics, or none.
final class LookupOwnBody extends SourceLookup {
  const LookupOwnBody(this.body);

  /// Null when the source has no lyrics for the item.
  final LyricsBody? body;
}

/// The source answered and has nothing for the song.
final class LookupMiss extends SourceLookup {
  const LookupMiss({this.partial = false});

  /// A run of the lookup had a failed request inside: the miss is not the
  /// source's last word.
  final bool partial;
}

final class LookupSourceFailed extends SourceLookup {
  const LookupSourceFailed(this.kind, {this.retryAfter});

  final SourceFailKind kind;
  final Duration? retryAfter;
}

final class LookupSourceSkipped extends SourceLookup {
  const LookupSourceSkipped(this.reason, {this.until});

  final SourceSkip reason;
  final DateTime? until;
}

/// The caller cancelled; nothing to record.
final class LookupAbandoned extends SourceLookup {
  const LookupAbandoned();
}

/// Looks [target] up at one source: `search` by the tags, the match gate and
/// ranking, then the first good match that carries lyrics, else up to
/// [maxLookupFetches] `lyrics` calls for good matches without. When that is a
/// miss (the source answered, nothing matched) and the target has a
/// [LookupTarget.fallbackQuery], one more search and ranking runs with it, so
/// a lookup makes at most 2 `search` and 2 × [maxLookupFetches] `lyrics`
/// calls; a failure, skip or cancel ends it at once. A result the
/// user [rejected] (by id or text) never wins. A failure is returned, never
/// turned into a miss; nothing is written here.
///
/// [accept] adds the caller's own condition to a good match. It is asked
/// before the lyrics are fetched (the candidate has no body yet) and again
/// with the fetched body; a refused candidate is passed over.
Future<SourceLookup> runOnlineLookup({
  required LyricsRunClient client,
  required String installId,
  required LookupTarget target,
  required RejectedResults rejected,
  RunCancel? cancel,
  ArtistSplitRules? artistRules,
  FutureOr<bool> Function(LyricsCandidate)? accept,
}) async {
  Future<SourceLookup> once(LyricsQuery query) => _lookupOnce(
    client: client,
    installId: installId,
    target: target,
    query: query,
    rejected: rejected,
    cancel: cancel,
    artistRules: artistRules,
    accept: accept,
  );
  final first = await once(target.searchQuery);
  final fallback = target.fallbackQuery;
  if (first is! LookupMiss || fallback == null) return first;
  final second = await once(fallback);
  return second is LookupMiss && first.partial
      ? const LookupMiss(partial: true)
      : second;
}

Future<SourceLookup> _lookupOnce({
  required LyricsRunClient client,
  required String installId,
  required LookupTarget target,
  required LyricsQuery query,
  required RejectedResults rejected,
  RunCancel? cancel,
  ArtistSplitRules? artistRules,
  FutureOr<bool> Function(LyricsCandidate)? accept,
}) async {
  final searched = await client.searchByTags(
    installId,
    title: query.title,
    artist: primaryArtist(query.artist),
    artists: [for (final a in target.artists) searchArtist(a)],
    album: query.album,
    duration: query.duration,
    cancel: cancel,
  );
  final SearchRead read;
  var partial = false;
  switch (searched) {
    case SourceOk(:final value, partial: final cut):
      read = value;
      partial = cut;
    case SourceFailed(:final kind, :final retryAfter):
      return LookupSourceFailed(kind, retryAfter: retryAfter);
    case SourceSkipped(:final reason, :final until):
      return LookupSourceSkipped(reason, until: until);
    case SourceAbandoned():
      return const LookupAbandoned();
  }
  final ranked = rankCandidates(
    query,
    read.candidates,
    rejected: rejected.refs,
    rejectedHashes: rejected.hashes,
    rules: artistRules,
  );
  var fetches = 0;
  for (final match in ranked) {
    if (!match.goodMatch) continue;
    var candidate = match.candidate;
    if (accept != null && !await accept(candidate)) continue;
    if (!candidate.hasBody) {
      if (fetches >= maxLookupFetches) break;
      fetches++;
      final fetched = await client.fetchLyrics(
        installId,
        candidate.remoteId,
        cancel: cancel,
      );
      switch (fetched) {
        case SourceOk(:final value, partial: final cut):
          partial = partial || cut;
          if (value == null) continue;
          candidate = candidate.withBody(value);
          // The fetched text is judged again: it may be a refused one.
          final judged = matchCandidate(
            query,
            candidate,
            rejected: rejected.refs,
            rejectedHashes: rejected.hashes,
            rules: artistRules,
          );
          if (!judged.goodMatch) continue;
          if (accept != null && !await accept(candidate)) continue;
        case SourceFailed(:final kind, :final retryAfter):
          return LookupSourceFailed(kind, retryAfter: retryAfter);
        case SourceSkipped(:final reason, :final until):
          return LookupSourceSkipped(reason, until: until);
        case SourceAbandoned():
          return const LookupAbandoned();
      }
    }
    return LookupFound(candidate);
  }
  return LookupMiss(partial: partial);
}
