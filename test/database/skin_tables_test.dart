import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart'
    show
        ApplyInterceptor,
        OpeningDetails,
        QueryExecutor,
        QueryExecutorUser,
        QueryInterceptor,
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

    test('downgrade from a closed DELETE-mode v3 fixture is refused without modifying rows, version, or journal mode', () async {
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
          ..execute('PRAGMA user_version = 3')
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
        expect(check.select('PRAGMA user_version').first['user_version'], 3);
        expect(check.select('SELECT id FROM future_v3').first['id'], 42);
        expect(check.select('SELECT COUNT(*) AS n FROM tracks').first['n'], 1);
        expect(check.select('SELECT COUNT(*) AS n FROM skins').first['n'], 1);
      } finally {
        check.close();
      }
    });

    test('dropped v1 index is repaired during v1 -> v2 upgrade and passes reopen guard', () async {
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

    test(
      'incompatible v1 baseline refuses before stamping v2 and writes nothing',
      () async {
        seedFrozenV1(
          file,
          mutate: (raw) {
            raw
              ..execute('DROP TABLE play_stats_ctl')
              ..execute('PRAGMA user_version = 1');
          },
        );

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
              predicate(
                (Object e) => !isOldSchemaError(e),
                '!isOldSchemaError',
              ),
            ),
          ),
        );

        final check = sqlite.sqlite3.open(file.path);
        try {
          expect(check.select('PRAGMA user_version').first['user_version'], 1);
          expect(
            check.select(
              "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'skins'",
            ),
            isEmpty,
          );
          expect(
            check.select('SELECT COUNT(*) AS n FROM tracks').first['n'],
            1,
          );
        } finally {
          check.close();
        }
      },
    );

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

      // Synchronize both connections right after the index-shape SELECT for
      // skins_repo_entry: atomic IF NOT EXISTS creates the index before that
      // SELECT so both succeed; a non-atomic SELECT-then-CREATE lets both see
      // an absent index and causes the loser to fail with "index already exists".
      final barrier = Completer<void>();
      var arrived = 0;
      final interceptor = _IndexSelectBarrier(
        onIndexSelect: () {
          arrived++;
          if (arrived == 2 && !barrier.isCompleted) {
            barrier.complete();
          }
          return barrier.future;
        },
      );

      final first = AppDatabase(
        NativeDatabase(
          file,
          setup: configureConnection,
        ).interceptWith(interceptor),
      );
      final second = AppDatabase(
        NativeDatabase(
          file,
          setup: configureConnection,
        ).interceptWith(interceptor),
      );
      addTearDown(first.close);
      addTearDown(second.close);

      await Future.wait([first.openedConnection(), second.openedConnection()]);

      expect(arrived, 2);
      await expectV1DataIntact(first);
      await first.verifySchemaMatchesReference();
    });
  });
}

class _IndexSelectBarrier extends QueryInterceptor {
  _IndexSelectBarrier({required this.onIndexSelect});

  final Future<void> Function() onIndexSelect;

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) =>
      executor.ensureOpen(_InterceptedUser(user, this));

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final result = await executor.runSelect(statement, args);
    if (statement.contains("type = 'index'") &&
        args.contains('skins_repo_entry')) {
      await onIndexSelect();
    }
    return result;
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
