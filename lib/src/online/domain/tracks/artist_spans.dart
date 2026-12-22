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
    while (at >= 0 &&
        !(_beforeName.hasMatch(text.substring(0, at)) &&
            _afterName.hasMatch(text.substring(at + name.length)))) {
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

/// Which plugin artist each name of an edited credit still stands for, as an
/// index into [plugin]; null for plain text. A name equal to a plugin name
/// keeps that artist. The other names take the other artists in order, only
/// when there are as many of each.
List<int?> matchEditedArtists(List<String> shows, List<String> plugin) {
  final left = [for (var k = 0; k < plugin.length; k++) k];
  final out = List<int?>.filled(shows.length, null);
  final unmatched = <int>[];
  for (var i = 0; i < shows.length; i++) {
    final key = groupKey(shows[i]);
    final at = left.indexWhere((k) => groupKey(plugin[k]) == key);
    if (at < 0) {
      unmatched.add(i);
    } else {
      out[i] = left.removeAt(at);
    }
  }
  if (unmatched.length == left.length) {
    for (var j = 0; j < left.length; j++) {
      out[unmatched[j]] = left[j];
    }
  }
  return out;
}
