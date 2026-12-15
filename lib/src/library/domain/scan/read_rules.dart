import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'artist_split_rules.dart';

export 'artist_split_rules.dart'
    show
        defaultArtistKeepWhole,
        defaultArtistSeparators,
        defaultGenreKeepWhole,
        defaultGenreSeparators,
        isWordSeparator;

/// Longest entry of a separator or keep-whole list, in characters.
const int maxSplitEntryLength = 64;

/// Most entries in a separator list.
const int maxSplitSeparators = 64;

/// Most entries in a keep-whole list.
const int maxKeepWholeEntries = 1000;

/// Which language the library keeps for a track.
enum LanguageSource {
  /// The language tag, else the language detected from the lyrics / text.
  tagThenDetected,

  /// Only the language tag.
  tagOnly,

  /// Only the detected language.
  detectedOnly,
}

/// Why an entry of a separator or keep-whole list was refused.
enum SplitEntryProblem { empty, tooLong, duplicate, listFull }

/// Thrown by [cleanSeparator] and [cleanKeepWhole]. A [FormatException], so
/// a stored list with a refused entry counts as damaged.
class SplitEntryException extends FormatException {
  SplitEntryException(this.problem) : super('split entry refused: $problem');

  final SplitEntryProblem problem;
}

String _normalizeEntry(String raw) {
  final text = String.fromCharCodes([
    for (final unit in raw.codeUnits)
      if (unit >= 0x20 && unit != 0x7f) unit,
  ]).trim();
  if (text.isEmpty) throw SplitEntryException(SplitEntryProblem.empty);
  if (text.runes.length > maxSplitEntryLength) {
    throw SplitEntryException(SplitEntryProblem.tooLong);
  }
  return text;
}

String _cleanEntry(
  String raw,
  Iterable<String> existing, {
  required int maxEntries,
}) {
  final text = _normalizeEntry(raw);
  final lower = text.toLowerCase();
  final seen = <String>{};
  var count = 0;
  for (final e in existing) {
    count++;
    seen.add(e.toLowerCase());
  }
  if (seen.contains(lower)) {
    throw SplitEntryException(SplitEntryProblem.duplicate);
  }
  if (count >= maxEntries) {
    throw SplitEntryException(SplitEntryProblem.listFull);
  }
  return text;
}

/// A separator as the list stores it: without control characters, trimmed.
/// Throws [SplitEntryException] when it is empty, longer than
/// [maxSplitEntryLength], already in [existing] (any case) or [existing] has
/// reached [maxSplitSeparators].
String cleanSeparator(String raw, {Iterable<String> existing = const []}) =>
    _cleanEntry(raw, existing, maxEntries: maxSplitSeparators);

/// A keep-whole name as the list stores it; same rules as [cleanSeparator],
/// with a limit of [maxKeepWholeEntries].
String cleanKeepWhole(String raw, {Iterable<String> existing = const []}) =>
    _cleanEntry(raw, existing, maxEntries: maxKeepWholeEntries);

/// A stored list of entries. Throws [FormatException] when [json] is not a
/// list of strings or any entry would be refused, so a damaged list falls
/// back to the default as a whole. An empty list is valid.
List<String> decodeSplitEntries(
  Object? json, {
  int maxEntries = maxSplitSeparators,
}) {
  if (json is! List) throw FormatException('not a list: $json');
  final out = <String>[];
  final seen = <String>{};
  for (final item in json) {
    if (item is! String) throw FormatException('not a string: $item');
    final text = _normalizeEntry(item);
    if (!seen.add(text.toLowerCase())) {
      throw SplitEntryException(SplitEntryProblem.duplicate);
    }
    if (out.length >= maxEntries) {
      throw SplitEntryException(SplitEntryProblem.listFull);
    }
    out.add(text);
  }
  return out;
}

/// Decodes a stored separator list (at most [maxSplitSeparators] entries).
List<String> decodeSeparatorEntries(Object? json) =>
    decodeSplitEntries(json, maxEntries: maxSplitSeparators);

/// Decodes a stored keep-whole list (at most [maxKeepWholeEntries] entries).
List<String> decodeKeepWholeEntries(Object? json) =>
    decodeSplitEntries(json, maxEntries: maxKeepWholeEntries);

/// How tags become library rows, beyond the scan rules: the artist and genre
/// separators, the names kept whole and the language source. A change
/// re-reads every music folder ([fingerprint] tells).
///
/// Fixed, not in the lists: the NUL separator and the bracketed
/// "(feat. ...)" part always split (see `artist_split.dart`).
class LibraryReadRules {
  LibraryReadRules({
    List<String> separators = defaultArtistSeparators,
    List<String> keepWhole = defaultArtistKeepWhole,
    List<String> genreSeparators = defaultGenreSeparators,
    List<String> genreKeepWhole = defaultGenreKeepWhole,
    this.languageSource = LanguageSource.tagThenDetected,
  }) : separators = List.unmodifiable(separators),
       keepWhole = List.unmodifiable(keepWhole),
       genreSeparators = List.unmodifiable(genreSeparators),
       genreKeepWhole = List.unmodifiable(genreKeepWhole);

  /// Today's behaviour.
  static final LibraryReadRules defaults = LibraryReadRules();

  final List<String> separators;
  final List<String> keepWhole;
  final List<String> genreSeparators;
  final List<String> genreKeepWhole;
  final LanguageSource languageSource;

  /// The compiled artist split rules, built on first use.
  late final ArtistSplitRules artistSplit = ArtistSplitRules(
    separators: separators,
    keepWhole: keepWhole,
  );

  /// The compiled genre split rules, built on first use.
  late final ArtistSplitRules genreSplit = ArtistSplitRules(
    separators: genreSeparators,
    keepWhole: genreKeepWhole,
  );

  /// Lower-hex SHA-1 of the canonical JSON of these rules. Stable across
  /// runs and builds (never a `hashCode`).
  late final String fingerprint = sha1
      .convert(
        utf8.encode(
          jsonEncode({
            'v': 2,
            'sep': separators,
            'keep': keepWhole,
            'genreSep': genreSeparators,
            'genreKeep': genreKeepWhole,
            'lang': languageSource.name,
          }),
        ),
      )
      .toString();

  @override
  bool operator ==(Object other) =>
      other is LibraryReadRules && other.fingerprint == fingerprint;

  @override
  int get hashCode => fingerprint.hashCode;
}
