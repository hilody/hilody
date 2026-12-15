import 'dart:convert';
import 'dart:typed_data';

import '../../../foundation/result.dart';
import 'read_rules.dart';

/// Maximum size of a split-rules JSON file read from disk (1 MiB).
const int maxSplitRulesFileBytes = 1024 * 1024;

/// Format header constants for exported split-rules files.
const String splitRulesFileApp = 'hilody';
const String splitRulesFileKind = 'split-rules';
const int splitRulesFileVersion = 1;
const String splitRulesDefaultFileName = 'hilody-split-rules.json';

/// Which settings page (artist or genre) an export/import operates on.
enum SplitRulesScope { artist, genre }

/// How imported entries combine with the current list.
enum SplitImportMode { merge, replace }

/// Why a split-rules file could not be decoded.
enum SplitRulesFileError {
  invalidJson,
  wrongKind,
  unsupportedVersion,
  invalidStructure,
}

/// One decoded list from a split-rules JSON file, with normalized valid
/// entries and the count of entries discarded during decoding.
class SplitRulesRawList {
  const SplitRulesRawList({required this.entries, this.dropped = 0});

  final List<String> entries;
  final int dropped;
}

/// Parsed split-rules JSON document. A null field means that key was omitted
/// from the file and should not be touched.
class SplitRulesFile {
  const SplitRulesFile({
    this.artistSeparators,
    this.artistKeepWhole,
    this.genreSeparators,
    this.genreKeepWhole,
  });

  final SplitRulesRawList? artistSeparators;
  final SplitRulesRawList? artistKeepWhole;
  final SplitRulesRawList? genreSeparators;
  final SplitRulesRawList? genreKeepWhole;

  bool hasScope(SplitRulesScope scope) => switch (scope) {
    SplitRulesScope.artist =>
      artistSeparators != null || artistKeepWhole != null,
    SplitRulesScope.genre => genreSeparators != null || genreKeepWhole != null,
  };
}

/// Outcome of merging an imported list into the current list.
class SplitRuleMergeResult {
  const SplitRuleMergeResult({
    required this.result,
    required this.added,
    required this.existing,
    required this.dropped,
    this.singleCharWarnings = const [],
  });

  final List<String> result;
  final int added;
  final int existing;
  final int dropped;
  final List<String> singleCharWarnings;
}

final RegExp _singleAlnum = RegExp(r'^[\p{L}\p{N}]$', unicode: true);

/// True when [entry] is a single letter or digit (e.g. `a`, `x`, `1`), which
/// would split inside ordinary words if used as a separator.
bool isSingleAlphanumericSeparator(String entry) =>
    entry.runes.length == 1 && _singleAlnum.hasMatch(entry);

String _stripControlAndTrim(String raw) => String.fromCharCodes([
  for (final unit in raw.codeUnits)
    if (unit >= 0x20 && unit != 0x7f) unit,
]).trim();

/// Encodes the non-null split-rule lists into the shared JSON format.
String encodeSplitRulesFile({
  List<String>? artistSeparators,
  List<String>? artistKeepWhole,
  List<String>? genreSeparators,
  List<String>? genreKeepWhole,
}) {
  final map = <String, Object?>{
    'app': splitRulesFileApp,
    'kind': splitRulesFileKind,
    'version': splitRulesFileVersion,
    'artistSeparators': ?artistSeparators,
    'artistKeepWhole': ?artistKeepWhole,
    'genreSeparators': ?genreSeparators,
    'genreKeepWhole': ?genreKeepWhole,
  };
  return const JsonEncoder.withIndent('  ').convert(map);
}

/// Encodes split-rule lists to UTF-8 bytes ready to write with `DocumentPicker`.
Uint8List encodeSplitRulesBytes({
  List<String>? artistSeparators,
  List<String>? artistKeepWhole,
  List<String>? genreSeparators,
  List<String>? genreKeepWhole,
}) => Uint8List.fromList(
  utf8.encode(
    encodeSplitRulesFile(
      artistSeparators: artistSeparators,
      artistKeepWhole: artistKeepWhole,
      genreSeparators: genreSeparators,
      genreKeepWhole: genreKeepWhole,
    ),
  ),
);

Result<SplitRulesRawList?, SplitRulesFileError> _decodeList(
  Map<String, Object?> map,
  String key,
) {
  if (!map.containsKey(key) || map[key] == null) return const Ok(null);
  final raw = map[key];
  if (raw is! List) return const Err(SplitRulesFileError.invalidStructure);
  final entries = <String>[];
  var dropped = 0;
  for (final item in raw) {
    if (item is! String) {
      dropped++;
      continue;
    }
    final cleaned = _stripControlAndTrim(item);
    if (cleaned.isEmpty || cleaned.runes.length > maxSplitEntryLength) {
      dropped++;
      continue;
    }
    entries.add(cleaned);
  }
  return Ok(SplitRulesRawList(entries: entries, dropped: dropped));
}

/// Decodes a UTF-8 JSON string into [SplitRulesFile].
/// Rejects malformed JSON, wrong `kind`, or unsupported `version`.
Result<SplitRulesFile, SplitRulesFileError> decodeSplitRulesFile(
  String source,
) {
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    return const Err(SplitRulesFileError.invalidJson);
  }
  if (decoded is! Map) {
    return const Err(SplitRulesFileError.invalidStructure);
  }
  final map = <String, Object?>{
    for (final e in decoded.entries)
      if (e.key is String) e.key as String: e.value,
  };
  if (map['kind'] != splitRulesFileKind) {
    return const Err(SplitRulesFileError.wrongKind);
  }
  final version = map['version'];
  if (version is! int || version != splitRulesFileVersion) {
    return const Err(SplitRulesFileError.unsupportedVersion);
  }

  final artistSep = _decodeList(map, 'artistSeparators');
  if (artistSep case Err(:final error)) return Err(error);
  final artistKeep = _decodeList(map, 'artistKeepWhole');
  if (artistKeep case Err(:final error)) return Err(error);
  final genreSep = _decodeList(map, 'genreSeparators');
  if (genreSep case Err(:final error)) return Err(error);
  final genreKeep = _decodeList(map, 'genreKeepWhole');
  if (genreKeep case Err(:final error)) return Err(error);

  return Ok(
    SplitRulesFile(
      artistSeparators:
          (artistSep as Ok<SplitRulesRawList?, SplitRulesFileError>).value,
      artistKeepWhole:
          (artistKeep as Ok<SplitRulesRawList?, SplitRulesFileError>).value,
      genreSeparators:
          (genreSep as Ok<SplitRulesRawList?, SplitRulesFileError>).value,
      genreKeepWhole:
          (genreKeep as Ok<SplitRulesRawList?, SplitRulesFileError>).value,
    ),
  );
}

/// Decodes raw UTF-8 bytes into [SplitRulesFile].
Result<SplitRulesFile, SplitRulesFileError> decodeSplitRulesBytes(
  Uint8List bytes,
) {
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    return const Err(SplitRulesFileError.invalidJson);
  }
  return decodeSplitRulesFile(text);
}

/// Combines [current] with [imported] under [mode] (merge or replace),
/// deduplicating case-insensitively and dropping empty, too-long, or overflow
/// entries beyond [maxEntries].
SplitRuleMergeResult mergeSplitRuleList(
  List<String> current,
  List<String> imported, {
  required SplitImportMode mode,
  required int maxEntries,
  int preDropped = 0,
  bool checkSingleChar = false,
}) {
  final out = mode == SplitImportMode.merge ? [...current] : <String>[];
  final seen = <String>{
    if (mode == SplitImportMode.merge)
      for (final e in current) e.toLowerCase(),
  };
  var added = 0;
  var existing = 0;
  var dropped = preDropped;
  final warnings = <String>[];

  for (final raw in imported) {
    final cleaned = _stripControlAndTrim(raw);
    if (cleaned.isEmpty || cleaned.runes.length > maxSplitEntryLength) {
      dropped++;
      continue;
    }
    final lower = cleaned.toLowerCase();
    if (!seen.add(lower)) {
      existing++;
      continue;
    }
    if (out.length >= maxEntries) {
      dropped++;
      continue;
    }
    out.add(cleaned);
    added++;
    if (checkSingleChar && isSingleAlphanumericSeparator(cleaned)) {
      warnings.add(cleaned);
    }
  }
  return SplitRuleMergeResult(
    result: out,
    added: added,
    existing: existing,
    dropped: dropped,
    singleCharWarnings: warnings,
  );
}

/// Re-adds any entries from [defaults] missing from [current]
/// (case-insensitively) without removing or reordering user entries.
({List<String> result, int restored}) restoreDeletedDefaults(
  List<String> current,
  List<String> defaults, {
  required int maxEntries,
}) {
  final out = [...current];
  final seen = {for (final e in current) e.toLowerCase()};
  var restored = 0;
  for (final entry in defaults) {
    if (out.length >= maxEntries) break;
    if (seen.add(entry.toLowerCase())) {
      out.add(entry);
      restored++;
    }
  }
  return (result: out, restored: restored);
}
