import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/scan/ios_music_folder.dart';
import 'package:kanaru/src/library/data/scan/music_folder_writer.dart';
import 'package:kanaru/src/library/data/scan/scan_folders.dart';
import 'package:logging/logging.dart';

import '../../database/support/test_db.dart';

String _documents(String id, {bool private = true}) =>
    '${private ? '/private' : ''}/var/mobile/Containers/Data/Application/'
    '$id/Documents';

const _oldId = '11111111-AAAA-4AAA-8AAA-111111111111';
const _newId = '22222222-BBBB-4BBB-8BBB-222222222222';

void main() {
  final current = _documents(_newId);
  late AppDatabase db;
  setUp(() => db = openTestDb());
  tearDown(() => db.close());

  Future<int> folder(String root, {int tracks = 0}) async {
    await addLocalSource(db, root: root, name: 'Documents', now: 1);
    final id = (await liveScanFolders(db))
        .singleWhere((f) => f.root == root)
        .sourceId;
    for (var i = 0; i < tracks; i++) {
      await addTrack(db, id, locator: 'song$i.flac');
    }
    return id;
  }

  Future<List<(int, String)>> live() async => [
    for (final f in await liveScanFolders(db)) (f.sourceId, f.root),
  ];

  Future<Set<String>> statuses(int source) async => {
    for (final t in await (db.select(
      db.tracks,
    )..where((t) => t.sourceId.equals(source))).get())
      t.status,
  };

  for (final private in [true, false]) {
    test('a moved app folder keeps its source '
        '(${private ? '/private/var' : '/var'})', () async {
      final id = await folder(_documents(_oldId, private: private), tracks: 2);
      await prepareIosMusicFolder(db, () async => current);
      expect(await live(), [(id, current)]);
      expect(await statuses(id), {TrackStatus.present});
    });
  }

  test('a sub-folder and the exclusion labels move along', () async {
    final id = await folder('${_documents(_oldId)}/Rock');
    await applyFolderExclusion(
      db,
      sourceId: id,
      folderKey: 'Live',
      displayPath: '${_documents(_oldId)}/Rock/Live',
      now: 2,
    );
    await prepareIosMusicFolder(db, () async => current);
    expect(await live(), [(id, '$current/Rock')]);
    final excluded = await db.select(db.excludedFolders).getSingle();
    expect(excluded.displayPath, '$current/Rock/Live');
    expect(excluded.folderKey, 'Live');
  });

  test('inside a host app the folder follows the host', () async {
    const inner =
        'Data/Application/33333333-CCCC-4CCC-8CCC-333333333333/Documents';
    final id = await folder('${_documents(_oldId)}/$inner', tracks: 1);
    final now = '$current/$inner';
    await prepareIosMusicFolder(db, () async => now);
    expect(await live(), [(id, now)]);
    await prepareIosMusicFolder(db, () async => now);
    expect(await live(), [(id, now)]);
  });

  test('a second run changes nothing', () async {
    await folder(_documents(_oldId), tracks: 1);
    await prepareIosMusicFolder(db, () async => current);
    final mounts = await db.select(db.sourceMounts).get();
    final sources = await db.select(db.sources).get();
    await prepareIosMusicFolder(db, () async => current);
    expect(await db.select(db.sourceMounts).get(), mounts);
    expect(await db.select(db.sources).get(), sources);
  });

  test('of two folders in use for one path the fuller stays', () async {
    final empty = await folder(current);
    final full = await folder(_documents(_oldId), tracks: 3);
    await prepareIosMusicFolder(db, () async => current);
    expect(await live(), [(full, current)]);
    final gone = await (db.select(
      db.sources,
    )..where((s) => s.id.equals(empty))).getSingle();
    expect(gone.deletedAt, isNotNull);
  });

  test('a removed folder at the new path gives way to one in use', () async {
    final removed = await folder(current, tracks: 5);
    await removeLocalSource(db, removed, 2);
    final used = await folder(_documents(_oldId), tracks: 1);
    await prepareIosMusicFolder(db, () async => current);
    expect(await live(), [(used, current)]);
    expect(await statuses(removed), {TrackStatus.hidden});
  });

  test('a database without a music folder gets Documents', () async {
    await prepareIosMusicFolder(db, () async => current);
    expect([for (final (_, root) in await live()) root], [current]);
  });

  test('a folder the user removed is not added again', () async {
    final id = await folder(current);
    await removeLocalSource(db, id, 2);
    await prepareIosMusicFolder(db, () async => current);
    expect(await live(), isEmpty);
  });

  test('one app id stored in both path forms becomes one folder', () async {
    final id = await folder(_documents(_oldId), tracks: 2);
    await folder(_documents(_oldId, private: false));
    await prepareIosMusicFolder(db, () async => current);
    expect(await live(), [(id, current)]);
  });

  test('the log names the old and the new app id', () async {
    await folder(_documents(_oldId));
    final lines = <String>[];
    final sub = Logger.root.onRecord.listen((r) => lines.add(r.message));
    addTearDown(sub.cancel);
    await prepareIosMusicFolder(db, () async => current);
    expect(lines.single, allOf(contains(_oldId), contains(_newId)));
  });

  test('an unknown Documents path does not stop the start', () async {
    await prepareIosMusicFolder(db, () async => throw StateError('no path'));
    expect(await live(), isEmpty);
  });

  test('a failure does not stop the start', () async {
    await db.customStatement('DROP TABLE excluded_folders');
    final id = await folder(_documents(_oldId));
    await prepareIosMusicFolder(db, () async => current);
    // Rolled back as a whole.
    expect(await live(), [(id, _documents(_oldId))]);
  });
}
