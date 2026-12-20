/// Shared control-character and bidirectional-override patterns used when
/// cleaning untrusted text (manifests, plugin outputs, font labels, M3U names).
///
/// Two tiers exist on purpose:
/// - [unsafeControlAndBidiChars] / [unsafeControlAndBidiKeepNewlineTab] strip
///   C0/C1 controls (`\p{Cc}`), bidi marks/overrides/isolates, and Unicode
///   line/paragraph separators while keeping ZWJ/ZWNJ intact for emoji and
///   complex scripts.
/// - [unsafeFormatChars] / [unsafeFormatCharsKeepNewline] additionally strip
///   all Unicode format characters (`\p{Cf}`), including zero-width spaces and
///   BOMs, for strict metadata labels such as plugin manifests.
library;

/// C0/C1 control characters, bidi direction marks/overrides/isolates, and
/// Unicode line/paragraph separators.
final unsafeControlAndBidiChars = RegExp(
  r'[\p{Cc}\u061C\u200E\u200F\u2028\u2029\u202A-\u202E\u2066-\u2069]',
  unicode: true,
);

/// Same as [unsafeControlAndBidiChars], except `\n` and `\t` are preserved for
/// multiline text such as lyrics.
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

/// Normalizes `\r\n` and lone `\r` line endings to `\n`, then strips control
/// and bidi-override characters other than `\n` and `\t`.
String stripUnsafeMultilineText(String raw) => raw
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .replaceAll(unsafeControlAndBidiKeepNewlineTab, '');
