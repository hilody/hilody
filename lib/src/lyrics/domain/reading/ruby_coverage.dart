import '../../../text/domain/reading_script.dart';
import '../../../text/domain/ruby_span.dart';

/// Whether [line] holds any Han character.
bool containsHan(String line) => line.runes.any(isHanCodePoint);

/// Whether every Han character of [shown] lies under a span of [ruby], which
/// is sorted and does not overlap (`sanitizeRubySpans`).
bool allHanCoveredByRuby(String shown, List<RubySpan> ruby) {
  if (ruby.isEmpty) return !containsHan(shown);
  var offset = 0;
  var next = 0;
  for (final rune in shown.runes) {
    final len = rune > 0xFFFF ? 2 : 1;
    if (isHanCodePoint(rune)) {
      while (next < ruby.length && ruby[next].end < offset + len) {
        next++;
      }
      if (next == ruby.length || ruby[next].start > offset) return false;
    }
    offset += len;
  }
  return true;
}
