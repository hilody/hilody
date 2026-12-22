import '../../../text/domain/reading_script.dart';
import '../../../text/domain/ruby_span.dart';

/// Whether [line] holds any Han character.
bool containsHan(String line) => line.runes.any(isHanCodePoint);

/// Whether every Han character of [shown] lies under a span of [ruby].
bool allHanCoveredByRuby(String shown, List<RubySpan> ruby) {
  if (ruby.isEmpty) return !containsHan(shown);
  var offset = 0;
  for (final rune in shown.runes) {
    final len = rune > 0xFFFF ? 2 : 1;
    if (isHanCodePoint(rune)) {
      final covered = ruby.any(
        (span) => span.start <= offset && offset + len <= span.end,
      );
      if (!covered) return false;
    }
    offset += len;
  }
  return true;
}
