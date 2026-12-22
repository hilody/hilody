import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/track_snapshot_batch.dart';
import 'package:hilody/src/library/data/scan/scan_writer.dart';
import 'package:hilody/src/library/data/scan/track_row_builder.dart';
import 'package:hilody/src/library/domain/cloud/cloud_versions.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';

import 'support/test_db.dart';

void main() {
  late AppDatabase db;
  late int source;
  late PendingTrackSnapshot input;
  late BuiltTrack built;
  setUp(() async {
    db = openTestDb();
    source = await addSource(db, kind: SourceKind.webdav);
    await db.customStatement(
      'INSERT INTO source_mounts(source_id,added_at) VALUES(?,1)',
      [source],
    );
    input = PendingTrackSnapshot(
      sourceId: source,
      sourceUid: 'dav',
      locator: 'file',
      relPath: 'Music/file',
      mtimeMs: null,
      sizeBytes: 4,
      revision: 'rev',
      read: const TagRead(
        path: '',
        fields: TagFields(title: 'Song', comment: 'detail'),
      ),
      now: 1,
      tagsVersion: cloudTagsVersion,
    );
    built = buildSnapshotRow(
      sourceId: source,
      sourceUid: input.sourceUid,
      locator: input.locator,
      relPath: input.relPath,
      mtimeMs: input.mtimeMs,
      sizeBytes: input.sizeBytes,
      revision: input.revision,
      read: input.read,
      now: input.now,
      tagsVersion: input.tagsVersion,
    );
  });
  tearDown(() => db.close());
  test('a WebDAV scan requires an enabled mount', () async {
    expect(await isSourceLive(db, source), isTrue);
    await db.delete(db.sourceMounts).go();
    expect(await isSourceLive(db, source), isFalse);
  });

  test(
    'a WebDAV scan preserves explicit exclusion across removal and re-add',
    () async {
      final id = await upsertTrackSnapshot(
        db,
        db.tracks,
        built.row,
        statusPolicy: SnapshotStatusPolicy.scanInScope,
      );
      await db.customStatement(
        "UPDATE tracks SET excluded_at=20,status='hidden'",
      );
      final out = await writeBatch(db, source, [
        PendingSnapshotWrite(input),
      ], statusPolicy: SnapshotStatusPolicy.scanInScope);
      expect(out.snapshotIds, [id]);
      final t = await db.select(db.tracks).getSingle();
      expect((t.excludedAt, t.status, t.lib), (20, 'present', 0));
    },
  );

  test('remote identity follows edits and salts a reused address', () async {
    Future<({int? sourceId, String uid})> lookup(String root) =>
        remoteSourceIdentity(db, 'webdav', 'a', root);
    const old = 'https://host/old';
    final first = await lookup(old);
    expect(first.uid, sourceUidForRemote('webdav', 'a', old));
    await db.customStatement(
      "UPDATE sources SET uid=?,account='a',root='https://host/new' WHERE id=?",
      [first.uid, source],
    );
    expect(await lookup('https://host/new'), (
      sourceId: source,
      uid: first.uid,
    ));
    final reused = await lookup(old);
    expect(reused.sourceId, isNull);
    expect(reused.uid, isNot(first.uid));
    expect(await lookup(old), reused);
  });

  for (final batch in [false, true]) {
    test('cloud status transitions with batch=$batch', () async {
      Future<String> write(SnapshotStatusPolicy policy) async {
        if (batch) {
          await upsertTrackSnapshots(db, db.tracks, [
            built.row,
          ], statusPolicy: policy);
        } else {
          await upsertTrackSnapshot(
            db,
            db.tracks,
            built.row,
            statusPolicy: policy,
          );
        }
        return (await db.select(db.tracks).getSingle()).status;
      }

      const ref = SnapshotStatusPolicy.remoteRef;
      const scan = SnapshotStatusPolicy.scanInScope;
      expect(await write(ref), 'remote');
      expect(await write(ref), 'remote');
      expect(
        await write(SnapshotStatusPolicy.promoteHidden('present')),
        'remote',
      );
      expect(await write(scan), 'present');
      expect(await write(ref), 'present');
      for (final status in ['hidden', 'missing']) {
        for (final target in ['remote', 'present']) {
          await db.customStatement(
            "UPDATE tracks SET status = ?,missing_since=5",
            [status],
          );
          expect(await write(ref), status);
          expect((await db.select(db.tracks).getSingle()).missingSince, 5);
          expect(
            await write(SnapshotStatusPolicy.promoteHidden(target)),
            target,
          );
          expect((await db.select(db.tracks).getSingle()).missingSince, isNull);
        }
      }
      await db.customStatement("UPDATE tracks SET status='hidden'");
      expect(await write(scan), 'present');
    });
  }
  test('cloud checkpoint failure rolls back scan and details', () async {
    await expectLater(
      writeBatch(
        db,
        source,
        [PendingSnapshotWrite(input)],
        statusPolicy: SnapshotStatusPolicy.remoteRef,
        afterWrite: () async {
          final track = await db.select(db.tracks).getSingle();
          expect(track.status, 'remote');
          expect(track.relPath, 'Music/file');
          expect(track.revision, 'rev');
          expect(
            (await db.select(db.trackDetails).getSingle()).comment,
            'detail',
          );
          throw StateError('checkpoint');
        },
      ),
      throwsStateError,
    );
    expect(await db.select(db.tracks).get(), isEmpty);
  });
}
