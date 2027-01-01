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
import 'package:hilody/src/database/schema_guard.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/test_db.dart';

const _kept = ['ai_conversations', 'ai_messages', 'tracks', 'playlists'];

/// Every version that has a frozen fixture.
const _fixtures = [1, 2, 3, 4, 5, 6, 7];

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('hilody_mig_v8_');
    file = File('${dir.path}/hilody.db');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  T withRaw<T>(T Function(sqlite.Database raw) body) {
    final raw = sqlite.sqlite3.open(file.path);
    try {
      return body(raw);
    } finally {
      raw.close();
    }
  }

  /// Rows of the tables the upgrade must not touch, the schema, the version
  /// and the journal mode.
  Map<String, Object?> snapshot(sqlite.Database raw) => {
    for (final table in _kept)
      table: [
        for (final r in raw.select('SELECT * FROM $table ORDER BY id')) {...r},
      ],
    'schema': [
      for (final r in raw.select(
        'SELECT type, name, sql FROM sqlite_master ORDER BY type, name',
      ))
        {...r},
    ],
    'version': raw.select('PRAGMA user_version').first.values.first,
    'journal': raw.select('PRAGMA journal_mode').first.values.first,
  };

  Map<String, Object?> seed(int version, [String? extraSql]) => withRaw((raw) {
    configureConnection(raw);
    raw
      ..execute(
        File('test/database/fixtures/schema_v$version.sql').readAsStringSync(),
      )
      ..execute(
        'INSERT INTO sources (uid, kind, name, added_at, updated_at) '
        "VALUES ('src:1', 'local', 'Music', 1, 1)",
      )
      ..execute(
        'INSERT INTO tracks (uid, source_id, locator, rel_path, title, '
        'added_at, updated_at) '
        "VALUES ('trk:1', 1, 'a.flac', 'a.flac', 'Song', 10, 10)",
      )
      ..execute(
        'INSERT INTO playlists (uid, name, kind, created_at, updated_at) '
        "VALUES ('pl:1', 'Mix', NULL, 20, 20)",
      )
      ..execute(
        'INSERT INTO ai_conversations '
        '(title, permission, created_at, updated_at, last_message_at) '
        "VALUES ('Chat', 'ask', 1, 1, 1)",
      )
      ..execute(
        'INSERT INTO ai_messages '
        '(conversation_id, seq, role, parts_json, state, created_at) '
        "VALUES (1, 0, 'user', '[]', 'complete', 1)",
      );
    if (extraSql != null) raw.execute(extraSql);
    raw.execute('PRAGMA journal_mode = DELETE');
    return snapshot(raw);
  });

  Future<String> tableSql() async {
    final ref = openTestDb();
    try {
      return (await dumpSchema(ref))['table:ai_skills']!.sql;
    } finally {
      await ref.close();
    }
  }

  Future<void> upgradeAndCheck(Map<String, Object?> before) async {
    for (var open = 0; open < 2; open++) {
      final db = AppDatabase.file(file);
      await db.openedConnection();
      await db.verifySchemaMatchesReference();
      await db.close();
      final after = withRaw(snapshot);
      expect(after['version'], AppDatabase.currentSchemaVersion);
      for (final table in _kept) {
        expect(after[table], before[table], reason: table);
      }
      expect(withRaw((raw) => raw.select('SELECT * FROM ai_skills')), isEmpty);
    }
  }

  for (final version in _fixtures) {
    test('v$version upgrades keeping its rows, then opens again', () async {
      final before = seed(version);
      await upgradeAndCheck(before);
    });
  }

  test('frozen schema_v7 is the reference without ai_skills', () async {
    final ref = openTestDb();
    final expected = await dumpSchema(ref);
    await ref.close();
    expected.remove('table:ai_skills');
    expected.remove('table:ai_store_skills');
    expected
      ..remove('table:restore_pending')
      ..remove('index:restore_pending_key')
      ..remove('index:restore_pending_track')
      ..remove('table:play_matches')
      ..remove('index:play_matches_track');
    // Changed in v11.
    expected.remove('table:plugins');
    seed(7);
    final actual = withRaw(
      (raw) => {
        for (final r in raw.select(
          'SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL',
        ))
          '${r['type']}:${r['name']}': (r['sql'] as String)
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim(),
      },
    );
    for (final e in expected.entries) {
      expect(actual[e.key], e.value.sql, reason: e.key);
    }
    expect(actual.keys, isNot(contains('table:ai_skills')));
  });

  test('an interrupted upgrade with the exact table already there', () async {
    final before = seed(7, await tableSql());
    await upgradeAndCheck(before);
  });

  for (final (name, sql) in [
    ('a wrong shape', 'CREATE TABLE ai_skills (id INTEGER PRIMARY KEY)'),
    ('a name taken by a view', 'CREATE VIEW "AI_SKILLS" AS SELECT 1'),
  ]) {
    test('$name is refused and the file stays as it was', () async {
      final before = seed(7, sql);
      final db = AppDatabase.file(file);
      addTearDown(db.close);
      await expectLater(
        db.openedConnection(),
        throwsA(predicate(isIncompatibleMigrationError)),
      );
      expect(withRaw(snapshot), before);
    });
  }

  test('a failure inside the step leaves the old file unchanged', () async {
    final before = seed(7);
    final fault = _FailAfterCreate();
    final db = AppDatabase(
      NativeDatabase(file, setup: configureConnection).interceptWith(fault),
    );
    addTearDown(db.close);
    await expectLater(
      db.openedConnection(),
      throwsA(predicate((Object e) => e.toString().contains('injected'))),
    );
    expect(fault.created, isTrue);
    expect(withRaw(snapshot), before);
  });
}

class _FailAfterCreate extends QueryInterceptor {
  bool created = false;

  // The upgrade runs on the executor drift hands to `beforeOpen`.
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
    final lower = statement.toLowerCase();
    if (lower.contains('create table') && lower.contains('ai_skills')) {
      created = true;
      throw StateError('injected failure');
    }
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
