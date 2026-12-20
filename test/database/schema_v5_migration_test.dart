import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/old_database_file.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/test_db.dart';

void main() {
  group('schema v5 migration', () {
    late Directory dir;
    late File file;

    setUp(() {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      dir = Directory.systemTemp.createTempSync('hilody_mig_v5_');
      file = File('${dir.path}/hilody.db');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    void seedFrozenVersion(
      File target,
      int version, {
      void Function(sqlite.Database)? mutate,
      bool deleteMode = false,
    }) {
      final schemaSql = File('test/database/fixtures/schema_v$version.sql')
          .readAsStringSync();
      final raw = sqlite.sqlite3.open(target.path);
      try {
        if (!deleteMode) configureConnection(raw);
        raw.execute(schemaSql);
        mutate?.call(raw);
        if (deleteMode) {
          raw.execute('PRAGMA journal_mode = DELETE');
        }
      } finally {
        raw.close();
      }
    }

    Future<int> userVersionOf(AppDatabase db) async =>
        (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
          'user_version',
        );

    test('fresh database opens at v5 and matches reference schema', () async {
      expect(AppDatabase.currentSchemaVersion, 5);
      final fresh = AppDatabase.file(file);
      expect(await userVersionOf(fresh), 5);
      await fresh.verifySchemaMatchesReference();
      await fresh.close();

      final reopened = AppDatabase.file(file);
      addTearDown(reopened.close);
      expect(await userVersionOf(reopened), 5);
    });

    test('v4 DB with tracks, lyrics_pins and online_lyrics upgrades to v5 preserving every row', () async {
      seedFrozenVersion(
        file,
        4,
        deleteMode: true,
        mutate: (raw) {
          raw
            ..execute(
              'INSERT INTO sources (uid, kind, name, added_at, updated_at) '
              "VALUES ('src:1', 'local', 'Music', 1, 1)",
            )
            ..execute(
              'INSERT INTO tracks (uid, source_id, locator, rel_path, title, '
              'added_at, updated_at) '
              "VALUES ('trk:1', 1, 'a.flac', 'a.flac', 'Song A', 10, 10)",
            )
            ..execute(
              'INSERT INTO lyrics_pins (track_id, uid, provider_id, '
              'provider_name, remote_id, synced_text, plain_text, '
              'instrumental, remote_duration_ms, pinned_at, updated_at) '
              "VALUES (1, 'pin:1', 'p1', 'Provider', 'rem-1', "
              "'[00:05.00] 夜空の星', '夜空の星', 0, 180000, 100, 100)",
            )
            ..execute(
              'INSERT INTO online_lyrics (cache_key, provider_id, status, '
              'remote_id, synced_text, plain_text, instrumental, '
              'remote_duration_ms, fetched_at) '
              "VALUES ('k1', 'p1', 'found', 'rem-1', '[00:05.00] 夜空の星', "
              "'夜空の星', 0, 180000, 200)",
            )
            ..execute(
              'INSERT INTO online_lyrics (cache_key, provider_id, status, '
              'fetched_at) '
              "VALUES ('k2', 'p1', 'not_found', 201)",
            );
        },
      );

      final upgraded = AppDatabase.file(file);
      expect(await userVersionOf(upgraded), 5);
      await upgraded.verifySchemaMatchesReference();

      // Preserved lyrics_pins row with NULL new columns.
      final pin = await upgraded.select(upgraded.lyricsPins).getSingle();
      expect(pin.trackId, 1);
      expect(pin.uid, 'pin:1');
      expect(pin.syncedText, '[00:05.00] 夜空の星');
      expect(pin.romanizedText, isNull);
      expect(pin.romanizedLanguage, isNull);
      expect(pin.rubyJson, isNull);

      // Preserved online_lyrics rows with NULL new columns.
      final onlineRows = await upgraded.select(upgraded.onlineLyrics).get();
      expect(onlineRows, hasLength(2));
      final found = onlineRows.singleWhere((r) => r.cacheKey == 'k1');
      expect(found.status, 'found');
      expect(found.plainText, '夜空の星');
      expect(found.romanizedText, isNull);
      expect(found.romanizedLanguage, isNull);
      expect(found.rubyJson, isNull);
      final miss = onlineRows.singleWhere((r) => r.cacheKey == 'k2');
      expect(miss.status, 'not_found');

      // Updated CHECK constraint rejects not_found with transliteration data.
      await expectLater(
        upgraded.customStatement(
          'INSERT INTO online_lyrics (cache_key, provider_id, status, '
          'romanized_text, fetched_at) '
          "VALUES ('k3', 'p1', 'not_found', 'yozora', 300)",
        ),
        throwsConstraint('CHECK'),
      );

      // New tables are usable immediately after migration.
      await upgraded.customStatement(
        'INSERT INTO lyrics_readings (content_hash, source, language, '
        'lines_json, engine_version, dict_version, updated_at) '
        "VALUES ('h1', 'engine', 'ja', '{}', '1.0', 'd1', 400)",
      );
      await upgraded.customStatement(
        'INSERT INTO track_reading_prefs (track_id, enabled, style, source, '
        'updated_at) '
        "VALUES (1, 1, 'furiganaOnly', 'onDeviceOnly', 400)",
      );

      await upgraded.close();

      // Reopen at v5 passes schema guard cleanly.
      final reopened = AppDatabase.file(file);
      addTearDown(reopened.close);
      expect(await userVersionOf(reopened), 5);
      expect(
        await reopened.select(reopened.lyricsReadings).get(),
        hasLength(1),
      );
      expect(
        await reopened.select(reopened.trackReadingPrefs).get(),
        hasLength(1),
      );
    });

    for (final fromVersion in [1, 2, 3]) {
      test(
        'frozen v$fromVersion DB upgrades directly to v5 and matches reference',
        () async {
          seedFrozenVersion(file, fromVersion);
          final upgraded = AppDatabase.file(file);
          addTearDown(upgraded.close);
          expect(await userVersionOf(upgraded), 5);
          await upgraded.verifySchemaMatchesReference();
        },
      );
    }

    test('migration v5 is idempotent when resumed after user_version reset to 4', () async {
      seedFrozenVersion(file, 4);

      final first = AppDatabase.file(file);
      expect(await userVersionOf(first), 5);
      await first.verifySchemaMatchesReference();
      await first.close();

      // Simulate an interrupted upgrade where user_version was not stamped yet.
      final raw = sqlite.sqlite3.open(file.path);
      try {
        raw.execute('PRAGMA user_version = 4');
      } finally {
        raw.close();
      }

      final second = AppDatabase.file(file);
      addTearDown(second.close);
      expect(await userVersionOf(second), 5);
      await second.verifySchemaMatchesReference();
    });

    test('incompatible v4 baseline or reserved temp table collision is refused unchanged', () async {
      seedFrozenVersion(
        file,
        4,
        deleteMode: true,
        mutate: (raw) {
          raw
            ..execute('CREATE TABLE _migration_v5_online_lyrics_old (id INT)')
            ..execute('PRAGMA user_version = 4');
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
              (Object e) => e.toString().contains('(v4 -> v5)'),
              'mentions (v4 -> v5)',
            ),
          ),
        ),
      );
      expect(File('${file.path}-wal').existsSync(), isFalse);
      final check = sqlite.sqlite3.open(file.path);
      try {
        expect(check.select('PRAGMA user_version').first['user_version'], 4);
      } finally {
        check.close();
      }
    });
  });
}
