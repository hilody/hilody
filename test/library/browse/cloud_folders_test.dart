import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/remote_library_folders.dart';
import 'package:kanaru/src/library/data/browse/folder_rows_query.dart';
import 'package:kanaru/src/library/data/browse/menu_queries.dart';
import 'package:kanaru/src/library/data/info/song_details_query.dart';
import 'package:kanaru/src/library/domain/browse/folder_tree.dart';
import 'package:kanaru/src/library/domain/browse/list_view_prefs.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/library/ui/folders/folder_locations.dart';
import 'package:kanaru/src/library/ui/folders/folder_place.dart';
import 'package:kanaru/src/library/ui/folders/folder_reveal.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';
import 'support/library_fixture.dart';

void main() {
  late AppDatabase db;
  late int dav;
  setUp(() async {
    db = openTestDb();
    dav = await addSource(db, kind: 'webdav', uid: 'dav', name: 'Home');
  });
  tearDown(() => db.close());
  test(
    'deep links resolve the right account folder and stop at its root',
    () async {
      for (final key in ['Music/B', 'Music/A']) {
        await addRemoteLibraryFolder(db, dav, key, key, 1);
      }
      await addLibraryTrack(db, source: dav, locator: 'Music/A/a.mp3');
      await addLibraryTrack(db, source: dav, locator: 'Music/AA/a.mp3');
      final id = await addLibraryTrack(
        db,
        source: dav,
        locator: 'Music/B/Live/b.mp3',
      );
      final roots = buildSourceTrees(
        await cloudFolderRoots(db),
        await folderRows(db, [dav]),
      );
      expect(roots.map((r) => (r.node.name, r.node.deepSongs)), [
        ('A', 1),
        ('B', 1),
      ]);
      final ref = (await trackLinks(db, TrackId(id)))!.folder!;
      final location = FolderLocation(
        sourceUid: ref.sourceUid,
        key: ref.folderKey,
      );
      final place =
          resolveFolderPlace(roots, location, FolderView.tree) as LevelPlace;
      expect(place.root, roots.last);
      expect(place.node, nodeAt(roots, dav, 'Music/B/Live'));
      expect(place.node.name, 'Live');
      expect(rootsRevealIndex(roots, location), 1);
      expect(place.parent!.key, 'Music/B');
      expect(
        resolveFolderPlace(roots, place.parent!, FolderView.tree).parent,
        FolderLocation.top,
      );
      await addRemoteLibraryFolder(db, dav, '', '', 2);
      final whole = (await cloudFolderRoots(db)).single;
      expect(whole.folderName, 'Home');
      expect(
        rootForKey([
          ...buildSourceTrees([whole], []),
          ...roots,
        ], 'Music/B/Live'),
        roots.last,
      );
      await removeSource(db, dav, 4);
      expect(await cloudFolderRoots(db), isEmpty);
    },
  );
  test('each file belongs only to its longest matching root', () async {
    await addRemoteLibraryFolder(db, dav, 'Rock', 'Rock', 1);
    final child = (await cloudFolderRoots(db)).single;
    await addRemoteLibraryFolder(db, dav, '', '', 2);
    final whole = (await cloudFolderRoots(db)).single;
    final trees = buildSourceTrees(
      [whole, child],
      [
        (sourceId: dav, locator: 'Rock/Live/song', coverKey: null),
        (sourceId: dav, locator: 'Rockabilly/song', coverKey: null),
      ],
    );
    expect(trees.map((r) => r.node.deepSongs), [1, 1]);
  });

  // ID-based sources still need a mapping from display paths to keys for links.
  test('only folder labels are independent of the locator', () async {
    await addRemoteLibraryFolder(db, dav, 'opaque', 'Rock/Live', 1);
    final id = await addLibraryTrack(db, source: dav, locator: 'opaque/file');
    await db.customStatement(
      "UPDATE tracks SET rel_path='Rock/Live/song.flac'",
    );
    final roots = buildSourceTrees(
      await cloudFolderRoots(db),
      await folderRows(db, [dav]),
    );
    expect(
      (roots.single.node.name, roots.single.node.directSongs),
      ('Live', 1),
    );
    expect((await trackLinks(db, TrackId(id)))!.folder!.folderKey, 'Rock/Live');
    expect(
      (await watchSongDetails(db, TrackId(id)).first)!.folder!.folderKey,
      'Rock/Live',
    );
    expect(
      (await foldersOf(db, const SongScope.all())).single.folderKey,
      'Rock/Live',
    );
  });
  test(
    'pathless songs retain non-folder links and never populate folders',
    () async {
      final sub = await addSource(db, kind: 'subsonic', uid: 'sub');
      await addRemoteLibraryFolder(db, sub, '', '', 1);
      for (final source in [sub, dav]) {
        final id = await addLibraryTrack(
          db,
          source: source,
          locator: 'id/$source',
          status: source == sub ? 'remote' : 'present',
        );
        await db.customStatement("UPDATE tracks SET rel_path='',in_library=1");
        expect((await trackLinks(db, TrackId(id)))!.folder, isNull);
        expect((await watchSongDetails(db, TrackId(id)).first)!.folder, isNull);
      }
      expect(await cloudFolderRoots(db), isEmpty);
      expect(await folderRows(db, [dav, sub]), isEmpty);
      expect(await foldersOf(db, const SongScope.all()), isEmpty);
    },
  );
}
