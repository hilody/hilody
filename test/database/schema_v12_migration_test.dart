import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/schema_guard.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/test_db.dart';

const _kept = ['sources', 'tracks', 'playlists', 'plugins', 'plugin_data'];

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('hilody_mig_v12_');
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

  /// The seeded rows; `plugins` without the column v11 dropped.
  Map<String, Object?> rows(sqlite.Database raw) => {
    for (final table in _kept)
      table: [
        for (final r in raw.select('SELECT * FROM $table ORDER BY rowid'))
          {...r}..remove('consented_hosts_json'),
      ],
  };

  Map<String, Object?> seed(int version) => withRaw((raw) {
    configureConnection(raw);
    final hosts = version < 11;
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
        "added_at, updated_at) VALUES ('trk:1', 1, 'a', 'a', 'A', 1, 1)",
      )
      ..execute(
        'INSERT INTO playlists (uid, name, created_at, updated_at) '
        "VALUES ('pl:1', 'P', 1, 1)",
      )
      ..execute(
        'INSERT INTO plugins (install_id, kind, name, version, api_version, '
        'manifest_json, package_sha256, origin, origin_label, installed_at, '
        "updated_at${hosts ? ', consented_hosts_json' : ''}) "
        "VALUES ('plugin-1', 'lyrics', 'P', 1, 1, '{}', '${'a' * 64}', "
        "'file', 'p.zip', 1, 1${hosts ? ", '[]'" : ''})",
      )
      ..execute("INSERT INTO plugin_data (install_id) VALUES ('plugin-1')")
      ..execute('PRAGMA user_version = $version')
      ..execute('PRAGMA journal_mode = DELETE');
    return rows(raw);
  });

  for (var version = 1; version <= 11; version++) {
    test('v$version upgrades keeping its rows, then opens again', () async {
      final before = seed(version);
      for (var open = 0; open < 2; open++) {
        final db = AppDatabase.file(file);
        await db.openedConnection();
        await db.verifySchemaMatchesReference();
        expect(await db.select(db.playMatches).get(), isEmpty);
        await db.close();
        expect(withRaw(rows), before);
        expect(
          withRaw(
            (raw) => raw.select('PRAGMA user_version').first.values.first,
          ),
          12,
        );
      }
    });
  }

  test('frozen schema_v11 is the reference without play_matches', () async {
    final ref = openTestDb();
    final expected = await dumpSchema(ref);
    await ref.close();
    expected
      ..remove('table:play_matches')
      ..remove('index:play_matches_track');
    seed(11);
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
    expect(actual.keys, isNot(contains('table:play_matches')));
  });
}
