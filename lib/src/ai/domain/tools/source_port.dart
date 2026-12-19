import 'ai_tool.dart';
import 'item_caps.dart';
import 'source_answer.dart';
import 'source_info.dart';

export 'source_answer.dart';
export 'source_info.dart';

/// Default and maximum row count (`songs + collections`) for one source call.
const int sourcePageDefault = 20;
const int sourcePageMax = 50;

/// Longest search query the source tools accept (Unicode code points after
/// trimming).
const int sourceQueryMaxRunes = 200;

/// Default port-side deadline for a source call (< 30 s tool timeout so the
/// port ends the call with a real outcome).
const Duration sourcePortDeadline = Duration(seconds: 25);

/// Per-call runtime hooks passed into [SourcePort.search] and
/// [SourcePort.browse].
class SourceCallCtx {
  const SourceCallCtx({
    required this.cancelled,
    required this.recordSent,
    this.usage = TurnItemUsage.none,
    this.deadline = sourcePortDeadline,
    this.deadlineAt,
  });

  final bool Function() cancelled;
  final Future<bool> Function(ToolSent sent) recordSent;

  /// Turn usage captured at tool entry so every start (home tabs, retries)
  /// checks the remaining per-turn and per-source allowance before recording.
  final TurnItemUsage usage;
  final Duration deadline;

  /// Shared absolute deadline captured at tool entry (covers source reads,
  /// settlement, and script runs). When null, the port computes
  /// `now() + deadline` at port entry.
  final DateTime? deadlineAt;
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
