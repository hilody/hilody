import 'dart:convert';
import 'dart:typed_data';

import '../../../foundation/result.dart';
import '../package/json_read.dart';
import '../package/package_problem.dart';
import 'skin_limits.dart';
import 'skin_manifest.dart';
import 'skin_parts.dart';
import '../package/skin_warning.dart';

// Format characters (Cf: bidi overrides/isolates, zero-width chars, BOM).
final _formatChars = RegExp(r'\p{Cf}', unicode: true);

// Control characters (Cc) and Unicode line/paragraph separators become spaces
// so every skin text field is a single paragraph.
final _controlOrBreak = RegExp(r'[\p{Cc}\u2028\u2029]', unicode: true);

// Runs of whitespace collapse into one ASCII space.
final _whitespaceRun = RegExp(r'\s+');

/// Normalizes [raw] into a single paragraph: format characters are removed,
/// control characters and newlines become spaces, consecutive whitespace is
/// collapsed to one space, and leading/trailing spaces are trimmed.
String cleanSkinParagraph(String raw) => raw
    .replaceAll(_formatChars, '')
    .replaceAll(_controlOrBreak, ' ')
    .replaceAll(_whitespaceRun, ' ')
    .trim();

/// The one line a part that is left out reports: broken by default, or
/// [SkinWarningProblem.unsupportedPart].
SkinWarning droppedSkinPart(
  String name, [
  SkinWarningProblem problem = SkinWarningProblem.droppedPart,
]) => SkinWarning(
  path: name,
  problem: problem,
  part: name,
  fallback: SkinWarningFallback.dropped,
);

/// Parses raw UTF-8 bytes of `skin.json`. Refuses inputs over
/// [maxSkinManifestBytes] (256 KiB) with [PackageTooLarge].
Result<ParsedSkinManifest, PackageProblem> parseSkinManifestBytes(
  Uint8List bytes,
) {
  if (bytes.length > maxSkinManifestBytes) {
    return const Err(PackageTooLarge('skin.json'));
  }
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    return const Err(InvalidManifest('skin.json'));
  }
  return _parseDecodedText(text);
}

/// Parses the text of `skin.json`. Enforces the 256 KiB UTF-8 byte cap,
/// checks required fields (`schema`, `id`, `version`, `name`, one drawable
/// part),
/// ignores unknown keys silently, and collects bounded lenient warnings for
/// wrong optional / seekbar values.
Result<ParsedSkinManifest, PackageProblem> parseSkinManifest(String text) {
  if (utf8.encode(text).length > maxSkinManifestBytes) {
    return const Err(PackageTooLarge('skin.json'));
  }
  return _parseDecodedText(text);
}

Result<ParsedSkinManifest, PackageProblem> _parseDecodedText(String text) {
  try {
    return Ok(_read(text));
  } on PackageProblemError catch (e) {
    return Err(e.problem);
  }
}

ParsedSkinManifest _read(String text) {
  final Object? json;
  try {
    json = jsonDecode(text.startsWith('\uFEFF') ? text.substring(1) : text);
  } on FormatException {
    invalid('skin.json');
  }
  final root = asObject(json);
  if (root == null) invalid('skin.json');

  final schema = root['schema'];
  if (schema is! int || schema < 1) invalid('schema');
  if (schema > supportedSkinSchema) {
    throw PackageProblemError(NeedsNewerApp('$schema'));
  }

  final id = root['id'];
  if (id is! String || !skinIdPattern.hasMatch(id)) invalid('id');

  final version = root['version'];
  if (version is! int || version < 1 || version > maxSkinVersion) {
    invalid('version');
  }

  final warnings = SkinWarningCollector();

  final name = _readRequiredText(
    root['name'],
    'name',
    maxRunes: skinNameMaxRunes,
    warnings: warnings,
  );
  final author = _readNonFatalText(
    root,
    'author',
    maxRunes: skinAuthorMaxRunes,
    warnWhenMissingOrEmpty: true,
    warnings: warnings,
  );
  final license = _readNonFatalText(
    root,
    'license',
    maxRunes: skinLicenseMaxRunes,
    warnWhenMissingOrEmpty: true,
    warnings: warnings,
  );
  final description = _readNonFatalText(
    root,
    'description',
    maxRunes: skinDescriptionMaxRunes,
    warnWhenMissingOrEmpty: false,
    warnings: warnings,
  );

  // Once here, not once per part that looks for its pictures.
  if (root.containsKey('preview') && asObject(root['preview']) == null) {
    warnings.add(
      const SkinWarning(
        path: 'preview',
        problem: SkinWarningProblem.wrongType,
        expectedType: SkinExpectedType.object,
        fallback: SkinWarningFallback.emptyPreview,
      ),
    );
  }

  final parts = <String, SkinManifestPart>{};
  final skipped = <String, SkinWarningProblem>{};
  PackageProblem? broken;
  for (final part in appSkinParts) {
    if (!root.containsKey(part.name)) continue;
    // Buffered so a part that is left out reports one line, not the values
    // read before it failed.
    final found = SkinWarningCollector();
    final SkinPreviewPaths preview;
    final Object? spec;
    try {
      preview = _readPreviewPaths(root, part.name, found);
      spec = part.read(root[part.name], found.add);
    } on PackageProblemError catch (e) {
      if (!part.dropsWhenBroken) rethrow;
      broken ??= e.problem;
      skipped[part.name] = SkinWarningProblem.droppedPart;
      continue;
    }
    if (spec == null) {
      skipped[part.name] = SkinWarningProblem.unsupportedPart;
      continue;
    }
    parts[part.name] = SkinManifestPart(
      part,
      spec,
      preview: preview,
      warnings: found.build(),
    );
  }
  if (parts.isEmpty) {
    if (broken != null) throw PackageProblemError(broken);
    if (skipped.isNotEmpty) {
      throw PackageProblemError(NeedsNewerApp(skipped.keys.first));
    }
    invalid('seekbar');
  }
  final leftOut = [
    for (final MapEntry(key: name, value: problem) in skipped.entries)
      droppedSkinPart(name, problem),
  ];
  final outside = SkinWarningCollector()..addAll(warnings.build());
  for (final entry in parts.values) {
    warnings.addAll(entry.warnings);
  }
  for (final line in leftOut) {
    warnings.add(line);
    outside.add(line);
  }

  return ParsedSkinManifest(
    manifest: SkinManifest(
      schema: schema,
      id: id,
      version: version,
      name: name,
      author: author,
      license: license,
      description: description,
      parts: Map.unmodifiable(parts),
      skippedParts: Set.unmodifiable(skipped.keys),
    ),
    warnings: warnings.build(),
    outsideParts: outside.build(),
  );
}

String _readRequiredText(
  Object? raw,
  String field, {
  required int maxRunes,
  required SkinWarningCollector warnings,
}) {
  if (raw is! String) invalid(field);
  final cleaned = cleanSkinParagraph(raw);
  if (cleaned.isEmpty) invalid(field);
  return _capRunes(cleaned, field, maxRunes, warnings);
}

String _readNonFatalText(
  JsonObject root,
  String field, {
  required int maxRunes,
  required bool warnWhenMissingOrEmpty,
  required SkinWarningCollector warnings,
}) {
  if (!root.containsKey(field)) {
    if (warnWhenMissingOrEmpty) {
      warnings.add(
        SkinWarning(
          path: field,
          problem: SkinWarningProblem.missing,
          fallback: SkinWarningFallback.emptyText,
        ),
      );
    }
    return '';
  }
  final raw = root[field];
  if (raw is! String) {
    warnings.add(
      SkinWarning(
        path: field,
        problem: SkinWarningProblem.wrongType,
        expectedType: SkinExpectedType.string,
        fallback: SkinWarningFallback.emptyText,
      ),
    );
    return '';
  }
  final cleaned = cleanSkinParagraph(raw);
  if (cleaned.isEmpty) {
    if (warnWhenMissingOrEmpty) {
      warnings.add(
        SkinWarning(
          path: field,
          problem: SkinWarningProblem.empty,
          fallback: SkinWarningFallback.emptyText,
        ),
      );
    }
    return '';
  }
  return _capRunes(cleaned, field, maxRunes, warnings);
}

String _capRunes(
  String cleaned,
  String field,
  int maxRunes,
  SkinWarningCollector warnings,
) {
  final length = cleaned.runes.length;
  if (length <= maxRunes) return cleaned;
  final head = String.fromCharCodes(cleaned.runes.take(maxRunes - 1))
      .trimRight();
  warnings.add(
    SkinWarning(
      path: field,
      problem: SkinWarningProblem.truncated,
      length: length,
      limit: maxRunes,
      fallback: SkinWarningFallback.truncated,
    ),
  );
  return '$head…';
}

SkinPreviewPaths _readPreviewPaths(
  JsonObject root,
  String part,
  SkinWarningCollector warnings,
) {
  final key = 'preview.$part';
  if (!root.containsKey('preview')) {
    warnings.add(
      SkinWarning(
        path: key,
        problem: SkinWarningProblem.missing,
        fallback: SkinWarningFallback.emptyPreview,
      ),
    );
    return SkinPreviewPaths.empty;
  }
  final preview = asObject(root['preview']);
  if (preview == null) return SkinPreviewPaths.empty;
  if (!preview.containsKey(part)) {
    warnings.add(
      SkinWarning(
        path: key,
        problem: SkinWarningProblem.missing,
        fallback: SkinWarningFallback.emptyPreview,
      ),
    );
    return SkinPreviewPaths.empty;
  }
  final entry = preview[part];
  if (entry is String) {
    if (!_isValidPreviewPath(entry)) {
      warnings.add(
        SkinWarning(
          path: key,
          problem: SkinWarningProblem.invalidPath,
          fallback: SkinWarningFallback.emptyPreview,
        ),
      );
      return SkinPreviewPaths.empty;
    }
    return SkinPreviewPaths(light: entry, dark: entry, isSinglePath: true);
  }
  final map = asObject(entry);
  if (map == null) {
    warnings.add(
      SkinWarning(
        path: key,
        problem: SkinWarningProblem.wrongType,
        expectedType: SkinExpectedType.previewSpec,
        fallback: SkinWarningFallback.emptyPreview,
      ),
    );
    return SkinPreviewPaths.empty;
  }
  final light = _readPreviewMode(map, '$key.light', 'light', warnings);
  final dark = _readPreviewMode(map, '$key.dark', 'dark', warnings);
  return SkinPreviewPaths(light: light, dark: dark);
}

String? _readPreviewMode(
  JsonObject map,
  String path,
  String mode,
  SkinWarningCollector warnings,
) {
  if (!map.containsKey(mode)) {
    warnings.add(
      SkinWarning(
        path: path,
        problem: SkinWarningProblem.missing,
        fallback: SkinWarningFallback.emptyPreview,
      ),
    );
    return null;
  }
  final value = map[mode];
  if (value is! String) {
    warnings.add(
      SkinWarning(
        path: path,
        problem: SkinWarningProblem.wrongType,
        expectedType: SkinExpectedType.string,
        fallback: SkinWarningFallback.emptyPreview,
      ),
    );
    return null;
  }
  if (!_isValidPreviewPath(value)) {
    warnings.add(
      SkinWarning(
        path: path,
        problem: SkinWarningProblem.invalidPath,
        fallback: SkinWarningFallback.emptyPreview,
      ),
    );
    return null;
  }
  return value;
}

bool _isValidPreviewPath(String path) =>
    !path.contains('..') && skinPreviewPathPattern.hasMatch(path);
