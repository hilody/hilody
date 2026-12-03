/// `m:ss`, or `h:mm:ss` from one hour. A negative [d] reads `0:00`.
///
/// Whole seconds are dropped (floor), so a position never runs ahead of the
/// audio. A countdown passes [roundUp] to count a started second as a whole
/// one: it never reads `0:00` while time is still left.
String formatClock(Duration d, {bool roundUp = false}) {
  // Clamp before rounding: rounding a negative value up would wrap around.
  final ms = d.isNegative ? 0 : d.inMilliseconds;
  final total = roundUp ? (ms + 999) ~/ 1000 : ms ~/ 1000;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  // reuse-ok: clock-text: formatClock itself
  final ss = (total % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
}
