import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/track_relocate.dart';

import 'support/test_db.dart';

import 'remote_library_folders_test.dart' show seedFile;

void main() {
  late AppDatabase db;
  late int source;
  setUp(() async {
    db = openTestDb();
    source = await addSource(db, uid: 'dav', kind: SourceKind.webdav);
    await db.customStatement(
      "INSERT INTO source_mounts(source_id,scan_cursor,added_at) VALUES(?,'keep',1)",
      [source],
    );
  });
  tearDown(() => db.close());

  test('move preserves favorites, playlist and history and refuses an occupied path', () async {
    final id = await seedFile(db, source, 'A/song.mp3', saved: true);
    final other = await seedFile(db, source, 'taken');
    await db.customStatement(
      "INSERT INTO track_details(track_id,lrc_locator) VALUES(?,'A/song.lrc')",
      [id],
    );
    await db.customStatement(
      "INSERT INTO play_log(uid,track_id,played_at,device_id,updated_at) VALUES('play',?,2,'device',2)",
      [id],
    );
    for (final list in ['favorites', 'normal']) {
      await db.customStatement(
        "INSERT INTO playlists(uid,name,kind,created_at,updated_at) VALUES(?,?,?,1,1)",
        [list, list, list == 'favorites' ? list : null],
      );
      await db.customStatement(
        "INSERT INTO playlist_entries(uid,playlist_id,track_id,sort_key,added_at,updated_at) SELECT ?,id,?,'a0',1,1 FROM playlists WHERE uid=?",
        [list, id, list],
      );
    }
    expect(
      await relocateTrack(db, source, id, 'B/new.mp3', 'display', 3),
      isA<Relocated>(),
    );
    expect(
      (await relocateTrack(
        db,
        source,
        id,
        'taken',
        'other',
        4,
      ) as Collision).otherId,
      other,
    );
    final track = (await db.select(db.tracks).get()).first;
    expect(
      (track.id, track.uid, track.locator, track.relPath, track.updatedAt),
      (id, 't$source/A/song.mp3', 'B/new.mp3', 'display', 3),
    );
    expect(
      (await db.select(db.trackDetails).getSingle()).lrcLocator,
      'B/new.lrc',
    );
    expect((await db.select(db.playLog).getSingle()).trackId, id);
    expect((await db.select(db.playlistEntries).get()).map((r) => r.trackId), [
      id,
      id,
    ]);
  });
}
