import 'dart:convert';

import '../../../foundation/text/unsafe_text.dart';
import 'lyrics_candidate.dart';

/// Most results one `search` answer may carry; the rest is dropped.
const maxProviderResults = 20;

/// Longest result id, in characters.
const maxRemoteIdLength = 256;

/// Longest title, artist or album, in code points.
const maxLabelLength = 512;

/// Largest lyrics text, in UTF-8 bytes. A larger text is refused.
const maxLyricsTextBytes = 1024 * 1024;

/// Largest romanized lyrics text, in UTF-8 bytes.
const maxRomanizedBytes = 512 * 1024;

/// Largest serialized ruby payload, in UTF-8 bytes.
const maxRubyBytes = 512 * 1024;

/// A duration of this much or more is not believed: the result has none.
const maxCandidateDuration = Duration(hours: 24);

/// The data a plugin script returned does not have the documented shape.
/// [reason] is runtime-made text naming the field, never a script value, so
/// it is safe to log (pass it to `PluginRunner.reportRejectedOutput`).
class PluginOutputException implements Exception {
  const PluginOutputException(this.reason, {this.dropped = const []});

  final String reason;

  /// The per-item reasons collected before the output was refused.
  final List<String> dropped;

  @override
  String toString() => 'PluginOutputException($reason)';
}

/// What `search` returned: the usable [candidates] and one numbered reason per
/// item that was left out.
class SearchRead {
  const SearchRead(this.candidates, this.dropped);

  final List<LyricsCandidate> candidates;

  /// Like `result #4: "artist" must be a non-empty string` (numbered from 1).
  final List<String> dropped;

  /// One line for the run log: how many were dropped and the first reasons;
  /// null when nothing was dropped.
  String? get rejectionSummary => dropped.isEmpty
      ? null
      : '${dropped.length} dropped: ${dropped.take(3).join('; ')}';
}

// C0/C1 controls except \n and \t, bidi marks/overrides/isolates, and Unicode
// line/paragraph separators.
final unsafeTextChars = unsafeControlAndBidiKeepNewlineTab;

/// Decodes the JSON [json] of a plugin output; a text that is not JSON throws
/// [PluginOutputException].
Object? decodePluginOutput(String json) {
  try {
    return jsonDecode(json);
  } on FormatException {
    throw const PluginOutputException('the output is not valid JSON');
  }
}

/// Whether [text] exceeds [maxBytes] when UTF-8 encoded. Null is never over
/// the limit.
bool exceedsUtf8ByteLimit(String? text, int maxBytes) {
  if (text == null) return false;
  // A UTF-16 unit is at least one byte, and at most three.
  if (text.length > maxBytes) return true;
  if (text.length * 3 <= maxBytes) return false;
  return utf8.encode(text).length > maxBytes;
}

/// Whether [text] is over [maxLyricsTextBytes] in UTF-8 bytes.
bool lyricsTextTooLarge(String? text) =>
    exceedsUtf8ByteLimit(text, maxLyricsTextBytes);

/// Whether [text] is over [maxRomanizedBytes] in UTF-8 bytes.
bool romanizedTextTooLarge(String? text) =>
    exceedsUtf8ByteLimit(text, maxRomanizedBytes);

/// Whether [text] is over [maxRubyBytes] in UTF-8 bytes.
bool rubyPayloadTooLarge(String? text) =>
    exceedsUtf8ByteLimit(text, maxRubyBytes);
