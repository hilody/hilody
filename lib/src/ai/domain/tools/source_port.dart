import 'ai_tool.dart';

/// Default and maximum row count (`songs + collections`) for one source call.
const int sourcePageDefault = 20;
const int sourcePageMax = 50;

/// Longest search query the source tools accept (Unicode code points after
/// trimming).
const int sourceQueryMaxRunes = 200;

/// Default port-side deadline for a source call (< 30 s tool timeout so the
/// port ends the call with a real outcome).
const Duration sourcePortDeadline = Duration(seconds: 25);

/// Availability state of an installed music-source plugin.
enum SourceState { ready, locked, paused, needsSetup, broken }

/// Pages `browse_source` can request. Frozen wire names; may only grow.
enum SourcePage {
  home('home'),
  genres('genres'),
  genre('genre'),
  tab('tab'),
  album('album'),
  playlist('playlist'),
  artist('artist'),
  related('related');

  const SourcePage(this.wire);

  final String wire;

  static SourcePage? fromWire(String wire) {
    for (final v in values) {
      if (v.wire == wire) return v;
    }
    return null;
  }
}

/// Summary of one installed streaming source for `list_sources` and target
/// resolution.
class SourceInfo {
  const SourceInfo({
    required this.id,
    required this.name,
    required this.state,
    this.retryAfter,
    this.pages = const [],
    this.current = false,
  });

  final String id;
  final String name;
  final SourceState state;
  final Duration? retryAfter;
  final List<String> pages;
  final bool current;

  /// Whether this source declares support for [page]. `tab` handles come only
  /// from a `home` page, so `tab` is supported whenever `home` is.
  bool supportsPage(SourcePage page) => page == SourcePage.tab
      ? pages.contains('home') || pages.contains('tab')
      : pages.contains(page.wire);
}

/// Which source a `search` or `browse` call targets.
sealed class SourceTarget {
  const SourceTarget();

  /// Omitted `source`: uses the current source (or the seed track's install
  /// for `related`). Never silently switches when current is not ready.
  const factory SourceTarget.current() = CurrentSourceTarget;

  /// Model-provided install id or unique case-insensitive display name.
  const factory SourceTarget.named(String query) = NamedSourceTarget;

  /// Already-resolved install id.
  const factory SourceTarget.install(String installId) = InstallSourceTarget;
}

final class CurrentSourceTarget extends SourceTarget {
  const CurrentSourceTarget();
}

final class NamedSourceTarget extends SourceTarget {
  const NamedSourceTarget(this.query);

  final String query;
}

final class InstallSourceTarget extends SourceTarget {
  const InstallSourceTarget(this.installId);

  final String installId;
}

/// Outcome of resolving a [SourceTarget] against the installed [SourceInfo]s.
sealed class SourceResolution {
  const SourceResolution();
}

final class SourceResolved extends SourceResolution {
  const SourceResolved(this.info);

  final SourceInfo info;
}

final class SourceNotResolved extends SourceResolution {
  const SourceNotResolved(this.reason);

  final String reason;
}

/// Pure source resolution shared by `source_tools.dart` and
/// `source_port_impl.dart`.
SourceResolution resolveSourceInfo(
  List<SourceInfo> sources,
  SourceTarget target,
) {
  SourceInfo? chosen;
  var fromCurrent = false;
  switch (target) {
    case InstallSourceTarget(:final installId):
      for (final s in sources) {
        if (s.id == installId) {
          chosen = s;
          break;
        }
      }
      if (chosen == null) {
        return const SourceNotResolved('unknown source; call list_sources');
      }
    case NamedSourceTarget(:final query):
      final trimmed = query.trim();
      if (trimmed.isEmpty) {
        return const SourceNotResolved('unknown source; call list_sources');
      }
      for (final s in sources) {
        if (s.id == trimmed) {
          chosen = s;
          break;
        }
      }
      if (chosen == null) {
        final lower = trimmed.toLowerCase();
        final matches = [
          for (final s in sources)
            if (s.name.toLowerCase() == lower) s,
        ];
        if (matches.isEmpty) {
          return const SourceNotResolved('unknown source; call list_sources');
        }
        if (matches.length > 1) {
          return const SourceNotResolved(
            'ambiguous source name; use sourceId from list_sources',
          );
        }
        chosen = matches.single;
      }
    case CurrentSourceTarget():
      fromCurrent = true;
      for (final s in sources) {
        if (s.current) {
          chosen = s;
          break;
        }
      }
      if (chosen == null) {
        return const SourceNotResolved(
          'no source available; call list_sources',
        );
      }
  }
  if (chosen.state != SourceState.ready) {
    return SourceNotResolved(
      sourceStateRefusal(
        chosen.state,
        retryAfter: chosen.retryAfter,
        hintList: fromCurrent,
      ),
    );
  }
  return SourceResolved(chosen);
}

/// Short English refusal wording for a non-ready [SourceState].
String sourceStateRefusal(
  SourceState state, {
  Duration? retryAfter,
  bool hintList = false,
}) {
  final base = switch (state) {
    SourceState.ready => 'source is ready',
    SourceState.locked => 'source is locked (Free allows 2 sources)',
    SourceState.paused => _pausedText(retryAfter),
    SourceState.needsSetup => 'source needs setup',
    SourceState.broken => 'source is broken',
  };
  return hintList ? '$base; call list_sources' : base;
}

String _pausedText(Duration? retryAfter) {
  final secs = retryAfter == null ? 0 : retryAfter.inSeconds;
  if (secs > 0) {
    return 'source is paused (retry after $secs s; do not retry this turn)';
  }
  return 'source is paused (do not retry this turn)';
}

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
  });

  final int trackId;
  final String title;
  final String? artist;
  final String? album;
  final int? durationSec;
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

/// One tab entry (`home` page). [value] holds the opaque encoded script call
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

/// Per-call runtime hooks passed into [SourcePort.search] and
/// [SourcePort.browse].
class SourceCallCtx {
  const SourceCallCtx({
    required this.cancelled,
    required this.recordSent,
    this.deadline = sourcePortDeadline,
  });

  final bool Function() cancelled;
  final Future<bool> Function(ToolSent sent) recordSent;
  final Duration deadline;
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
          ? 'source is paused (retry after $secs s; do not retry this turn)'
          : 'source is rate limited (do not retry this turn)';
    case SourceFailureKind.paused:
      return _pausedText(retryAfter);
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

/// Thrown by [SourcePort.sources] when the source list could not settle within
/// the wait window (mapped to a non-reported error outcome by the tools).
class SourcePortUnavailable implements Exception {
  const SourcePortUnavailable(this.message);

  final String message;

  @override
  String toString() => 'SourcePortUnavailable($message)';
}

/// Music-source plugin port used by `list_sources`, `search_source`, and
/// `browse_source`. Implemented by `ai/data/source_port_impl.dart`.
abstract interface class SourcePort {
  Future<List<SourceInfo>> sources();

  /// Resolves a Hilody track id for `browse_source(page: 'related')` before
  /// caps and handle checks run.
  Future<SeedTrackLookup> seedTrack(int trackId);

  Future<SourceAnswer> search(
    SourceTarget target,
    String query, {
    String? nextToken,
    required int limit,
    required SourceCallCtx ctx,
  });

  Future<SourceAnswer> browse(
    SourceTarget target,
    SourcePage page, {
    String? value,
    String? valueTitle,
    int? seedTrackId,
    String? nextToken,
    required int limit,
    required SourceCallCtx ctx,
  });
}
