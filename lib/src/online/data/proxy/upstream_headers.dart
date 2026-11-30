final _contentRange = RegExp(r'^bytes\s+(\d{1,15})-(\d{1,15})/(\d{1,15}|\*)$');
final _unsatisfied = RegExp(r'^bytes\s+\*/(\d{1,15})$');

/// The parts of a `206` answer's `Content-Range: bytes start-end/total`;
/// `total` is null for `*`. Null when [value] does not have that shape or its
/// ends are out of order.
({int start, int end, int? total})? parseContentRange(String? value) {
  if (value == null) return null;
  final match = _contentRange.firstMatch(value.trim());
  if (match == null) return null;
  final start = int.parse(match.group(1)!);
  final end = int.parse(match.group(2)!);
  final total = int.tryParse(match.group(3)!);
  if (end < start || (total != null && end >= total)) return null;
  return (start: start, end: end, total: total);
}

/// The total of a `416` answer's `Content-Range: bytes */total`, or null.
int? unsatisfiedRangeTotal(String? value) {
  if (value == null) return null;
  final match = _unsatisfied.firstMatch(value.trim());
  return match == null ? null : int.parse(match.group(1)!);
}
