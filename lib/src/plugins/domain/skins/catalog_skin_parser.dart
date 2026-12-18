import '../catalog/catalog.dart';
import '../package/json_read.dart';
import 'skin_limits.dart';
import 'skin_manifest_parser.dart' show cleanSkinParagraph;

/// Result of parsing a catalog's optional `skins` section (or its persisted
/// `skinsDropped` marker).
typedef ParsedCatalogSkins = ({
  List<CatalogSkinEntry> skins,
  int droppedSkins,
  CatalogSkinsDropReason? skinsDropReason,
});

/// Parses the optional root `skins` array (and persisted [catalogSkinsDroppedKey]
/// marker when `skins` is absent) of a repository catalog.
///
/// A bad `skins` value drops only the skins section, never plugin `data`.
ParsedCatalogSkins parseCatalogSkins(
  JsonObject root, {
  required Uri? Function(Object? value) resolveReference,
}) {
  final rawSkins = root['skins'];
  if (rawSkins == null) {
    return (
      skins: const [],
      droppedSkins: 0,
      skinsDropReason: _readSkinsDropReason(root[catalogSkinsDroppedKey]),
    );
  }
  if (rawSkins is! List) {
    return (
      skins: const [],
      droppedSkins: 0,
      skinsDropReason: CatalogSkinsDropReason.invalidType,
    );
  }
  if (rawSkins.length > maxCatalogEntries) {
    return (
      skins: const [],
      droppedSkins: rawSkins.length,
      skinsDropReason: CatalogSkinsDropReason.tooManyEntries,
    );
  }
  final skins = <CatalogSkinEntry>[];
  final ids = <String>{};
  var dropped = 0;
  for (final raw in rawSkins) {
    final object = asObject(raw);
    final entry = object == null ? null : _skinEntry(object, resolveReference);
    if (entry == null || !ids.add(entry.id)) {
      dropped++;
      continue;
    }
    skins.add(entry);
  }
  return (
    skins: List.unmodifiable(skins),
    droppedSkins: dropped,
    skinsDropReason: null,
  );
}

CatalogSkinsDropReason? _readSkinsDropReason(Object? raw) {
  if (raw is! String) return null;
  for (final reason in CatalogSkinsDropReason.values) {
    if (reason.name == raw) return reason;
  }
  return null;
}

CatalogSkinEntry? _skinEntry(
  JsonObject json,
  Uri? Function(Object? value) resolveReference,
) {
  final id = json['id'];
  if (id is! String || !skinIdPattern.hasMatch(id)) return null;
  final name = _skinText(json['name'], min: 1, max: skinNameMaxRunes);
  final version = json['version'];
  final schema = json['schema'];
  if (name == null) return null;
  if (version is! int || version < 1 || version > maxSkinVersion) {
    return null;
  }
  if (schema is! int || schema < 1) return null;
  final author = _skinText(
    json['author'],
    max: skinAuthorMaxRunes,
    optional: true,
  );
  final description = _skinText(
    json['description'],
    max: skinDescriptionMaxRunes,
    optional: true,
  );
  final license = _skinText(
    json['license'],
    max: skinLicenseMaxRunes,
    optional: true,
  );
  final parts = _skinParts(json['parts']);
  if (author == null ||
      description == null ||
      license == null ||
      parts == null) {
    return null;
  }
  final path = resolveReference(json['path']);
  if (path == null) return null;
  final sha256 = json['sha256'];
  final size = json['size'];
  if (sha256 != null &&
      (sha256 is! String || !catalogSha256Pattern.hasMatch(sha256))) {
    return null;
  }
  if (size != null &&
      (size is! int || size < 1 || size > maxSkinPackageBytes)) {
    return null;
  }
  final preview = _skinPreview(json['preview'], parts, resolveReference);
  return CatalogSkinEntry(
    id: id,
    name: name,
    version: version,
    schema: schema,
    author: author,
    description: description,
    license: license,
    parts: parts,
    path: path,
    size: size as int?,
    sha256: (sha256 as String?)?.toLowerCase(),
    preview: preview,
  );
}

List<String>? _skinParts(Object? value) {
  if (value is! List || value.isEmpty || value.length > maxSkinParts) {
    return null;
  }
  final seen = <String>{};
  final parts = <String>[];
  for (final item in value) {
    if (item is! String || !skinPartNamePattern.hasMatch(item)) return null;
    if (seen.add(item)) parts.add(item);
  }
  return List.unmodifiable(parts);
}

Map<String, CatalogSkinPreview> _skinPreview(
  Object? value,
  List<String> parts,
  Uri? Function(Object? value) resolveReference,
) {
  final raw = asObject(value);
  if (raw == null) return const {};
  final out = <String, CatalogSkinPreview>{};
  for (final part in parts) {
    final entry = raw[part];
    if (entry is String) {
      final ref = resolveReference(entry);
      if (ref != null) {
        out[part] = CatalogSkinPreview(light: ref, dark: ref);
      }
      continue;
    }
    final map = asObject(entry);
    if (map == null) continue;
    final light = map['light'] == null ? null : resolveReference(map['light']);
    final dark = map['dark'] == null ? null : resolveReference(map['dark']);
    if (light != null || dark != null) {
      out[part] = CatalogSkinPreview(light: light, dark: dark);
    }
  }
  return Map.unmodifiable(out);
}

String? _skinText(
  Object? value, {
  int min = 0,
  required int max,
  bool optional = false,
}) {
  if (value == null && optional) return '';
  if (value is! String) return null;
  final cleaned = cleanSkinParagraph(value);
  final length = cleaned.runes.length;
  if (length < min || length > max) return null;
  return cleaned;
}
