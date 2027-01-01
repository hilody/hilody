import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart'
    show
        ApplyInterceptor,
        MigrationStrategy,
        OpeningDetails,
        QueryExecutor,
        QueryExecutorUser,
        QueryInterceptor,
        TransactionExecutor,
        driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/old_database_file.dart';
import 'package:hilody/src/database/schema_guard.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/pro_like_database.dart';
import 'support/test_db.dart';

const _v3Objects = {'table:saved_item_tracks', 'index:saved_item_tracks_track'};

const _v2DataTables = <(String table, String orderBy)>[
  ('sources', 'id'),
  ('tracks', 'id'),
  ('playlists', 'id'),
  ('playlist_entries', 'id'),
  ('play_log', 'id'),
  ('play_stats', 'track_id'),
  ('saved_items', 'id'),
];

const _v1DataTables = <(String table, String orderBy)>[
  ('sources', 'id'),
  ('tracks', 'id'),
];

const _savedItemTracksTableSql =
    'CREATE TABLE "saved_item_tracks" ('
    '"saved_item_id" INTEGER NOT NULL REFERENCES saved_items (id) ON DELETE CASCADE, '
    '"track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, '
    '"position" INTEGER NOT NULL, '
    '"kept" INTEGER NOT NULL DEFAULT 0 CHECK("kept" IN (0, 1)), '
    '"added_at" INTEGER NOT NULL, '
    '"deleted_at" INTEGER NULL, '
    'PRIMARY KEY ("saved_item_id", "track_id"))';

const _savedItemTracksIndexSql =
    'CREATE INDEX saved_item_tracks_track ON saved_item_tracks '
    '(track_id, deleted_at, saved_item_id)';

void main() {
  group('schema v3 migration', () {
    late Directory dir;
    late File file;

    setUp(() {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      dir = Directory.systemTemp.createTempSync('hilody_mig_v3_');
      file = File('${dir.path}/hilody.db');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    List<Map<String, Object?>> snapshotSchema(sqlite.Database raw) => [
      for (final r in raw.select(
        'SELECT type, name, tbl_name, sql FROM sqlite_master '
        'ORDER BY type, name',
      ))
        {
          'type': r['type'],
          'name': r['name'],
          'tbl_name': r['tbl_name'],
          'sql': r['sql'],
        },
    ];

    Map<String, List<Map<String, Object?>>> snapshotDataRaw(
      sqlite.Database raw, [
      List<(String, String)> tables = _v2DataTables,
    ]) => {
      for (final (table, orderBy) in tables)
        table: [
          for (final r in raw.select('SELECT * FROM $table ORDER BY $orderBy'))
            Map<String, Object?>.of(r),
        ],
    };

    Future<Map<String, List<Map<String, Object?>>>> snapshotData(
      AppDatabase db, [
      List<(String, String)> tables = _v2DataTables,
    ]) async => {
      for (final (table, orderBy) in tables)
        table: [
          for (final r
              in await db
                  .customSelect('SELECT * FROM $table ORDER BY $orderBy')
                  .get())
            Map<String, Object?>.of(r.data),
        ],
    };

    Map<String, List<Map<String, Object?>>> seedFrozenV2(
      File target, {
      void Function(sqlite.Database)? mutate,
      bool deleteMode = false,
    }) {
      final schemaSql = File('test/database/fixtures/schema_v2.sql')
          .readAsStringSync();
      final raw = sqlite.sqlite3.open(target.path);
      try {
        if (!deleteMode) configureConnection(raw);
        raw
          ..execute(schemaSql)
          ..execute(
            'INSERT INTO sources (uid, kind, name, added_at, updated_at) '
            "VALUES ('src:local', 'local', 'Music', 1, 1)",
          )
          ..execute(
            'INSERT INTO sources (uid, kind, name, root, added_at, updated_at) '
            "VALUES ('src:plugin', 'plugin', 'Stream', 'inst-1', 2, 2)",
          )
          ..execute(
            'INSERT INTO tracks (uid, source_id, locator, rel_path, title, '
            'status, in_library, added_at, updated_at) '
            "VALUES ('trk:local', 1, 'a.flac', 'a.flac', 'Local Song', "
            "'present', 0, 10, 10)",
          )
          ..execute(
            'INSERT INTO tracks (uid, source_id, locator, rel_path, title, '
            'status, in_library, added_at, updated_at) '
            "VALUES ('trk:rem-in', 2, 'r1', 'r1', 'Remote In', "
            "'remote', 1, 20, 20)",
          )
          ..execute(
            'INSERT INTO tracks (uid, source_id, locator, rel_path, title, '
            'status, in_library, added_at, updated_at) '
            "VALUES ('trk:rem-out', 2, 'r2', 'r2', 'Remote Out', "
            "'remote', 0, 30, 30)",
          )
          ..execute(
            'INSERT INTO playlists (uid, name, kind, created_at, updated_at) '
            "VALUES ('favorites', 'Favorites', 'favorites', 10, 10)",
          )
          ..execute(
            'INSERT INTO playlists (uid, name, kind, created_at, updated_at) '
            "VALUES ('pl:user', 'Mix', NULL, 11, 11)",
          )
          ..execute(
            'INSERT INTO playlists (uid, name, kind, created_at, updated_at, saved_at) '
            "VALUES ('pl:queue', 'Queue', 'queue', 12, 12, 12)",
          )
          ..execute(
            'INSERT INTO playlist_entries (uid, playlist_id, track_id, sort_key, '
            'added_at, updated_at) '
            "VALUES ('pe:fav', 1, 2, 'a0', 20, 20)",
          )
          ..execute(
            'INSERT INTO playlist_entries (uid, playlist_id, track_id, sort_key, '
            'added_at, updated_at) '
            "VALUES ('pe:mix', 2, 1, 'a0', 21, 21)",
          )
          ..execute(
            'INSERT INTO playlist_entries (uid, playlist_id, track_id, sort_key, '
            'added_at, updated_at) '
            "VALUES ('pe:q', 3, 3, 'a0', 22, 22)",
          )
          ..execute(
            'INSERT INTO play_log (uid, track_id, played_at, device_id, updated_at) '
            "VALUES ('play:1', 1, 100, 'dev-1', 100)",
          )
          ..execute(
            'INSERT INTO saved_items (uid, kind, source_id, remote_id, '
            'snapshot_json, saved_at, updated_at) '
            "VALUES ('saved:alb1', 'album', 2, 'alb-1', '{\"title\":\"Alb\"}', 50, 50)",
          );
        mutate?.call(raw);
        if (deleteMode) {
          raw.execute('PRAGMA journal_mode = DELETE');
        }
        return snapshotDataRaw(raw);
      } finally {
        raw.close();
      }
    }

    Map<String, List<Map<String, Object?>>> seedFrozenV1(
      File target, {
      void Function(sqlite.Database)? mutate,
      bool deleteMode = false,
    }) {
      final schemaSql = File('test/database/fixtures/schema_v1.sql')
          .readAsStringSync();
      final raw = sqlite.sqlite3.open(target.path);
      try {
        if (!deleteMode) configureConnection(raw);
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
          );
        mutate?.call(raw);
        if (deleteMode) {
          raw.execute('PRAGMA journal_mode = DELETE');
        }
        return snapshotDataRaw(raw, _v1DataTables);
      } finally {
        raw.close();
      }
    }

    Future<int> userVersionOf(AppDatabase db) async =>
        (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
          'user_version',
        );

    Future<int> rowCount(AppDatabase db, String table) async =>
        (await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle())
            .read<int>('n');

    Future<void> expectV2DataIntact(
      AppDatabase db, {
      Map<String, List<Map<String, Object?>>>? expected,
    }) async {
      expect(await userVersionOf(db), AppDatabase.currentSchemaVersion);
      expect(await rowCount(db, 'sources'), 2);
      expect(await rowCount(db, 'tracks'), 3);
      expect(await rowCount(db, 'playlists'), 3);
      expect(await rowCount(db, 'playlist_entries'), 3);
      expect(await rowCount(db, 'play_log'), 1);
      expect(await rowCount(db, 'saved_items'), 1);
      expect(await rowCount(db, 'saved_item_tracks'), 0);

      final actual = await snapshotData(db);
      if (expected != null) {
        expect(actual, expected);
      }
      expect(
        actual['tracks']!
            .map(
              (r) => (
                r['uid'],
                r['title'],
                r['locator'],
                r['status'],
                r['in_library'],
                r['lib'],
              ),
            )
            .toList(),
        [
          ('trk:local', 'Local Song', 'a.flac', 'present', 0, 1),
          ('trk:rem-in', 'Remote In', 'r1', 'remote', 1, 1),
          ('trk:rem-out', 'Remote Out', 'r2', 'remote', 0, 0),
        ],
      );
    }

    Future<String> referenceObjectSql(String type, String name) async {
      final ref = openTestDb();
      try {
        final schema = await dumpSchema(ref);
        return schema['$type:$name']!.sql;
      } finally {
        await ref.close();
      }
    }

    test('fresh database opens at current version with both new schema objects and passes reopen', () async {
      final fresh = AppDatabase.file(file);
      expect(await userVersionOf(fresh), AppDatabase.currentSchemaVersion);
      final schema = await dumpSchema(fresh);
      expect(schema.keys, containsAll(_v3Objects));
      await fresh.verifySchemaMatchesReference();
      await fresh.close();

      final reopened = AppDatabase.file(file);
      addTearDown(reopened.close);
      expect(await userVersionOf(reopened), AppDatabase.currentSchemaVersion);
      expect((await dumpSchema(reopened)).keys, containsAll(_v3Objects));
    });

    test('frozen v2 database with data upgrades to v3 preserving every row and passes reopen', () async {
      final before = seedFrozenV2(file);

      final upgraded = AppDatabase.file(file);
      await expectV2DataIntact(upgraded, expected: before);
      await upgraded.verifySchemaMatchesReference();
      await upgraded.close();

      final reopened = AppDatabase.file(file);
      addTearDown(reopened.close);
      await expectV2DataIntact(reopened, expected: before);
    });

    test('frozen v1 database upgrades directly to v3 in one transaction and passes reopen', () async {
      final before = seedFrozenV1(file);
      final spy = _DdlSpyInterceptor();

      final upgraded = AppDatabase(
        NativeDatabase(file, setup: configureConnection).interceptWith(spy),
      );
      expect(await userVersionOf(upgraded), AppDatabase.currentSchemaVersion);
      expect(spy.transactionsStarted, 1);
      expect(await snapshotData(upgraded, _v1DataTables), before);
      expect(await rowCount(upgraded, 'saved_item_tracks'), 0);
      await upgraded.verifySchemaMatchesReference();
      await upgraded.close();

      final reopened = AppDatabase.file(file);
      addTearDown(reopened.close);
      expect(await userVersionOf(reopened), AppDatabase.currentSchemaVersion);
      expect(await snapshotData(reopened, _v1DataTables), before);
    });

    test(
      'interrupted v2 to v3 with both objects already exact upgrades cleanly',
      () async {
        final tableSql = await referenceObjectSql('table', 'saved_item_tracks');
        final indexSql = await referenceObjectSql(
          'index',
          'saved_item_tracks_track',
        );
        seedFrozenV2(
          file,
          mutate: (raw) {
            raw
              ..execute(tableSql)
              ..execute(indexSql)
              ..execute('PRAGMA user_version = 2');
          },
        );

        final upgraded = AppDatabase.file(file);
        await expectV2DataIntact(upgraded);
        await upgraded.verifySchemaMatchesReference();
        await upgraded.close();

        final reopened = AppDatabase.file(file);
        addTearDown(reopened.close);
        await expectV2DataIntact(reopened);
      },
    );

    test('interrupted v2 to v3 with exact table and missing index creates the index', () async {
      final tableSql = await referenceObjectSql('table', 'saved_item_tracks');
      seedFrozenV2(
        file,
        mutate: (raw) {
          raw
            ..execute(tableSql)
            ..execute('PRAGMA user_version = 2');
        },
      );

      final upgraded = AppDatabase.file(file);
      await expectV2DataIntact(upgraded);
      await upgraded.verifySchemaMatchesReference();
      await upgraded.close();

      final reopened = AppDatabase.file(file);
      addTearDown(reopened.close);
      await expectV2DataIntact(reopened);
    });

    test('interrupted v2 to v3 with wrong saved_item_tracks shape is refused unchanged', () async {
      late List<Map<String, Object?>> schemaBefore;
      seedFrozenV2(
        file,
        deleteMode: true,
        mutate: (raw) {
          raw
            ..execute(
              'CREATE TABLE saved_item_tracks '
              '(saved_item_id INTEGER, track_id INTEGER)',
            )
            ..execute('PRAGMA user_version = 2');
          schemaBefore = snapshotSchema(raw);
        },
      );
      expect(File('${file.path}-wal').existsSync(), isFalse);

      final failing = AppDatabase.file(file);
      addTearDown(failing.close);
      await expectLater(
        failing.openedConnection(),
        throwsA(
          allOf(
            predicate(
              isIncompatibleMigrationError,
              'isIncompatibleMigrationError',
            ),
            predicate((Object e) => !isOldSchemaError(e), '!isOldSchemaError'),
            predicate(
              (Object e) => !isNewerSchemaError(e),
              '!isNewerSchemaError',
            ),
            predicate(
              (Object e) => e.toString().contains(
                '(v2 -> v${AppDatabase.currentSchemaVersion})',
              ),
              'mentions (v2 -> v${AppDatabase.currentSchemaVersion})',
            ),
          ),
        ),
      );

      expect(File('${file.path}-wal').existsSync(), isFalse);
      final check = sqlite.sqlite3.open(file.path);
      try {
        expect(
          (check.select('PRAGMA journal_mode').first['journal_mode']! as String)
              .toLowerCase(),
          'delete',
        );
        expect(check.select('PRAGMA user_version').first['user_version'], 2);
        expect(snapshotSchema(check), schemaBefore);
        expect(check.select('SELECT COUNT(*) AS n FROM tracks').first['n'], 3);
      } finally {
        check.close();
      }
    });

    test('interrupted v2 to v3 with wrong index SQL or extra index on saved_item_tracks is refused unchanged', () async {
      final tableSql = await referenceObjectSql('table', 'saved_item_tracks');
      final indexSql = await referenceObjectSql(
        'index',
        'saved_item_tracks_track',
      );
      final cases = <(String, void Function(sqlite.Database))>[
        (
          'wrong_index_sql',
          (raw) => raw
            ..execute(tableSql)
            ..execute(
              'CREATE INDEX saved_item_tracks_track '
              'ON saved_item_tracks (track_id)',
            ),
        ),
        (
          'extra_index',
          (raw) => raw
            ..execute(tableSql)
            ..execute(indexSql)
            ..execute(
              'CREATE INDEX saved_item_tracks_extra '
              'ON saved_item_tracks (added_at)',
            ),
        ),
      ];

      for (final (name, mutate) in cases) {
        final target = File('${dir.path}/$name.db');
        late List<Map<String, Object?>> schemaBefore;
        seedFrozenV2(
          target,
          deleteMode: true,
          mutate: (raw) {
            mutate(raw);
            raw.execute('PRAGMA user_version = 2');
            schemaBefore = snapshotSchema(raw);
          },
        );
        expect(File('${target.path}-wal').existsSync(), isFalse);

        final failing = AppDatabase.file(target);
        addTearDown(failing.close);
        await expectLater(
          failing.openedConnection(),
          throwsA(
            allOf(
              predicate(
                isIncompatibleMigrationError,
                'isIncompatibleMigrationError',
              ),
              predicate(
                (Object e) => !isOldSchemaError(e),
                '!isOldSchemaError',
              ),
              predicate(
                (Object e) => e.toString().contains(
                  '(v2 -> v${AppDatabase.currentSchemaVersion})',
                ),
                'mentions (v2 -> v${AppDatabase.currentSchemaVersion})',
              ),
            ),
          ),
          reason: name,
        );

        expect(File('${target.path}-wal').existsSync(), isFalse);
        final check = sqlite.sqlite3.open(target.path);
        try {
          expect(
            (check.select('PRAGMA journal_mode').first['journal_mode']!
                    as String)
                .toLowerCase(),
            'delete',
            reason: name,
          );
          expect(
            check.select('PRAGMA user_version').first['user_version'],
            2,
            reason: name,
          );
          expect(snapshotSchema(check), schemaBefore, reason: name);
          expect(
            check.select('SELECT COUNT(*) AS n FROM tracks').first['n'],
            3,
            reason: name,
          );
        } finally {
          check.close();
        }
      }
    });

    test(
      'v1 database that already has exact skins and v3 objects upgrades to v3',
      () async {
        final skinsSql = await referenceObjectSql('table', 'skins');
        final skinsIdxSql = await referenceObjectSql(
          'index',
          'skins_repo_entry',
        );
        final sitSql = await referenceObjectSql('table', 'saved_item_tracks');
        final sitIdxSql = await referenceObjectSql(
          'index',
          'saved_item_tracks_track',
        );
        seedFrozenV1(
          file,
          mutate: (raw) {
            raw
              ..execute(skinsSql)
              ..execute(skinsIdxSql)
              ..execute(sitSql)
              ..execute(sitIdxSql)
              ..execute('PRAGMA user_version = 1');
          },
        );

        final upgraded = AppDatabase.file(file);
        expect(await userVersionOf(upgraded), AppDatabase.currentSchemaVersion);
        expect(await rowCount(upgraded, 'tracks'), 1);
        await upgraded.verifySchemaMatchesReference();
        await upgraded.close();

        final reopened = AppDatabase.file(file);
        addTearDown(reopened.close);
        expect(await userVersionOf(reopened), AppDatabase.currentSchemaVersion);
      },
    );

    test('v2 database missing a v2 table or with altered tracks is refused before DDL', () async {
      final cases = <(String, void Function(sqlite.Database))>[
        ('missing_skins', (raw) => raw.execute('DROP TABLE skins')),
        (
          'altered_tracks',
          (raw) => raw.execute('ALTER TABLE tracks ADD COLUMN stray TEXT'),
        ),
      ];

      for (final (name, mutate) in cases) {
        final target = File('${dir.path}/v2_$name.db');
        late List<Map<String, Object?>> schemaBefore;
        seedFrozenV2(
          target,
          deleteMode: true,
          mutate: (raw) {
            mutate(raw);
            raw.execute('PRAGMA user_version = 2');
            schemaBefore = snapshotSchema(raw);
          },
        );

        final spy = _DdlSpyInterceptor();
        final failing = AppDatabase(
          NativeDatabase(target, setup: configureConnection).interceptWith(spy),
        );
        addTearDown(failing.close);

        await expectLater(
          failing.openedConnection(),
          throwsA(
            allOf(
              predicate(
                isIncompatibleMigrationError,
                'isIncompatibleMigrationError',
              ),
              predicate(
                (Object e) => !isOldSchemaError(e),
                '!isOldSchemaError',
              ),
              predicate(
                (Object e) => e.toString().contains(
                  '(v2 -> v${AppDatabase.currentSchemaVersion})',
                ),
                'mentions (v2 -> v${AppDatabase.currentSchemaVersion})',
              ),
            ),
          ),
          reason: name,
        );
        expect(spy.transactionsStarted, 0, reason: name);
        expect(spy.ddlStatements, isEmpty, reason: name);

        final check = sqlite.sqlite3.open(target.path);
        try {
          expect(
            (check.select('PRAGMA journal_mode').first['journal_mode']!
                    as String)
                .toLowerCase(),
            'delete',
            reason: name,
          );
          expect(
            check.select('PRAGMA user_version').first['user_version'],
            2,
            reason: name,
          );
          expect(snapshotSchema(check), schemaBefore, reason: name);
        } finally {
          check.close();
        }
      }
    });

    test('database from a newer schema version is refused unchanged', () async {
      final nextVersion = AppDatabase.currentSchemaVersion + 1;
      final seed = AppDatabase.file(file);
      final source = await addSource(seed);
      await addTrack(seed, source, locator: 'keep.flac');
      await seed.close();

      final raw = sqlite.sqlite3.open(file.path);
      try {
        raw
          ..execute('CREATE TABLE future_table (id INTEGER PRIMARY KEY)')
          ..execute('INSERT INTO future_table (id) VALUES (9)')
          ..execute('PRAGMA user_version = $nextVersion')
          ..execute('PRAGMA journal_mode = DELETE');
      } finally {
        raw.close();
      }
      expect(File('${file.path}-wal').existsSync(), isFalse);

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

      expect(File('${file.path}-wal').existsSync(), isFalse);
      final check = sqlite.sqlite3.open(file.path);
      try {
        expect(
          (check.select('PRAGMA journal_mode').first['journal_mode']! as String)
              .toLowerCase(),
          'delete',
        );
        expect(
          check.select('PRAGMA user_version').first['user_version'],
          nextVersion,
        );
        expect(check.select('SELECT id FROM future_table').first['id'], 9);
        expect(check.select('SELECT COUNT(*) AS n FROM tracks').first['n'], 1);
      } finally {
        check.close();
      }
    });

    test(
      'frozen schema_v2 fixture equals reference schema minus the v3 objects',
      () async {
        final ref = openTestDb();
        addTearDown(ref.close);
        final expected = await dumpSchema(ref);
        expect(expected.keys, containsAll(_v3Objects));

        final v2File = File('${dir.path}/v2_only.db');
        final raw = sqlite.sqlite3.open(v2File.path);
        try {
          raw.execute(
            File('test/database/fixtures/schema_v2.sql').readAsStringSync(),
          );
        } finally {
          raw.close();
        }
        final rawDb = _RawCheckDatabase(NativeDatabase(v2File));
        addTearDown(rawDb.close);
        final actual = await dumpSchema(rawDb);

        const laterNewObjects = {
          'table:lyrics_readings',
          'index:lyrics_readings_lookup',
          'table:track_reading_prefs',
          'table:track_edits',
          'table:ai_skills',
          'table:ai_store_skills',
          'table:restore_pending',
          'index:restore_pending_key',
          'index:restore_pending_track',
          'table:play_matches',
          'index:play_matches_track',
        };
        // Changed in v5, and `plugins` in v11.
        const alteredObjects = {
          'table:lyrics_pins',
          'table:online_lyrics',
          'table:plugins',
        };
        final expectedWithoutLater = {
          for (final e in expected.entries)
            if (!_v3Objects.contains(e.key) &&
                !laterNewObjects.contains(e.key) &&
                !alteredObjects.contains(e.key))
              e.key: e.value,
        };
        final actualWithoutAltered = {
          for (final e in actual.entries)
            if (!alteredObjects.contains(e.key)) e.key: e.value,
        };
        expect(actualWithoutAltered, expectedWithoutLater);
        expect(actual.keys, containsAll(alteredObjects));
      },
    );

    test('DELETE-mode v2 upgrades to WAL v3 in one transaction and preflight rejects bad v1 before DDL', () async {
      // Part 1: valid DELETE-mode v2 -> WAL v3 in one transaction.
      final okFile = File('${dir.path}/v2_delete.db');
      final before = seedFrozenV2(okFile, deleteMode: true);
      expect(File('${okFile.path}-wal').existsSync(), isFalse);

      final okSpy = _DdlSpyInterceptor();
      final upgraded = AppDatabase(
        NativeDatabase(okFile, setup: configureConnection).interceptWith(okSpy),
      );
      await expectV2DataIntact(upgraded, expected: before);
      expect(okSpy.transactionsStarted, 1);
      await upgraded.verifySchemaMatchesReference();
      final mode =
          (await upgraded.customSelect('PRAGMA journal_mode').getSingle())
              .read<String>('journal_mode')
              .toLowerCase();
      expect(mode, 'wal');
      await upgraded.close();

      // Part 2 (preflight): DELETE-mode v1 whose v3 object is wrong-shaped fails
      // in read-only preflight with zero transactions/DDL, staying DELETE mode,
      // v1, and without skins.
      final badFile = File('${dir.path}/v1_bad_v3.db');
      seedFrozenV1(
        badFile,
        deleteMode: true,
        mutate: (raw) {
          raw
            ..execute('CREATE TABLE saved_item_tracks (bad INTEGER)')
            ..execute('PRAGMA user_version = 1');
        },
      );
      expect(File('${badFile.path}-wal').existsSync(), isFalse);

      final preflightSpy = _DdlSpyInterceptor();
      final failing = AppDatabase(
        NativeDatabase(
          badFile,
          setup: configureConnection,
        ).interceptWith(preflightSpy),
      );
      addTearDown(failing.close);
      await expectLater(
        failing.openedConnection(),
        throwsA(
          allOf(
            predicate(
              isIncompatibleMigrationError,
              'isIncompatibleMigrationError',
            ),
            predicate(
              (Object e) => e.toString().contains(
                '(v1 -> v${AppDatabase.currentSchemaVersion})',
              ),
              'mentions (v1 -> v${AppDatabase.currentSchemaVersion})',
            ),
          ),
        ),
      );
      expect(preflightSpy.transactionsStarted, 0);
      expect(preflightSpy.ddlStatements, isEmpty);
      expect(File('${badFile.path}-wal').existsSync(), isFalse);
      final check = sqlite.sqlite3.open(badFile.path);
      try {
        expect(
          (check.select('PRAGMA journal_mode').first['journal_mode']! as String)
              .toLowerCase(),
          'delete',
        );
        expect(check.select('PRAGMA user_version').first['user_version'], 1);
        expect(
          check.select(
            "SELECT name FROM sqlite_master WHERE lower(name) = 'skins'",
          ),
          isEmpty,
        );
      } finally {
        check.close();
      }
    });

    test('in-transaction v3 CREATE TABLE failure rolls back v1 skins and v2 repair keeping old version and DELETE mode', () async {
      // Case A: DELETE-mode v1 fails on saved_item_tracks CREATE TABLE after
      // skins DDL has already run inside the transaction -> rolled back to v1,
      // no skins, DELETE mode, no -wal.
      final v1File = File('${dir.path}/v1_intxn_fail.db');
      late List<Map<String, Object?>> v1SchemaBefore;
      final v1DataBefore = seedFrozenV1(
        v1File,
        deleteMode: true,
        mutate: (raw) {
          raw.execute('PRAGMA user_version = 1');
          v1SchemaBefore = snapshotSchema(raw);
        },
      );
      expect(File('${v1File.path}-wal').existsSync(), isFalse);

      final v1Spy = _DdlSpyInterceptor(
        onRunCustom: (executor, statement, args) {
          final lower = statement.toLowerCase();
          if (lower.contains('create table') &&
              lower.contains('saved_item_tracks')) {
            throw StateError('injected v3 table DDL failure');
          }
          return executor.runCustom(statement, args);
        },
      );
      final v1Db = AppDatabase(
        NativeDatabase(v1File, setup: configureConnection).interceptWith(v1Spy),
      );
      addTearDown(v1Db.close);
      await expectLater(
        v1Db.openedConnection(),
        throwsA(
          predicate(
            (Object e) =>
                e.toString().contains('injected v3 table DDL failure'),
            'injected v3 table DDL failure',
          ),
        ),
      );
      expect(v1Spy.transactionsStarted, 1);
      expect(
        v1Spy.ddlStatements.any((s) => s.toLowerCase().contains('skins')),
        isTrue,
      );
      expect(File('${v1File.path}-wal').existsSync(), isFalse);
      final checkV1 = sqlite.sqlite3.open(v1File.path);
      try {
        expect(
          (checkV1.select('PRAGMA journal_mode').first['journal_mode']!
                  as String)
              .toLowerCase(),
          'delete',
        );
        expect(checkV1.select('PRAGMA user_version').first['user_version'], 1);
        expect(
          checkV1.select(
            "SELECT name FROM sqlite_master WHERE lower(name) = 'skins'",
          ),
          isEmpty,
        );
        expect(snapshotSchema(checkV1), v1SchemaBefore);
        expect(snapshotDataRaw(checkV1, _v1DataTables), v1DataBefore);
      } finally {
        checkV1.close();
      }

      // Case B: DELETE-mode v2 with dropped skins_repo_entry fails on
      // saved_item_tracks CREATE TABLE after index repair has run inside the
      // transaction -> rolled back to v2, index still missing, DELETE mode.
      final v2File = File('${dir.path}/v2_repair_intxn_fail.db');
      late List<Map<String, Object?>> v2SchemaBefore;
      final v2DataBefore = seedFrozenV2(
        v2File,
        deleteMode: true,
        mutate: (raw) {
          raw
            ..execute('DROP INDEX skins_repo_entry')
            ..execute('PRAGMA user_version = 2');
          v2SchemaBefore = snapshotSchema(raw);
        },
      );
      expect(File('${v2File.path}-wal').existsSync(), isFalse);

      final v2Spy = _DdlSpyInterceptor(
        onRunCustom: (executor, statement, args) {
          final lower = statement.toLowerCase();
          if (lower.contains('create table') &&
              lower.contains('saved_item_tracks')) {
            throw StateError('injected v3 table DDL failure after v2 repair');
          }
          return executor.runCustom(statement, args);
        },
      );
      final v2Db = AppDatabase(
        NativeDatabase(v2File, setup: configureConnection).interceptWith(v2Spy),
      );
      addTearDown(v2Db.close);
      await expectLater(
        v2Db.openedConnection(),
        throwsA(
          predicate(
            (Object e) => e.toString().contains(
              'injected v3 table DDL failure after v2 repair',
            ),
            'injected v3 table DDL failure after v2 repair',
          ),
        ),
      );
      expect(v2Spy.transactionsStarted, 1);
      expect(
        v2Spy.ddlStatements.any(
          (s) => s.toLowerCase().contains('skins_repo_entry'),
        ),
        isTrue,
      );
      expect(File('${v2File.path}-wal').existsSync(), isFalse);
      final checkV2 = sqlite.sqlite3.open(v2File.path);
      try {
        expect(
          (checkV2.select('PRAGMA journal_mode').first['journal_mode']!
                  as String)
              .toLowerCase(),
          'delete',
        );
        expect(checkV2.select('PRAGMA user_version').first['user_version'], 2);
        expect(
          checkV2.select(
            "SELECT name FROM sqlite_master WHERE name = 'skins_repo_entry'",
          ),
          isEmpty,
        );
        expect(snapshotSchema(checkV2), v2SchemaBefore);
        expect(snapshotDataRaw(checkV2), v2DataBefore);
      } finally {
        checkV2.close();
      }
    });

    test('post-creation table check catches wrong-shaped saved_item_tracks even when its index can still be created', () async {
      final target = File('${dir.path}/v2_bad_post_ddl.db');
      late List<Map<String, Object?>> schemaBefore;
      seedFrozenV2(
        target,
        deleteMode: true,
        mutate: (raw) {
          raw.execute('PRAGMA user_version = 2');
          schemaBefore = snapshotSchema(raw);
        },
      );
      expect(File('${target.path}-wal').existsSync(), isFalse);

      // Substitute a wrong-shaped saved_item_tracks table that still has the
      // columns needed for saved_item_tracks_track so skipping the table check
      // after m.createTable would silently succeed.
      final spy = _DdlSpyInterceptor(
        onRunCustom: (executor, statement, args) {
          final lower = statement.toLowerCase();
          if (lower.contains('create table') &&
              lower.contains('saved_item_tracks')) {
            return executor.runCustom(
              'CREATE TABLE "saved_item_tracks" ('
              '"saved_item_id" INTEGER NOT NULL, '
              '"track_id" INTEGER NOT NULL, '
              '"deleted_at" INTEGER NULL)',
              const [],
            );
          }
          return executor.runCustom(statement, args);
        },
      );
      final failing = AppDatabase(
        NativeDatabase(target, setup: configureConnection).interceptWith(spy),
      );
      addTearDown(failing.close);

      await expectLater(
        failing.openedConnection(),
        throwsA(
          allOf(
            predicate(
              isIncompatibleMigrationError,
              'isIncompatibleMigrationError',
            ),
            predicate((Object e) => !isOldSchemaError(e), '!isOldSchemaError'),
            predicate(
              (Object e) => !isNewerSchemaError(e),
              '!isNewerSchemaError',
            ),
            predicate(
              (Object e) => e.toString().contains('table saved_item_tracks'),
              'mentions table saved_item_tracks',
            ),
          ),
        ),
      );
      expect(File('${target.path}-wal').existsSync(), isFalse);
      final check = sqlite.sqlite3.open(target.path);
      try {
        expect(
          (check.select('PRAGMA journal_mode').first['journal_mode']! as String)
              .toLowerCase(),
          'delete',
        );
        expect(check.select('PRAGMA user_version').first['user_version'], 2);
        expect(snapshotSchema(check), schemaBefore);
      } finally {
        check.close();
      }
    });

    test('namespace collisions on v2 to v3 are refused before any DDL with DELETE mode kept', () async {
      final cases = <(String, void Function(sqlite.Database))>[
        (
          'table_Saved_Item_Tracks',
          (raw) => raw.execute(
            'CREATE TABLE Saved_Item_Tracks (id INTEGER PRIMARY KEY)',
          ),
        ),
        (
          'view_saved_item_tracks',
          (raw) =>
              raw.execute('CREATE VIEW saved_item_tracks AS SELECT 1 AS id'),
        ),
      ];

      for (final (name, mutate) in cases) {
        final target = File('${dir.path}/collision_$name.db');
        late List<Map<String, Object?>> schemaBefore;
        seedFrozenV2(
          target,
          deleteMode: true,
          mutate: (raw) {
            mutate(raw);
            raw.execute('PRAGMA user_version = 2');
            schemaBefore = snapshotSchema(raw);
          },
        );

        final spy = _DdlSpyInterceptor();
        final failing = AppDatabase(
          NativeDatabase(target, setup: configureConnection).interceptWith(spy),
        );
        addTearDown(failing.close);

        await expectLater(
          failing.openedConnection(),
          throwsA(
            allOf(
              predicate(
                isIncompatibleMigrationError,
                'isIncompatibleMigrationError',
              ),
              predicate(
                (Object e) => !isOldSchemaError(e),
                '!isOldSchemaError',
              ),
              predicate(
                (Object e) => e.toString().contains(
                  '(v2 -> v${AppDatabase.currentSchemaVersion})',
                ),
                'mentions (v2 -> v${AppDatabase.currentSchemaVersion})',
              ),
            ),
          ),
          reason: name,
        );
        expect(spy.transactionsStarted, 0, reason: name);
        expect(spy.ddlStatements, isEmpty, reason: name);

        final check = sqlite.sqlite3.open(target.path);
        try {
          expect(
            (check.select('PRAGMA journal_mode').first['journal_mode']!
                    as String)
                .toLowerCase(),
            'delete',
            reason: name,
          );
          expect(
            check.select('PRAGMA user_version').first['user_version'],
            2,
            reason: name,
          );
          expect(snapshotSchema(check), schemaBefore, reason: name);
        } finally {
          check.close();
        }
      }
    });

    test('v2 database with an extension table upgrades cleanly keeping extension data intact', () async {
      seedFrozenV2(
        file,
        mutate: (raw) {
          raw
            ..execute(
              'CREATE TABLE "pro_like_notes" ('
              '"id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
              '"track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, '
              '"body" TEXT NOT NULL)',
            )
            ..execute(
              "INSERT INTO pro_like_notes (track_id, body) VALUES (1, 'hello')",
            )
            ..execute('PRAGMA user_version = 2');
        },
      );

      final upgraded = AppDatabase.file(file);
      final conn = await upgraded.openedConnection();
      final ext = ProLikeDatabase.connect(conn);
      await expectV2DataIntact(upgraded);
      await upgraded.verifySchemaMatchesReference();
      final notes = await ext.select(ext.proLikeNotes).get();
      expect(notes.single.body, 'hello');
      await upgraded.close();

      final reopened = AppDatabase.file(file);
      addTearDown(reopened.close);
      final reopenedConn = await reopened.openedConnection();
      final reopenedExt = ProLikeDatabase.connect(reopenedConn);
      await expectV2DataIntact(reopened);
      expect(
        (await reopenedExt.select(reopenedExt.proLikeNotes).get()).single.body,
        'hello',
      );
    });

    test('v2 database missing skins_repo_entry repairs the index during v3 upgrade', () async {
      seedFrozenV2(
        file,
        mutate: (raw) {
          raw
            ..execute('DROP INDEX skins_repo_entry')
            ..execute('PRAGMA user_version = 2');
        },
      );

      final upgraded = AppDatabase.file(file);
      await expectV2DataIntact(upgraded);
      await upgraded.verifySchemaMatchesReference();
      await upgraded.close();

      final reopened = AppDatabase.file(file);
      addTearDown(reopened.close);
      await expectV2DataIntact(reopened);
    });

    test(
      'two overlapping upgraders on one v2 file both open at v3 cleanly',
      () async {
        seedFrozenV2(file);

        final firstPaused = Completer<void>();
        final releaseFirst = Completer<void>();
        var arrived = 0;

        final first = AppDatabase(
          NativeDatabase(file, setup: configureConnection).interceptWith(
            _BeforeOpenBarrier(
              onBeforeOpenPragma: () {
                arrived++;
                if (!firstPaused.isCompleted) firstPaused.complete();
                return releaseFirst.future;
              },
            ),
          ),
        );
        final second = AppDatabase(
          NativeDatabase(file, setup: configureConnection).interceptWith(
            _BeforeOpenBarrier(
              onBeforeOpenPragma: () async {
                arrived++;
              },
            ),
          ),
        );
        addTearDown(() async {
          if (!releaseFirst.isCompleted) releaseFirst.complete();
          await first.close();
          await second.close();
        });

        final firstOpen = first.openedConnection();
        await firstPaused.future;
        try {
          await second.openedConnection();
        } finally {
          if (!releaseFirst.isCompleted) releaseFirst.complete();
        }
        await firstOpen;

        expect(arrived, 2);
        await expectV2DataIntact(first);
        await first.verifySchemaMatchesReference();
      },
    );

    test('v3 DDL constants match reference schema SQL', () async {
      final ref = openTestDb();
      addTearDown(ref.close);
      final schema = await dumpSchema(ref);
      expect(schema['table:saved_item_tracks']?.sql, _savedItemTracksTableSql);
      expect(
        schema['index:saved_item_tracks_track']?.sql,
        _savedItemTracksIndexSql,
      );
    });
  });
}

class _RawCheckDatabase extends AppDatabase {
  _RawCheckDatabase(super.executor);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {},
    onUpgrade: (_, _, _) async {},
    beforeOpen: (_) async {},
  );
}

class _BeforeOpenBarrier extends QueryInterceptor {
  _BeforeOpenBarrier({required this.onBeforeOpenPragma});

  final Future<void> Function() onBeforeOpenPragma;

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) =>
      executor.ensureOpen(_InterceptedUser(user, this));

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    await executor.runCustom(statement, args);
    if (statement == 'PRAGMA busy_timeout = 5000') {
      await onBeforeOpenPragma();
    }
  }
}

class _DdlSpyInterceptor extends QueryInterceptor {
  _DdlSpyInterceptor({this.onRunCustom});

  final Future<void> Function(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  )?
  onRunCustom;

  int transactionsStarted = 0;
  final List<String> ddlStatements = [];

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) =>
      executor.ensureOpen(_InterceptedUser(user, this));

  @override
  TransactionExecutor beginTransaction(QueryExecutor parent) {
    transactionsStarted++;
    return parent.beginTransaction();
  }

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    final upper = statement.trimLeft().toUpperCase();
    if (upper.startsWith('CREATE ') ||
        upper.startsWith('ALTER ') ||
        upper.startsWith('DROP ')) {
      ddlStatements.add(statement);
    }
    if (onRunCustom != null) {
      return onRunCustom!(executor, statement, args);
    }
    return executor.runCustom(statement, args);
  }
}

class _InterceptedUser implements QueryExecutorUser {
  _InterceptedUser(this._inner, this._interceptor);

  final QueryExecutorUser _inner;
  final QueryInterceptor _interceptor;

  @override
  int get schemaVersion => _inner.schemaVersion;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) =>
      _inner.beforeOpen(executor.interceptWith(_interceptor), details);
}
