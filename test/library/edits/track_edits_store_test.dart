import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/database/track_relocate.dart';
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/data/scan/stored_rows.dart';
import 'package:hilody/src/library/domain/scan/native_failure.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';

import '../../database/support/test_db.dart';

class _UpdateSpy extends QueryInterceptor {
  final List<String> trackEditUpdates = [];

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (statement.toLowerCase().contains('update track_edits')) {
      trackEditUpdates.add(statement);
    }
    return executor.runUpdate(statement, args);
  }
}

void main() {
  late AppDatabase db;
  late _UpdateSpy spy;

  setUp(() {
    spy = _UpdateSpy();
    db = AppDatabase(
      NativeDatabase.memory(setup: configureConnection).interceptWith(spy),
    );
  });
  tearDown(() => db.close());

  Future<TrackEditRow?> readRaw(String uid) => (db.select(
    db.trackEdits,
  )..where((t) => t.trackUid.equals(uid))).getSingleOrNull();

  group('mergeTrackEditInTx source handling', () {
    const uid = 'trk:source-test';
    const initialSource = TagFields(
      title: 'Original',
      artists: ['Band A', 'Band B'],
      album: 'Album 1',
      year: 2020,
    );

    setUp(() async {
      await upsertTrackEdit(
        db,
        trackUid: uid,
        edits: TrackEdits({TrackEditField.title: 'User Title'}),
        source: TrackSource.fromTagFields(initialSource),
        sourceKind: TrackEditSourceKind.file,
        now: 100,
      );
      spy.trackEditUpdates.clear();
    });

    test(
      'placeholder listing read without fields never alters source',
      () async {
        final before = (await readRaw(uid))!;
        final stored = (await readTrackEditsByUids(db, [uid]))[uid];
        final res = await db.transaction(
          () => mergeTrackEditInTx(
            db,
            storedEdit: stored,
            read: const TagRead(path: 'a.flac'),
            now: 200,
          ),
        );
        expect(res.applied, isTrue);
        expect(res.overrideFields!.title, 'User Title');
        expect(res.overrideFields!.artists, ['Band A', 'Band B']);
        expect(spy.trackEditUpdates, isEmpty);
        final after = (await readRaw(uid))!;
        expect(after.source, before.source);
        expect(after.updatedAt, before.updatedAt);
      },
    );

    test('read error never alters source while keeping user edits', () async {
      final before = (await readRaw(uid))!;
      final stored = (await readTrackEditsByUids(db, [uid]))[uid];
      final res = await db.transaction(
        () => mergeTrackEditInTx(
          db,
          storedEdit: stored,
          read: const TagRead(
            path: 'a.flac',
            error: NativeFailure(kind: 'corrupt', transient: false),
          ),
          now: 300,
        ),
      );
      expect(res.applied, isTrue);
      expect(res.overrideFields!.title, 'User Title');
      expect(res.overrideFields!.album, 'Album 1');
      expect(spy.trackEditUpdates, isEmpty);
      expect((await readRaw(uid))!.source, before.source);
    });

    test(
      'authoritative read with identical typed data executes no UPDATE',
      () async {
        final stored = (await readTrackEditsByUids(db, [uid]))[uid];
        final res = await db.transaction(
          () => mergeTrackEditInTx(
            db,
            storedEdit: stored,
            read: const TagRead(
              path: 'a.flac',
              fields: TagFields(
                title: '  Original  ',
                artists: ['Band A', 'Band B', '   '],
                album: 'Album 1',
                year: 2020,
              ),
            ),
            now: 400,
          ),
        );
        expect(res.applied, isTrue);
        expect(res.overrideFields!.title, 'User Title');
        expect(spy.trackEditUpdates, isEmpty);
        expect((await readRaw(uid))!.updatedAt, 100);
      },
    );

    test('authoritative read with changed tags updates source only and keeps edits', () async {
      final before = (await readRaw(uid))!;
      final stored = (await readTrackEditsByUids(db, [uid]))[uid];
      final res = await db.transaction(
        () => mergeTrackEditInTx(
          db,
          storedEdit: stored,
          read: const TagRead(
            path: 'a.flac',
            fields: TagFields(
              title: 'Updated Tag Title',
              artists: ['Band A', 'Band C'],
              album: 'Album 2',
              year: 2021,
            ),
          ),
          now: 500,
        ),
      );
      expect(res.applied, isTrue);
      expect(res.overrideFields!.title, 'User Title');
      expect(res.overrideFields!.artists, ['Band A', 'Band C']);
      expect(res.overrideFields!.album, 'Album 2');
      expect(spy.trackEditUpdates, hasLength(1));

      final after = (await readRaw(uid))!;
      expect(after.edits, before.edits);
      expect(after.updatedAt, 500);
      final decodedSource =
          decodeTrackSource(after.source!) as TrackSourceDecoded;
      expect(decodedSource.source.title, 'Updated Tag Title');
      expect(decodedSource.source.artists, ['Band A', 'Band C']);
      expect(decodedSource.source.album, 'Album 2');
    });

    test('corrupt edits JSON, corrupt source JSON, or unknown version leaves DB row intact', () async {
      const cases = <(String, String, String?, int)>[
        ('trk:corrupt-edits', '{not-json', null, 1),
        ('trk:future-ver', '{"v":1,"title":"X"}', null, 99),
        ('trk:corrupt-src', '{"v":1,"title":"X"}', '{bad-source', 1),
      ];
      for (final (rowUid, editsJson, sourceJson, version) in cases) {
        await db.customStatement(
          'INSERT INTO track_edits '
          '(track_uid, edits, source, source_kind, version, updated_at) '
          'VALUES (?, ?, ?, ?, ?, ?)',
          [
            rowUid,
            editsJson,
            sourceJson,
            TrackEditSourceKind.file,
            version,
            77,
          ],
        );
        spy.trackEditUpdates.clear();

        final stored = (await readTrackEditsByUids(db, [rowUid]))[rowUid];
        expect(stored, isA<UnusableTrackEdit>(), reason: rowUid);

        final res = await db.transaction(
          () => mergeTrackEditInTx(
            db,
            storedEdit: stored,
            read: const TagRead(
              path: 'a.flac',
              fields: TagFields(title: 'From File'),
            ),
            now: 999,
          ),
        );
        expect(res.applied, isFalse, reason: rowUid);
        expect(res.overrideFields, isNull, reason: rowUid);
        expect(spy.trackEditUpdates, isEmpty, reason: rowUid);

        final after = (await readRaw(rowUid))!;
        expect(after.edits, editsJson, reason: rowUid);
        expect(after.source, sourceJson, reason: rowUid);
        expect(after.version, version, reason: rowUid);
        expect(after.updatedAt, 77, reason: rowUid);
      }
    });
  });

  test(
    'storedRowsOf reads authoritative tracks.uid including after relocate',
    () async {
      final sourceId = await addSource(db, uid: 'src:stored-uid');
      final originalUid = trackUid('src:stored-uid', 'old.flac');
      final trackId = await addTrack(
        db,
        sourceId,
        locator: 'old.flac',
        uid: originalUid,
      );
      expect(
        await relocateTrack(
          db,
          sourceId,
          trackId,
          'new.flac',
          'new.flac',
          2000,
        ),
        isA<Relocated>(),
      );

      final stored = await storedRowsOf(db, sourceId);
      expect(stored, hasLength(1));
      expect(stored.single.locator, 'new.flac');
      expect(stored.single.uid, originalUid);
      expect(stored.single.uid, isNot(trackUid('src:stored-uid', 'new.flac')));
    },
  );
}
