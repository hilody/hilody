import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/test_db.dart';

const _skinId1 = 'skin-00000000000000000000000000000001';
const _skinId2 = 'skin-00000000000000000000000000000002';

Future<void> _insertSkin(
  AppDatabase db, [
  Map<String, Object?> over = const {},
]) {
  final row = <String, Object?>{
    'install_id': _skinId1,
    'id': 'neon',
    'version': 1,
    'parts': '["seekbar"]',
    'manifest_json': '{"schema":1,"id":"neon","version":1,"name":"Neon"}',
    'package_dir': 'v1-100',
    'package_sha256': 'a' * 64,
    'size': 1234,
    'origin': 'file',
    'installed_at': 10,
    'updated_at': 10,
    ...over,
  };
  return db.customStatement(
    'INSERT INTO skins (${row.keys.join(', ')}) '
    'VALUES (${List.filled(row.length, '?').join(', ')})',
    row.values.toList(),
  );
}

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDb());
  tearDown(() => db.close());

  group('skins CHECK and UNIQUE constraints', () {
    test('accepts valid file and repo skin rows', () async {
      await _insertSkin(db);
      await _insertSkin(db, {
        'install_id': _skinId2,
        'id': 'neon',
        'origin': 'repo',
        'repo_url': 'https://r.example.com/skins.json',
      });
      final rows = await db.select(db.skins).get();
      expect(rows, hasLength(2));
    });

    test('origin repo requires repo_url', () async {
      await expectLater(
        _insertSkin(db, {'origin': 'repo'}),
        throwsConstraint('skins_origin_repo'),
      );
    });

    test('origin file forbids repo_url', () async {
      await expectLater(
        _insertSkin(db, {
          'origin': 'file',
          'repo_url': 'https://r.example.com/skins.json',
        }),
        throwsConstraint('skins_origin_repo'),
      );
    });

    test('unknown origin is refused by CHECK', () async {
      for (final bad in ['link', 'zip', '']) {
        await expectLater(
          _insertSkin(db, {'origin': bad}),
          throwsConstraint('CHECK'),
          reason: bad,
        );
      }
    });

    test('(repo_url, id) is unique for repo skins', () async {
      await _insertSkin(db, {
        'install_id': _skinId1,
        'id': 'neon',
        'origin': 'repo',
        'repo_url': 'https://r.example.com/skins.json',
      });
      await expectLater(
        _insertSkin(db, {
          'install_id': _skinId2,
          'id': 'neon',
          'origin': 'repo',
          'repo_url': 'https://r.example.com/skins.json',
        }),
        throwsConstraint('UNIQUE'),
      );
      // Same skin id in a different repo is allowed by the unique index.
      await _insertSkin(db, {
        'install_id': _skinId2,
        'id': 'neon',
        'origin': 'repo',
        'repo_url': 'https://other.example.com/skins.json',
      });
      expect(await db.select(db.skins).get(), hasLength(2));
    });
  });

  group('v1 -> v2 migration', () {
    late Directory dir;
    late File file;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('hilody_mig_v2_');
      file = File('${dir.path}/hilody.db');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test(
      'real v1 database with data upgrades to v2 without losing rows',
      () async {
        // Build a real database file with populated v1 tables, then rewind it
        // to an authentic v1 state (no skins table, user_version = 1).
        final seed = AppDatabase.file(file);
        final source = await addSource(seed);
        final track = await addTrack(seed, source, locator: 'song.flac');
        await addPlay(seed, track, playedAt: 100);
        await seed
            .into(seed.extensionSchema)
            .insert(
              ExtensionSchemaCompanion.insert(extensionId: 'pro', version: 2),
            );
        await seed
            .into(seed.pluginRepos)
            .insert(
              PluginReposCompanion.insert(
                url: 'https://r.example.com/plugins.json',
                name: 'Hilody',
                addedAt: 50,
                addressClass: 'public',
              ),
            );
        await seed.customStatement(
          'INSERT INTO plugins (install_id, kind, name, version, api_version, '
          'manifest_json, package_dir, package_sha256, origin, '
          'consented_hosts_json, installed_at, updated_at) VALUES '
          "(?, 'lyrics', 'Lyr', 1, 1, '{}', 'v1-1', ?, 'file', '[]', 10, 10)",
          ['plugin-${'1' * 32}', 'b' * 64],
        );
        await seed.close();

        final raw = sqlite.sqlite3.open(file.path);
        try {
          raw
            ..execute('DROP INDEX skins_repo_entry')
            ..execute('DROP TABLE skins')
            ..execute('PRAGMA user_version = 1');
        } finally {
          raw.close();
        }

        // Open as v2: migration creates skins + index, schema guard passes.
        final upgraded = AppDatabase.file(file);
        addTearDown(upgraded.close);

        final userVersion =
            (await upgraded.customSelect('PRAGMA user_version').getSingle())
                .read<int>('user_version');
        expect(userVersion, 2);

        // Existing v1 data is intact.
        expect(await upgraded.select(upgraded.sources).get(), hasLength(1));
        expect(await upgraded.select(upgraded.tracks).get(), hasLength(1));
        expect(
          (await upgraded.select(upgraded.playStats).getSingle()).playCount,
          1,
        );
        expect(
          (await upgraded.select(upgraded.extensionSchema).getSingle()).version,
          2,
        );
        expect(await upgraded.select(upgraded.pluginRepos).get(), hasLength(1));
        expect(await upgraded.select(upgraded.plugins).get(), hasLength(1));

        // New skins table works immediately after upgrade.
        await _insertSkin(upgraded, {
          'origin': 'repo',
          'repo_url': 'https://r.example.com/skins.json',
        });
        final saved = await upgraded.select(upgraded.skins).getSingle();
        expect(saved.installId, _skinId1);
        expect(saved.id, 'neon');
        expect(saved.size, 1234);
      },
    );
  });
}
