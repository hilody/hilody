import '../../../media/domain/library_keys.dart';

/// A stretch of an artist text: [text] as stored, and [ref] the index of the
/// name (in the list given to [splitArtistText]) it is the whole of; null for
/// text between names.
class ArtistSpan {
  const ArtistSpan(this.text, {this.ref});

  final String text;
  final int? ref;

  @override
  bool operator ==(Object other) =>
      other is ArtistSpan && other.text == text && other.ref == ref;

  @override
  int get hashCode => Object.hash(text, ref);

  @override
  String toString() => 'ArtistSpan($ref)';
}

/// Words that join two names in an artist text; around them stands white
/// space.
const _joiners = r'(?:&|\+|/|\||x|and|with|vs\.?|feat\.?|ft\.?|featuring|và)';

/// What may stand right before a name: the start of the text, a comma, a
/// semicolon (also the ideographic, Arabic and full-width ones, a middle dot,
/// a bullet, a full-width `＆`) or an opening bracket (white space after it
/// allowed), or a joiner word between spaces.
final _beforeName = RegExp(
  '(?:^\\s*|[,;、،·•，；＆(\\[]\\s*|[\\s(\\[]$_joiners\\s+)\$',
  caseSensitive: false,
);

/// What may stand right after a name: the end of the text, a comma, a
/// semicolon (the same signs as before a name) or a closing bracket (white
/// space before it allowed), or a joiner word between spaces.
final _afterName = RegExp(
  '^(?:\\s*\$|\\s*[,;、،·•，；＆)\\]]|\\s+$_joiners\\s)',
  caseSensitive: false,
);

bool _isWhole(String text, int start, int end) =>
    _beforeName.hasMatch(text.substring(0, start)) &&
    _afterName.hasMatch(text.substring(end));

/// As [_isWhole] for a name with an opening bracket after it: "Binz (feat. X)".
bool _isBracketed(String text, int start, int end) =>
    _beforeName.hasMatch(text.substring(0, start)) &&
    _openBracket.matchAsPrefix(text, end) != null;

final _openBracket = RegExp(r'\s*[(\[]');

/// Cuts [text] (`tracks.artist`: every artist in one text) into spans, naming
/// the spans that are the whole of one of [names], the stored artists in
/// order.
///
/// A name counts only where it stands as a whole name: the text before and
/// after it is a separator (see above), so "Queen" is not found inside
/// "Queensrÿche" nor in "Queen Latifah". Names are taken in order, each from
/// the end of the previous one, so two artists with one name get one span
/// each, and a name holding ", " or " & " is found whole. Text between names,
/// and the names of artists with no stored id, stay as plain spans, unchanged:
/// the spans always join back to [text].
///
/// When a name is not found at all (the text changed under it), nothing is
/// linked: one plain span holds the whole [text]. An empty [text] has none.
List<ArtistSpan> splitArtistText(String text, List<String> names) {
  if (text.isEmpty) return const [];
  final plain = [ArtistSpan(text)];
  final spans = <ArtistSpan>[];
  var cursor = 0;
  for (var k = 0; k < names.length; k++) {
    final name = names[k];
    if (name.isEmpty) return plain;
    var at = text.indexOf(name, cursor);
    while (at >= 0 && !_isWhole(text, at, at + name.length)) {
      at = text.indexOf(name, at + 1);
    }
    if (at < 0) return plain;
    if (at > cursor) spans.add(ArtistSpan(text.substring(cursor, at)));
    spans.add(ArtistSpan(name, ref: k));
    cursor = at + name.length;
  }
  if (cursor < text.length) spans.add(ArtistSpan(text.substring(cursor)));
  return spans;
}

/// Cuts an edited credit [text] into spans; [ArtistSpan.ref] is the index of
/// the [plugin] name a span still stands for. [shows] are the names the
/// library split [text] into.
///
/// A plugin name still standing whole in [text] keeps its artist: plugins join
/// names with ", ", on which the library does not split. What is left are the
/// new names, taken as the library split them, else also cut at commas. They
/// take the other artists in order, only when there are as many of each.
List<ArtistSpan> splitEditedArtists(
  String text,
  List<String> shows,
  List<String> plugin,
) {
  if (text.isEmpty) return const [];
  final linked = <_Link>[];
  // Longest first, so a shorter name never breaks a longer one.
  final byLength = [for (var k = 0; k < plugin.length; k++) k]
    ..sort((a, b) => plugin[b].length.compareTo(plugin[a].length));
  for (final k in byLength) {
    if (plugin[k].isEmpty) continue;
    final name = RegExp(RegExp.escape(plugin[k]), caseSensitive: false);
    for (var at = 0; at < text.length; at++) {
      final end = name.matchAsPrefix(text, at)?.end;
      if (end == null ||
          !(_isWhole(text, at, end) || _isBracketed(text, at, end))) {
        continue;
      }
      if (linked.any((l) => at < l.end && l.start < end)) continue;
      linked.add((start: at, end: end, ref: k));
      break;
    }
  }

  final fresh = <_Range>[];
  var at = 0;
  for (final s in splitArtistText(text, shows)) {
    final start = at;
    at += s.text.length;
    if (s.ref != null) fresh.addAll(_uncut(text, start, at, linked));
  }
  final left = [
    for (var k = 0; k < plugin.length; k++)
      if (!linked.any((l) => l.ref == k)) k,
  ];
  var added = _match(text, fresh, left, plugin);
  if (!added.complete) {
    final cut = _match(
      text,
      [for (final r in fresh) ..._atCommas(text, r)],
      left,
      plugin,
    );
    if (cut.complete) added = cut;
  }

  final spans = <ArtistSpan>[];
  var cursor = 0;
  for (final l in [
    ...linked,
    ...added.links,
  ]..sort((a, b) => a.start.compareTo(b.start))) {
    if (l.start > cursor) {
      spans.add(ArtistSpan(text.substring(cursor, l.start)));
    }
    spans.add(ArtistSpan(text.substring(l.start, l.end), ref: l.ref));
    cursor = l.end;
  }
  if (cursor < text.length) spans.add(ArtistSpan(text.substring(cursor)));
  return spans;
}

typedef _Range = ({int start, int end});
typedef _Link = ({int start, int end, int ref});

/// What a taken name leaves at the start of the text after it: a joiner word,
/// also inside an opening bracket, and separators.
final _cutHead = RegExp(
  '^(?:\\s+$_joiners(?=\\s)|\\s*[(\\[]\\s*(?:feat\\.?|ft\\.?|featuring|with)(?=\\s))?'
  '[\\s,;、،·•，；＆(\\[)\\]]*',
  caseSensitive: false,
);
final _separator = RegExp(r'[\s,;、،·•，；＆(\[]');
final _lastJoiner = RegExp('\\s$_joiners\$', caseSensitive: false);

/// Where [part] ends without the separators, joiner words and unopened closing
/// bracket at its end.
int _cutTail(String part) {
  var end = part.length;
  while (end > 0) {
    final last = part[end - 1];
    if (_separator.hasMatch(last)) {
      end--;
      if (last.trim().isNotEmpty) continue;
      // A joiner stands between spaces; the longest one has nine letters.
      final m = _lastJoiner.firstMatch(
        part.substring(end > 10 ? end - 10 : 0, end),
      );
      if (m != null) end -= m[0]!.length;
    } else if ((last == ')' && !part.contains('(')) ||
        (last == ']' && !part.contains('['))) {
      end--;
    } else {
      break;
    }
  }
  return end;
}

final _comma = RegExp('\\s*[,，、،]\\s*');

/// The parts of a library name from [start] to [end] that no [linked] plugin
/// name covers.
Iterable<_Range> _uncut(
  String text,
  int start,
  int end,
  List<_Link> linked,
) sync* {
  final cuts = [
    for (final l in linked)
      if (l.start < end && start < l.end) l,
  ]..sort((a, b) => a.start.compareTo(b.start));
  if (cuts.isEmpty) {
    yield (start: start, end: end);
    return;
  }
  var from = start;
  for (final (to, next) in [
    for (final c in cuts) (c.start, c.end),
    (end, end),
  ]) {
    if (to > from) {
      final at = from + _cutHead.matchAsPrefix(text.substring(from, to))!.end;
      final part = text.substring(at, to);
      final end = at + _cutTail(part);
      if (end > at) yield (start: at, end: end);
    }
    from = next;
  }
}

Iterable<_Range> _atCommas(String text, _Range range) sync* {
  var from = range.start;
  for (final m in _comma.allMatches(text.substring(0, range.end), from)) {
    if (m.start > from) yield (start: from, end: m.start);
    from = m.end;
  }
  if (from < range.end) yield (start: from, end: range.end);
}

/// Links the new [names] to the plugin artists still [left]: a name equal to a
/// plugin name keeps that artist, the others take the rest in order when the
/// counts are equal ([complete]).
({List<_Link> links, bool complete}) _match(
  String text,
  List<_Range> names,
  List<int> left,
  List<String> plugin,
) {
  final free = [...left];
  final links = <_Link>[];
  final unmatched = <_Range>[];
  for (final r in names) {
    final key = groupKey(text.substring(r.start, r.end));
    final at = free.indexWhere((k) => groupKey(plugin[k]) == key);
    if (at < 0) {
      unmatched.add(r);
    } else {
      links.add((start: r.start, end: r.end, ref: free.removeAt(at)));
    }
  }
  final complete = unmatched.length == free.length;
  if (complete) {
    for (var j = 0; j < free.length; j++) {
      links.add((
        start: unmatched[j].start,
        end: unmatched[j].end,
        ref: free[j],
      ));
    }
  }
  return (links: links, complete: complete);
}
