import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/info/unreadable_files_query.dart';
import 'package:hilody/src/library/domain/info/unreadable_file.dart';

import '../database/support/test_db.dart';

void main() {
  late AppDatabase db;
  late int local;

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    local = await addSource(db, root: '/music');
    await addMount(db, local, root: '/music');
  });

  Future<void> add(
    String locator, {
    int? source,
    String status = TrackStatus.present,
    String? scanError = 'corrupt',
    String? coverError,
    String? revision = '1:1',
    int? excludedAt,
  }) async {
    final id = await addTrack(
      db,
      source ?? local,
      locator: locator,
      status: status,
    );
    await db.customStatement(
      'UPDATE tracks SET scan_error = ?, cover_error = ?, revision = ?, '
      'excluded_at = ? WHERE id = ?',
      [scanError, coverError, revision, excludedAt, id],
    );
  }

  for (final count in [0, 1, 12, 1000]) {
    test('lists $count files', () async {
      for (var i = 0; i < count; i++) {
        await add('a/$i.mp3');
      }
      await add('fine.mp3', scanError: null);

      expect(await watchUnreadableFiles(db).first, hasLength(count));
    });
  }

  test('says why each file is listed', () async {
    await add('a/broken.mp3', coverError: 'timeout');
    await add('a/cover.mp3', scanError: null, coverError: 'corrupt');
    await add('new.mp3', scanError: 'timeout', revision: null);

    expect(await watchUnreadableFiles(db).first, [
      (path: '/music/a/broken.mp3', reason: UnreadableReason.broken),
      (path: '/music/a/cover.mp3', reason: UnreadableReason.cover),
      (path: '/music/new.mp3', reason: UnreadableReason.transient),
    ]);
  });

  test('writes close together do not each read the list again', () async {
    final seen = <List<UnreadableFile>>[];
    final sub = watchUnreadableFiles(db).listen(seen.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();

    for (var i = 0; i < 5; i++) {
      await add('$i.mp3');
      db.markTablesUpdated({db.tracks});
      await pumpEventQueue();
    }

    expect(seen, [isEmpty]);
  });

  test('leaves out excluded songs', () async {
    await add('excluded.mp3', excludedAt: 5);

    expect(await watchUnreadableFiles(db).first, isEmpty);
  });

  test('leaves out missing and hidden songs', () async {
    await add('missing.mp3', status: TrackStatus.missing);
    await add('hidden.mp3', status: TrackStatus.hidden);

    expect(await watchUnreadableFiles(db).first, isEmpty);
  });

  test('leaves out server songs', () async {
    final cloud = await addSource(db, kind: 'webdav', name: 'Server');
    await addMount(db, cloud, root: '/server');
    await add('gone.mp3', source: cloud, scanError: 'cloud_gone');

    expect(await watchUnreadableFiles(db).first, isEmpty);
  });
}
