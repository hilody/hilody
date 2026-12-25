import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/catalog/catalog.dart';

import '../fixtures/catalog_support.dart';

Map<String, Object?> _skill([
  Map<String, Object?> over = const {},
  String? without,
]) => {
  'id': 'mid',
  'schema': 1,
  'version': 2,
  'name': 'Running',
  'author': 'hilody',
  'description': 'A playlist for a run',
  'tools': ['search_library', 'create_playlist'],
  'path': 'skills/running/SKILL.md',
  'size': 1480,
  'sha256': 'A' * 64,
  ...over,
}..remove(without);

Catalog _parse(Object? skills, {bool Function(Uri)? allowed}) => okCatalog({
  ...catalogJson([entryJson()]),
  'skins': const [
    {
      'id': 'neon',
      'name': 'Neon',
      'version': 1,
      'schema': 1,
      'parts': ['seekbar'],
      'path': 'neon.zip',
      'size': 10,
      'sha256':
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    },
  ],
  'skills': skills,
}, allowed: allowed);

/// [bad] between two good entries.
Catalog _between(Map<String, Object?> bad, {bool Function(Uri)? allowed}) =>
    _parse([
      _skill({'id': 'first'}),
      bad,
      _skill({'id': 'last'}),
    ], allowed: allowed);

void main() {
  test('reads a full entry and ignores unknown fields', () {
    final catalog = _parse([
      _skill({'extra': true}),
    ]);
    final skill = catalog.skills.single;
    expect(skill.id, 'mid');
    expect(skill.version, 2);
    expect(skill.name, 'Running');
    expect(skill.author, 'hilody');
    expect(skill.description, 'A playlist for a run');
    expect(skill.tools, ['search_library', 'create_playlist']);
    expect(
      skill.path,
      Uri.parse('https://repo.example.com/skills/running/SKILL.md'),
    );
    expect(skill.size, 1480);
    expect(skill.sha256, 'a' * 64);
    expect(catalog.droppedSkills, 0);
  });

  final bad = <String, Map<String, Object?>>{
    'a bad id': _skill({'id': 'No Spaces'}),
    'a repeated id': _skill({'id': 'first'}),
    'no schema': _skill(const {}, 'schema'),
    'schema 0': _skill({'schema': 0}),
    'a name of 41 characters': _skill({'name': 'n' * 41}),
    'no description': _skill(const {}, 'description'),
    'an author of 81 characters': _skill({'author': 'a' * 81}),
    'version 0': _skill({'version': 0}),
    'version 1000001': _skill({'version': 1000001}),
    'no tools': _skill(const {}, 'tools'),
    '65 tools': _skill({'tools': List.filled(65, 't')}),
    'a tool name with a space': _skill({
      'tools': ['a b'],
    }),
    'size 65537': _skill({'size': 65537}),
    'sha256 of 63 characters': _skill({'sha256': 'a' * 63}),
    'a file path': _skill({'path': 'file:///etc/SKILL.md'}),
  };
  for (final MapEntry(key: name, value: entry) in bad.entries) {
    test('drops an entry with $name', () {
      final catalog = _between(entry);
      expect(catalog.skills.map((s) => s.id), ['first', 'last']);
      expect(catalog.droppedSkills, 1);
    });
  }

  test('drops an entry whose address the policy refuses', () {
    final catalog = _between(
      _skill({'path': 'https://refused.example.com/SKILL.md'}),
      allowed: (uri) => uri.host != 'refused.example.com',
    );
    expect(catalog.skills.map((s) => s.id), ['first', 'last']);
    expect(catalog.droppedSkills, 1);
  });

  test('keeps only id and schema of an entry of a newer schema', () {
    final catalog = _between({'id': 'next', 'schema': 2, 'size': 900000});
    expect(catalog.newerSkills, [(id: 'next', schema: 2)]);
    expect(catalog.droppedSkills, 0);
    expect(catalog.skills.map((s) => s.id), ['first', 'last']);
  });

  test('drops a newer entry with a bad id', () {
    final catalog = _between({'id': 'No Spaces', 'schema': 2});
    expect(catalog.newerSkills, isEmpty);
    expect(catalog.droppedSkills, 1);
  });

  test('the first of a repeated id wins across both kinds', () {
    final newerFirst = _parse([
      {'id': 'mid', 'schema': 2},
      _skill(),
    ]);
    expect(newerFirst.newerSkills, hasLength(1));
    expect(newerFirst.skills, isEmpty);
    final knownFirst = _parse([
      _skill(),
      {'id': 'mid', 'schema': 2},
    ]);
    expect(knownFirst.skills, hasLength(1));
    expect(knownFirst.newerSkills, isEmpty);
    expect(knownFirst.droppedSkills, 1);
  });

  test('a bad skills section keeps data and skins', () {
    for (final (skills, dropped) in [
      ('text', 0),
      (List.generate(501, (i) => _skill({'id': 's$i'})), 501),
    ]) {
      final catalog = _parse(skills);
      expect(catalog.skills, isEmpty);
      expect(catalog.newerSkills, isEmpty);
      expect(catalog.droppedSkills, dropped);
      expect(catalog.entries, hasLength(1));
      expect(catalog.skins, hasLength(1));
    }
  });

  test('data stays required next to skills', () {
    final metadata = {'name': 'Skills', 'author': 'a'};
    expect(
      problemOfCatalog({
        'metadata': metadata,
        'skills': [_skill()],
      }),
      CatalogProblem.invalidCatalog,
    );
    final catalog = okCatalog({
      'metadata': metadata,
      'data': <Object?>[],
      'skills': [_skill()],
    });
    expect(catalog.skills, hasLength(1));
  });
}
