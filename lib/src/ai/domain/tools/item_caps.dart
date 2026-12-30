import '../conversation/parts.dart';

/// Most queue and playlist items the assistant may remove in one user turn.
const int maxRemovedItemsPerTurn = 50;

/// Most items it may add (play, queue, create or add to a playlist) in one
/// user turn.
const int maxAddedItemsPerTurn = 200;

/// Most music-source plugin runs the assistant may start in one user turn.
const int maxSourceRunsPerTurn = 8;

/// Most music-source plugin runs on one source install in one user turn.
const int maxSourceRunsPerSource = 4;

/// What the assistant already changed or sent since the user's last message,
/// counted from the persisted `DonePart`s and `SentPart`s of that turn so a
/// retry or a restart never resets it.
class TurnItemUsage {
  const TurnItemUsage({
    this.added = 0,
    this.removed = 0,
    this.sourceRuns = 0,
    this.sourceRunsByInstall = const {},
    this.rateLimitedInstalls = const {},
  });

  static const none = TurnItemUsage();

  /// Counts the `DonePart`s and non-empty `SentPart`s among [parts] (the parts
  /// of every message of the turn); other parts are ignored.
  factory TurnItemUsage.fromParts(Iterable<AiPart> parts) {
    var added = 0;
    var removed = 0;
    var sourceRuns = 0;
    final byInstall = <String, int>{};
    final rateLimited = <String>{};
    for (final p in parts) {
      if (p is DonePart) {
        added += p.added.length;
        removed += p.removed.length;
      } else if (p is SentPart) {
        if (p.rateLimited && p.installId != null) {
          rateLimited.add(p.installId!);
        }
        if (p.state != SentState.nothing) {
          final count = p.runs.isEmpty ? 1 : p.runs.length;
          sourceRuns += count;
          if (p.installId != null) {
            byInstall[p.installId!] = (byInstall[p.installId!] ?? 0) + count;
          }
        }
      } else if (p is SourceUsagePart) {
        var installSum = 0;
        for (final e in p.runsByInstall.entries) {
          byInstall[e.key] = (byInstall[e.key] ?? 0) + e.value;
          installSum += e.value;
        }
        sourceRuns += p.sourceRuns > installSum ? p.sourceRuns : installSum;
        rateLimited.addAll(p.rateLimitedInstalls);
      }
    }
    return TurnItemUsage(
      added: added,
      removed: removed,
      sourceRuns: sourceRuns,
      sourceRunsByInstall: Map.unmodifiable(byInstall),
      rateLimitedInstalls: Set.unmodifiable(rateLimited),
    );
  }

  final int added;
  final int removed;
  final int sourceRuns;
  final Map<String, int> sourceRunsByInstall;
  final Set<String> rateLimitedInstalls;

  /// The runs on a named source, which the per-turn source cap counts.
  /// [sourceRuns] also holds the outside reads that named no source.
  int get namedSourceRuns =>
      sourceRunsByInstall.values.fold(0, (a, b) => a + b);

  /// Whether [count] more items can be added within the turn's limit.
  bool canAdd(int count) => added + count <= maxAddedItemsPerTurn;

  /// Whether [count] more items can be removed within the turn's limit.
  bool canRemove(int count) => removed + count <= maxRemovedItemsPerTurn;

  /// How many source runs [installId] has used in this turn.
  int runsForSource(String installId) => sourceRunsByInstall[installId] ?? 0;

  /// Whether [count] more runs on [installId] stay within both the per-turn
  /// and per-source caps.
  bool canRunSource(String installId, {int count = 1}) =>
      namedSourceRuns + count <= maxSourceRunsPerTurn &&
      runsForSource(installId) + count <= maxSourceRunsPerSource;

  /// Whether [installId] hit a rate limit or pause earlier in this turn.
  bool isSourceRateLimited(String installId) =>
      rateLimitedInstalls.contains(installId);
}

/// Whether a turn's stored [parts] record at least one online-source read: a
/// [SentPart] whose state is not [SentState.nothing], or a [SourceUsagePart]
/// with recorded runs (flattened turns).
bool turnReadSources(Iterable<AiPart> parts) {
  for (final p in parts) {
    if (p is SentPart && p.state != SentState.nothing) return true;
    if (p is SourceUsagePart) {
      if (p.sourceRuns > 0 || p.runsByInstall.values.any((n) => n > 0)) {
        return true;
      }
    }
  }
  return false;
}
