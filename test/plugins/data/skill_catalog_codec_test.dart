import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/repos/catalog_codec.dart';
import 'package:hilody/src/plugins/domain/catalog/catalog.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';

final _url = Uri.parse('https://repo.example.com/skills.json');

CatalogSkillEntry _skill(String id, {String description = 'd', Uri? path}) =>
    CatalogSkillEntry(
      id: id,
      version: 1,
      name: 'Skill',
      author: 'hilody',
      description: description,
      tools: const ['get_queue'],
      path: path ?? Uri.parse('https://cdn.example.com/$id/SKILL.md'),
      size: 10,
      sha256: 'a' * 64,
    );

CatalogSkinEntry _skin(String id, {String description = ''}) =>
    CatalogSkinEntry(
      id: id,
      name: 'Skin',
      version: 1,
      schema: 1,
      author: '',
      description: description,
      license: '',
      parts: const ['seekbar'],
      path: Uri.parse('https://cdn.example.com/$id/${'p' * 1500}.zip'),
      size: 10,
      sha256: 'a' * 64,
      preview: const {},
    );

Catalog _catalog({
  List<CatalogSkinEntry> skins = const [],
  List<CatalogSkillEntry> skills = const [],
  List<NewerCatalogSkill> newerSkills = const [],
}) => Catalog(
  name: 'Repo',
  author: 'a',
  entries: [
    CatalogEntry(
      slug: 'keep-me',
      kind: PluginKind.lyrics,
      name: 'Keep Me',
      version: 1,
      apiVersion: 1,
      hosts: const ['example.com'],
      path: Uri.parse('https://cdn.example.com/keep.zip'),
    ),
  ],
  dropped: 0,
  skins: skins,
  skills: skills,
  newerSkills: newerSkills,
);

Catalog _decode(String stored) =>
    switch (decodeCatalog(stored, _url, AddressKind.public)) {
      Ok(:final value) => value,
      Err(:final error) => fail('decode failed: $error'),
    };

void main() {
  test('skills read back the same, with absolute addresses', () {
    final written = _skill('one');
    final read = _decode(encodeCatalog(_catalog(skills: [written])))
        .skills
        .single;
    expect(read.id, written.id);
    expect(read.version, written.version);
    expect(read.name, written.name);
    expect(read.author, written.author);
    expect(read.description, written.description);
    expect(read.tools, written.tools);
    expect(read.path, written.path);
    expect(read.size, written.size);
    expect(read.sha256, written.sha256);
  });

  test('a newer skill is still counted once after two round trips', () {
    final once = _decode(
      encodeCatalog(_catalog(newerSkills: [(id: 'next', schema: 2)])),
    );
    final twice = _decode(encodeCatalog(once));
    expect(twice.newerSkills, [(id: 'next', schema: 2)]);
    expect(twice.droppedSkills, 0);
  });

  test('over the cap because of skills: they go, data and skins stay', () {
    final encoded = encodeCatalogChecked(
      _catalog(
        skins: [_skin('neon')],
        skills: [
          for (var i = 0; i < 500; i++) _skill('s$i', description: 'é' * 1024),
        ],
        newerSkills: [(id: 'next', schema: 2)],
      ),
    );
    expect(utf8.encode(encoded.json).length, lessThan(maxCatalogBytes));
    expect(encoded.skinsDroppedReason, isNull);
    final read = _decode(encoded.json);
    expect(read.entries, hasLength(1));
    expect(read.skins, hasLength(1));
    expect(read.skills, isEmpty);
    expect(read.newerSkills, isEmpty);
  });

  test('over the cap because of skins: they are dropped as before', () {
    final encoded = encodeCatalogChecked(
      _catalog(
        skins: [
          for (var i = 0; i < 500; i++) _skin('s$i', description: 'é' * 200),
        ],
        skills: [_skill('one')],
      ),
    );
    expect(encoded.skinsDroppedReason, CatalogSkinsDropReason.encodedTooLarge);
    final read = _decode(encoded.json);
    expect(read.entries, hasLength(1));
    expect(read.skins, isEmpty);
    expect(read.skinsDropReason, CatalogSkinsDropReason.encodedTooLarge);
  });
}
