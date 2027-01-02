import 'ai_tool.dart';
import 'source_info.dart';

/// Result of resolving a Hilody song id as a `related` seed.
sealed class SeedTrackLookup {
  const SeedTrackLookup();
}

final class SeedTrackFound extends SeedTrackLookup {
  const SeedTrackFound({required this.installId});

  final String installId;
}

/// The track exists as a local or non-plugin song.
final class SeedTrackNotOnline extends SeedTrackLookup {
  const SeedTrackNotOnline();
}

/// The track is missing, hidden, dup-hidden, or belongs to a removed/reinstalled
/// plugin source.
final class SeedTrackNotFound extends SeedTrackLookup {
  const SeedTrackNotFound();
}

/// One song returned by a source call, already assigned a Hilody track id.
class SourceSongRow {
  const SourceSongRow({
    required this.trackId,
    required this.title,
    this.artist,
    this.album,
    this.durationSec,
    this.plays,
  });

  final int trackId;
  final String title;
  final String? artist;
  final String? album;
  final int? durationSec;

  /// Play count reported by the source.
  final int? plays;
}

/// One non-track collection (`album`, `playlist`, `artist`) returned by a
/// source call. [value] is the raw plugin id (stored behind a handle, never
/// shown to the model).
class SourceCollectionRow {
  const SourceCollectionRow({
    required this.kind,
    required this.value,
    required this.title,
    this.artist,
  });

  final String kind;
  final String value;
  final String title;
  final String? artist;
}

/// One genre entry (`genres` page). [value] holds the opaque encoded script
/// call (stored behind a handle, never shown to the model).
class SourceGenreRow {
  const SourceGenreRow({required this.value, required this.title});

  final String value;
  final String title;
}

/// One tab entry: a `home` tab, or a section of any page that can be opened
/// in full. [value] holds the opaque encoded script call
/// (stored behind a handle, never shown to the model).
class SourceTabRow {
  const SourceTabRow({required this.value, required this.title});

  final String value;
  final String title;
}

/// Safe metadata header for an `album`, `playlist`, or `artist` page (never
/// includes `description`).
class SourceDetailInfo {
  const SourceDetailInfo({
    required this.title,
    this.artist,
    this.year,
    this.trackCount,
  });

  final String title;
  final String? artist;
  final int? year;
  final int? trackCount;
}

/// Failure kinds returned in [SourceFailed].
enum SourceFailureKind {
  network,
  busy,
  timeout,
  rateLimited,
  paused,
  needsSetup,
  invalidOutput,
  notFound,
  unsupported,
  lockedOrUnavailable,
  sourceChanged,
  server,
  broken,
  cancelled,
  aborted,
}

/// Short English error message for [SourceFailureKind].
String sourceFailureText(SourceFailureKind kind, {Duration? retryAfter}) {
  switch (kind) {
    case SourceFailureKind.network:
      return 'network unavailable';
    case SourceFailureKind.busy:
      return 'source is busy, try again';
    case SourceFailureKind.timeout:
      return 'source timed out';
    case SourceFailureKind.rateLimited:
      final secs = retryAfter == null ? 0 : retryAfter.inSeconds;
      return secs > 0
          ? 'source is rate-limited, retry after $secs s; do not retry this '
                'turn'
          : 'source is rate-limited; do not retry this turn';
    case SourceFailureKind.paused:
      return sourceStateRefusal(SourceState.paused, retryAfter: retryAfter);
    case SourceFailureKind.needsSetup:
      return 'source needs setup';
    case SourceFailureKind.invalidOutput:
      return 'source returned invalid output';
    case SourceFailureKind.notFound:
      return 'not found (online results expire after a day; search again)';
    case SourceFailureKind.unsupported:
      return 'page not supported';
    case SourceFailureKind.lockedOrUnavailable:
      return 'source is locked or unavailable; call list_sources';
    case SourceFailureKind.sourceChanged:
      return 'source changed, try again';
    case SourceFailureKind.server:
      return 'source server error, try again';
    case SourceFailureKind.broken:
      return 'source is broken';
    case SourceFailureKind.cancelled:
      return 'cancelled';
    case SourceFailureKind.aborted:
      return 'could not start source run';
  }
}

/// Answer of [SourcePort.search] or [SourcePort.browse].
sealed class SourceAnswer {
  const SourceAnswer();
}

final class SourceOk extends SourceAnswer {
  const SourceOk({
    required this.sourceName,
    this.songs = const [],
    this.collections = const [],
    this.genres = const [],
    this.tabs = const [],
    this.info,
    this.cut = 0,
    this.nextToken,
    required this.sent,
  });

  final String sourceName;
  final List<SourceSongRow> songs;
  final List<SourceCollectionRow> collections;
  final List<SourceGenreRow> genres;
  final List<SourceTabRow> tabs;
  final SourceDetailInfo? info;
  final int cut;
  final String? nextToken;
  final ToolSent sent;
}

final class SourceRefused extends SourceAnswer {
  const SourceRefused(this.reason, {this.sent = const ToolSent.nothing()});

  final String reason;
  final ToolSent sent;
}

final class SourceFailed extends SourceAnswer {
  const SourceFailed({required this.kind, this.retryAfter, required this.sent});

  final SourceFailureKind kind;
  final Duration? retryAfter;
  final ToolSent sent;
}
