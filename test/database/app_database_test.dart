import 'dart:io';

import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/kanaru.dart';

import 'support/test_db.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDb());
  tearDown(() => db.close());

  /// The schema guard runs in `beforeOpen` on the calling isolate; its
  /// StateError reaches the caller wrapped (twice) in DriftRemoteException.
  /// Only toString() is the contract: it is the original message, which the
  /// startup error screen prints.
  final guardError = isA<DriftRemoteException>();

  Future<int> pragma(AppDatabase d, String name) async {
    // The result column is not always named like the pragma (`busy_timeout`
    // returns `timeout`), so read the only value by position.
    final row = await d.customSelect('PRAGMA $name').getSingle();
    return row.data.values.single! as int;
  }

  test(
    'enables foreign keys and recursive triggers on the test helper',
    () async {
      expect(await pragma(db, 'foreign_keys'), 1);
      expect(await pragma(db, 'recursive_triggers'), 1);
    },
  );

  test('creates extension_schema and stores a version', () async {
    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    expect(
      tables.map((r) => r.read<String>('name')),
      contains('extension_schema'),
    );

    await db
        .into(db.extensionSchema)
        .insert(
          ExtensionSchemaCompanion.insert(extensionId: 'pro', version: 3),
        );
    final stored = await db.select(db.extensionSchema).getSingle();
    expect(stored.extensionId, 'pro');
    expect(stored.version, 3);
  });

  group('file database', () {
    late Directory dir;
    late File file;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('kanaru_db_');
      file = File('${dir.path}/kanaru.db');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('enables both pragmas on AppDatabase.file', () async {
      final d = AppDatabase.file(file);
      addTearDown(d.close);
      expect(await pragma(d, 'foreign_keys'), 1);
      expect(await pragma(d, 'recursive_triggers'), 1);
    });

    test('sets WAL, NORMAL sync, busy timeout and WAL size limit', () async {
      final d = AppDatabase.file(file);
      addTearDown(d.close);
      final mode = await d.customSelect('PRAGMA journal_mode').getSingle();
      expect(mode.read<String>('journal_mode'), 'wal');
      expect(await pragma(d, 'synchronous'), 1);
      expect(await pragma(d, 'busy_timeout'), 5000);
      expect(await pragma(d, 'journal_size_limit'), 8388608);
    });

    test('reopening keeps data and passes the schema guard', () async {
      final first = AppDatabase.file(file);
      await first
          .into(first.extensionSchema)
          .insert(
            ExtensionSchemaCompanion.insert(extensionId: 'pro', version: 2),
          );
      await first.close();

      final second = AppDatabase.file(file);
      addTearDown(second.close);
      final stored = await second.select(second.extensionSchema).getSingle();
      expect(stored.version, 2);
    });

    test('the guard names an index dropped from an older file', () async {
      final first = AppDatabase.file(file);
      await first.customStatement('DROP INDEX tracks_language');
      await first.close();

      final second = AppDatabase.file(file);
      addTearDown(second.close);
      await expectLater(
        second.customSelect('SELECT 1').get(),
        throwsA(
          guardError.having(
            (e) => e.toString(),
            'message',
            allOf(
              contains('delete it'),
              contains('kanaru.db-wal'),
              contains('kanaru.db-shm'),
              contains('index:tracks_language'),
            ),
          ),
        ),
      );
    });

    test('the guard refuses a file that still has a dropped index', () async {
      final first = AppDatabase.file(file);
      await first.customStatement(
        'CREATE INDEX tracks_song_key ON tracks (title)',
      );
      await first.close();

      final second = AppDatabase.file(file);
      addTearDown(second.close);
      await expectLater(
        second.customSelect('SELECT 1').get(),
        throwsA(
          guardError.having(
            (e) => e.toString(),
            'message',
            contains('extra index:tracks_song_key'),
          ),
        ),
      );
    });

    test('the guard names a stale trigger on a public table', () async {
      final first = AppDatabase.file(file);
      await first.customStatement(
        'CREATE TRIGGER stale_tr AFTER INSERT ON tracks BEGIN SELECT 1; END',
      );
      await first.close();

      final second = AppDatabase.file(file);
      addTearDown(second.close);
      await expectLater(
        second.customSelect('SELECT 1').get(),
        throwsA(
          guardError.having(
            (e) => e.toString(),
            'message',
            allOf(contains('extra trigger:stale_tr'), contains(file.path)),
          ),
        ),
      );
    });

    test('the guard names a missing play_stats_ctl seed row', () async {
      final first = AppDatabase.file(file);
      await first.customStatement('DELETE FROM play_stats_ctl');
      await first.close();

      final second = AppDatabase.file(file);
      addTearDown(second.close);
      await expectLater(
        second.customSelect('SELECT 1').get(),
        throwsA(
          guardError.having(
            (e) => e.toString(),
            'message',
            contains('play_stats_ctl'),
          ),
        ),
      );
    });

    test('a stale bulk switch is reset on open', () async {
      final first = AppDatabase.file(file);
      await first.customStatement('UPDATE play_stats_ctl SET bulk = 1');
      await first.close();

      final second = AppDatabase.file(file);
      addTearDown(second.close);
      final bulk = await second
          .customSelect('SELECT bulk FROM play_stats_ctl')
          .getSingle();
      expect(bulk.read<int>('bulk'), 0);
      final source = await addSource(second);
      final track = await addTrack(second, source, locator: 'a.flac');
      await addPlay(second, track, playedAt: 5);
      expect((await second.select(second.playStats).getSingle()).playCount, 1);
    });

    test('the guard ignores tables added by an extension', () async {
      final first = AppDatabase.file(file);
      await first.customStatement(
        'CREATE TABLE pro_extra (id INTEGER PRIMARY KEY)',
      );
      await first.close();

      final second = AppDatabase.file(file);
      addTearDown(second.close);
      await second.customSelect('SELECT 1').get();
    });
  });
}
