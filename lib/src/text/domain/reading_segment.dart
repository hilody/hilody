import 'ruby_span.dart';

/// Alignment between a slice `[srcStart, srcEnd)` of the displayed source line
/// and `[readStart, readEnd)` of the romanized reading line.
///
/// Offsets are UTF-16 code-unit indices into `displayText ?? line.text` and
/// `LineReading.text` respectively.
class ReadingSegment {
  const ReadingSegment({
    required this.srcStart,
    required this.srcEnd,
    required this.readStart,
    required this.readEnd,
  });

  final int srcStart;
  final int srcEnd;
  final int readStart;
  final int readEnd;

  @override
  bool operator ==(Object other) =>
      other is ReadingSegment &&
      other.srcStart == srcStart &&
      other.srcEnd == srcEnd &&
      other.readStart == readStart &&
      other.readEnd == readEnd;

  @override
  int get hashCode => Object.hash(srcStart, srcEnd, readStart, readEnd);

  @override
  String toString() =>
      'ReadingSegment(src:$srcStart..$srcEnd, read:$readStart..$readEnd)';
}

/// Returns an unmodifiable copy of [segments] when every segment lies within
/// UTF-16 surrogate boundaries of [shownText] and [readingText] and source
/// ranges are sorted and non-overlapping. Otherwise returns an empty list
/// without throwing.
List<ReadingSegment> sanitizeReadingSegments(
  List<ReadingSegment> segments,
  String shownText,
  String? readingText,
) {
  if (segments.isEmpty) return const [];
  if (readingText == null || readingText.isEmpty) return const [];
  var prevSrcEnd = 0;
  for (final seg in segments) {
    if (seg.srcStart < prevSrcEnd ||
        seg.srcEnd <= seg.srcStart ||
        seg.srcEnd > shownText.length ||
        seg.readStart < 0 ||
        seg.readEnd <= seg.readStart ||
        seg.readEnd > readingText.length ||
        !isUtf16Boundary(shownText, seg.srcStart) ||
        !isUtf16Boundary(shownText, seg.srcEnd) ||
        !isUtf16Boundary(readingText, seg.readStart) ||
        !isUtf16Boundary(readingText, seg.readEnd)) {
      return const [];
    }
    prevSrcEnd = seg.srcEnd;
  }
  return List<ReadingSegment>.unmodifiable(segments);
}
