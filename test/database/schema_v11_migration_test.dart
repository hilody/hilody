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
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/pro_like_database.dart';
import 'support/test_db.dart';

const _kept = [
  'sources',
  'ai_conversations',
  'ai_messages',
  'tracks',
  'playlists',
  'plugin_repos',
  'plugin_data',
  'ai_skills',
  'ai_store_skills',
  'restore_pending',
  'pro_like_notes',
];

/// Every version that has a frozen fixture.
const _fixtures = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];

const _dropped = 'consented_hosts_json';

const _manifest =
    '{"metadata":{"apiVersion":1,"type":"lyrics","name":"X","version":1,'
    '"hosts":["music.example.com"]},'
    '"script":{"search":"search.js","lyrics":"lyrics.js"}}';

String _id(int n) => 'plugin-${'$n'.padLeft(32, '0')}';

void main() {
  for (final undo in [1, 2, 3, 4, 5]) {
    group('undo $undo', () {
      setUp(() => undoForCheck = undo);
      tearDown(() => undoForCheck = 0);
      _suite();
    });
  }
}

void _suite() {
  late Directory dir;
  late File file;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('hilody_mig_v11_');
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

  /// Rows of the seeded tables, `plugins` included, the schema, the version
  /// and the journal mode.
  Map<String, Object?> snapshot(sqlite.Database raw) => {
    for (final table in [..._kept, 'plugins'])
      if (raw.select('SELECT 1 FROM sqlite_master WHERE name = ?', [
        table,
      ]).isNotEmpty)
        table: [
          for (final r in raw.select('SELECT * FROM $table ORDER BY rowid'))
            {...r},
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

  /// Three installed plugins (repository, file, link) and one removed one,
  /// each with its saved settings and storage.
  void seedPlugins(sqlite.Database raw) {
    for (final (n, origin, repoUrl, slug, label, removedAt) in [
      (1, 'repo', 'https://example.com/c.json', 'one', null, null),
      (2, 'file', null, null, 'two.zip', null),
      (3, 'link', null, null, 'https://example.com/3.zip', null),
      (4, 'file', null, null, 'gone.zip', 9),
    ]) {
      raw
        ..execute(
          'INSERT INTO plugins (install_id, kind, name, author, version, '
          'api_version, manifest_json, package_dir, package_sha256, origin, '
          'repo_url, repo_slug, origin_label, consented_hosts_json, '
          'installed_at, updated_at, removed_at) '
          "VALUES (?, 'lyrics', 'P', 'a', 1, 1, ?, ?, ?, ?, ?, ?, ?, "
          '\'["music.example.com"]\', ?, ?, ?)',
          [
            _id(n),
            _manifest,
            removedAt == null ? 'v1-1' : null,
            'a' * 64,
            origin,
            repoUrl,
            slug,
            label,
            n,
            n,
            removedAt,
          ],
        )
        ..execute(
          'INSERT INTO plugin_data (install_id, config_json, '
          'custom_choices_json, storage_json, storage_rev) '
          'VALUES (?, \'{"key":"secret"}\', \'{"model":[{"value":"x"}]}\', '
          '\'{"token":"t"}\', 3)',
          [_id(n)],
        );
    }
  }

  Map<String, Object?> seed(
    int version, [
    List<String> extraSql = const [],
  ]) => withRaw((raw) {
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
      )
      ..execute(
        'INSERT INTO plugin_repos '
        '(url, name, catalog_json, refreshed_at, added_at, address_class) '
        "VALUES ('https://example.com/c.json', 'Repo', '{}', 5, 1, 'public')",
      );
    seedPlugins(raw);
    if (version >= 8) {
      raw.execute(
        'INSERT INTO ai_skills '
        '(name, description, instructions, created_at, updated_at) '
        "VALUES ('Mine', '', 'Do it', 1, 1)",
      );
    }
    if (version >= 9) {
      raw.execute(
        'INSERT INTO ai_store_skills '
        '(install_id, skill_id, repo_url, version, sha256, size, name, author, '
        'description, instructions, tools_json, installed_at, updated_at) '
        "VALUES ('i', 's', 'u', 1, 'h', 1, 'n', 'a', 'd', 'x', '[]', 1, 1)",
      );
    }
    if (version >= 10) {
      raw.execute(
        'INSERT INTO restore_pending (part, row_key, payload) '
        "VALUES ('playlists', 'k', '{}')",
      );
    }
    extraSql.forEach(raw.execute);
    raw.execute('PRAGMA journal_mode = DELETE');
    return snapshot(raw);
  });

  Future<void> upgradeAndCheck(Map<String, Object?> before) async {
    for (var open = 0; open < 2; open++) {
      final db = AppDatabase.file(file);
      await db.openedConnection();
      await db.verifySchemaMatchesReference();
      await db.close();
      final after = withRaw(snapshot);
      expect(after['version'], AppDatabase.currentSchemaVersion);
      expect(after['plugins'], [
        for (final r in before['plugins']! as List<Map<String, Object?>>)
          {...r}..remove(_dropped),
      ]);
      for (final table in _kept) {
        if (!before.containsKey(table)) continue;
        // The v9 step, for an older file, marks stored catalogs to be read.
        final rows = table == 'plugin_repos' && (before['version']! as int) < 9
            ? [
                for (final r in before[table]! as List<Map<String, Object?>>)
                  {...r, 'refreshed_at': null},
              ]
            : before[table];
        expect(after[table], rows, reason: table);
      }
      withRaw((raw) {
        expect(raw.select('PRAGMA foreign_key_check'), isEmpty);
        raw.execute('PRAGMA foreign_keys = ON');
        expect(
          () =>
              raw.execute('DELETE FROM plugins WHERE install_id = ?', [_id(1)]),
          throwsA(isA<sqlite.SqliteException>()),
        );
      });
    }
  }

  for (final version in _fixtures) {
    test('v$version upgrades keeping its rows, then opens again', () async {
      await upgradeAndCheck(seed(version));
    });
  }

  test('a stored manifest that still lists hosts is read', () async {
    seed(10);
    final db = AppDatabase.file(file);
    addTearDown(db.close);
    await db.openedConnection();
    final rows = PluginRows(db);
    final row = (await rows.liveById(_id(1)))!;
    expect(rows.manifestOf(row), isNotNull);
  });

  test('frozen schema_v10 is the reference except plugins', () async {
    final ref = openTestDb();
    final expected = await dumpSchema(ref);
    await ref.close();
    withRaw(
      (raw) => raw.execute(
        File('test/database/fixtures/schema_v10.sql').readAsStringSync(),
      ),
    );
    final actual = withRaw(
      (raw) => {
        for (final r in raw.select(
          'SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL '
          "AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\'",
        ))
          '${r['type']}:${r['name']}': (r['sql'] as String)
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim(),
      },
    );
    for (final e in expected.entries) {
      expect(
        actual[e.key],
        e.key == 'table:plugins' ? isNot(e.value.sql) : e.value.sql,
        reason: e.key,
      );
    }
  });

  test('a v10 file already without the column opens', () async {
    final before = seed(10);
    withRaw(
      (raw) => raw.execute('ALTER TABLE "plugins" DROP COLUMN "$_dropped"'),
    );
    final db = AppDatabase.file(file);
    await db.openedConnection();
    await db.verifySchemaMatchesReference();
    await db.close();
    final after = withRaw(snapshot);
    expect(after['version'], AppDatabase.currentSchemaVersion);
    expect(after['plugin_data'], before['plugin_data']);
  });

  test('an unknown column is refused and the file stays as it was', () async {
    final before = seed(10, ['ALTER TABLE plugins ADD COLUMN extra TEXT']);
    final db = AppDatabase.file(file);
    addTearDown(db.close);
    await expectLater(
      db.openedConnection(),
      throwsA(predicate(isIncompatibleMigrationError)),
    );
    expect(withRaw(snapshot), before);
  });

  test('a failure after the column is dropped leaves the old file', () async {
    final before = seed(10);
    final fault = _FailAfterDrop();
    final db = AppDatabase(
      NativeDatabase(file, setup: configureConnection).interceptWith(fault),
    );
    addTearDown(db.close);
    await expectLater(
      db.openedConnection(),
      throwsA(predicate((Object e) => e.toString().contains('injected'))),
    );
    expect(fault.failed, isTrue);
    expect(withRaw(snapshot), before);
  });

  test('a file with extension tables, a view and a trigger upgrades', () async {
    final before = seed(10, [
      'CREATE TABLE pro_like_notes (id INTEGER PRIMARY KEY, track_id INTEGER '
          'NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, '
          'body TEXT NOT NULL)',
      "INSERT INTO pro_like_notes (track_id, body) VALUES (1, 'note')",
      'CREATE VIEW pro_like_view AS SELECT n.body, p.name '
          'FROM pro_like_notes AS n, plugins AS p',
      'CREATE TRIGGER pro_like_trigger AFTER INSERT ON pro_like_notes '
          'BEGIN SELECT count(*) FROM plugins; END',
    ]);
    await upgradeAndCheck(before);
    final db = AppDatabase.file(file);
    addTearDown(db.close);
    final pro = ProLikeDatabase.connect(await db.openedConnection());
    expect(await pro.select(pro.proLikeNotes).get(), hasLength(1));
  });
}

class _FailAfterDrop extends QueryInterceptor {
  bool failed = false;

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
    if (lower.contains('drop column')) {
      failed = true;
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
