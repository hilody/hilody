import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/tables.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/data/track_info_rows.dart';

import '../../database/support/test_db.dart';

void main() {
  test(
    'cloud rows retain their account identity and server removal state',
    () async {
      final db = openTestDb();
      addTearDown(db.close);
      final dav = await addSource(
        db,
        kind: SourceKind.webdav,
        root: 'https://x',
      );
      final local = await addSource(db);
      final id = TrackId(await addTrack(db, dav, locator: 'song.mp3'));
      final other = TrackId(await addTrack(db, local, locator: 'other.mp3'));
      final source = await (db.select(
        db.sources,
      )..where((s) => s.id.equals(dav))).getSingle();
      final before = (await loadTrackInfos(db, [id])).single;
      expect(before.cloudSourceUid, source.uid);
      expect(before.cloudSourceKind, SourceKind.webdav);
      expect(before.remote, isNull);
      expect(before.cloudGone, isFalse);
      await db.customStatement("UPDATE tracks SET scan_error = 'cloud_gone'");
      final after = await loadTrackInfos(db, [id, other]);
      expect(after.first.cloudGone, isTrue);
      expect(after.first, isNot(before));
      expect(after.last.cloudSourceUid, isNull);
      expect(after.last.cloudSourceKind, isNull);
      expect(after.last.cloudGone, isFalse);
    },
  );
}
