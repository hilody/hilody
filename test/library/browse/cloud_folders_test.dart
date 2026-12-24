import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/library/data/browse/folder_rows_query.dart';
import 'package:hilody/src/library/data/browse/menu_queries.dart';
import 'package:hilody/src/library/data/info/song_details_query.dart';
import 'package:hilody/src/library/domain/browse/folder_tree.dart';
import 'package:hilody/src/library/domain/browse/list_view_prefs.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/ui/folders/folder_locations.dart';
import 'package:hilody/src/library/ui/folders/folder_place.dart';
import 'package:hilody/src/library/ui/folders/folder_reveal.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';
import '../../support/test_cloud_connections.dart';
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
        await cloudFolderRoots(db, traitsOf: testTraitsOf),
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
      final whole = (await cloudFolderRoots(db, traitsOf: testTraitsOf)).single;
      expect(whole.folderName, 'Home');
      expect(
        rootForKey([
          ...buildSourceTrees([whole], []),
          ...roots,
        ], 'Music/B/Live'),
        roots.last,
      );
      await removeSource(db, dav, 4);
      expect(await cloudFolderRoots(db, traitsOf: testTraitsOf), isEmpty);
    },
  );
  test('each file belongs only to its longest matching root', () async {
    await addRemoteLibraryFolder(db, dav, 'Rock', 'Rock', 1);
    final child = (await cloudFolderRoots(db, traitsOf: testTraitsOf)).single;
    await addRemoteLibraryFolder(db, dav, '', '', 2);
    final whole = (await cloudFolderRoots(db, traitsOf: testTraitsOf)).single;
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
      await cloudFolderRoots(db, traitsOf: testTraitsOf),
      await folderRows(db, [dav]),
    );
    expect(
      (roots.single.node.name, roots.single.node.directSongs),
      ('Live', 1),
    );
    expect((await trackLinks(db, TrackId(id)))!.folder!.folderKey, 'Rock/Live');
    expect(
      (await watchSongDetails(
        db,
        TrackId(id),
        traitsOf: testTraitsOf,
      ).first)!.folder!.folderKey,
      'Rock/Live',
    );
    expect(
      (await foldersOf(db, const SongScope.all())).single.folderKey,
      'Rock/Live',
    );
  });
  test('a third kind that scans has its root, an unknown one none', () async {
    for (final kind in ['third', 'gone']) {
      final id = await addSource(db, kind: kind, uid: kind);
      await addRemoteLibraryFolder(db, id, '', '', 1);
    }
    final roots = await cloudFolderRoots(
      db,
      traitsOf: (kind) =>
          kind == 'third' ? testTraitsOf('webdav') : testTraitsOf(kind),
    );
    expect(roots.map((r) => r.sourceUid), ['third']);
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
        expect(
          (await watchSongDetails(
            db,
            TrackId(id),
            traitsOf: testTraitsOf,
          ).first)!.folder,
          isNull,
        );
      }
      expect(await cloudFolderRoots(db, traitsOf: testTraitsOf), isEmpty);
      expect(await folderRows(db, [dav, sub]), isEmpty);
      expect(await foldersOf(db, const SongScope.all()), isEmpty);
    },
  );

  test('extracts host from source root with explicit ports only and no credentials or path', () async {
    final plain = await addSource(
      db,
      kind: 'webdav',
      uid: 'dav-plain',
      name: 'A-Plain',
      root: 'https://192.168.1.20/remote.php/dav/files/an',
    );
    final defaultHttps = await addSource(
      db,
      kind: 'webdav',
      uid: 'dav-https443',
      name: 'B-Https443',
      root: 'https://192.168.1.20:443/remote.php/dav',
    );
    final defaultHttp = await addSource(
      db,
      kind: 'webdav',
      uid: 'dav-http80',
      name: 'C-Http80',
      root: 'http://nas.local:80/dav',
    );
    final explicitPort = await addSource(
      db,
      kind: 'webdav',
      uid: 'dav-port',
      name: 'D-Port',
      root: 'https://192.168.1.20:8443/remote.php/dav',
    );
    final withCreds = await addSource(
      db,
      kind: 'webdav',
      uid: 'dav-creds',
      name: 'E-Creds',
      root: 'https://alice:secret@cloud.example.com:8080/dav/files/alice',
    );
    final withCredsNoPort = await addSource(
      db,
      kind: 'webdav',
      uid: 'dav-creds-noport',
      name: 'E2-CredsNoPort',
      root: 'https://a:b@Host/x?token=1#f',
    );
    final ipv6NoPort = await addSource(
      db,
      kind: 'webdav',
      uid: 'dav-ipv6',
      name: 'E3-Ipv6',
      root: 'https://[fd00::1]/dav',
    );
    final ipv6DefaultPort = await addSource(
      db,
      kind: 'webdav',
      uid: 'dav-ipv6-443',
      name: 'E4-Ipv6DefaultPort',
      root: 'https://[::1]:443/dav',
    );
    final ipv6ExplicitPort = await addSource(
      db,
      kind: 'webdav',
      uid: 'dav-ipv6-port',
      name: 'E5-Ipv6Port',
      root: 'https://[fd00::1]:8443/dav',
    );
    final ipv6CredsPort = await addSource(
      db,
      kind: 'webdav',
      uid: 'dav-ipv6-creds',
      name: 'E6-Ipv6Creds',
      root: 'https://alice:secret@[2001:db8::1]:8443/dav',
    );
    final noRoot = await addSource(
      db,
      kind: 'webdav',
      uid: 'dav-null',
      name: 'F-Null',
    );
    final badRoot = await addSource(
      db,
      kind: 'webdav',
      uid: 'dav-bad',
      name: 'G-Bad',
      root: ':::',
    );
    final pathOnly = await addSource(
      db,
      kind: 'webdav',
      uid: 'dav-path',
      name: 'H-Path',
      root: '/just/a/path',
    );
    for (final id in [
      plain,
      defaultHttps,
      defaultHttp,
      explicitPort,
      withCreds,
      withCredsNoPort,
      ipv6NoPort,
      ipv6DefaultPort,
      ipv6ExplicitPort,
      ipv6CredsPort,
      noRoot,
      badRoot,
      pathOnly,
    ]) {
      await addRemoteLibraryFolder(db, id, 'Music', 'Music', 1);
    }
    final byUid = {
      for (final r in await cloudFolderRoots(db, traitsOf: testTraitsOf))
        r.sourceUid: r.host,
    };
    expect(byUid['dav-plain'], '192.168.1.20');
    expect(byUid['dav-https443'], '192.168.1.20');
    expect(byUid['dav-http80'], 'nas.local');
    expect(byUid['dav-port'], '192.168.1.20:8443');
    expect(byUid['dav-creds'], 'cloud.example.com:8080');
    expect(byUid['dav-creds'], isNot(contains('alice')));
    expect(byUid['dav-creds'], isNot(contains('secret')));
    expect(byUid['dav-creds'], isNot(contains('/dav')));
    expect(byUid['dav-creds-noport'], 'host');
    expect(byUid['dav-ipv6'], '[fd00::1]');
    expect(byUid['dav-ipv6-443'], '[::1]');
    expect(byUid['dav-ipv6-port'], '[fd00::1]:8443');
    expect(byUid['dav-ipv6-creds'], '[2001:db8::1]:8443');
    expect(byUid['dav-null'], '');
    expect(byUid['dav-bad'], '');
    expect(byUid['dav-path'], '');
  });

  test('flat folders under a cloud root start with the account name once', () {
    const folderRoot = CloudFolderRoot(
      sourceId: 1,
      sourceUid: 'dav-folder',
      kind: 'webdav',
      accountName: 'Nextcloud',
      host: '192.168.1.20',
      folderKey: 'Music/Albums',
      displayPath: 'Music/Albums',
    );
    const wholeRoot = CloudFolderRoot(
      sourceId: 2,
      sourceUid: 'dav-whole',
      kind: 'webdav',
      accountName: 'NAS',
      host: '192.168.1.30',
      folderKey: '',
      displayPath: '',
    );
    final roots = buildSourceTrees(
      const [folderRoot, wholeRoot],
      const [
        (sourceId: 1, locator: 'Music/Albums/top.flac', coverKey: null),
        (sourceId: 1, locator: 'Music/Albums/Adele/21/a.flac', coverKey: null),
        (sourceId: 2, locator: 'root.flac', coverKey: null),
        (sourceId: 2, locator: 'Adele/21/b.flac', coverKey: null),
      ],
    );
    final flat = flatFolders(roots);
    expect(
      [for (final f in flat) '${f.name}|${f.ancestors.join('/')}'],
      ['Albums|Nextcloud', '21|Nextcloud/Albums/Adele', 'NAS|', '21|NAS/Adele'],
    );
  });
}
