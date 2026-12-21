import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/data/scan/scan_writer.dart';
import 'package:hilody/src/library/data/scan/track_row_builder.dart';
import 'package:hilody/src/library/domain/cloud/cloud_versions.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:logging/logging.dart';

import 'fixture.dart';

void main() {
  test('held Subsonic songs remain remote and regain a live mount on re-add while unheld songs leave', () async {
    final f = Fixture();
    addTearDown(f.db.close);
    final messages = <String>[];
    final capture = Logger.root.onRecord.listen(
      (record) => messages.add('${record.message} ${record.error}'),
    );
    addTearDown(capture.cancel);
    final uid = await f.add('subsonic');
    final source = (await f.repo.accounts.live(uid)).source;
    final heldRow = buildSnapshotRow(
      sourceId: source.id,
      sourceUid: uid,
      locator: 'server-song-held',
      relPath: '',
      mtimeMs: null,
      sizeBytes: null,
      revision: '1',
      read: const TagRead(path: 'server-song-held'),
      now: 1,
      tagsVersion: cloudTagsVersion,
    );
    final unheldRow = buildSnapshotRow(
      sourceId: source.id,
      sourceUid: uid,
      locator: 'server-song-unheld',
      relPath: '',
      mtimeMs: null,
      sizeBytes: null,
      revision: '2',
      read: const TagRead(path: 'server-song-unheld'),
      now: 1,
      tagsVersion: cloudTagsVersion,
    );
    final written = await writeBatch(f.db, source.id, [
      SnapshotWrite(heldRow),
      SnapshotWrite(unheldRow),
    ]);
    final heldId = written.snapshotIds[0];
    final unheldId = written.snapshotIds[1];
    await f.db.customStatement(
      "UPDATE tracks SET status='remote',in_library=1 WHERE id IN (?,?)",
      [heldId, unheldId],
    );
    await f.db.customStatement(
      "INSERT INTO playlists(uid,name,kind,created_at,updated_at) VALUES('favorites','Favorites','favorites',1,1)",
    );
    await f.db.customStatement(
      "INSERT INTO playlist_entries(uid,playlist_id,track_id,sort_key,added_at,updated_at) "
      "SELECT 'fav-1',id,?,'a0',2,2 FROM playlists WHERE uid='favorites'",
      [heldId],
    );
    Future<int> playable() async =>
        (await f.db
                .customSelect(
                  "SELECT count(*) AS n FROM tracks t JOIN sources s ON t.source_id=s.id JOIN source_mounts m ON m.source_id=s.id WHERE t.status='remote' AND t.in_library=1 AND s.deleted_at IS NULL AND m.enabled=1",
                )
                .getSingle())
            .read<int>('n');
    expect(await playable(), 2);
    await f.repo.remove(uid);
    expect(await playable(), 0);
    final afterRemove = await f.db.select(f.db.tracks).get();
    expect(afterRemove.map((t) => (t.id, t.status, t.inLibrary, t.lib)), [
      (heldId, 'remote', 1, 1),
      (unheldId, 'remote', 0, 0),
    ]);
    final prefill = (await f.repo.reAddPrefill(uid))!;
    final restored = await f.repo.add(
      prefill.kind,
      prefill.address,
      prefill.username,
      'replacement',
      'Server',
    ) as Added;
    expect(restored.uid, uid);
    expect(await playable(), 1);
    expect(f.scans, 0);
    expect(messages.join(), isNot(contains('secret')));
    expect(messages.join(), isNot(contains('replacement')));
  });
}
