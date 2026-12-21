/// Shared control-character and bidirectional-override patterns used when
/// cleaning untrusted text (manifests, plugin outputs, font labels, M3U names).
///
/// Three tiers exist on purpose:
/// - [unsafeLyricsControlAndBidi] strips C0 controls (except `\n`/`\t`) plus DEL and
///   bidi overrides/embeddings/isolates (`\u202A-\u202E`, `\u2066-\u2069`)
///   while preserving benign direction marks (`\u200E` LRM, `\u200F` RLM,
///   `\u061C` ALM) needed by Arabic/Hebrew lyrics as well as ZWJ/ZWNJ.
/// - [unsafeControlAndBidiChars] / [unsafeControlAndBidiKeepNewlineTab] are the
///   stricter filter for readings, font labels, and M3U names: they also strip C1 and
///   direction marks (`\u061C`, `\u200E`, `\u200F`) and Unicode line/paragraph
///   separators while keeping ZWJ/ZWNJ intact.
/// - [unsafeFormatChars] / [unsafeFormatCharsKeepNewline] additionally strip
///   all Unicode format characters (`\p{Cf}`), including zero-width spaces and
///   BOMs, for strict metadata labels such as plugin manifests.
library;

/// C0 control characters (except `\n` and `\t`) plus DEL and bidi
/// overrides/embeddings/isolates for lyrics text. Preserves LRM/RLM/ALM
/// (`\u200E`, `\u200F`, `\u061C`) and ZWJ/ZWNJ.
final unsafeLyricsControlAndBidi = RegExp(
  r'[\u0000-\u0008\u000B-\u001F\u007F\u202A-\u202E\u2066-\u2069]',
);

/// C0/C1 control characters, bidi direction marks/overrides/isolates, and
/// Unicode line/paragraph separators.
final unsafeControlAndBidiChars = RegExp(
  r'[\p{Cc}\u061C\u200E\u200F\u2028\u2029\u202A-\u202E\u2066-\u2069]',
  unicode: true,
);

/// Same as [unsafeControlAndBidiChars], except `\n` and `\t` are preserved for
/// multiline untrusted text such as plugin readings.
final unsafeControlAndBidiKeepNewlineTab = RegExp(
  r'(?![\n\t])\p{Cc}|[\u061C\u200E\u200F\u2028\u2029\u202A-\u202E\u2066-\u2069]',
  unicode: true,
);

/// Control characters (`Cc`), all format characters (`Cf`: bidi overrides and
/// isolates, zero-width characters, BOM), and line/paragraph separators.
final unsafeFormatChars = RegExp(r'[\p{Cc}\p{Cf}\u2028\u2029]', unicode: true);

/// Same as [unsafeFormatChars], except `\n` is preserved.
final unsafeFormatCharsKeepNewline = RegExp(
  r'(?!\n)\p{Cc}|[\p{Cf}\u2028\u2029]',
  unicode: true,
);

/// Normalizes `\r\n`, lone `\r`, and Unicode line/paragraph separators
/// (`\u2028`, `\u2029`) to `\n`, then strips C0 control characters (except
/// `\n` and `\t`) plus DEL and bidi overrides/embeddings/isolates while keeping
/// LRM/RLM/ALM for RTL lyrics.
String stripUnsafeLyricsText(String raw) => raw
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .replaceAll('\u2028', '\n')
    .replaceAll('\u2029', '\n')
    .replaceAll(unsafeLyricsControlAndBidi, '');

/// Strict multiline cleaner for untrusted readings (`romanized`): normalizes
/// `\r\n`, lone `\r`, `\u2028`, and `\u2029` to `\n`, then strips C0/C1
/// controls (except `\n` and `\t`) and all bidi direction marks, overrides,
/// and isolates.
String stripUnsafeReadingMultilineText(String raw) => raw
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .replaceAll('\u2028', '\n')
    .replaceAll('\u2029', '\n')
    .replaceAll(unsafeControlAndBidiKeepNewlineTab, '');

/// Whether [text] contains an unpaired UTF-16 lead (`0xD800..0xDBFF`) or trail
/// (`0xDC00..0xDFFF`) surrogate code unit.
bool hasUnpairedSurrogate(String text) {
  final len = text.length;
  for (var i = 0; i < len; i++) {
    final u = text.codeUnitAt(i);
    if (u >= 0xD800 && u <= 0xDBFF) {
      if (i + 1 >= len) return true;
      final next = text.codeUnitAt(i + 1);
      if (next < 0xDC00 || next > 0xDFFF) return true;
      i++;
    } else if (u >= 0xDC00 && u <= 0xDFFF) {
      return true;
    }
  }
  return false;
}
