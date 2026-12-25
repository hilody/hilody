import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/remote_library_folders.dart';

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

  Future<void> node() => db.customStatement(
    "INSERT INTO remote_scan_nodes(source_id,node_key) VALUES(?,'A')",
    [source],
  );
  Future<void> revive() => reviveSource(
    db,
    source,
    5,
    name: 'dav',
    account: 'a',
    configJson: '{}',
    credentialRef: null,
    scansIntoLibrary: true,
  );
  test('mount changes and source lifecycle invalidate device nodes', () async {
    await node();
    await setMountEnabled(db, source, false, 2);
    expect(await db.select(db.remoteScanNodes).get(), isEmpty);
    await node();
    await removeSource(db, source, 3);
    expect(await db.select(db.remoteScanNodes).get(), isEmpty);
    await node();
    await revive();
    expect(await db.select(db.remoteScanNodes).get(), isEmpty);
    await node();
    await addRemoteLibraryFolder(db, source, 'B', 'B', 2);
    await db.customStatement('DELETE FROM sources WHERE id=?', [source]);
    expect(await db.select(db.remoteScanNodes).get(), isEmpty);
    expect(await db.select(db.remoteLibraryFolders).get(), isEmpty);
  });
  test(
    'held cloud songs survive removal and GC, only live folders reopen',
    () async {
      await addRemoteLibraryFolder(db, source, 'A', 'A', 2);
      final heart = await seedFile(db, source, 'A/heart');
      final fav = await addPlaylist(db, kind: PlaylistKind.favorites);
      await addEntry(db, fav, heart, sortKey: 'a0');
      await seedFile(db, source, 'A/file');
      await seedFile(db, source, 'B/file', status: 'hidden');
      await removeSource(db, source, 3);
      final removed = await db.select(db.tracks).get();
      expect(removed.map((t) => (t.status, t.lib)), [
        ('remote', 1),
        ('hidden', 0),
        ('hidden', 0),
      ]);
      expect((await db.select(db.sources).getSingle()).deletedAt, 3);
      await collectOrphanTracks(db, now: remoteGraceMs + 4);
      await revive();
      expect((await db.select(db.sources).getSingle()).deletedAt, isNull);
      expect((await db.select(db.tracks).get()).map((t) => t.status), [
        'remote',
        'missing',
        'hidden',
      ]);
    },
  );
  test('Subsonic references survive tombstone and revive', () async {
    await db.customStatement("UPDATE sources SET kind='subsonic'");
    final held = await seedFile(db, source, 'id', status: 'remote');
    final playlist = await addPlaylist(db, name: 'Mix');
    await addEntry(db, playlist, held, sortKey: 'a0');
    final unheld = await seedFile(
      db,
      source,
      'unheld',
      status: 'remote',
      saved: true,
    );
    await removeSource(db, source, 2);
    final afterRemove = {
      for (final t in await db.select(db.tracks).get())
        t.id: (t.status, t.inLibrary, t.lib),
    };
    expect(afterRemove[held], ('remote', 1, 1));
    expect(afterRemove[unheld], ('remote', 0, 0));
    await collectOrphanTracks(db, now: hiddenGraceMs + 10);
    await revive();
    final track = await db.select(db.tracks).getSingle();
    expect((track.id, track.status, track.lib), (held, 'remote', 1));
  });
}
