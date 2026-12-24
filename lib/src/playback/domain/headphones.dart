import '../../foundation/text/text_fold.dart';
import '../../foundation/text/unsafe_text.dart';
import 'equalizer.dart';

/// Headphones and their corrections, read from AutoEq's `results` folder. All
/// of it is untrusted data.

enum HeadphoneKind {
  inEar('in-ear'),
  overEar('over-ear'),
  earbud('earbud');

  const HeadphoneKind(this.folderWord);

  /// Last word of the folder that holds measurements of this kind.
  final String folderWord;
}

/// One measurement of one headphone model.
class Headphone {
  Headphone({
    required this.name,
    required this.path,
    required this.kind,
    required this.source,
    this.rig,
  }) : folded = foldDiacritics(name);

  final String name;

  /// Decoded segments below `results/`, the last one the headphone's folder.
  final List<String> path;
  final HeadphoneKind kind;

  /// Who measured it.
  final String source;

  /// What it was measured on, only when another entry has the same name, kind
  /// and source; else null.
  final String? rig;

  /// [name] as search compares it.
  final String folded;
}

/// Longest name taken from the list, in characters.
const int _nameMax = 200;

/// Longest line read as an entry; [_indexLine] is quadratic on a hostile one.
const int _lineMax = 1000;

/// [shown] as the screen may draw it. Paths are not cleaned: they make URLs.
String _clean(String shown) => shown.replaceAll(unsafeFormatChars, '').trim();

final RegExp _indexLine = RegExp(
  r'^- \[(.+)\]\(\./(.+)\) by (.+?)(?: on (.+))?$',
);

/// The entries of `INDEX.md`, in its order (AutoEq's preference). A line that
/// is not an entry, or whose path could leave `results/`, is skipped.
List<Headphone> parseHeadphoneIndex(String index) {
  final entries = <(String, List<String>, HeadphoneKind, String, String?)>[];
  final alike = <(String, HeadphoneKind, String), int>{};
  for (final line in index.split('\n')) {
    if (line.length > _lineMax) continue;
    final match = _indexLine.firstMatch(line.trimRight());
    if (match == null) continue;
    final name = _clean(match[1]!);
    if (name.isEmpty || name.length > _nameMax) continue;
    final path = _safeSegments(match[2]!);
    if (path == null) continue;
    final folder = path[path.length - 2].split(' ').last;
    for (final kind in HeadphoneKind.values) {
      if (kind.folderWord != folder) continue;
      final source = _clean(match[3]!);
      if (source.isEmpty) continue;
      final rig = _clean(match[4] ?? '');
      entries.add((name, path, kind, source, rig.isEmpty ? null : rig));
      alike.update((name, kind, source), (n) => n + 1, ifAbsent: () => 1);
    }
  }
  return [
    for (final (name, path, kind, source, rig) in entries)
      Headphone(
        name: name,
        path: path,
        kind: kind,
        source: source,
        rig: alike[(name, kind, source)]! > 1 ? rig : null,
      ),
  ];
}

/// The decoded segments of [encoded]; null when there are fewer than two or
/// one of them is empty, `.`, `..` or holds a separator.
List<String>? _safeSegments(String encoded) {
  final segments = <String>[];
  for (final part in encoded.split('/')) {
    final String segment;
    try {
      segment = Uri.decodeComponent(part);
    } on ArgumentError {
      return null;
    } on FormatException {
      return null;
    }
    if (segment.isEmpty || segment == '.' || segment == '..') return null;
    if (segment.contains('/') || segment.contains(r'\')) return null;
    segments.add(segment);
  }
  return segments.length < 2 ? null : segments;
}

/// The entries that hold every word of [query], case and diacritics aside:
/// names that start with it first, the rest in the list's order. An empty
/// query keeps everything.
List<Headphone> searchHeadphones(List<Headphone> all, String query) {
  final typed = foldDiacritics(query).trim();
  if (typed.isEmpty) return all;
  final matches = foldedMatcher(typed);
  final starting = <Headphone>[], others = <Headphone>[];
  for (final h in all) {
    if (!matches(h.folded)) continue;
    (h.folded.startsWith(typed) ? starting : others).add(h);
  }
  return [...starting, ...others];
}

/// The band frequencies as AutoEq writes them.
const _fileFrequencies = [
  31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000, //
];

/// A filter gain beyond this is not a real correction, dB.
const double _fileGainMax = 30;

final RegExp _filterLine = RegExp(
  r'^Filter \d+: ON PK Fc (\d+) Hz Gain (\S+) dB Q 1\.41$',
);

/// The band levels of a `FixedBandEQ.txt`: the response of its ten filters at
/// the ten band centres. The `Preamp` line is not used, the app lowers the
/// level itself. Anything but exactly the ten expected filters throws a
/// [FormatException].
List<double> parseFixedBandEq(String text) {
  final gains = <double>[];
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (!line.startsWith('Filter')) continue;
    final match = _filterLine.firstMatch(line);
    final gain = double.tryParse(match?[2] ?? '');
    if (gains.length >= _fileFrequencies.length ||
        match == null ||
        int.tryParse(match[1]!) != _fileFrequencies[gains.length] ||
        gain == null ||
        !gain.isFinite ||
        gain.abs() > _fileGainMax) {
      throw FormatException('Not a fixed band filter', line);
    }
    gains.add(gain);
  }
  if (gains.length != _fileFrequencies.length) {
    throw const FormatException('Not ten filters');
  }
  return [
    for (final hz in equalizerFrequencies)
      roundEqualizerDb(equalizerResponseDb(gains, hz)),
  ];
}
