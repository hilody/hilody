import '../../../foundation/text/unsafe_text.dart';

/// [text] without characters that could spoof or break a dialog, trimmed.
/// Lengths in the plugin rules count Unicode code points (`runes`).
String cleanText(String text, {bool keepNewlines = false}) => text
    .replaceAll(
      keepNewlines ? unsafeFormatCharsKeepNewline : unsafeFormatChars,
      '',
    )
    .trim();

/// [text] with unwanted characters shown as `?` and cut to [maxRunes] code
/// points, for echoing attacker-controlled text in a problem detail.
String limitText(String text, int maxRunes) {
  final cleaned = text.replaceAll(unsafeFormatChars, '?');
  if (cleaned.runes.length <= maxRunes) return cleaned;
  return String.fromCharCodes(cleaned.runes.take(maxRunes));
}
