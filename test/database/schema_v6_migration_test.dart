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

import 'support/test_db.dart';

const _v6Objects = {'table:track_edits'};
const _v8Objects = {'table:ai_skills'};
const _v9Objects = {'table:ai_store_skills'};
const _v10Objects = {
  'table:restore_pending',
  'index:restore_pending_key',
  'index:restore_pending_track',
  'table:play_matches',
  'index:play_matches_track',
};

/// Changed again in v7.
const _v7Altered = {'table:lyrics_readings', 'table:track_reading_prefs'};

const _dataTables = <(String table, String orderBy)>[
  ('sources', 'id'),
  ('tracks', 'id'),
  ('playlists', 'id'),
  ('playlist_entries', 'id'),
];

const _v5DataTables = <(String table, String orderBy)>[
  ..._dataTables,
  ('lyrics_pins', 'track_id'),
  ('online_lyrics', 'cache_key, provider_id'),
  ('track_reading_prefs', 'track_id'),
];

void main() {
  group('schema v6 migration', () {
    late Directory dir;
    late File file;

    setUp(() {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      dir = Directory.systemTemp.createTempSync('hilody_mig_v6_');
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
      sqlite.Database raw, {
      List<(String, String)> tables = _dataTables,
    }) => {
      for (final (table, orderBy) in tables)
        table: [
          for (final r in raw.select('SELECT * FROM $table ORDER BY $orderBy'))
            Map<String, Object?>.of(r),
        ],
    };

    /// What a v5 row snapshot reads as once v7 added its two columns.
    Map<String, List<Map<String, Object?>>> upgradedRows(
      Map<String, List<Map<String, Object?>>> before,
    ) => {
      for (final MapEntry(:key, :value) in before.entries)
        key: key != 'track_reading_prefs'
            ? value
            : [
                for (final row in value)
                  {...row, 'ai_plugin': null, 'ai_plugin_installed_at': null},
              ],
    };

    Future<Map<String, List<Map<String, Object?>>>> snapshotData(
      AppDatabase db, {
      List<(String, String)> tables = _dataTables,
    }) async => {
      for (final (table, orderBy) in tables)
        table: [
          for (final r
              in await db
                  .customSelect('SELECT * FROM $table ORDER BY $orderBy')
                  .get())
            Map<String, Object?>.of(r.data),
        ],
    };

    Map<String, List<Map<String, Object?>>> seedFrozenVersion(
      File target,
      int version, {
      void Function(sqlite.Database)? mutate,
      bool deleteMode = false,
      bool includeV5Rows = false,
    }) {
      final schemaSql = File('test/database/fixtures/schema_v$version.sql')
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
            "VALUES ('trk:1', 1, 'song.flac', 'song.flac', 'Song', 10, 10)",
          )
          ..execute(
            'INSERT INTO playlists (uid, name, kind, created_at, updated_at) '
            "VALUES ('pl:1', 'Mix', NULL, 20, 20)",
          )
          ..execute(
            'INSERT INTO playlist_entries (uid, playlist_id, track_id, sort_key, '
            'added_at, updated_at) '
            "VALUES ('pe:1', 1, 1, 'a0', 30, 30)",
          );
        if (includeV5Rows) {
          raw
            ..execute(
              'INSERT INTO lyrics_pins (track_id, uid, provider_id, '
              'provider_name, remote_id, plain_text, romanized_text, '
              'romanized_language, pinned_at, updated_at) '
              "VALUES (1, 'pin:1', 'p1', 'Provider', 'rem-1', "
              "'夜空', 'yozora', 'ja', 40, 40)",
            )
            ..execute(
              'INSERT INTO online_lyrics (cache_key, provider_id, status, '
              'remote_id, plain_text, romanized_text, romanized_language, '
              'fetched_at) '
              "VALUES ('k1', 'p1', 'found', 'rem-1', '夜空', 'yozora', 'ja', 40)",
            )
            ..execute(
              'INSERT INTO lyrics_readings (content_hash, source, language, '
              'lines_json, engine_version, dict_version, updated_at) '
              "VALUES ('h1', 'engine', 'ja', '{}', '1.0', 'd1', 40)",
            )
            ..execute(
              'INSERT INTO track_reading_prefs (track_id, enabled, style, '
              'source, updated_at) '
              "VALUES (1, 1, 'furiganaOnly', 'onDeviceOnly', 40)",
            );
        }
        mutate?.call(raw);
        if (deleteMode) {
          raw.execute('PRAGMA journal_mode = DELETE');
        }
        return snapshotDataRaw(
          raw,
          tables: includeV5Rows ? _v5DataTables : _dataTables,
        );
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

    Future<String> referenceObjectSql(String type, String name) async {
      final ref = openTestDb();
      try {
        final schema = await dumpSchema(ref);
        return schema['$type:$name']!.sql;
      } finally {
        await ref.close();
      }
    }

    test('fresh database opens with track_edits and passes reopen', () async {
      final fresh = AppDatabase.file(file);
      expect(await userVersionOf(fresh), AppDatabase.currentSchemaVersion);
      expect((await dumpSchema(fresh)).keys, containsAll(_v6Objects));
      await fresh.verifySchemaMatchesReference();
      await fresh.close();

      final reopened = AppDatabase.file(file);
      addTearDown(reopened.close);
      expect(await userVersionOf(reopened), AppDatabase.currentSchemaVersion);
      expect((await dumpSchema(reopened)).keys, containsAll(_v6Objects));
    });

    test(
      'frozen schema_v5 fixture equals reference schema minus later objects',
      () async {
        final ref = openTestDb();
        addTearDown(ref.close);
        final expected = await dumpSchema(ref)
          ..removeWhere(
            (k, _) =>
                _v6Objects.contains(k) ||
                _v7Altered.contains(k) ||
                k == 'table:plugins' ||
                _v8Objects.contains(k) ||
                _v9Objects.contains(k) ||
                _v10Objects.contains(k),
          );

        final v5File = File('${dir.path}/v5_only.db');
        final raw = sqlite.sqlite3.open(v5File.path);
        try {
          raw.execute(
            File('test/database/fixtures/schema_v5.sql').readAsStringSync(),
          );
        } finally {
          raw.close();
        }
        final rawDb = _RawCheckDatabase(NativeDatabase(v5File));
        addTearDown(rawDb.close);
        expect(
          await dumpSchema(rawDb)
            ..removeWhere(
              (k, _) => _v7Altered.contains(k) || k == 'table:plugins',
            ),
          expected,
        );
      },
    );

    for (final fromVersion in [1, 2, 3, 4, 5]) {
      test(
        'v$fromVersion database upgrades preserving data and passes reopen',
        () async {
          final target = File('${dir.path}/from_v$fromVersion.db');
          final checkV5Tables = fromVersion == 5;
          final tables = checkV5Tables ? _v5DataTables : _dataTables;
          final before = seedFrozenVersion(
            target,
            fromVersion,
            includeV5Rows: checkV5Tables,
          );

          final upgraded = AppDatabase.file(target);
          expect(
            await userVersionOf(upgraded),
            AppDatabase.currentSchemaVersion,
          );
          expect(
            await snapshotData(upgraded, tables: tables),
            upgradedRows(before),
          );
          expect(await rowCount(upgraded, 'track_edits'), 0);
          await upgraded.verifySchemaMatchesReference();

          await upgraded.customStatement(
            'INSERT INTO track_edits '
            '(track_uid, edits, source, source_kind, version, updated_at) '
            "VALUES ('trk:1', '{\"v\":1}', NULL, 'file', 1, 100)",
          );
          await upgraded.close();

          final reopened = AppDatabase.file(target);
          addTearDown(reopened.close);
          expect(
            await userVersionOf(reopened),
            AppDatabase.currentSchemaVersion,
          );
          expect(
            await snapshotData(reopened, tables: tables),
            upgradedRows(before),
          );
          expect(await rowCount(reopened, 'track_edits'), 1);
        },
      );
    }

    test(
      'interrupted v5 upgrade with exact track_edits already present succeeds',
      () async {
        final tableSql = await referenceObjectSql('table', 'track_edits');
        final before = seedFrozenVersion(
          file,
          5,
          includeV5Rows: true,
          mutate: (raw) {
            raw
              ..execute(tableSql)
              ..execute('PRAGMA user_version = 5');
          },
        );

        final upgraded = AppDatabase.file(file);
        expect(await userVersionOf(upgraded), AppDatabase.currentSchemaVersion);
        expect(
          await snapshotData(upgraded, tables: _v5DataTables),
          upgradedRows(before),
        );
        await upgraded.verifySchemaMatchesReference();
        await upgraded.close();

        final reopened = AppDatabase.file(file);
        addTearDown(reopened.close);
        expect(await userVersionOf(reopened), AppDatabase.currentSchemaVersion);
      },
    );

    test('v5 database with wrong-shaped track_edits or name collision is refused unchanged', () async {
      final cases = <(String, void Function(sqlite.Database))>[
        (
          'wrong_columns',
          (raw) => raw.execute(
            'CREATE TABLE "track_edits" ("track_uid" TEXT PRIMARY KEY, "edits" TEXT NOT NULL)',
          ),
        ),
        (
          'view_collision',
          (raw) => raw.execute('CREATE VIEW "TRACK_EDITS" AS SELECT 1'),
        ),
        (
          'extra_index_on_track_edits',
          (raw) => raw
            ..execute(
              'CREATE TABLE "track_edits" ('
              '"track_uid" TEXT NOT NULL, '
              '"edits" TEXT NOT NULL, '
              '"source" TEXT NULL, '
              '"source_kind" TEXT NOT NULL, '
              '"version" INTEGER NOT NULL, '
              '"updated_at" INTEGER NOT NULL, '
              'PRIMARY KEY ("track_uid"))',
            )
            ..execute(
              'CREATE INDEX track_edits_stray ON track_edits (updated_at)',
            ),
        ),
      ];

      for (final (name, mutate) in cases) {
        final target = File('${dir.path}/bad_$name.db');
        late List<Map<String, Object?>> schemaBefore;
        final dataBefore = seedFrozenVersion(
          target,
          5,
          deleteMode: true,
          includeV5Rows: true,
          mutate: (raw) {
            mutate(raw);
            raw.execute('PRAGMA user_version = 5');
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
                  '(v5 -> v${AppDatabase.currentSchemaVersion})',
                ),
                'mentions both versions',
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
            5,
            reason: name,
          );
          expect(snapshotSchema(check), schemaBefore, reason: name);
          expect(
            snapshotDataRaw(check, tables: _v5DataTables),
            dataBefore,
            reason: name,
          );
        } finally {
          check.close();
        }
      }
    });

    test(
      'failure after track_edits DDL rolls back schema, data, and user_version',
      () async {
        late List<Map<String, Object?>> schemaBefore;
        final dataBefore = seedFrozenVersion(
          file,
          5,
          deleteMode: true,
          includeV5Rows: true,
          mutate: (raw) {
            raw.execute('PRAGMA user_version = 5');
            schemaBefore = snapshotSchema(raw);
          },
        );
        expect(File('${file.path}-wal').existsSync(), isFalse);

        var sawCreateTrackEdits = false;
        final spy = _UpgradeFaultInterceptor(
          onRunCustom: (executor, statement, args) async {
            final lower = statement.toLowerCase();
            if (lower.contains('create table') &&
                lower.contains('track_edits')) {
              sawCreateTrackEdits = true;
              await executor.runCustom(statement, args);
              throw StateError('injected failure after track_edits DDL');
            }
            return executor.runCustom(statement, args);
          },
        );

        final failing = AppDatabase(
          NativeDatabase(file, setup: configureConnection).interceptWith(spy),
        );
        addTearDown(failing.close);
        await expectLater(
          failing.openedConnection(),
          throwsA(
            predicate(
              (Object e) => e.toString().contains(
                'injected failure after track_edits DDL',
              ),
            ),
          ),
        );

        expect(sawCreateTrackEdits, isTrue);
        expect(spy.transactionsStarted, 1);
        expect(File('${file.path}-wal').existsSync(), isFalse);
        final check = sqlite.sqlite3.open(file.path);
        try {
          expect(
            (check.select('PRAGMA journal_mode').first['journal_mode']!
                    as String)
                .toLowerCase(),
            'delete',
          );
          expect(check.select('PRAGMA user_version').first['user_version'], 5);
          expect(
            check.select(
              "SELECT name FROM sqlite_master WHERE name = 'track_edits'",
            ),
            isEmpty,
          );
          expect(snapshotSchema(check), schemaBefore);
          expect(snapshotDataRaw(check, tables: _v5DataTables), dataBefore);
        } finally {
          check.close();
        }
      },
    );

    test('older v5 build refuses a newer database unchanged', () async {
      final v6Db = AppDatabase.file(file);
      await v6Db.openedConnection();
      await v6Db.close();

      final raw = sqlite.sqlite3.open(file.path);
      try {
        raw.execute('PRAGMA journal_mode = DELETE');
      } finally {
        raw.close();
      }
      expect(File('${file.path}-wal').existsSync(), isFalse);

      // Simulate an older v5 build whose schemaVersion is 5 trying to open a
      // v6 database file (exercising the downgrade guard in onUpgrade as well
      // as the configureConnection check for a version above currentSchemaVersion).
      final v5Build = _OlderV5BuildDatabase(NativeDatabase(file));
      addTearDown(v5Build.close);
      await expectLater(
        v5Build.openedConnection(),
        throwsA(
          allOf(
            predicate(isNewerSchemaError, 'isNewerSchemaError'),
            predicate((Object e) => !isOldSchemaError(e), '!isOldSchemaError'),
          ),
        ),
      );

      // Also verify configureConnection refuses user_version > currentSchemaVersion
      // before touching journal_mode.
      final newerFile = File('${dir.path}/newer.db');
      final rawNewer = sqlite.sqlite3.open(newerFile.path);
      try {
        rawNewer
          ..execute('PRAGMA journal_mode = DELETE')
          ..execute(
            'PRAGMA user_version = ${AppDatabase.currentSchemaVersion + 1}',
          );
      } finally {
        rawNewer.close();
      }
      final v6Build = AppDatabase.file(newerFile);
      addTearDown(v6Build.close);
      await expectLater(
        v6Build.openedConnection(),
        throwsA(
          allOf(
            predicate(isNewerSchemaError, 'isNewerSchemaError'),
            predicate((Object e) => !isOldSchemaError(e), '!isOldSchemaError'),
          ),
        ),
      );
      expect(File('${newerFile.path}-wal').existsSync(), isFalse);
      final checkV6 = sqlite.sqlite3.open(file.path);
      try {
        expect(
          checkV6.select('PRAGMA user_version').first['user_version'],
          AppDatabase.currentSchemaVersion,
        );
        expect(
          (checkV6.select('PRAGMA journal_mode').first['journal_mode']!
                  as String)
              .toLowerCase(),
          'delete',
        );
      } finally {
        checkV6.close();
      }
    });
  });
}

class _RawCheckDatabase extends AppDatabase {
  _RawCheckDatabase(super.executor);

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {},
    onUpgrade: (_, _, _) async {},
    beforeOpen: (_) async {},
  );
}

class _OlderV5BuildDatabase extends AppDatabase {
  _OlderV5BuildDatabase(super.executor);

  @override
  int get schemaVersion => 5;
}

class _UpgradeFaultInterceptor extends QueryInterceptor {
  _UpgradeFaultInterceptor({required this.onRunCustom});

  final Future<void> Function(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  )
  onRunCustom;
  int transactionsStarted = 0;

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) =>
      executor.ensureOpen(_InterceptedUser(user, this));

  @override
  TransactionExecutor beginTransaction(QueryExecutor parent) {
    transactionsStarted++;
    return super.beginTransaction(parent);
  }

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => onRunCustom(executor, statement, args);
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
