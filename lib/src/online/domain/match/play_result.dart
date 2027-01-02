import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../contract/online_card.dart';
import '../failure/online_failure.dart';
import 'play_candidate.dart';

/// The song asked for: its install and the source's own id.
typedef PlayKey = ({String installId, String itemId});

/// One version that could play.
sealed class PlayVersion {
  const PlayVersion();

  PlayListing get listing;
}

final class LibraryVersion extends PlayVersion {
  const LibraryVersion(this.info);

  final TrackInfo info;

  @override
  PlayListing get listing => PlayListing(
    title: info.title,
    artists: info.artists.isNotEmpty ? info.artists : [?info.artist],
    album: info.album ?? '',
    durationMs: info.durationMs,
  );
}

final class SourceVersion extends PlayVersion {
  const SourceVersion(this.installId, this.card);

  final String installId;
  final OnlineCard card;

  @override
  PlayListing get listing => PlayListing(
    title: card.title,
    artists: card.artists.isNotEmpty
        ? [for (final a in card.artists) a.name]
        : [?card.artist],
    album: card.album?.name ?? '',
    durationMs: card.duration?.inMilliseconds,
  );
}

/// The answer of one lookup. Switch over it without a default.
sealed class PlayMatchResult {
  const PlayMatchResult({this.failed = const {}});

  /// Why each install that was asked gave no answer, in the sources' order.
  final Map<String, OnlineFailure> failed;
}

/// [track] plays without asking.
final class Matched extends PlayMatchResult {
  const Matched(this.track, {super.failed});

  final TrackId track;
}

/// Versions of the song, none beyond doubt: the user picks. The Library
/// first, then the sources in their order.
final class Unsure extends PlayMatchResult {
  const Unsure(this.versions, {super.failed});

  final List<PlayMatch<PlayVersion>> versions;
}

final class NotFound extends PlayMatchResult {
  const NotFound({super.failed});
}

/// No source plays music and the Library has no version.
final class NoPlayer extends PlayMatchResult {
  const NoPlayer();
}

final class Offline extends PlayMatchResult {
  const Offline({super.failed});
}

/// No source answered and at least one rests; the first is back at [until].
final class RateLimited extends PlayMatchResult {
  const RateLimited(this.until, {super.failed});

  final DateTime until;
}

/// When the first source resting behind a "not sure" or "not found" is back;
/// null when none rests.
DateTime? restingUntil(PlayMatchResult result) {
  if (result is! Unsure && result is! NotFound) return null;
  final rests = <DateTime>[
    for (final f in result.failed.values)
      if (f.kind == OnlineFailureKind.rateLimited ||
          f.kind == OnlineFailureKind.paused)
        ?f.until,
  ]..sort();
  return rests.isEmpty ? null : rests.first;
}

/// The caller, or a newer tap, cancelled it: nothing was written.
final class MatchAbandoned extends PlayMatchResult {
  const MatchAbandoned();
}
