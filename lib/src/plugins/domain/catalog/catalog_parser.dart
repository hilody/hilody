import 'dart:convert';
import 'dart:typed_data';

import '../../../foundation/result.dart';
import '../contract/shared_limits.dart';
import '../package/json_read.dart';
import '../package/manifest_rules.dart' show maxScripts;
import '../package/old_script_names.dart' show oldFormKind;
import '../package/package_limits.dart';
import '../package/package_problem.dart';
import '../package/plugin_languages.dart';
import '../skills/catalog_skill_parser.dart';
import '../skins/catalog_skin_parser.dart';
import 'catalog.dart';

final _slug = RegExp(r'^[a-z0-9_-]{1,64}$');

/// Parses a catalog fetched from [url] (the final address after redirects,
/// which relative `path` and `icon` are resolved against).
///
/// Returns `tooLarge` for a body over [maxCatalogBytes] and `invalidCatalog`
/// for bad JSON or shape, a missing name, more than [maxCatalogEntries]
/// entries, or a non-empty `data` of which no entry is usable. An entry that
/// is not valid is dropped and counted in [Catalog.dropped]: the entry rules
/// are those of the manifest (name, version, text cleaning) plus the
/// slug rule, an `https` / `http` `path` of at most [maxPluginUrlChars] characters once
/// absolute, and `sha256` / `size` when present. A bad `icon` only drops the
/// icon; a bad `languages` means global.
///
/// An entry whose `apiVersion` is newer, or whose `scripts` (or older `type`)
/// give no kind this app runs, is kept with [CatalogEntry.needsNewerApp] true.
///
/// [isReferenceAllowed] is the caller's address policy (public against local
/// addresses); it gets each resolved `path` and `icon`. The parser itself
/// only checks scheme, host and absence of user info.
Result<Catalog, CatalogProblem> parseCatalog(
  Uint8List bytes,
  Uri url, {
  required bool Function(Uri reference) isReferenceAllowed,
}) {
  if (bytes.length > maxCatalogBytes) return const Err(CatalogProblem.tooLarge);
  const invalidCatalog = Err<Catalog, CatalogProblem>(
    CatalogProblem.invalidCatalog,
  );
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    return invalidCatalog;
  }
  final root = asObject(json);
  final metadata = asObject(root?['metadata']);
  final data = root?['data'];
  if (metadata == null || data is! List || data.length > maxCatalogEntries) {
    return invalidCatalog;
  }
  final name = _text(metadata['name'], min: 1, max: 80);
  final author = _text(metadata['author'], max: 80, optional: true);
  if (name == null || author == null) return invalidCatalog;

  bool allowed(Uri reference) => isReferenceAllowed(reference);
  final entries = <CatalogEntry>[];
  final slugs = <String>{};
  var dropped = 0;
  for (final raw in data) {
    final object = asObject(raw);
    final entry = object == null ? null : _entry(object, url, allowed);
    if (entry == null || !slugs.add(entry.slug)) {
      dropped++;
      continue;
    }
    entries.add(entry);
  }
  if (data.isNotEmpty && entries.isEmpty) return invalidCatalog;
  final (:skins, :droppedSkins, :skinsDropReason) = parseCatalogSkins(
    root!,
    resolveReference: (v) => _reference(v, url, allowed),
  );
  final skills = parseCatalogSkills(
    root,
    resolveReference: (v) => _reference(v, url, allowed),
  );
  return Ok(
    Catalog(
      name: name,
      author: author,
      entries: List.unmodifiable(entries),
      dropped: dropped,
      skins: skins,
      droppedSkins: droppedSkins,
      skinsDropReason: skinsDropReason,
      skills: skills.skills,
      newerSkills: skills.newerSkills,
      droppedSkills: skills.dropped,
    ),
  );
}

CatalogEntry? _entry(JsonObject json, Uri url, bool Function(Uri) allowed) {
  final slug = json['slug'];
  if (slug is! String || !_slug.hasMatch(slug)) return null;
  final listed = json['scripts'];
  final scripts = _strings(listed, maxScripts);
  final declaredAi = json['usesAi'] ?? false;
  if (listed != null && scripts == null || declaredAi is! bool) return null;
  final type = json['type'];
  if (scripts == null && type is! String) return null;
  // What gives no kind is kept (see `needsNewerApp`).
  final kind = scripts == null
      ? oldFormKind(type)
      : pluginKindOf(scripts, usesAi: declaredAi);
  final usesAi = scripts == null
      ? kind == PluginKind.aiTranslate || kind == PluginKind.aiChat
      : declaredAi || kind == PluginKind.aiChat;
  final name = _text(json['name'], min: 1, max: 80);
  final version = json['version'];
  final apiVersion = json['apiVersion'];
  if (name == null) return null;
  if (version is! int || version < 1 || version > maxPackageVersion) {
    return null;
  }
  if (apiVersion is! int || apiVersion < 1) return null;
  final features = json['features'] == null
      ? const <String>[]
      : _strings(
          json['features'],
          maxFeatureNames,
          maxLength: maxFeatureNameLength,
        );
  final author = _text(json['author'], max: 80, optional: true);
  final description = _text(
    json['description'],
    max: 500,
    optional: true,
    keepNewlines: true,
  );
  if (features == null || author == null || description == null) {
    return null;
  }
  final path = _reference(json['path'], url, allowed);
  if (path == null) return null;
  final iconField = json['icon'];
  final sha256 = json['sha256'];
  final size = json['size'];
  if (sha256 != null &&
      (sha256 is! String || !catalogSha256Pattern.hasMatch(sha256))) {
    return null;
  }
  if (size != null && (size is! int || size < 1 || size > maxPackageBytes)) {
    return null;
  }
  return CatalogEntry(
    slug: slug,
    kind: kind,
    name: name,
    version: version,
    apiVersion: apiVersion,
    path: path,
    icon: iconField == null ? null : _reference(iconField, url, allowed),
    description: description,
    author: author,
    languages: parsePluginLanguages(json['languages']),
    sha256: (sha256 as String?)?.toLowerCase(),
    size: size as int?,
    features: features,
    scripts: scripts,
    usesAi: usesAi,
  );
}

/// Resolves [value] against the catalog address; null when it is not an
/// `http(s)` address with a host and no user info, is over [maxPluginUrlChars] characters
/// once absolute (what is accepted here is what reads back), or is refused
/// by the caller's policy. A fragment is dropped.
Uri? _reference(Object? value, Uri url, bool Function(Uri) allowed) {
  if (value is! String || value.isEmpty || value.length > maxPluginUrlChars) {
    return null;
  }
  final parsed = Uri.tryParse(value);
  if (parsed == null) return null;
  final resolved = url.resolveUri(parsed).removeFragment();
  if (resolved.toString().length > maxPluginUrlChars) return null;
  final scheme = resolved.scheme;
  if ((scheme != 'http' && scheme != 'https') ||
      resolved.host.isEmpty ||
      resolved.userInfo.isNotEmpty) {
    return null;
  }
  return allowed(resolved) ? resolved : null;
}

/// A list of at most [maxItems] names, each of 1 to [maxLength] characters
/// when given; null for anything else.
List<String>? _strings(Object? value, int maxItems, {int? maxLength}) {
  if (value is! List || value.length > maxItems) return null;
  for (final item in value) {
    if (item is! String ||
        maxLength != null && (item.isEmpty || item.runes.length > maxLength)) {
      return null;
    }
  }
  return List<String>.unmodifiable(value);
}

/// Same cleaning and length rules as the manifest fields. Null when the
/// value breaks them; a missing optional value gives ''.
String? _text(
  Object? value, {
  int min = 0,
  required int max,
  bool optional = false,
  bool keepNewlines = false,
}) {
  try {
    return readText(
      value,
      'catalog',
      min: min,
      max: max,
      optional: optional,
      keepNewlines: keepNewlines,
    );
  } on PackageProblemError {
    return null;
  }
}
