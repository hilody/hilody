/// Cleans text that is untrusted for the model or for the screen: control
/// characters, bidirectional controls, zero-width characters and lone
/// surrogates. Shared by the tool rows, the model-text rules of the write
/// tools and the data fences of the prompt.
///
/// Removed: C0 and C1 controls (also DEL), soft hyphen, Arabic letter mark,
/// Mongolian vowel separator, zero-width space / joiners (U+200B-200D), the
/// bidi marks and overrides (U+200E-200F, U+202A-202E, U+2066-2069), word
/// joiner and invisible operators (U+2060-2064), the byte order mark, and the
/// specials block's interlinear marks. A lone surrogate becomes U+FFFD.
///
/// Also removed: the combining grapheme joiner (U+034F), U+2065, U+206A-206F,
/// the Hangul fillers (U+115F, U+1160, U+3164, U+FFA0), the Khmer inherent
/// vowels (U+17B4-17B5), U+FFF0-FFF8, the shorthand (U+1BCA0-1BCA3) and musical
/// (U+1D173-1D17A) format controls, and U+E0000-E00FF (the tag characters) and
/// U+E01F0-E0FFF. This is a fixed list: other invisible characters, such as
/// U+2800 or those from U+13430, stay.
///
/// A variation selector (U+180B-180D, U+180F, U+FE00-FE0F, U+E0100-E01EF)
/// stays only right after a base character (not white space, a mark, a format
/// character, an ASCII letter or one of `<>/-`, where it could hide a data or
/// skill marker), so at most one per base. A subdivision flag emoji loses its
/// tags and shows as a plain black flag.
///
/// Line breaks (LF, CR, CRLF, NEL, U+2028, U+2029) are kept as one `\n` when
/// [keepLineBreaks] is true (a tab is kept too), otherwise they and tabs
/// become one space.
String sanitizeText(String input, {bool keepLineBreaks = false}) {
  final out = StringBuffer();
  final units = input.codeUnits;
  var i = 0;
  // The last character written, 0 when it cannot take a variation selector.
  var previous = 0;
  while (i < units.length) {
    var u = units[i];
    i++;
    if (u >= 0xD800 && u <= 0xDFFF) {
      if (u <= 0xDBFF &&
          i < units.length &&
          units[i] >= 0xDC00 &&
          units[i] <= 0xDFFF) {
        u = 0x10000 + ((u - 0xD800) << 10) + (units[i] - 0xDC00);
        i++;
      } else {
        u = 0xFFFD;
      }
    }
    if (u == 0x0D) {
      // CRLF is one break.
      if (i < units.length && units[i] == 0x0A) i++;
      _lineBreak(out, keepLineBreaks);
      previous = 0;
    } else if (u == 0x0A || u == 0x85 || u == 0x2028 || u == 0x2029) {
      _lineBreak(out, keepLineBreaks);
      previous = 0;
    } else if (u == 0x09) {
      out.writeCharCode(keepLineBreaks ? 0x09 : 0x20);
      previous = 0;
    } else if (_isVariationSelector(u)) {
      if (previous != 0 && !_notABase.hasMatch(String.fromCharCode(previous))) {
        out.writeCharCode(u);
      }
      previous = 0;
    } else if (!_isRemoved(u)) {
      out.writeCharCode(u);
      previous = u;
    }
  }
  return out.toString();
}

/// ASCII digits, `#` and `*` stay bases: keycap emoji are built on them.
final _notABase = RegExp(r'[\s\p{M}\p{Cf}A-Za-z<>/-]', unicode: true);

bool _isVariationSelector(int u) =>
    (u >= 0x180B && u <= 0x180D) ||
    u == 0x180F ||
    (u >= 0xFE00 && u <= 0xFE0F) ||
    (u >= 0xE0100 && u <= 0xE01EF);

void _lineBreak(StringBuffer out, bool keep) =>
    out.writeCharCode(keep ? 0x0A : 0x20);

bool _isRemoved(int u) =>
    u < 0x20 ||
    (u >= 0x7F && u <= 0x9F) ||
    u == 0xAD ||
    u == 0x034F ||
    u == 0x061C ||
    u == 0x115F ||
    u == 0x1160 ||
    u == 0x17B4 ||
    u == 0x17B5 ||
    u == 0x180E ||
    (u >= 0x200B && u <= 0x200F) ||
    (u >= 0x202A && u <= 0x202E) ||
    (u >= 0x2060 && u <= 0x206F) ||
    u == 0x3164 ||
    u == 0xFEFF ||
    u == 0xFFA0 ||
    (u >= 0xFFF0 && u <= 0xFFFB) ||
    (u >= 0x1BCA0 && u <= 0x1BCA3) ||
    (u >= 0x1D173 && u <= 0x1D17A) ||
    (u >= 0xE0000 && u <= 0xE00FF) ||
    (u >= 0xE01F0 && u <= 0xE0FFF);

/// Cuts [text] to at most [maxRunes] characters (code points), never inside a
/// surrogate pair.
String clipRunes(String text, int maxRunes) {
  if (maxRunes <= 0) return '';
  var count = 0;
  var end = 0;
  for (final r in text.runes) {
    if (count == maxRunes) return text.substring(0, end);
    count++;
    end += r > 0xFFFF ? 2 : 1;
  }
  return text;
}
