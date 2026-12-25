/// A word-time tag of enhanced LRC: `<mm:ss>`, `<mm:ss.f>` .. `<mm:ss.fff>`,
/// `<mm:ss:ff>`. Anything else in angle brackets stays text.
final _wordTag = RegExp(r'<(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?>');

/// Milliseconds of a `mm`, `ss`, fraction tag group (one fraction digit is
/// tenths, two hundredths, three milliseconds).
Duration lrcTimeOf(String minutes, String seconds, String? fraction) {
  final ms = fraction == null
      ? 0
      : int.parse(fraction) * const [100, 10, 1][fraction.length - 1];
  return Duration(
    minutes: int.parse(minutes),
    seconds: int.parse(seconds),
    milliseconds: ms,
  );
}

/// Whether [rest] holds a word tag (cheap test before splitting).
bool hasWordTags(String rest) => rest.contains('<') && _wordTag.hasMatch(rest);

/// [rest] without its word tags.
String stripWordTags(String rest) => rest.replaceAll(_wordTag, '');

/// [rest] cut at its word tags: each tag's time with the text up to the next
/// one, empty pieces included. The text before the first tag comes first, at
/// [lineTime]. Times are as written; the parser applies `[offset:]` later.
List<(Duration, String)> splitWordTags(
  String rest, {
  required Duration lineTime,
}) {
  final pieces = <(Duration, String)>[];
  var start = lineTime;
  var from = 0;
  for (final m in _wordTag.allMatches(rest)) {
    pieces.add((start, rest.substring(from, m.start)));
    start = lrcTimeOf(m.group(1)!, m.group(2)!, m.group(3));
    from = m.end;
  }
  pieces.add((start, rest.substring(from)));
  return pieces;
}
