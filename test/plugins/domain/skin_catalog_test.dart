import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/catalog/catalog.dart';
import 'package:hilody/src/plugins/domain/catalog/catalog_parser.dart';
import 'package:hilody/src/plugins/domain/skins/skin_limits.dart';

import '../fixtures/catalog_support.dart';

Map<String, Object?> _skinEntry([Map<String, Object?>? over]) => {
  'id': 'neon',
  'name': 'Neon',
  'version': 2,
  'schema': 1,
  'author': 'hilody',
  'description': 'Neon seekbar skin.',
  'license': 'CC0-1.0',
  'parts': ['seekbar'],
  'path': 'dist/neon/skin.zip',
  'size': 10614,
  'sha256': 'ab' * 32,
  'preview': {
    'seekbar': {
      'light': 'dist/neon/seekbar-light.webp',
      'dark': 'dist/neon/seekbar-dark.webp',
    },
  },
  ...?over,
};

Map<String, Object?> _catalogWithSkins(
  Object? skins, {
  List<Object?> data = const [],
}) => {
  'metadata': {'name': 'Hilody', 'author': 'hilody'},
  'data': data,
  'skins': skins,
};

void main() {
  test('parses hilody-skins fixture catalog listing all 28 skins', () {
    final bytes = File('test/plugins/fixtures/skins/skins.json')
        .readAsBytesSync();
    final url = Uri.parse(
      'https://raw.githubusercontent.com/hilody/hilody-skins/main/skins.json',
    );
    final catalog = switch (parseCatalog(
      bytes,
      url,
      isReferenceAllowed: allowAll,
    )) {
      Ok(:final value) => value,
      Err(:final error) => fail('failed: $error'),
    };
    expect(catalog.name, 'Hilody');
    expect(catalog.author, 'hilody');
    expect(catalog.entries, isEmpty);
    expect(catalog.skins, hasLength(28));
    expect(catalog.droppedSkins, 0);
    expect(catalog.skinsDropReason, isNull);
    final aurora = catalog.skins.first;
    expect(aurora.id, 'aurora');
    expect(aurora.parts, ['seekbar']);
    expect(aurora.parts, contains('seekbar'));
    expect(aurora.needsNewerApp, isFalse);
    expect(
      aurora.path,
      Uri.parse(
        'https://raw.githubusercontent.com/hilody/hilody-skins/main/dist/aurora/skin.zip',
      ),
    );
    expect(
      aurora.preview['seekbar']?.light,
      Uri.parse(
        'https://raw.githubusercontent.com/hilody/hilody-skins/main/dist/aurora/seekbar-light.webp',
      ),
    );
    expect(
      aurora.preview['seekbar']?.dark,
      Uri.parse(
        'https://raw.githubusercontent.com/hilody/hilody-skins/main/dist/aurora/seekbar-dark.webp',
      ),
    );
  });

  test('old catalogs with only data read identically as before', () {
    final catalog = okCatalog(catalogJson([entryJson()]));
    expect(catalog.entries, hasLength(1));
    expect(catalog.skins, isEmpty);
    expect(catalog.droppedSkins, 0);
    expect(catalog.skinsDropReason, isNull);
  });

  test('resolves skin path and preview references with the address policy', () {
    final catalog = okCatalog(
      _catalogWithSkins([
        _skinEntry({
          'id': 'ok',
          'path': 'dist/ok/skin.zip',
          'preview': {
            'seekbar': {
              'light': 'https://cdn.example.com/light.webp',
              'dark': 'https://blocked.example.com/dark.webp',
            },
          },
        }),
        _skinEntry({
          'id': 'blocked',
          'path': 'https://blocked.example.com/skin.zip',
        }),
      ]),
      url: Uri.parse('https://cdn.example.com/repo/skins.json'),
      allowed: (uri) => uri.host == 'cdn.example.com',
    );
    expect(catalog.skins.map((s) => s.id), ['ok']);
    expect(catalog.droppedSkins, 1);
    final s = catalog.skins.single;
    expect(s.path, Uri.parse('https://cdn.example.com/repo/dist/ok/skin.zip'));
    expect(
      s.preview['seekbar']?.light,
      Uri.parse('https://cdn.example.com/light.webp'),
    );
    expect(s.preview['seekbar']?.dark, isNull);
  });

  test('duplicate skin id keeps the first entry', () {
    final catalog = okCatalog(
      _catalogWithSkins([
        _skinEntry({'id': 'neon', 'name': 'First'}),
        _skinEntry({'id': 'neon', 'name': 'Second'}),
      ]),
    );
    expect(catalog.skins.single.name, 'First');
    expect(catalog.droppedSkins, 1);
  });

  test('bad skin entries drop only themselves; version 1 000 001 rejected', () {
    final bad = <Map<String, Object?>>[
      {'id': 'BAD'},
      {'name': ''},
      {'name': 'x' * 41},
      {'version': 0},
      {'version': 1000001},
      {'schema': 0},
      {'parts': <Object?>[]},
      {'path': 'ftp://cdn.example.com/skin.zip'},
      {'sha256': 'nope'},
      {'sha256': null},
      {'size': 0},
      {'size': null},
      {'size': maxSkinPackageBytes + 1},
    ];
    final missingSha = Map<String, Object?>.of(_skinEntry({'id': 'nosha'}))
      ..remove('sha256');
    final missingSize = Map<String, Object?>.of(_skinEntry({'id': 'nosize'}))
      ..remove('size');
    final catalog = okCatalog(
      _catalogWithSkins([
        for (var i = 0; i < bad.length; i++)
          _skinEntry({'id': 'bad$i', ...bad[i]}),
        missingSha,
        missingSize,
        _skinEntry({
          'id': 'good',
          'version': 1000000,
          'size': maxSkinPackageBytes,
        }),
      ]),
    );
    expect(catalog.skins.map((s) => s.id), ['good']);
    expect(catalog.skins.single.version, 1000000);
    expect(catalog.skins.single.size, maxSkinPackageBytes);
    expect(catalog.droppedSkins, bad.length + 2);
  });

  test('a bad root skins value drops only skins, never data', () {
    for (final badSkins in <Object?>[
      <String, Object?>{},
      'not-a-list',
      42,
      true,
    ]) {
      final catalog = okCatalog(
        _catalogWithSkins(badSkins, data: [entryJson()]),
      );
      expect(catalog.entries, hasLength(1), reason: '$badSkins');
      expect(catalog.skins, isEmpty, reason: '$badSkins');
      expect(
        catalog.skinsDropReason,
        CatalogSkinsDropReason.invalidType,
        reason: '$badSkins',
      );
    }
  });

  test('more than 500 skins drops the skins part while keeping data', () {
    List<Object?> many(int n) => [
      for (var i = 0; i < n; i++) _skinEntry({'id': 'skin-$i'}),
    ];
    final ok500 = okCatalog(_catalogWithSkins(many(500), data: [entryJson()]));
    expect(ok500.entries, hasLength(1));
    expect(ok500.skins, hasLength(500));
    expect(ok500.skinsDropReason, isNull);

    final over500 = okCatalog(
      _catalogWithSkins(many(501), data: [entryJson()]),
    );
    expect(over500.entries, hasLength(1));
    expect(over500.skins, isEmpty);
    expect(over500.droppedSkins, 501);
    expect(over500.skinsDropReason, CatalogSkinsDropReason.tooManyEntries);
  });

  test(
    'newer schema or unsupported-only parts stay listed with needsNewerApp',
    () {
      final catalog = okCatalog(
        _catalogWithSkins([
          _skinEntry({'id': 'v2', 'schema': 2}),
          _skinEntry({
            'id': 'cover-only',
            'parts': ['cover'],
          }),
          _skinEntry({
            'id': 'cassette',
            'parts': ['cover', 'seekbar'],
            'preview': {
              'seekbar': {'light': 's-l.webp', 'dark': 's-d.webp'},
              'cover': {'light': 'c-l.webp', 'dark': 'c-d.webp'},
            },
          }),
        ]),
      );
      expect(catalog.skins, hasLength(3));
      expect(catalog.skins[0].needsNewerApp, isTrue);
      expect(catalog.skins[1].needsNewerApp, isTrue);
      expect(catalog.skins[2].needsNewerApp, isFalse);
      expect(
        catalog.skins[2].preview.keys,
        unorderedEquals(['seekbar', 'cover']),
      );
    },
  );

  test('utf8 catalog parsing still enforces 1 MiB wire cap', () {
    final raw = Uint8List(maxCatalogBytes + 1);
    final res = parseCatalog(raw, catalogUrl, isReferenceAllowed: allowAll);
    expect(
      (res as Err<Catalog, CatalogProblem>).error,
      CatalogProblem.tooLarge,
    );
  });

  test('non-object entries inside skins drop only themselves', () {
    final raw = Uint8List.fromList(
      utf8.encode(jsonEncode(_catalogWithSkins([null, 5, 'x', _skinEntry()]))),
    );
    final catalog = (parseCatalog(
      raw,
      catalogUrl,
      isReferenceAllowed: allowAll,
    ) as Ok<Catalog, CatalogProblem>).value;
    expect(catalog.skins, hasLength(1));
    expect(catalog.droppedSkins, 3);
  });
}
