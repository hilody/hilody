import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart'
    show
        ApplyInterceptor,
        QueryExecutor,
        QueryInterceptor,
        TransactionExecutor,
        Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/data/playlists/playlist_import_writes.dart';
import 'package:hilody/src/library/data/scan/scan_writer.dart';
import 'package:hilody/src/library/data/scan/tag_pass.dart';
import 'package:hilody/src/library/domain/playlists/playlist_import.dart';
import 'package:hilody/src/library/domain/scan/scan_versions.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/storage/domain/local_folder_listing.dart';

import '../../database/support/test_db.dart';
import '../scan/support/scan_fixtures.dart';

class _FailLocatorInterceptor extends QueryInterceptor {
  _FailLocatorInterceptor(this.badLocator);
  final String badLocator;
  late QueryExecutor connection;
  late TransactionExecutor outer;
  bool changed = false;

  @override
  TransactionExecutor beginTransaction(QueryExecutor parent) {
    final tx = super.beginTransaction(parent);
    if (parent is! TransactionExecutor) {
      connection = parent;
      outer = tx;
    }
    return tx;
  }

  @override
  Future<void> rollbackTransaction(TransactionExecutor inner) async {
    await super.rollbackTransaction(inner);
    // Change the saved edit after the entire batch rolled back, before retry.
    if (!changed && identical(inner, outer)) {
      changed = true;
      await connection.runCustom(
        "UPDATE track_edits SET edits=json_set(edits,'\$.title','Saved After Rollback')",
        [],
      );
    }
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (statement.contains('INSERT INTO tracks') && args.contains(badLocator)) {
      return Future<List<Map<String, Object?>>>.error(
        Exception('simulated row failure for $badLocator'),
      );
    }
    return executor.runSelect(statement, args);
  }
}

void main() {
  group('local scan transactional edit merge (file DB)', () {
    late Directory dir;
    late File dbFile;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('hilody_local_edits_');
      dbFile = File('${dir.path}/hilody.db');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('save raced between tag read and flush preserves edits and survives reopen', () async {
      final db = AppDatabase.file(dbFile);
      final folder = await addScanFolder(db, uid: 'src:local-race-save');
      final reader = FakeTagReader();
      reader.byName['song.flac'] = tagged(
        'Initial Title',
        fields: const TagFields(
          title: 'Initial Title',
          artists: ['Initial Artist'],
          album: 'Initial Album',
          durationMs: 200000,
        ),
      );

      final firstListing = SourceListing(
        files: [listed('song.flac', mtime: 10, size: 100)],
      );
      await runTagPass(folder, firstListing, passDeps(db, reader));
      final initial = await trackAt(db, folder.sourceId, 'song.flac');

      // Start a rescan for modified file tags, paused inside the tag reader
      // after tags are read and before writeBatch flushes.
      final readStarted = Completer<void>();
      final releaseRead = Completer<void>();
      reader.byName['song.flac'] = tagged(
        'File V2 Title',
        fields: const TagFields(
          title: 'File V2 Title',
          artists: ['File V2 Artist'],
          album: 'File V2 Album',
          year: 2025,
          durationMs: 205000,
        ),
      );
      reader.onRead = (_) async {
        if (!readStarted.isCompleted) readStarted.complete();
        await releaseRead.future;
      };
      final rescanFuture = runTagPass(
        folder,
        SourceListing(files: [listed('song.flac', mtime: 20, size: 200)]),
        passDeps(db, reader, now: 7000),
      );
      await readStarted.future;

      // Interleave a user Save (track_edits + tracks row) while the scan is
      // suspended between tag reading and flush.
      const savedAlbum = 'User Saved Album';
      await db.transaction(() async {
        await upsertTrackEdit(
          db,
          trackUid: initial.uid,
          edits: TrackEdits({
            TrackEditField.title: 'User Saved Title',
            TrackEditField.album: savedAlbum,
          }),
          source: TrackSource.fromTagFields(
            const TagFields(
              title: 'Initial Title',
              artists: ['Initial Artist'],
              album: 'Initial Album',
            ),
          ),
          sourceKind: TrackEditSourceKind.file,
          now: 6000,
        );
        await (db.update(
          db.tracks,
        )..where((t) => t.id.equals(initial.id))).write(
          TracksCompanion(
            title: const Value('User Saved Title'),
            titleSearch: Value(searchForm('User Saved Title')),
            titleSort: Value(sortForm('User Saved Title')),
            album: const Value(savedAlbum),
            albumSearch: Value(searchForm(savedAlbum)),
          ),
        );
      });

      // Release the tag reader and let the scan flush.
      releaseRead.complete();
      final result = await rescanFuture;
      expect(result.finished, isTrue);
      expect(result.affectedAlbumBaseTitles, contains(groupKey(savedAlbum)));

      Future<void> verifyCommitted(AppDatabase checkDb) async {
        final row = await trackAt(checkDb, folder.sourceId, 'song.flac');
        expect(row.uid, initial.uid);
        expect(row.title, 'User Saved Title');
        expect(row.titleSort, sortForm('User Saved Title'));
        expect(row.album, savedAlbum);
        expect(row.artist, 'File V2 Artist');
        expect(row.year, 2025);

        final editRow = await (checkDb.select(
          checkDb.trackEdits,
        )..where((e) => e.trackUid.equals(initial.uid))).getSingle();
        final source =
            (decodeTrackSource(editRow.source!) as TrackSourceDecoded).source;
        expect(source.title, 'File V2 Title');
        expect(source.artists, ['File V2 Artist']);
        expect(source.album, 'File V2 Album');
        expect(source.year, 2025);
      }

      await verifyCommitted(db);
      await db.close();

      final reopened = AppDatabase.file(dbFile);
      addTearDown(reopened.close);
      await verifyCommitted(reopened);
    });

    test('revert raced between tag read and flush does not resurrect edits and survives reopen', () async {
      final db = AppDatabase.file(dbFile);
      final folder = await addScanFolder(db, uid: 'src:local-race-revert');
      final reader = FakeTagReader();
      reader.byName['song.flac'] = tagged(
        'Initial Title',
        fields: const TagFields(title: 'Initial Title', durationMs: 200000),
      );
      await runTagPass(
        folder,
        SourceListing(files: [listed('song.flac', mtime: 10, size: 100)]),
        passDeps(db, reader),
      );
      final initial = await trackAt(db, folder.sourceId, 'song.flac');

      await upsertTrackEdit(
        db,
        trackUid: initial.uid,
        edits: TrackEdits({TrackEditField.title: 'Temporary Edit'}),
        source: TrackSource.fromTagFields(
          const TagFields(title: 'Initial Title'),
        ),
        sourceKind: TrackEditSourceKind.file,
        now: 5500,
      );

      final readStarted = Completer<void>();
      final releaseRead = Completer<void>();
      reader.byName['song.flac'] = tagged(
        'Fresh Tag Title',
        fields: const TagFields(title: 'Fresh Tag Title', durationMs: 200000),
      );
      reader.onRead = (_) async {
        if (!readStarted.isCompleted) readStarted.complete();
        await releaseRead.future;
      };
      final rescanFuture = runTagPass(
        folder,
        SourceListing(files: [listed('song.flac', mtime: 20, size: 200)]),
        passDeps(db, reader, now: 7000),
      );
      await readStarted.future;

      // Interleave user revert/unlock (deleting the track_edits row) before flush.
      expect(await deleteTrackEdit(db, initial.uid), isTrue);

      releaseRead.complete();
      final result = await rescanFuture;
      expect(result.finished, isTrue);

      Future<void> verifyReverted(AppDatabase checkDb) async {
        final row = await trackAt(checkDb, folder.sourceId, 'song.flac');
        expect(row.title, 'Fresh Tag Title');
        final edits = await checkDb.select(checkDb.trackEdits).get();
        expect(edits, isEmpty);
      }

      await verifyReverted(db);
      await db.close();

      final reopened = AppDatabase.file(dbFile);
      addTearDown(reopened.close);
      await verifyReverted(reopened);
    });

    test('already-buffered PendingSnapshotWrite reads live edits inside writeBatch transaction', () async {
      final db = AppDatabase.file(dbFile);
      addTearDown(db.close);
      final folder = await addScanFolder(db, uid: 'src:buffered-tx');
      final file = listed('song.flac', mtime: 10, size: 100);

      await writeBatch(db, folder.sourceId, [
        PendingSnapshotWrite(
          PendingTrackSnapshot.local(
            folder: folder,
            file: file,
            read: const TagRead(
              path: '/music/song.flac',
              fields: TagFields(title: 'Orig'),
            ),
            now: 1000,
          ),
        ),
      ]);
      final existing = await trackAt(db, folder.sourceId, 'song.flac');

      // Build PendingSnapshotWrite BEFORE user edits exist in the database.
      final buffered = PendingSnapshotWrite(
        PendingTrackSnapshot.local(
          folder: folder,
          file: listed('song.flac', mtime: 20, size: 200),
          read: const TagRead(
            path: '/music/song.flac',
            fields: TagFields(title: 'Scan Title', album: 'Scan Album'),
          ),
          now: 2000,
        ),
      );

      // Save user edits AFTER buffering and BEFORE flush.
      await upsertTrackEdit(
        db,
        trackUid: existing.uid,
        edits: TrackEdits({
          TrackEditField.title: 'Saved After Buffer',
          TrackEditField.album: 'Edited Album',
        }),
        source: TrackSource.fromTagFields(const TagFields(title: 'Orig')),
        sourceKind: TrackEditSourceKind.file,
        now: 1500,
      );

      final out = await writeBatch(db, folder.sourceId, [buffered]);
      expect(out.albumBaseTitleKeys, [groupKey('Edited Album')]);
      final after = await trackAt(db, folder.sourceId, 'song.flac');
      expect(after.title, 'Saved After Buffer');
      expect(after.album, 'Edited Album');
    });
  });

  test(
    'failed read without cached source keeps previous artist and album',
    () async {
      final db = openTestDb();
      addTearDown(db.close);
      final folder = await addScanFolder(db);
      final reader = FakeTagReader()
        ..byName['keep.flac'] = tagged(
          'Original',
          fields: const TagFields(
            title: 'Original',
            artists: ['Band'],
            album: 'Record',
          ),
        );
      await runTagPass(
        folder,
        SourceListing(files: [listed('keep.flac', mtime: 1)]),
        passDeps(db, reader),
      );
      final before = await trackAt(db, folder.sourceId, 'keep.flac');
      await upsertTrackEdit(
        db,
        trackUid: before.uid,
        edits: TrackEdits({TrackEditField.comment: 'Saved'}),
        sourceKind: TrackEditSourceKind.file,
        now: 1,
      );
      reader.byName['keep.flac'] = failed('corrupt', transient: false);
      Future<void> scan(int mtime) async {
        await runTagPass(
          folder,
          SourceListing(
            files: [listed('keep.flac', mtime: mtime)],
            lyrics: {
              '': [
                ListedLyrics(locator: 'keep.lrc', sizeBytes: 7, mtimeMs: mtime),
              ],
            },
          ),
          passDeps(db, reader),
        );
      }

      await scan(2);
      await scan(3);
      final details = await db.select(db.trackDetails).getSingle();
      expect((details.lrcLocator, details.lrcRevision), ('keep.lrc', '3:7'));
      expect(reader.readCount, 3);
      await scan(3);
      expect(reader.readCount, 3);
      // Removing the lyrics while the broken file changes drops the link.
      await runTagPass(
        folder,
        SourceListing(files: [listed('keep.flac', mtime: 4)]),
        passDeps(db, reader),
      );
      final unlinked = await db.select(db.trackDetails).getSingle();
      expect((unlinked.lrcLocator, unlinked.comment), (null, null));
      final after = await trackAt(db, folder.sourceId, 'keep.flac');
      expect(
        (
          after.title,
          after.artist,
          after.album,
          after.tagsVersion,
          after.scanError,
        ),
        ('Original', 'Band', 'Record', tagsPassVersion, 'corrupt'),
      );
      expect((await db.select(db.trackArtists).getSingle()).artistName, 'Band');
    },
  );

  group('retry, identity, and playlist import boundaries', () {
    test(
      'writeBatchSafely per-item retry merges edits and updates source',
      () async {
        final db = AppDatabase(
          NativeDatabase.memory(setup: configureConnection)
              .interceptWith(_FailLocatorInterceptor('bad.flac')),
        );
        addTearDown(db.close);
        final folder = await addScanFolder(db, uid: 'src:retry-merge');

        final goodFile = listed('good.flac', mtime: 10, size: 100);
        await writeBatch(db, folder.sourceId, [
          PendingSnapshotWrite(
            PendingTrackSnapshot.local(
              folder: folder,
              file: goodFile,
              read: const TagRead(
                path: '/music/good.flac',
                fields: TagFields(title: 'Good V1'),
              ),
              now: 100,
            ),
          ),
        ]);
        final stored = await trackAt(db, folder.sourceId, 'good.flac');
        await upsertTrackEdit(
          db,
          trackUid: stored.uid,
          edits: TrackEdits({
            TrackEditField.title: 'Kept Across Retry',
            TrackEditField.album: 'Retry Album',
          }),
          source: TrackSource.fromTagFields(const TagFields(title: 'Good V1')),
          sourceKind: TrackEditSourceKind.file,
          now: 200,
        );

        final out = await writeBatchSafely(db, folder.sourceId, [
          PendingSnapshotWrite(
            PendingTrackSnapshot.local(
              folder: folder,
              file: listed('good.flac', mtime: 20, size: 200),
              read: const TagRead(
                path: '/music/good.flac',
                fields: TagFields(
                  title: 'Good V2',
                  artists: ['Updated Artist'],
                ),
              ),
              now: 300,
            ),
          ),
          PendingSnapshotWrite(
            PendingTrackSnapshot.local(
              folder: folder,
              file: listed('bad.flac', mtime: 20, size: 200),
              read: const TagRead(
                path: '/music/bad.flac',
                fields: TagFields(title: 'Bad'),
              ),
              now: 300,
            ),
          ),
        ]);

        expect(out.failed, 1);
        expect(out.ids[0], stored.id);
        expect(out.ids[1], isNull);
        expect(out.albumBaseTitleKeys[0], groupKey('Retry Album'));
        expect(out.albumBaseTitleKeys[1], isNull);

        final updated = await trackAt(db, folder.sourceId, 'good.flac');
        expect(updated.title, 'Saved After Rollback');
        expect(updated.artist, 'Updated Artist');
        final edit = await (db.select(
          db.trackEdits,
        )..where((e) => e.trackUid.equals(stored.uid))).getSingle();
        expect(
          (decodeTrackSource(edit.source!) as TrackSourceDecoded).source.title,
          'Good V2',
        );
      },
    );

    test('new local file and M3U import placeholder never apply orphaned track_edits', () async {
      final db = openTestDb();
      addTearDown(db.close);
      final folder = await addScanFolder(db, uid: 'src:orphan-guard');

      final paths = ['fresh.flac', 'missing.flac'];
      await runTagPass(
        folder,
        SourceListing(
          files: [for (final path in paths) listed(path, mtime: 1)],
        ),
        passDeps(
          db,
          FakeTagReader()
            ..byName.addAll({for (final path in paths) path: tagged('Old')}),
        ),
      );
      for (final track in await db.select(db.tracks).get()) {
        await upsertTrackEdit(
          db,
          trackUid: track.uid,
          edits: TrackEdits({TrackEditField.title: 'Orphan Override'}),
          source: TrackSource.fromTagFields(const TagFields(title: 'Old')),
          sourceKind: TrackEditSourceKind.file,
          now: 100,
        );
      }
      final before = await db.select(db.trackEdits).get();
      expect(before, hasLength(2));
      await db.delete(db.tracks).go();

      // 1) New file scan: brand-new track row must ignore orphaned edit.
      final reader = FakeTagReader();
      reader.byName['fresh.flac'] = tagged(
        'Real File Title',
        fields: const TagFields(title: 'Real File Title', durationMs: 200000),
      );
      await runTagPass(
        folder,
        SourceListing(files: [listed('fresh.flac')]),
        passDeps(db, reader),
      );
      final freshTrack = await trackAt(db, folder.sourceId, 'fresh.flac');
      expect(freshTrack.title, 'Real File Title');

      // 2) M3U import placeholder: must keep M3U title and ignore orphaned edit.
      await createImportedPlaylistWrite(
        db,
        name: 'Imported',
        entries: [
          ImportedMissing(
            sourceId: folder.sourceId,
            locator: 'missing.flac',
            title: 'M3U Placeholder Title',
          ),
        ],
        now: 500,
      );
      final placeholder = await trackAt(db, folder.sourceId, 'missing.flac');
      expect(placeholder.title, 'M3U Placeholder Title');
      expect(placeholder.status, TrackStatus.missing);
      expect([
        freshTrack.uid,
        placeholder.uid,
      ], isNot(anyElement(isIn(before.map((e) => e.trackUid)))));
      reader.byName['missing.flac'] = tagged(
        'New file',
        fields: const TagFields(title: 'New file'),
      );
      for (final mtime in [25, 35]) {
        await runTagPass(
          folder,
          SourceListing(
            files: [for (final path in paths) listed(path, mtime: mtime)],
          ),
          passDeps(db, reader),
        );
        for (final path in paths) {
          final row = await trackAt(db, folder.sourceId, path);
          expect(row.uid, isNot(trackUid(folder.sourceUid, path)));
          expect(
            row.title,
            path == 'fresh.flac' ? 'Real File Title' : 'New file',
          );
        }
        expect(await db.select(db.trackEdits).get(), unorderedEquals(before));
      }
    });
  });
}
