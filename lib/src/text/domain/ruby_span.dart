/// One phonetic annotation above a slice `[start, end)` of displayed text.
///
/// [start] and [end] are UTF-16 code-unit offsets into `displayText ?? line.text`
/// (the shown string of the line), never splitting a UTF-16 surrogate pair.
class RubySpan {
  const RubySpan({required this.start, required this.end, required this.text});

  final int start;
  final int end;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is RubySpan &&
      other.start == start &&
      other.end == end &&
      other.text == text;

  @override
  int get hashCode => Object.hash(start, end, text);

  @override
  String toString() => 'RubySpan($start..$end, $text)';
}

/// Whether [offset] is a valid UTF-16 code-point boundary within [text]
/// (`0 <= offset <= text.length` and not between a lead and trail surrogate).
bool isUtf16Boundary(String text, int offset) {
  if (offset < 0 || offset > text.length) return false;
  if (offset == 0 || offset == text.length) return true;
  final prev = text.codeUnitAt(offset - 1);
  final curr = text.codeUnitAt(offset);
  return !(prev >= 0xD800 &&
      prev <= 0xDBFF &&
      curr >= 0xDC00 &&
      curr <= 0xDFFF);
}

/// Returns an unmodifiable copy of [spans] when every span obeys the ruby
/// invariants for [text] (within bounds, `start < end`, non-empty [RubySpan.text],
/// sorted, non-overlapping, and on UTF-16 surrogate boundaries).
///
/// If any span violates an invariant, returns an empty list without throwing
/// (drops ruby for the whole line).
List<RubySpan> sanitizeRubySpans(List<RubySpan> spans, String text) {
  if (spans.isEmpty) return const [];
  var prevEnd = 0;
  for (final span in spans) {
    if (span.start < prevEnd ||
        span.end <= span.start ||
        span.end > text.length ||
        span.text.trim().isEmpty ||
        !isUtf16Boundary(text, span.start) ||
        !isUtf16Boundary(text, span.end)) {
      return const [];
    }
    prevEnd = span.end;
  }
  return List<RubySpan>.unmodifiable(spans);
}
