import 'package:kanaru/src/database/database.dart';

import '../../database/support/test_db.dart';
import 'library_scale_fixture.dart';
import 'library_scale_sql.dart';

const cloud100k = LibraryShape(
  name: 'cloud100k',
  local: 45000,
  remote: 55000,
  remoteInLibrary: 5000,
);
const folder = 'Collection00';
final bounds = folderLocatorRange(folder)!;

Future<({int dav, int sub})> seedCloud(AppDatabase db) async {
  final local = await addSource(db, uid: 'local', root: '/music');
  await addMount(db, local, root: '/music');
  final dav = await addSource(db, uid: 'dav', kind: SourceKind.webdav);
  final sub = await addSource(db, uid: 'sub', kind: SourceKind.subsonic);
  final gen = LibrarySql(artists: 2000, albums: 8000, dupMod: 75001);
  await db.transaction(() async {
    await db.customStatement(
      '''CREATE TABLE remote_library_folders(
 id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
 source_id INTEGER NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
 folder_key TEXT NOT NULL, display_path TEXT NOT NULL,
 added_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER)''',
    );
    await db.customStatement(
      'CREATE INDEX remote_folder_key ON remote_library_folders(source_id,folder_key)',
    );
    await db.customStatement('''CREATE TABLE remote_scan_nodes(
 source_id INTEGER NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
 node_key TEXT NOT NULL, revision TEXT, mtime_ms INTEGER, listed_gen INTEGER,
 PRIMARY KEY(source_id,node_key))''');
    var base = 0;
    for (final (id, key, n) in [
      (local, 'local', cloud100k.local),
      (dav, 'dav', cloud100k.remote - cloud100k.remoteInLibrary),
      (sub, 'sub', cloud100k.remoteInLibrary),
    ]) {
      await gen.insertTracks(
        db,
        key,
        id,
        n,
        base,
        local: id != sub,
        addedFrom: benchNow.millisecondsSinceEpoch - 31536000000,
        addedSpan: 31104000000,
      );
      await gen.insertNames(db, key, n, base);
      base += n;
    }
    await db.customStatement(
      "UPDATE tracks SET status='present', missing_since=NULL,dup_hidden=0 WHERE source_id IN ($local,$dav)",
    );
    await db.customStatement(
      "UPDATE tracks SET rel_path='',in_library=1 WHERE source_id=$sub",
    );
    // 10 collections of 3000 and 10 of 2000. Group files in albums of 12.
    await db.customStatement("""WITH paths AS MATERIALIZED (
 SELECT id,printf('Collection%02d/',CASE WHEN i<30000 THEN i/3000 ELSE 10+(i-30000)/2000 END)
 || CASE (i/12)%3 WHEN 0 THEN '' WHEN 1 THEN 'Lossless/' ELSE 'Archive/Live/' END
 || printf('Artist %d/Album %d/Track %d.flac',i/120,i/12,i%12) AS path
 FROM (SELECT id, id-45001 AS i FROM tracks WHERE source_id=$dav))
 UPDATE tracks SET locator=path,rel_path=path,in_library=(tracks.id%100=0)
 FROM paths WHERE tracks.id=paths.id""");
    await db.customStatement(
      """INSERT INTO remote_library_folders
 (uid,source_id,folder_key,display_path,added_at,updated_at)
 SELECT DISTINCT 'dav-'||substr(locator,1,12),$dav,substr(locator,1,12),substr(locator,1,12),1,1 FROM tracks WHERE source_id=$dav""",
    );
    await db.customStatement(
      """INSERT INTO remote_scan_nodes(source_id,node_key,listed_gen)
 SELECT DISTINCT $dav,substr(locator,1,instr(locator,'/Track ')-1),1 FROM tracks WHERE source_id=$dav""",
    );
  });
  return (dav: dav, sub: sub);
}
