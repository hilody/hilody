import 'package:collection/collection.dart';

import 'reading_script.dart';
import 'ruby_span.dart';

/// Result of extracting inline bracketed kana readings (e.g. `夜空（よぞら）`)
/// from a lyrics line (T10).
///
/// Every index in [ruby], [sourceToShown], and [shownToSource] is a UTF-16
/// code-unit offset.
class InlineReadingsResult {
  const InlineReadingsResult({
    required this.shown,
    required this.ruby,
    required this.sourceToShown,
    required this.shownToSource,
  });

  /// Displayed line text with recognized inline readings removed.
  final String shown;

  /// Extracted ruby spans covering the immediately preceding Han runs,
  /// indexed on [shown].
  final List<RubySpan> ruby;

  /// Maps every UTF-16 offset `0..source.length` to its offset in [shown].
  /// Offsets inside a stripped bracket map to the end of the preceding Han run.
  final List<int> sourceToShown;

  /// Maps every UTF-16 offset `0..shown.length` to its offset in `source`.
  final List<int> shownToSource;

  /// Whether any inline reading was stripped from the source line.
  bool get hasInlineReadings => ruby.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is InlineReadingsResult &&
      other.shown == shown &&
      const ListEquality<RubySpan>().equals(other.ruby, ruby) &&
      const ListEquality<int>().equals(other.sourceToShown, sourceToShown) &&
      const ListEquality<int>().equals(other.shownToSource, shownToSource);

  @override
  int get hashCode => Object.hash(
    shown,
    const ListEquality<RubySpan>().hash(ruby),
    const ListEquality<int>().hash(sourceToShown),
    const ListEquality<int>().hash(shownToSource),
  );

  @override
  String toString() =>
      'InlineReadingsResult(shown: $shown, ruby: ${ruby.length})';
}

const int _openAscii = 0x0028; // (
const int _closeAscii = 0x0029; // )
const int _openFull = 0xFF08; // （
const int _closeFull = 0xFF09; // ）

/// Extracts inline bracketed kana readings (`(...)` and `（...）`) that appear
/// immediately after a Han run in [text] (T10).
///
/// Only brackets at top level (not nested), with a matching closing bracket and
/// non-empty all-kana content, are stripped and converted into [RubySpan]s.
/// Any other bracketed text is preserved verbatim.
///
/// Known limitation (T10): ruby attaches only to the immediately preceding
/// contiguous Han run, so words with intervening okurigana such as
/// `思い出（おもいで）` attach the ruby span to `出` alone rather than the whole
/// compound.
InlineReadingsResult inlineReadings(String text) {
  final buffer = StringBuffer();
  final ruby = <RubySpan>[];
  final sourceToShown = List<int>.filled(text.length + 1, 0);
  final shownToSource = <int>[];

  var srcPos = 0;
  var shownPos = 0;
  var hanRunStart = -1;
  var parenDepth = 0;

  while (srcPos < text.length) {
    final unit = text.codeUnitAt(srcPos);
    final isOpen = unit == _openAscii || unit == _openFull;
    final isClose = unit == _closeAscii || unit == _closeFull;

    if (isOpen && parenDepth == 0 && hanRunStart != -1) {
      final expectedClose = unit == _openAscii ? _closeAscii : _closeFull;
      final closeIdx = _matchKanaBracket(text, srcPos, expectedClose);
      if (closeIdx != -1) {
        final reading = text.substring(srcPos + 1, closeIdx);
        ruby.add(RubySpan(start: hanRunStart, end: shownPos, text: reading));
        for (var i = srcPos; i <= closeIdx; i++) {
          sourceToShown[i] = shownPos;
        }
        srcPos = closeIdx + 1;
        hanRunStart = -1;
        continue;
      }
    }

    final int rune;
    final int unitLen;
    if (unit >= 0xD800 &&
        unit <= 0xDBFF &&
        srcPos + 1 < text.length &&
        text.codeUnitAt(srcPos + 1) >= 0xDC00 &&
        text.codeUnitAt(srcPos + 1) <= 0xDFFF) {
      final trail = text.codeUnitAt(srcPos + 1);
      rune = 0x10000 + ((unit - 0xD800) << 10) + (trail - 0xDC00);
      unitLen = 2;
    } else {
      rune = unit;
      unitLen = 1;
    }

    if (isOpen) {
      parenDepth++;
      hanRunStart = -1;
    } else if (isClose) {
      if (parenDepth > 0) parenDepth--;
      hanRunStart = -1;
    } else if (parenDepth == 0 && isHanCodePoint(rune)) {
      if (hanRunStart == -1) {
        hanRunStart = shownPos;
      }
    } else {
      hanRunStart = -1;
    }

    for (var k = 0; k < unitLen; k++) {
      sourceToShown[srcPos + k] = shownPos + k;
      shownToSource.add(srcPos + k);
    }
    buffer.write(text.substring(srcPos, srcPos + unitLen));
    srcPos += unitLen;
    shownPos += unitLen;
  }

  sourceToShown[text.length] = shownPos;
  shownToSource.add(text.length);

  final shown = buffer.toString();
  return InlineReadingsResult(
    shown: shown,
    ruby: sanitizeRubySpans(ruby, shown),
    sourceToShown: List<int>.unmodifiable(sourceToShown),
    shownToSource: List<int>.unmodifiable(shownToSource),
  );
}

/// Returns the UTF-16 index of [expectedClose] if `text[openIdx..closeIdx]` is
/// a non-nested, non-empty, all-kana bracketed reading (accepting combining
/// voiced/semi-voiced marks `U+3099`/`U+309A` immediately after kana without
/// normalizing [text]); otherwise `-1`.
int _matchKanaBracket(String text, int openIdx, int expectedClose) {
  var pos = openIdx + 1;
  var kanaCount = 0;
  var prevWasKana = false;

  while (pos < text.length) {
    final unit = text.codeUnitAt(pos);
    if (unit == expectedClose) {
      return kanaCount > 0 ? pos : -1;
    }
    if (unit == _openAscii ||
        unit == _openFull ||
        unit == _closeAscii ||
        unit == _closeFull) {
      return -1;
    }

    final int rune;
    final int unitLen;
    if (unit >= 0xD800 &&
        unit <= 0xDBFF &&
        pos + 1 < text.length &&
        text.codeUnitAt(pos + 1) >= 0xDC00 &&
        text.codeUnitAt(pos + 1) <= 0xDFFF) {
      final trail = text.codeUnitAt(pos + 1);
      rune = 0x10000 + ((unit - 0xD800) << 10) + (trail - 0xDC00);
      unitLen = 2;
    } else {
      rune = unit;
      unitLen = 1;
    }

    if (isKanaCodePoint(rune)) {
      kanaCount++;
      prevWasKana = true;
    } else if (prevWasKana && isKanaCombiningVoiceMark(rune)) {
      prevWasKana = false;
    } else {
      return -1;
    }
    pos += unitLen;
  }

  return -1;
}
