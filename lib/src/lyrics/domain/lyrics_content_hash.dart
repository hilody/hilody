import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'lyrics.dart';

/// Identifies the words of [lines]: lowercase hex sha256 of the non-blank line
/// texts joined with `\n`. Timestamps, gaps and word timings are ignored, so
/// re-timed lyrics of the same words keep their saved translation and a
/// re-timed copy of a rejected online text is recognised.
///
/// This definition is a storage contract in two places: the
/// `lyrics_translations.content_hash` cache key and the rejected online lyrics
/// hashes. Changing it orphans every cached translation and forgets every
/// rejection.
String lyricsContentHash(List<LyricLine> lines) {
  final texts = [
    for (final line in lines)
      if (line.text.trim().isNotEmpty) line.text,
  ];
  return sha256.convert(utf8.encode(texts.join('\n'))).toString();
}
