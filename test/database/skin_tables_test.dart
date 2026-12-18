import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/old_database_file.dart';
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
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      dir = Directory.systemTemp.createTempSync('hilody_mig_v2_');
      file = File('${dir.path}/hilody.db');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    /// Builds a populated v1 database from the frozen v1 schema fixture.
    void seedFrozenV1(File target, {void Function(sqlite.Database)? mutate}) {
      final schemaSql = File('test/database/fixtures/schema_v1.sql')
          .readAsStringSync();
      final raw = sqlite.sqlite3.open(target.path);
      try {
        configureConnection(raw);
        raw
          ..execute(schemaSql)
          ..execute(
            'INSERT INTO sources (uid, kind, name, added_at, updated_at) '
            "VALUES ('src:1', 'local', 'Music', 1, 1)",
          )
          ..execute(
            'INSERT INTO tracks (uid, source_id, locator, rel_path, title, '
            'added_at, updated_at) '
            "VALUES ('trk:1', 1, 'song.flac', 'song.flac', 'Song', 1, 1)",
          )
          ..execute(
            'INSERT INTO play_log (uid, track_id, played_at, device_id, '
            'updated_at) VALUES (\'pl:1\', 1, 100, \'dev-1\', 100)',
          )
          ..execute(
            "INSERT INTO extension_schema (extension_id, version) "
            "VALUES ('pro', 2)",
          )
          ..execute(
            'INSERT INTO plugin_repos (url, name, added_at, address_class) '
            "VALUES ('https://r.example.com/plugins.json', 'Hilody', 50, 'public')",
          )
          ..execute(
            'INSERT INTO plugins (install_id, kind, name, version, '
            'api_version, manifest_json, package_dir, package_sha256, origin, '
            'consented_hosts_json, installed_at, updated_at) VALUES '
            "(?, 'lyrics', 'Lyr', 1, 1, '{}', 'v1-1', ?, 'file', '[]', 10, 10)",
            ['plugin-${'1' * 32}', 'b' * 64],
          );
        mutate?.call(raw);
      } finally {
        raw.close();
      }
    }

    Future<void> expectV1DataIntact(AppDatabase upgraded) async {
      final userVersion =
          (await upgraded.customSelect('PRAGMA user_version').getSingle())
              .read<int>('user_version');
      expect(userVersion, 2);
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
    }

    Future<String> skinsTableSql() async {
      final ref = openTestDb();
      try {
        return (await ref
                .customSelect(
                  "SELECT sql FROM sqlite_master "
                  "WHERE type = 'table' AND name = 'skins'",
                )
                .getSingle())
            .read<String>('sql');
      } finally {
        await ref.close();
      }
    }

    test('frozen v1 database with data upgrades to v2 without losing rows and '
        'passes the schema guard check', () async {
      seedFrozenV1(file);

      final upgraded = AppDatabase.file(file);
      await expectV1DataIntact(upgraded);
      await upgraded.verifySchemaMatchesReference();

      await _insertSkin(upgraded, {
        'origin': 'repo',
        'repo_url': 'https://r.example.com/skins.json',
      });
      final saved = await upgraded.select(upgraded.skins).getSingle();
      expect(saved.installId, _skinId1);
      expect(saved.id, 'neon');
      expect(saved.size, 1234);
      await upgraded.close();

      // Reopen at v2 so the same-version schema guard runs automatically.
      final reopened = AppDatabase.file(file);
      addTearDown(reopened.close);
      await expectV1DataIntact(reopened);
      expect(await reopened.select(reopened.skins).get(), hasLength(1));
    });

    test(
      'interrupted upgrade with skins table already created recovers cleanly',
      () async {
        final tableSql = await skinsTableSql();
        seedFrozenV1(
          file,
          mutate: (raw) {
            raw
              ..execute(tableSql)
              ..execute('PRAGMA user_version = 1');
          },
        );

        final upgraded = AppDatabase.file(file);
        await expectV1DataIntact(upgraded);
        await upgraded.verifySchemaMatchesReference();
        await upgraded.close();

        for (var i = 0; i < 2; i++) {
          final reopened = AppDatabase.file(file);
          await expectV1DataIntact(reopened);
          await reopened.close();
        }
      },
    );

    test('interrupted upgrade with both skins table and index already created '
        'recovers cleanly', () async {
      final tableSql = await skinsTableSql();
      seedFrozenV1(
        file,
        mutate: (raw) {
          raw
            ..execute(tableSql)
            ..execute(
              'CREATE UNIQUE INDEX skins_repo_entry ON skins (repo_url, id)',
            )
            ..execute('PRAGMA user_version = 1');
        },
      );

      final upgraded = AppDatabase.file(file);
      await expectV1DataIntact(upgraded);
      await upgraded.verifySchemaMatchesReference();
      await upgraded.close();

      for (var i = 0; i < 2; i++) {
        final reopened = AppDatabase.file(file);
        await expectV1DataIntact(reopened);
        await reopened.close();
      }
    });

    test('downgrade from a newer schema version is refused without modifying '
        'data or version', () async {
      final seed = AppDatabase.file(file);
      final source = await addSource(seed);
      await addTrack(seed, source, locator: 'keep.flac');
      await _insertSkin(seed);
      await seed.close();

      final stamp = sqlite.sqlite3.open(file.path);
      try {
        stamp
          ..execute('CREATE TABLE future_v3 (id INTEGER PRIMARY KEY)')
          ..execute('INSERT INTO future_v3 (id) VALUES (42)')
          ..execute('PRAGMA user_version = 3');
      } finally {
        stamp.close();
      }

      final olderBuild = AppDatabase.file(file);
      addTearDown(olderBuild.close);
      await expectLater(
        olderBuild.openedConnection(),
        throwsA(
          allOf(
            predicate(isNewerSchemaError, 'isNewerSchemaError'),
            predicate((Object e) => !isOldSchemaError(e), '!isOldSchemaError'),
          ),
        ),
      );

      final check = sqlite.sqlite3.open(file.path);
      try {
        expect(check.select('PRAGMA user_version').first['user_version'], 3);
        expect(check.select('SELECT id FROM future_v3').first['id'], 42);
        expect(check.select('SELECT COUNT(*) AS n FROM tracks').first['n'], 1);
        expect(check.select('SELECT COUNT(*) AS n FROM skins').first['n'], 1);
      } finally {
        check.close();
      }
    });

    test('schema guard skips opens where a migration ran', () async {
      seedFrozenV1(
        file,
        mutate: (raw) {
          // Introduce schema drift on a v1 index: a migration open must not
          // trip the dev schema guard, whereas a same-version open would.
          raw.execute('DROP INDEX tracks_language');
        },
      );

      final upgraded = AppDatabase.file(file);
      addTearDown(upgraded.close);
      await expectV1DataIntact(upgraded);
    });
  });
}
