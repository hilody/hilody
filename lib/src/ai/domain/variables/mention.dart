import '../conversation/parts.dart';
import '../text/text_sanitizer.dart';

/// The name that always stands for the playing song, and the one for a
/// selection.
const nowPlayingMention = '@nowplaying';
const selectedMention = '@selected';
const mentionMaxChars = 80;

typedef MentionSpan = ({int start, int end, String name});

/// '@' and the chip's name: fixed for the playing song and a selection, else
/// its label.
String mentionBase(ChipPart chip) {
  if (chip.kind == ChipKind.nowPlaying) return nowPlayingMention;
  // A selection's label is only the number of songs of a cut list.
  if (chip.kind == ChipKind.songs) return selectedMention;
  // One brace at most in a row: a name left half edited in the text must not
  // become a `{{variable}}`.
  final label = sanitizeText(chip.label ?? '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'\{+'), '{')
      .trim();
  if (label.isEmpty) return '@${chip.kind.name}';
  if (label.runes.length <= mentionMaxChars) return '@$label';
  return '@${clipRunes(label, mentionMaxChars).trimRight()}…';
}

/// [base], or '[base] (2)', '(3)'… when [taken] has it.
String freeMention(String base, bool Function(String name) taken) {
  var name = base;
  for (var n = 2; taken(name); n++) {
    name = '$base ($n)';
  }
  return name;
}

/// Where [names] stand in [text], longest name first.
List<MentionSpan> findMentions(String text, Iterable<String> names) {
  final longestFirst = names.toSet().toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  // An empty pattern would match everywhere.
  if (longestFirst.isEmpty) return const [];
  final pattern = RegExp(
    '(?<=^|[\\s(\\[{"\'“‘«])'
    '(?:${longestFirst.map(RegExp.escape).join('|')})'
    r'(?![\p{L}\p{N}\p{M}_])',
    unicode: true,
  );
  return [
    for (final m in pattern.allMatches(text))
      (start: m.start, end: m.end, name: m[0]!),
  ];
}

/// The text handed to the engine: each name as a marker it keeps as written.
class MarkedText {
  factory MarkedText(String text, List<String> names) {
    // Longer until the user's own text holds nothing that looks like it.
    var at = '@';
    while (text.contains('{{$at')) {
      at += '@';
    }
    final out = StringBuffer();
    var cursor = 0;
    for (final span in findMentions(text, names)) {
      out
        ..write(text.substring(cursor, span.start))
        ..write('{{$at${names.indexOf(span.name) + 1}}}');
      cursor = span.end;
    }
    out.write(text.substring(cursor));
    return MarkedText._(
      out.toString(),
      List.unmodifiable(names),
      RegExp('\\{\\{$at(\\d+)\\}\\}'),
    );
  }

  const MarkedText._(this.text, this._names, this._marker);

  final String text;
  final List<String> _names;
  final RegExp _marker;

  /// [filled] with the names back in place of the markers (the title).
  String restore(String filled) => filled.replaceAllMapped(_marker, (m) {
    // A filled value may hold a look-alike: left as it is.
    final n = int.tryParse(m[1]!) ?? 0;
    return n >= 1 && n <= _names.length ? _names[n - 1] : m[0]!;
  });

  /// [prepared] with each chip and its data moved to where the text names it.
  /// The chips of [prepared] are in the order of the names. Throws when a chip
  /// came without its data or has no place: nothing is sent short of data.
  List<AiPart> place(List<AiPart> prepared) {
    final pairs = <(ChipPart, DataPart)>[];
    final rest = <AiPart>[];
    for (var i = 0; i < prepared.length; i++) {
      final part = prepared[i];
      final next = i + 1 < prepared.length ? prepared[i + 1] : null;
      if (part is ChipPart && next is DataPart && next.variable == null) {
        pairs.add((part, next));
        i++;
      } else {
        rest.add(part);
      }
    }
    if (pairs.length != _names.length) {
      throw StateError('a mention came back without its data');
    }

    final out = <AiPart>[];
    // Mention index -> the number of the data block that holds its data.
    final placed = <int, int>{};
    var blocks = 0;
    void add(AiPart part) {
      if (part is DataPart) blocks++;
      out.add(part);
    }

    void words(String text) {
      if (text.isNotEmpty) out.add(TextPart(text));
    }

    for (final part in rest) {
      if (part is! TextPart) {
        add(part);
        continue;
      }
      var cursor = 0;
      for (final m in _marker.allMatches(part.text)) {
        words(part.text.substring(cursor, m.start));
        cursor = m.end;
        final index = int.parse(m[1]!) - 1;
        final (chip, data) = pairs[index];
        final first = placed[index];
        if (first == null) add(chip);
        add(
          DataPart(
            source: data.source,
            text: first == null
                ? data.text
                // Counted back: a skill's own data blocks go before these.
                : 'note: the same ${data.source.wire} data as the data block '
                      '${blocks + 1 - first} back from this one',
            display: _names[index],
          ),
        );
        placed[index] ??= blocks;
      }
      words(part.text.substring(cursor));
    }
    if (placed.length != _names.length) {
      throw StateError('a mention has no place in the text');
    }
    return out;
  }
}
