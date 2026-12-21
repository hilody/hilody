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

    void seedTrackAndLyricsRows(sqlite.Database raw) {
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
    }

    Future<int> userVersionOf(AppDatabase db) async =>
        (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
          'user_version',
        );

    test(
      'fresh database opens at current version and matches reference schema',
      () async {
        expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(5));
        final fresh = AppDatabase.file(file);
        expect(await userVersionOf(fresh), AppDatabase.currentSchemaVersion);
        await fresh.verifySchemaMatchesReference();
        await fresh.close();

        final reopened = AppDatabase.file(file);
        addTearDown(reopened.close);
        expect(await userVersionOf(reopened), AppDatabase.currentSchemaVersion);
      },
    );

    test('v4 DB drops and recreates lyrics_pins and online_lyrics while preserving tracks', () async {
      seedFrozenVersion(
        file,
        4,
        deleteMode: true,
        mutate: seedTrackAndLyricsRows,
      );

      final upgraded = AppDatabase.file(file);
      expect(await userVersionOf(upgraded), AppDatabase.currentSchemaVersion);
      await upgraded.verifySchemaMatchesReference();

      // Both recreated tables are empty with v5 shape.
      expect(await upgraded.select(upgraded.lyricsPins).get(), isEmpty);
      expect(await upgraded.select(upgraded.onlineLyrics).get(), isEmpty);

      // Parent tracks row is untouched when dropping child lyrics_pins.
      final track = await upgraded.select(upgraded.tracks).getSingle();
      expect(track.id, 1);
      expect(track.uid, 'trk:1');
      expect(track.title, 'Song A');

      // Updated CHECK constraint rejects not_found with transliteration data.
      await expectLater(
        upgraded.customStatement(
          'INSERT INTO online_lyrics (cache_key, provider_id, status, '
          'romanized_text, fetched_at) '
          "VALUES ('k3', 'p1', 'not_found', 'yozora', 300)",
        ),
        throwsConstraint('CHECK'),
      );

      // Write new v5 rows across recreated and new tables.
      await upgraded.customStatement(
        'INSERT INTO lyrics_pins (track_id, uid, provider_id, '
        'provider_name, remote_id, plain_text, romanized_text, '
        'romanized_language, pinned_at, updated_at) '
        "VALUES (1, 'pin:2', 'p1', 'Provider', 'rem-2', "
        "'夜空', 'yozora', 'ja', 500, 500)",
      );
      await upgraded.customStatement(
        'INSERT INTO online_lyrics (cache_key, provider_id, status, '
        'remote_id, plain_text, romanized_text, romanized_language, '
        'fetched_at) '
        "VALUES ('k-new', 'p1', 'found', 'rem-2', '夜空', 'yozora', 'ja', 500)",
      );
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

      // Reopen at current version passes schema guard and preserves newly written rows.
      final reopened = AppDatabase.file(file);
      addTearDown(reopened.close);
      expect(await userVersionOf(reopened), AppDatabase.currentSchemaVersion);
      final pin = await reopened.select(reopened.lyricsPins).getSingle();
      expect(pin.uid, 'pin:2');
      expect(pin.romanizedText, 'yozora');
      final online = await reopened.select(reopened.onlineLyrics).getSingle();
      expect(online.cacheKey, 'k-new');
      expect(online.romanizedText, 'yozora');
      expect(
        await reopened.select(reopened.lyricsReadings).get(),
        hasLength(1),
      );
      expect(
        await reopened.select(reopened.trackReadingPrefs).get(),
        hasLength(1),
      );
      expect(await reopened.select(reopened.tracks).get(), hasLength(1));
    });

    test('v3 DB with data in lyrics_pins and online_lyrics upgrades to current version cleanly', () async {
      seedFrozenVersion(
        file,
        3,
        deleteMode: true,
        mutate: seedTrackAndLyricsRows,
      );

      final upgraded = AppDatabase.file(file);
      addTearDown(upgraded.close);
      expect(await userVersionOf(upgraded), AppDatabase.currentSchemaVersion);
      await upgraded.verifySchemaMatchesReference();
      expect(await upgraded.select(upgraded.lyricsPins).get(), isEmpty);
      expect(await upgraded.select(upgraded.onlineLyrics).get(), isEmpty);
      final track = await upgraded.select(upgraded.tracks).getSingle();
      expect(track.uid, 'trk:1');
      expect(track.title, 'Song A');
    });

    for (final fromVersion in [1, 2]) {
      test(
        'frozen v$fromVersion DB upgrades directly to current version and matches reference',
        () async {
          seedFrozenVersion(file, fromVersion);
          final upgraded = AppDatabase.file(file);
          addTearDown(upgraded.close);
          expect(
            await userVersionOf(upgraded),
            AppDatabase.currentSchemaVersion,
          );
          await upgraded.verifySchemaMatchesReference();
        },
      );
    }

    test('migration v5 does not drop already-v5 tables when resumed after user_version reset to 4', () async {
      seedFrozenVersion(file, 4, mutate: seedTrackAndLyricsRows);

      final first = AppDatabase.file(file);
      expect(await userVersionOf(first), AppDatabase.currentSchemaVersion);
      await first.verifySchemaMatchesReference();
      await first.customStatement(
        'INSERT INTO lyrics_pins (track_id, uid, provider_id, '
        'provider_name, remote_id, plain_text, romanized_text, '
        'romanized_language, pinned_at, updated_at) '
        "VALUES (1, 'pin:keep', 'p1', 'Provider', 'rem-keep', "
        "'星', 'hoshi', 'ja', 500, 500)",
      );
      await first.customStatement(
        'INSERT INTO online_lyrics (cache_key, provider_id, status, '
        'remote_id, plain_text, romanized_text, romanized_language, '
        'fetched_at) '
        "VALUES ('k-keep', 'p1', 'found', 'rem-keep', '星', 'hoshi', 'ja', 500)",
      );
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
      expect(await userVersionOf(second), AppDatabase.currentSchemaVersion);
      await second.verifySchemaMatchesReference();
      final pin = await second.select(second.lyricsPins).getSingle();
      expect(pin.uid, 'pin:keep');
      expect(pin.romanizedText, 'hoshi');
      final online = await second.select(second.onlineLyrics).getSingle();
      expect(online.cacheKey, 'k-keep');
      expect(online.romanizedText, 'hoshi');
    });

    test('incompatible v4 baseline is refused unchanged', () async {
      seedFrozenVersion(
        file,
        4,
        deleteMode: true,
        mutate: (raw) {
          raw
            ..execute('ALTER TABLE lyrics_pins ADD COLUMN stray TEXT')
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
              (Object e) => e.toString().contains(
                '(v4 -> v${AppDatabase.currentSchemaVersion})',
              ),
              'mentions (v4 -> v${AppDatabase.currentSchemaVersion})',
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
