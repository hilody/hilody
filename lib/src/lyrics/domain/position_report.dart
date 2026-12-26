// How a player's position report is read while the song runs on between two of
// them; the word clock and the line timer share it.

/// A report further off than this is a jump.
const positionJump = Duration(milliseconds: 300);

/// How far a position runs on without a new report.
const longestAhead = Duration(seconds: 1);

/// Whether the position [at], reported after [before] while [shown] is on
/// screen, must stand until a later report: after a jump, or (with [held]
/// already) until a small step forward shows the song moving again.
/// [running] is whether it was running on when the report came.
bool reportStands({
  required bool held,
  required bool running,
  required Duration before,
  required Duration at,
  required Duration shown,
}) {
  if (held) return at < before || at - before > longestAhead;
  if (running) return (at - shown).abs() > positionJump;
  return (at < before && shown - at > positionJump) ||
      at - before > longestAhead;
}
