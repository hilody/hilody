import 'dart:io';

import 'package:drift/drift.dart' show MigrationStrategy, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/schema_guard.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/test_db.dart';

void main() {
  late Directory dir;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('hilody_mig_v7_');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  File seed(int version) {
    final file = File('${dir.path}/from_v$version.db');
    final raw = sqlite.sqlite3.open(file.path);
    try {
      configureConnection(raw);
      raw
        ..execute(
          File('test/database/fixtures/schema_v$version.sql')
              .readAsStringSync(),
        )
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
          'INSERT INTO lyrics_readings (content_hash, source, language, '
          'lines_json, engine_version, dict_version, updated_at) '
          "VALUES ('h1', 'engine', 'ja', '{}', '1.0', 'd1', 40)",
        )
        ..execute(
          'INSERT INTO track_reading_prefs (track_id, enabled, style, '
          'source, updated_at) '
          "VALUES (1, 1, 'furiganaOnly', 'onDeviceOnly', 40)",
        );
    } finally {
      raw.close();
    }
    return file;
  }

  Future<List<Map<String, Object?>>> rows(AppDatabase db, String sql) async => [
    for (final r in await db.customSelect(sql).get()) r.data,
  ];

  for (final version in [5, 6]) {
    test('v$version upgrades: the reading cache is emptied, the song '
        'choices and the library stay', () async {
      final file = seed(version);
      final db = AppDatabase.file(file);
      addTearDown(db.close);
      await db.openedConnection();

      await db.verifySchemaMatchesReference();
      expect(await rows(db, 'SELECT title FROM tracks'), [
        {'title': 'Song'},
      ]);
      expect(await rows(db, 'SELECT name FROM playlists'), [
        {'name': 'Mix'},
      ]);
      expect(await rows(db, 'SELECT * FROM lyrics_readings'), isEmpty);
      expect(await rows(db, 'SELECT * FROM track_reading_prefs'), [
        {
          'track_id': 1,
          'enabled': 1,
          'style': 'furiganaOnly',
          'source': 'onDeviceOnly',
          'updated_at': 40,
          'ai_plugin': null,
          'ai_plugin_installed_at': null,
        },
      ]);
    });
  }

  test('frozen schema_v6 differs from the reference only in the two '
      'changed tables and the later ones', () async {
    final ref = openTestDb();
    addTearDown(ref.close);
    final expected = await dumpSchema(ref);
    final file = File('${dir.path}/v6_only.db');
    final raw = sqlite.sqlite3.open(file.path);
    try {
      raw.execute(
        File('test/database/fixtures/schema_v6.sql').readAsStringSync(),
      );
    } finally {
      raw.close();
    }
    final old = _RawDatabase(NativeDatabase(file));
    addTearDown(old.close);
    final actual = await dumpSchema(old);
    expected.remove('table:ai_skills');
    expected.remove('table:ai_store_skills');
    expected
      ..remove('table:restore_pending')
      ..remove('index:restore_pending_key')
      ..remove('index:restore_pending_track')
      ..remove('table:play_matches')
      ..remove('index:play_matches_track');
    expect(actual.keys.toSet(), expected.keys.toSet());
    expect(
      {
        for (final k in expected.keys)
          if (actual[k] != expected[k]) k,
      },
      {'table:lyrics_readings', 'table:track_reading_prefs', 'table:plugins'},
    );
  });
}

class _RawDatabase extends AppDatabase {
  _RawDatabase(super.executor);

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {},
    onUpgrade: (_, _, _) async {},
    beforeOpen: (_) async {},
  );
}
