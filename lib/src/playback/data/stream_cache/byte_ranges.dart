/// The half-open byte span `[start, end)`.
typedef ByteRange = (int start, int end);

/// The spans of a file that are present: sorted, merged, none empty.
class ByteRanges {
  ByteRanges([Iterable<ByteRange> ranges = const []]) {
    for (final (start, end) in ranges) {
      add(start, end);
    }
  }

  final _ranges = <ByteRange>[];
  var _length = 0;

  List<ByteRange> get ranges => List.unmodifiable(_ranges);

  /// How many bytes are present.
  int get length => _length;

  /// One past the last present byte.
  int get end => _ranges.isEmpty ? 0 : _ranges.last.$2;

  void add(int start, int end) {
    if (end <= start) return;
    var from = start;
    var to = end;
    var at = 0;
    while (at < _ranges.length && _ranges[at].$2 < from) {
      at++;
    }
    while (at < _ranges.length && _ranges[at].$1 <= to) {
      final (s, e) = _ranges.removeAt(at);
      _length -= e - s;
      if (s < from) from = s;
      if (e > to) to = e;
    }
    _ranges.insert(at, (from, to));
    _length += to - from;
  }

  /// The parts of `[start, end)` that are not present.
  List<ByteRange> missing(int start, int end) {
    final out = <ByteRange>[];
    var from = start;
    for (final (s, e) in _ranges) {
      if (e <= from) continue;
      if (s >= end) break;
      if (s > from) out.add((from, s));
      from = e;
    }
    if (from < end) out.add((from, end));
    return out;
  }

  /// Where the present run holding [offset] stops; null when that byte is
  /// not present.
  int? availableEnd(int offset) {
    for (final (s, e) in _ranges) {
      if (offset < s) break;
      if (offset < e) return e;
    }
    return null;
  }

  /// Where the first run beginning after [offset] starts, or null.
  int? nextStart(int offset) {
    for (final (s, _) in _ranges) {
      if (s > offset) return s;
    }
    return null;
  }

  /// Whether every byte of a file of [total] bytes is present.
  bool covers(int total) => total > 0 && (availableEnd(0) ?? 0) >= total;
}
