import 'dart:convert';
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../../foundation/result.dart';
import '../../domain/catalog/catalog.dart';
import '../../domain/catalog/catalog_parser.dart';
import '../../domain/net/address_rules.dart';
import '../../domain/net/net_policy.dart';

final _log = Logger('plugin_repos');

/// Stored catalog JSON produced by [encodeCatalogChecked], plus the reason
/// `skins` was omitted if encoding exceeded [maxCatalogBytes].
class EncodedCatalog {
  const EncodedCatalog({required this.json, this.skinsDroppedReason});

  final String json;
  final CatalogSkinsDropReason? skinsDroppedReason;
}

/// Encodes [catalog] into the text kept in `plugin_repos.catalog_json`:
/// parsed plugin `data`, `skins` and `skills` written back in the catalog wire
/// format with every reference already absolute, so it reads the same
/// whatever address the catalog was fetched from (a redirect changes what a
/// relative path resolves against).
///
/// `scripts` and `usesAi` are written whole, so an updated app reads the roles
/// this one does not know. An older entry of an unknown type is written with the
/// type `unknown`: it stays listed as "needs a newer app".
///
/// If the encoded UTF-8 bytes exceed [maxCatalogBytes] (1 MiB), `skills` is
/// dropped first. If they still do and `skins` is non-empty, `skins` is
/// dropped so `data` stays within the cap, and
/// [EncodedCatalog.skinsDroppedReason] records
/// [CatalogSkinsDropReason.encodedTooLarge].
EncodedCatalog encodeCatalogChecked(Catalog catalog) {
  final base = <String, Object?>{
    'metadata': {'name': catalog.name, 'author': catalog.author},
    'data': [for (final e in catalog.entries) _encodeEntry(e)],
  };
  if (catalog.skins.isEmpty && catalog.skinsDropReason != null) {
    base[catalogSkinsDroppedKey] = catalog.skinsDropReason!.name;
  }
  final skills = [
    for (final s in catalog.skills) _encodeSkill(s),
    for (final s in catalog.newerSkills) {'id': s.id, 'schema': s.schema},
  ];
  if (skills.isNotEmpty) {
    final all = jsonEncode({
      ...base,
      if (catalog.skins.isNotEmpty)
        'skins': [for (final s in catalog.skins) _encodeSkin(s)],
      'skills': skills,
    });
    final byteCount = utf8.encode(all).length;
    if (byteCount <= maxCatalogBytes) {
      return EncodedCatalog(
        json: all,
        skinsDroppedReason: catalog.skins.isEmpty
            ? catalog.skinsDropReason
            : null,
      );
    }
    _log.warning(
      'Stored catalog exceeded $maxCatalogBytes bytes ($byteCount B); '
      'dropped ${skills.length} skill(s).',
    );
  }
  if (catalog.skins.isEmpty) {
    return EncodedCatalog(
      json: jsonEncode(base),
      skinsDroppedReason: catalog.skinsDropReason,
    );
  }
  final withSkins = jsonEncode({
    ...base,
    'skins': [for (final s in catalog.skins) _encodeSkin(s)],
  });
  final byteCount = utf8.encode(withSkins).length;
  if (byteCount <= maxCatalogBytes) {
    return EncodedCatalog(json: withSkins);
  }
  _log.warning(
    'Stored catalog exceeded $maxCatalogBytes bytes ($byteCount B); '
    'dropped ${catalog.skins.length} skin(s) to keep data within limit.',
  );
  return EncodedCatalog(
    json: jsonEncode({
      ...base,
      catalogSkinsDroppedKey: CatalogSkinsDropReason.encodedTooLarge.name,
    }),
    skinsDroppedReason: CatalogSkinsDropReason.encodedTooLarge,
  );
}

/// Convenience wrapper returning the JSON text of [encodeCatalogChecked].
String encodeCatalog(Catalog catalog) => encodeCatalogChecked(catalog).json;

Map<String, Object?> _encodeEntry(CatalogEntry e) => {
  'slug': e.slug,
  if (e.scripts == null) 'type': e.kind?.wire ?? 'unknown',
  'scripts': ?e.scripts,
  if (e.scripts != null && e.usesAi) 'usesAi': true,
  'name': e.name,
  'version': e.version,
  'apiVersion': e.apiVersion,
  'path': e.path.toString(),
  if (e.icon != null) 'icon': e.icon.toString(),
  'description': e.description,
  'author': e.author,
  'languages': e.languages,
  if (e.features.isNotEmpty) 'features': e.features,
  if (e.sha256 != null) 'sha256': e.sha256,
  if (e.size != null) 'size': e.size,
};

Map<String, Object?> _encodeSkill(CatalogSkillEntry s) => {
  'id': s.id,
  'schema': supportedSkillSchema,
  'version': s.version,
  'name': s.name,
  'description': s.description,
  if (s.author.isNotEmpty) 'author': s.author,
  'tools': s.tools,
  'path': s.path.toString(),
  'size': s.size,
  'sha256': s.sha256,
};

Map<String, Object?> _encodeSkin(CatalogSkinEntry s) => {
  'id': s.id,
  'name': s.name,
  'version': s.version,
  'schema': s.schema,
  if (s.author.isNotEmpty) 'author': s.author,
  if (s.description.isNotEmpty) 'description': s.description,
  if (s.license.isNotEmpty) 'license': s.license,
  'parts': s.parts,
  'path': s.path.toString(),
  'size': s.size,
  'sha256': s.sha256,
  if (s.preview.isNotEmpty)
    'preview': {
      for (final entry in s.preview.entries)
        entry.key: {
          if (entry.value.light != null) 'light': entry.value.light.toString(),
          if (entry.value.dark != null) 'dark': entry.value.dark.toString(),
        },
    },
};

/// Reads a stored catalog again with the address rules of [kind] (what the
/// repository row stored), so a stored reference that no longer passes is
/// dropped like a fresh one.
Result<Catalog, CatalogProblem> decodeCatalog(
  String stored,
  Uri repoUrl,
  AddressKind kind,
) => parseCatalog(
  Uint8List.fromList(utf8.encode(stored)),
  repoUrl,
  isReferenceAllowed: isCatalogReferenceAllowed(kind),
);
