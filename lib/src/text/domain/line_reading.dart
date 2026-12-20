import 'package:collection/collection.dart';

import 'reading_segment.dart';
import 'ruby_span.dart';

/// Phonetic reading data for a single lyrics line.
///
/// All UTF-16 indices in [ruby] and [segments] address [shownText], i.e.
/// `displayText ?? line.text`. [displayText] is non-null only when inline
/// bracketed readings were stripped from the original line text.
class LineReading {
  const LineReading({
    this.displayText,
    this.ruby = const [],
    this.text,
    this.segments = const [],
  });

  /// Builds a [LineReading] whose [ruby] and [segments] have been validated
  /// against `displayText ?? sourceText`. Any invariant violation drops only
  /// the offending collection without throwing. If [ruby] is empty after
  /// sanitization and [displayText] was set, [displayText] is cleared so the
  /// original [sourceText] (including inline brackets) is shown and [segments]
  /// are dropped, since they were positioned on [displayText].
  factory LineReading.sanitized({
    required String sourceText,
    String? displayText,
    List<RubySpan> ruby = const [],
    String? text,
    List<ReadingSegment> segments = const [],
  }) {
    final target = displayText ?? sourceText;
    final cleanText = (text != null && text.trim().isNotEmpty) ? text : null;
    final cleanRuby = sanitizeRubySpans(ruby, target);
    final droppedDisplay = displayText != null && cleanRuby.isEmpty;
    return LineReading(
      displayText: droppedDisplay ? null : displayText,
      ruby: cleanRuby,
      text: cleanText,
      segments: droppedDisplay
          ? const []
          : sanitizeReadingSegments(segments, target, cleanText),
    );
  }

  /// Shown line text when stripped of inline readings; `null` means show the
  /// original `line.text`.
  final String? displayText;

  /// Phonetic annotations positioned above [shownText].
  final List<RubySpan> ruby;

  /// Full romanized / pinyin line rendered under the lyrics line.
  final String? text;

  /// Token-level alignment between [shownText] and [text].
  final List<ReadingSegment> segments;

  /// The text actually rendered for this line (`displayText ?? sourceText`).
  String shownText(String sourceText) => displayText ?? sourceText;

  bool get hasRuby => ruby.isNotEmpty;

  bool get hasText => text != null && text!.trim().isNotEmpty;

  bool get isEmpty => !hasRuby && !hasText;

  /// Returns a copy with [ruby] and [segments] verified against
  /// `displayText ?? sourceText`. Invalid ruby spans are dropped (never throws).
  LineReading validatedFor(String sourceText) => LineReading.sanitized(
    sourceText: sourceText,
    displayText: displayText,
    ruby: ruby,
    text: text,
    segments: segments,
  );

  @override
  bool operator ==(Object other) =>
      other is LineReading &&
      other.displayText == displayText &&
      other.text == text &&
      const ListEquality<RubySpan>().equals(other.ruby, ruby) &&
      const ListEquality<ReadingSegment>().equals(other.segments, segments);

  @override
  int get hashCode => Object.hash(
    displayText,
    text,
    const ListEquality<RubySpan>().hash(ruby),
    const ListEquality<ReadingSegment>().hash(segments),
  );

  @override
  String toString() =>
      'LineReading(displayText: $displayText, ruby: ${ruby.length}, '
      'text: $text, segments: ${segments.length})';
}
