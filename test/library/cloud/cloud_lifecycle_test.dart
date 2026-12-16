import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/data/scan/scan_writer.dart';
import 'package:hilody/src/library/data/scan/track_row_builder.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:logging/logging.dart';

import 'fixture.dart';

void main() {
  test(
    'saved Subsonic songs remain remote and regain a live mount on re-add',
    () async {
      final f = Fixture();
      addTearDown(f.db.close);
      final messages = <String>[];
      final capture = Logger.root.onRecord.listen(
        (record) => messages.add('${record.message} ${record.error}'),
      );
      addTearDown(capture.cancel);
      final uid = await f.add('subsonic');
      final source = (await f.repo.accounts.live(uid)).source;
      final built = buildSnapshotRow(
        sourceId: source.id,
        sourceUid: uid,
        locator: 'server-song',
        relPath: '',
        mtimeMs: null,
        sizeBytes: null,
        revision: '1',
        read: const TagRead(path: 'server-song'),
        now: 1,
      );
      final written = await writeBatch(f.db, source.id, [SnapshotWrite(built)]);
      await f.db.customStatement(
        "UPDATE tracks SET status='remote',in_library=1 WHERE id=?",
        [written.snapshotIds.single],
      );
      Future<int> playable() async =>
          (await f.db
                  .customSelect(
                    "SELECT count(*) AS n FROM tracks t JOIN sources s ON t.source_id=s.id JOIN source_mounts m ON m.source_id=s.id WHERE t.status='remote' AND t.in_library=1 AND s.deleted_at IS NULL AND m.enabled=1",
                  )
                  .getSingle())
              .read<int>('n');
      expect(await playable(), 1);
      await f.repo.remove(uid);
      expect(await playable(), 0);
      expect(
        (await f.db.select(f.db.tracks).getSingle()).id,
        written.snapshotIds.single,
      );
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
    },
  );
}
