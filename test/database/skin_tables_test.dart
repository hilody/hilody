import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart'
    show
        ApplyInterceptor,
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

  group('v1 -> current schema migration', () {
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
      expect(userVersion, AppDatabase.currentSchemaVersion);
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

    test('frozen v1 database with data upgrades to current schema without losing rows and '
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

      // Reopen at current schema version so the same-version schema guard runs automatically.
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

    test('downgrade from a closed DELETE-mode newer fixture is refused without modifying rows, version, or journal mode', () async {
      final newerVersion = AppDatabase.currentSchemaVersion + 1;
      final seed = AppDatabase.file(file);
      final source = await addSource(seed);
      await addTrack(seed, source, locator: 'keep.flac');
      await _insertSkin(seed);
      await seed.close();

      final stamp = sqlite.sqlite3.open(file.path);
      try {
        stamp
          ..execute('CREATE TABLE future_schema (id INTEGER PRIMARY KEY)')
          ..execute('INSERT INTO future_schema (id) VALUES (42)')
          ..execute('PRAGMA user_version = $newerVersion')
          ..execute('PRAGMA journal_mode = DELETE');
        expect(
          (stamp.select('PRAGMA journal_mode').first['journal_mode']! as String)
              .toLowerCase(),
          'delete',
        );
      } finally {
        stamp.close();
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
          newerVersion,
        );
        expect(check.select('SELECT id FROM future_schema').first['id'], 42);
        expect(check.select('SELECT COUNT(*) AS n FROM tracks').first['n'], 1);
        expect(check.select('SELECT COUNT(*) AS n FROM skins').first['n'], 1);
      } finally {
        check.close();
      }
    });

    test('dropped v1 index is repaired during v1 -> current upgrade and passes reopen guard', () async {
      seedFrozenV1(
        file,
        mutate: (raw) {
          raw.execute('DROP INDEX tracks_language');
        },
      );

      final upgraded = AppDatabase.file(file);
      await expectV1DataIntact(upgraded);
      await upgraded.verifySchemaMatchesReference();
      await upgraded.close();

      final reopened = AppDatabase.file(file);
      addTearDown(reopened.close);
      await expectV1DataIntact(reopened);
    });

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

    test('closed DELETE-mode v1 missing a required table is refused without '
        'changing journal mode, schema, version, or rows', () async {
      late List<Map<String, Object?>> schemaBefore;
      seedFrozenV1(
        file,
        mutate: (raw) {
          raw
            ..execute('DROP TABLE play_stats_ctl')
            ..execute('PRAGMA user_version = 1')
            ..execute('PRAGMA journal_mode = DELETE');
          expect(
            (raw.select('PRAGMA journal_mode').first['journal_mode']! as String)
                .toLowerCase(),
            'delete',
          );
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
        expect(check.select('PRAGMA user_version').first['user_version'], 1);
        expect(snapshotSchema(check), schemaBefore);
        expect(check.select('SELECT COUNT(*) AS n FROM tracks').first['n'], 1);
      } finally {
        check.close();
      }
    });

    test('closed DELETE-mode v1 with altered play_stats_ctl is refused with '
        'classified error without probing missing id column', () async {
      late List<Map<String, Object?>> schemaBefore;
      seedFrozenV1(
        file,
        mutate: (raw) {
          raw
            ..execute('DROP TABLE play_stats_ctl')
            ..execute('CREATE TABLE play_stats_ctl (bulk INTEGER)')
            ..execute('PRAGMA user_version = 1')
            ..execute('PRAGMA journal_mode = DELETE');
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
        expect(check.select('PRAGMA user_version').first['user_version'], 1);
        expect(snapshotSchema(check), schemaBefore);
        expect(check.select('SELECT COUNT(*) AS n FROM tracks').first['n'], 1);
      } finally {
        check.close();
      }
    });

    test('closed DELETE-mode v1 with two dropped unique indexes and duplicate '
        'source_mounts roots rolls back completely and reports incompatible baseline', () async {
      late List<Map<String, Object?>> schemaBefore;
      seedFrozenV1(
        file,
        mutate: (raw) {
          raw
            ..execute(
              'INSERT INTO sources (uid, kind, name, added_at, updated_at) '
              "VALUES ('src:2', 'local', 'Music 2', 2, 2)",
            )
            ..execute('DROP INDEX plugins_repo_entry')
            ..execute('DROP INDEX source_mounts_root')
            ..execute(
              'INSERT INTO source_mounts (source_id, root, added_at) '
              "VALUES (1, '/music/dup', 1)",
            )
            ..execute(
              'INSERT INTO source_mounts (source_id, root, added_at) '
              "VALUES (2, '/music/dup', 2)",
            )
            ..execute('PRAGMA user_version = 1')
            ..execute('PRAGMA journal_mode = DELETE');
          expect(
            (raw.select('PRAGMA journal_mode').first['journal_mode']! as String)
                .toLowerCase(),
            'delete',
          );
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
        expect(check.select('PRAGMA user_version').first['user_version'], 1);
        expect(snapshotSchema(check), schemaBefore);
        expect(
          check.select(
            "SELECT name FROM sqlite_master WHERE name IN ('plugins_repo_entry', 'source_mounts_root', 'skins')",
          ),
          isEmpty,
        );
        expect(
          check
              .select(
                "SELECT COUNT(*) AS n FROM source_mounts WHERE root = '/music/dup'",
              )
              .first['n'],
          2,
        );
        expect(check.select('SELECT COUNT(*) AS n FROM tracks').first['n'], 1);
      } finally {
        check.close();
      }
    });

    test('transient SQLITE_BUSY and SQLITE_IOERR during index repair stay '
        'distinct from incompatible baseline and roll back', () async {
      for (final (code, msg) in [
        (5, 'database is locked'),
        (10, 'disk I/O error'),
      ]) {
        final target = File('${dir.path}/transient_$code.db');
        late List<Map<String, Object?>> schemaBefore;
        seedFrozenV1(
          target,
          mutate: (raw) {
            raw
              ..execute('DROP INDEX plugins_repo_entry')
              ..execute('DROP INDEX tracks_language')
              ..execute('PRAGMA user_version = 1')
              ..execute('PRAGMA journal_mode = DELETE');
            schemaBefore = snapshotSchema(raw);
          },
        );

        final failing = AppDatabase(
          NativeDatabase(target, setup: configureConnection).interceptWith(
            _FailOnStatementInterceptor(
              match: (sql) => sql.contains('tracks_language'),
              error: SqliteException(extendedResultCode: code, message: msg),
            ),
          ),
        );
        addTearDown(failing.close);
        await expectLater(
          failing.openedConnection(),
          throwsA(
            allOf(
              predicate(
                (Object e) => !isIncompatibleMigrationError(e),
                '!isIncompatibleMigrationError',
              ),
              predicate(
                (Object e) => !isOldSchemaError(e),
                '!isOldSchemaError',
              ),
              predicate(
                (Object e) => !isNewerSchemaError(e),
                '!isNewerSchemaError',
              ),
            ),
          ),
          reason: 'code $code',
        );

        final check = sqlite.sqlite3.open(target.path);
        try {
          expect(
            (check.select('PRAGMA journal_mode').first['journal_mode']!
                    as String)
                .toLowerCase(),
            'delete',
          );
          expect(check.select('PRAGMA user_version').first['user_version'], 1);
          expect(snapshotSchema(check), schemaBefore);
        } finally {
          check.close();
        }
      }
    });

    test(
      'valid closed DELETE-mode v1 upgrades to WAL current schema cleanly',
      () async {
        seedFrozenV1(
          file,
          mutate: (raw) {
            raw
              ..execute('PRAGMA user_version = 1')
              ..execute('PRAGMA journal_mode = DELETE');
          },
        );
        expect(File('${file.path}-wal').existsSync(), isFalse);

        final upgraded = AppDatabase.file(file);
        await expectV1DataIntact(upgraded);
        await upgraded.verifySchemaMatchesReference();
        final mode =
            (await upgraded.customSelect('PRAGMA journal_mode').getSingle())
                .read<String>('journal_mode')
                .toLowerCase();
        expect(mode, 'wal');
        await upgraded.close();
      },
    );

    test(
      'case-insensitive name collisions across tables, views, and indexes are '
      'refused before any DDL or transaction runs',
      () async {
        final cases = <(String, void Function(sqlite.Database))>[
          (
            'table_Skins',
            (raw) => raw.execute('CREATE TABLE Skins (repo_url TEXT, id TEXT)'),
          ),
          (
            'view_skins',
            (raw) => raw.execute('CREATE VIEW skins AS SELECT 1 AS id'),
          ),
          (
            'table_Tracks_Language',
            (raw) => raw
              ..execute('DROP INDEX tracks_language')
              ..execute('CREATE TABLE Tracks_Language (id INTEGER)'),
          ),
        ];

        for (final (name, mutate) in cases) {
          final target = File('${dir.path}/collision_$name.db');
          late List<Map<String, Object?>> schemaBefore;
          seedFrozenV1(
            target,
            mutate: (raw) {
              mutate(raw);
              raw
                ..execute('PRAGMA user_version = 1')
                ..execute('PRAGMA journal_mode = DELETE');
              schemaBefore = snapshotSchema(raw);
            },
          );

          final spy = _DdlSpyInterceptor();
          final failing = AppDatabase(
            NativeDatabase(
              target,
              setup: configureConnection,
            ).interceptWith(spy),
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
            );
            expect(
              check.select('PRAGMA user_version').first['user_version'],
              1,
            );
            expect(snapshotSchema(check), schemaBefore);
          } finally {
            check.close();
          }
        }
      },
    );

    test('post-create verification rejects wrong skins table SQL and wrong index '
        'owner table with non-recovery error and rolls back', () async {
      // Case A: skins table created with wrong columns while index SQL & owner
      // match; only post-create table verification catches this.
      final tableMismatch = File('${dir.path}/post_table_mismatch.db');
      seedFrozenV1(
        tableMismatch,
        mutate: (raw) {
          raw
            ..execute('PRAGMA user_version = 1')
            ..execute('PRAGMA journal_mode = DELETE');
        },
      );
      final dbA = AppDatabase(
        NativeDatabase(tableMismatch, setup: configureConnection).interceptWith(
          _RewriteCustomStatementInterceptor(
            match: (sql) => sql.contains('CREATE TABLE IF NOT EXISTS "skins"'),
            replacement: 'CREATE TABLE skins (repo_url TEXT, id TEXT)',
          ),
        ),
      );
      addTearDown(dbA.close);
      await expectLater(
        dbA.openedConnection(),
        throwsA(
          allOf(
            predicate(
              isIncompatibleMigrationError,
              'isIncompatibleMigrationError',
            ),
            predicate((Object e) => !isOldSchemaError(e), '!isOldSchemaError'),
          ),
        ),
      );
      final checkA = sqlite.sqlite3.open(tableMismatch.path);
      try {
        expect(checkA.select('PRAGMA user_version').first['user_version'], 1);
        expect(
          checkA.select(
            "SELECT name FROM sqlite_master WHERE lower(name) = 'skins'",
          ),
          isEmpty,
        );
      } finally {
        checkA.close();
      }

      // Case B: index SQL matches verbatim, but its owner tbl_name differs
      // ('Skins' instead of 'skins'); only owner-table verification catches this.
      final ownerMismatch = File('${dir.path}/post_owner_mismatch.db');
      seedFrozenV1(
        ownerMismatch,
        mutate: (raw) {
          raw
            ..execute('PRAGMA user_version = 1')
            ..execute('PRAGMA journal_mode = DELETE');
        },
      );
      final dbB = AppDatabase(
        NativeDatabase(
          ownerMismatch,
          setup: configureConnection,
        ).interceptWith(_SpoofIndexOwnerInterceptor(spoofedOwner: 'Skins')),
      );
      addTearDown(dbB.close);
      await expectLater(
        dbB.openedConnection(),
        throwsA(
          allOf(
            predicate(
              isIncompatibleMigrationError,
              'isIncompatibleMigrationError',
            ),
            predicate((Object e) => !isOldSchemaError(e), '!isOldSchemaError'),
          ),
        ),
      );
      final checkB = sqlite.sqlite3.open(ownerMismatch.path);
      try {
        expect(checkB.select('PRAGMA user_version').first['user_version'], 1);
        expect(
          checkB.select(
            "SELECT name FROM sqlite_master WHERE name IN ('skins', 'skins_repo_entry')",
          ),
          isEmpty,
        );
      } finally {
        checkB.close();
      }
    });

    test(
      'two simultaneous opens of one populated v1 file both upgrade cleanly',
      () async {
        seedFrozenV1(file);

        final first = AppDatabase.file(file);
        final second = AppDatabase.file(file);
        addTearDown(first.close);
        addTearDown(second.close);

        await Future.wait([
          first.openedConnection(),
          second.openedConnection(),
        ]);

        await expectV1DataIntact(first);
        await expectV1DataIntact(second);
        await first.verifySchemaMatchesReference();
      },
    );

    test('concurrent index creation uses atomic IF NOT EXISTS when two upgraders overlap', () async {
      seedFrozenV1(file);

      // Pause the first upgrader right after its migration transaction commits
      // (holding no SQLite lock, before Drift stamps PRAGMA user_version = currentSchemaVersion)
      // so the second upgrader also reads user_version = 1 and runs onUpgrade
      // against the already-created migration tables and indexes.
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
      await expectV1DataIntact(first);
      await first.verifySchemaMatchesReference();
    });
  });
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
    return executor.runCustom(statement, args);
  }
}

class _FailOnStatementInterceptor extends QueryInterceptor {
  _FailOnStatementInterceptor({required this.match, required this.error});

  final bool Function(String sql) match;
  final Object error;

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) =>
      executor.ensureOpen(_InterceptedUser(user, this));

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (match(statement)) {
      return Future<void>.error(error);
    }
    return executor.runCustom(statement, args);
  }
}

class _RewriteCustomStatementInterceptor extends QueryInterceptor {
  _RewriteCustomStatementInterceptor({
    required this.match,
    required this.replacement,
  });

  final bool Function(String sql) match;
  final String replacement;

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) =>
      executor.ensureOpen(_InterceptedUser(user, this));

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (match(statement)) {
      return executor.runCustom(replacement, const []);
    }
    return executor.runCustom(statement, args);
  }
}

class _SpoofIndexOwnerInterceptor extends QueryInterceptor {
  _SpoofIndexOwnerInterceptor({required this.spoofedOwner});

  final String spoofedOwner;

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) =>
      executor.ensureOpen(_InterceptedUser(user, this));

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final rows = await executor.runSelect(statement, args);
    if (statement.contains('SELECT tbl_name, sql FROM sqlite_master') &&
        args.length == 2 &&
        args[0] == 'index' &&
        args[1] == 'skins_repo_entry') {
      return [
        for (final row in rows) {...row, 'tbl_name': spoofedOwner},
      ];
    }
    return rows;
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
