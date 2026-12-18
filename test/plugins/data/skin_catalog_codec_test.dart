import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/repos/catalog_codec.dart';
import 'package:hilody/src/plugins/data/repos/catalog_fetch.dart';
import 'package:hilody/src/plugins/domain/catalog/catalog.dart';
import 'package:hilody/src/plugins/domain/catalog/catalog_parser.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';

import 'services_test_support.dart';

void main() {
  final repoUrl = Uri.parse(
    'https://raw.githubusercontent.com/hilody/hilody-skins/main/skins.json',
  );

  test('codec round-trip preserves all 28 fixture skins and plugin data', () {
    final bytes = File('test/plugins/fixtures/skins/skins.json')
        .readAsBytesSync();
    final parsed = switch (parseCatalog(
      bytes,
      repoUrl,
      isReferenceAllowed: (_) => true,
    )) {
      Ok(:final value) => value,
      Err(:final error) => fail('parse failed: $error'),
    };
    final combined = Catalog(
      name: parsed.name,
      author: parsed.author,
      entries: [
        CatalogEntry(
          slug: 'demo-lyrics',
          kind: PluginKind.lyrics,
          name: 'Demo Lyrics',
          version: 1,
          apiVersion: 1,
          hosts: const ['example.com'],
          path: Uri.parse('https://cdn.example.com/demo.zip'),
        ),
      ],
      dropped: 0,
      skins: parsed.skins,
    );

    final encoded = encodeCatalogChecked(combined);
    expect(encoded.skinsDroppedReason, isNull);
    expect(
      utf8.encode(encoded.json).length,
      lessThanOrEqualTo(maxCatalogBytes),
    );

    final decoded = switch (decodeCatalog(
      encoded.json,
      Uri.parse('https://other.example.com/redirected/skins.json'),
      AddressKind.public,
    )) {
      Ok(:final value) => value,
      Err(:final error) => fail('decode failed: $error'),
    };
    expect(decoded.entries, hasLength(1));
    expect(decoded.entries.single.slug, 'demo-lyrics');
    expect(decoded.skins, hasLength(28));
    for (var i = 0; i < 28; i++) {
      final a = parsed.skins[i];
      final b = decoded.skins[i];
      expect(b.id, a.id);
      expect(b.name, a.name);
      expect(b.version, a.version);
      expect(b.schema, a.schema);
      expect(b.author, a.author);
      expect(b.description, a.description);
      expect(b.license, a.license);
      expect(b.parts, a.parts);
      expect(b.path, a.path);
      expect(b.size, a.size);
      expect(b.sha256, a.sha256);
      expect(b.preview['seekbar']?.light, a.preview['seekbar']?.light);
      expect(b.preview['seekbar']?.dark, a.preview['seekbar']?.dark);
    }
  });

  test('catalog with only data encodes without adding skins', () {
    final catalog = Catalog(
      name: 'Only Plugins',
      author: 'a',
      entries: [
        CatalogEntry(
          slug: 'lyrics',
          kind: PluginKind.lyrics,
          name: 'Lyrics',
          version: 1,
          apiVersion: 1,
          hosts: const ['example.com'],
          path: Uri.parse('https://cdn.example.com/p.zip'),
        ),
      ],
      dropped: 0,
    );
    final encoded = encodeCatalogChecked(catalog);
    expect(encoded.skinsDroppedReason, isNull);
    final raw = jsonDecode(encoded.json) as Map<String, dynamic>;
    expect(raw.containsKey('skins'), isFalse);
  });

  test(
    'encoded catalog over 1 MiB drops skins, keeps data, and records reason',
    () {
      final longHostPath = 'https://cdn.example.com/${'p' * 700}';
      final skins = [
        for (var i = 0; i < 500; i++)
          CatalogSkinEntry(
            id: 'skin-$i',
            name: 'Skin $i',
            version: 1,
            schema: 1,
            author: 'author',
            description: 'd' * 200,
            license: 'CC0-1.0',
            parts: const ['seekbar'],
            path: Uri.parse('$longHostPath/skin-$i.zip'),
            size: 12345,
            sha256: 'a' * 64,
            preview: {
              'seekbar': CatalogSkinPreview(
                light: Uri.parse('$longHostPath/skin-$i-light.webp'),
                dark: Uri.parse('$longHostPath/skin-$i-dark.webp'),
              ),
            },
          ),
      ];
      final catalog = Catalog(
        name: 'Big Repo',
        author: 'hilody',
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
      );

      final encoded = encodeCatalogChecked(catalog);
      expect(
        encoded.skinsDroppedReason,
        CatalogSkinsDropReason.encodedTooLarge,
      );
      expect(
        utf8.encode(encoded.json).length,
        lessThanOrEqualTo(maxCatalogBytes),
      );

      final decoded = switch (decodeCatalog(
        encoded.json,
        repoUrl,
        AddressKind.public,
      )) {
        Ok(:final value) => value,
        Err(:final error) => fail('decode failed: $error'),
      };
      expect(decoded.entries.map((e) => e.slug), ['keep-me']);
      expect(decoded.skins, isEmpty);
      expect(decoded.skinsDropReason, CatalogSkinsDropReason.encodedTooLarge);
    },
  );

  test('fetchCatalog drops skins in memory to match storage when encoded size '
      'exceeds 1 MiB', () async {
    final baseUrl = Uri.parse(
      'https://cdn.example.com/${'p' * 650}/skins.json',
    );
    final wireJson = jsonEncode({
      'metadata': {'name': 'Big Repo', 'author': 'hilody'},
      'data': [
        {
          'slug': 'keep-me',
          'type': 'lyrics',
          'name': 'Keep Me',
          'version': 1,
          'apiVersion': 1,
          'hosts': ['example.com'],
          'path': 'keep.zip',
        },
      ],
      'skins': [
        for (var i = 0; i < 500; i++)
          {
            'id': 'skin-$i',
            'name': 'Skin $i',
            'version': 1,
            'schema': 1,
            'parts': ['seekbar'],
            'path': 's$i.zip',
            'size': 2048,
            'sha256': 'a' * 64,
            'preview': {
              'seekbar': {'light': 'l$i.webp', 'dark': 'd$i.webp'},
            },
          },
      ],
    });
    final wireBytes = Uint8List.fromList(utf8.encode(wireJson));
    expect(wireBytes.length, lessThanOrEqualTo(maxCatalogBytes));

    final fetcher = FakeFetcher(
      (_) async => served(wireBytes, url: baseUrl, kind: AddressKind.public),
    );
    final fetched = switch (await fetchCatalog(fetcher, baseUrl)) {
      Ok(:final value) => value,
      Err(:final error) => fail('fetch failed: ${error.error}'),
    };

    expect(fetched.catalog.entries.map((e) => e.slug), ['keep-me']);
    expect(fetched.catalog.skins, isEmpty);
    expect(
      fetched.catalog.skinsDropReason,
      CatalogSkinsDropReason.encodedTooLarge,
    );
    expect(fetched.skinsDroppedReason, CatalogSkinsDropReason.encodedTooLarge);

    final decoded = switch (decodeCatalog(
      fetched.stored,
      baseUrl,
      fetched.kind,
    )) {
      Ok(:final value) => value,
      Err(:final error) => fail('decode failed: $error'),
    };
    expect(decoded.entries.map((e) => e.slug), ['keep-me']);
    expect(decoded.skins, isEmpty);
    expect(decoded.skinsDropReason, CatalogSkinsDropReason.encodedTooLarge);
  });
}
