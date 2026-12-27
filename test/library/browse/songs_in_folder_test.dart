import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/data/cloud/cloud_connections.dart';
import 'package:hilody/src/library/data/browse/folder_rows_query.dart';
import 'package:hilody/src/library/data/browse/menu_queries.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/data/edits/tag_editor_loader.dart';
import 'package:hilody/src/library/data/info/song_details_query.dart';
import 'package:hilody/src/library/data/scan/album_resolve_pass.dart';
import 'package:hilody/src/library/domain/browse/folder_tree.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/list_view_prefs.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/ui/folders/folder_bar.dart';
import 'package:hilody/src/library/ui/folders/folder_locations.dart';
import 'package:hilody/src/library/ui/folders/folder_place.dart';
import 'package:hilody/src/library/ui/folders/folder_tile.dart';
import 'package:hilody/src/library/ui/menus/folder_menu.dart';
import 'package:hilody/src/library/ui/menus/link_rows.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';

import '../../database/support/test_db.dart';
import '../../support/fake_cloud_source.dart';
import '../cloud/fixture.dart';
import '../../support/test_cloud_connections.dart';
import 'support/library_fixture.dart';

const _traits = CloudSourceTraits(
  browseView: CloudBrowseView.folder,
  savesCollections: false,
  scansIntoLibrary: true,
  hasFileNames: true,
  refreshesSongs: false,
  loginInKeyring: true,
  songsDirectlyInFolder: true,
);

CloudSourceTraits? _traitsOf(String kind) =>
    kind == 'chats' ? _traits : testTraitsOf(kind);

bool _isDirect(String kind) => kind == 'chats';

class _Chats extends FakeCloudSource {
  _Chats() : super(FakeCloudServer());

  @override
  CloudSourceTraits get traits => _traits;
}

void main() {
  late AppDatabase db;
  late int source;
  setUp(() async {
    db = openTestDb();
    source = await addSource(db, kind: 'chats', uid: 'c', name: 'Account');
  });
  tearDown(() => db.close());

  Future<int> add(String locator, {String? album, String? albumArtist}) =>
      addLibraryTrack(
        db,
        source: source,
        locator: locator,
        album: album,
        albumArtist: albumArtist,
      );

  Future<List<FolderRoot>> trees() async => buildSourceTrees(
    await cloudFolderRoots(db, traitsOf: _traitsOf),
    await folderRows(db, [source]),
  );

  Future<List<TrackId>> songs(SongScope scope) =>
      songIds(db, scope, SortOrder.by(SortCriterion.title), '');

  /// The songs the page of the folder [key] lists.
  Future<List<TrackId>> opened(String key) async {
    final place = resolveFolderPlace(
      await trees(),
      FolderLocation(sourceUid: 'c', key: key),
      FolderView.tree,
    ) as LevelPlace;
    expect(place.node.key, key);
    final ids = await songs(levelSongScope(place));
    expect(ids, hasLength(place.node.directSongs));
    return ids;
  }

  test('each folder lists its own songs under its name', () async {
    // Two folders with one name, which holds a slash.
    await addRemoteLibraryFolder(db, source, '100', 'AC/DC', 1);
    await addRemoteLibraryFolder(db, source, '200', 'AC/DC', 1);
    final a = await add('100/1/same.mp3');
    final b = await add('100/2/same.mp3');
    final c = await add('200/1/other.mp3');
    final roots = await trees();
    expect(
      [
        for (final r in roots)
          (r.node.name, r.node.directSongs, r.node.subfolders, r.ambiguous),
      ],
      [('AC/DC', 2, 0, true), ('AC/DC', 1, 0, true)],
    );
    expect(await opened('100'), unorderedEquals([TrackId(a), TrackId(b)]));
    expect(await opened('200'), [TrackId(c)]);
    final cloud = roots.first.source as CloudFolderRoot;
    expect(cloudRootLocationLabel(cloud, mobile: false), 'Account › AC/DC');
    expect(
      FolderMenuData(
        folder: cloud,
        key: '100',
        name: 'AC/DC',
        ids: const [],
        directIds: const [],
        subfolders: 0,
        durationMs: 0,
        flat: false,
      ).path,
      'AC/DC',
    );

    await removeRemoteLibraryFolder(db, source, '100', 5);
    expect((await trees()).single.node.directSongs, 1);
    expect(await songs(const SongScope.all()), [TrackId(c)]);
  });

  test('a source this build does not have shows no folder or path', () async {
    // Its stored path is ids; nothing here knows that without the source.
    final a = await add('100/7/a.mp3');
    bool hasSource(String kind) => false;
    final links = (await trackLinks(db, TrackId(a), hasSource: hasSource))!;
    expect(links.folder, isNull);
    expect(links.filePath, isNull);
    expect(
      await foldersOf(db, const SongScope.all(), hasSource: hasSource),
      isEmpty,
    );
    final editor = await DriftTagEditorStore(
      db,
      traitsOf: (_) => null,
    ).load([TrackId(a)]);
    expect(editor.songs.single.relPath, isEmpty);
  });

  test('links and texts name the folder and never an id', () async {
    await addRemoteLibraryFolder(db, source, '100', 'News', 1);
    final a = await add('100/1/a.mp3');
    await add('100/2/b.mp3');
    Future<void> expectNamed(String name) async {
      final folder = (await trackLinks(
        db,
        TrackId(a),
        songsDirectly: _isDirect,
      ))!.folder!;
      expect(
        (folder.folderKey, folder.name, folder.songCount),
        ('100', name, 0),
      );
      expect(folderLine(folder), name);
      final all = (await foldersOf(
        db,
        const SongScope.all(),
        songsDirectly: _isDirect,
      )).single;
      expect((all.folderKey, all.name, all.songCount), ('100', name, 2));
      final details = (await watchSongDetails(
        db,
        TrackId(a),
        traitsOf: _traitsOf,
      ).first)!;
      expect(details.path, '$name/a.mp3');
      expect((details.folder!.folderKey, details.folder!.name), ('100', name));
      final editor = await DriftTagEditorStore(
        db,
        traitsOf: _traitsOf,
      ).load([TrackId(a)]);
      expect(editor.songs.single.relPath, '$name/a.mp3');
    }

    await expectNamed('News');
    // The same key under another name: only the name changes.
    await db.customStatement(
      'INSERT INTO remote_scan_nodes(source_id,node_key) VALUES(?,?)',
      [source, '100'],
    );
    final result = await addRemoteLibraryFolder(db, source, '100', 'Old', 2);
    expect(result, isA<AlreadyCovered>());
    await expectNamed('Old');
    final nodes = await db
        .customSelect('SELECT COUNT(*) AS n FROM remote_scan_nodes')
        .getSingle();
    expect(nodes.read<int>('n'), 1);
    // Without a name the stored one stays.
    await addRemoteLibraryFolder(db, source, '100', '100', 3);
    await expectNamed('Old');
    // A blank name never replaces it.
    for (final blank in ['', '  ']) {
      await addRemoteLibraryFolder(db, source, '100', blank, 3);
      await expectNamed('Old');
    }
    // A removed folder keeps its name in the texts of a song still held.
    await removeRemoteLibraryFolder(db, source, '100', 4);
    expect(await libraryFolderName(db, source, '100'), 'Old');
  });

  test('adding a folder that is there takes the name it is given', () async {
    await addMount(db, source, root: '');
    final f = Fixture();
    addTearDown(f.db.close);
    final http = SourceHttpClient();
    addTearDown(http.close);
    final repo = CloudAccountRepository(
      db,
      CloudConnections(
        http: http,
        sourceOf: (_) => _Chats(),
        blockOf: (_) => null,
      ),
      f,
      f,
    );
    Future<String> name() async =>
        (await liveRemoteLibraryFolders(db, source)).single.displayPath;

    await repo.addLibraryFolder('c', '100', displayPath: 'News');
    expect(await name(), 'News');
    await repo.addLibraryFolder('c', '100', displayPath: 'Renamed');
    expect(await name(), 'Renamed');
    for (final missing in [null, '', '  ']) {
      await repo.addLibraryFolder('c', '100', displayPath: missing);
      expect(await name(), 'Renamed');
    }
    expect(f.scans, 1);

    // A removed folder added again without a name takes its old one.
    for (final missing in [null, '  ']) {
      await removeRemoteLibraryFolder(db, source, '100', 9);
      await repo.addLibraryFolder('c', '100', displayPath: missing);
      expect(await name(), 'Renamed');
    }

    // Never named: refused, so the id does not become its name.
    for (final missing in [null, '  ']) {
      await expectLater(
        repo.addLibraryFolder('c', '200', displayPath: missing),
        throwsStateError,
      );
    }
    expect(await name(), 'Renamed');
  });

  test('a song of a folder never added shows only its file name', () async {
    final a = await add('300/1/a.mp3');
    final links = await trackLinks(db, TrackId(a), songsDirectly: _isDirect);
    expect(links!.folder, isNull);
    expect(
      await foldersOf(db, const SongScope.all(), songsDirectly: _isDirect),
      isEmpty,
    );
    final details = (await watchSongDetails(
      db,
      TrackId(a),
      traitsOf: _traitsOf,
    ).first)!;
    expect((details.path, details.folder), ('a.mp3', null));
  });

  test('a compilation spread over messages stays one album', () async {
    await add('100/1/a.mp3', album: 'Hits', albumArtist: 'Various Artists');
    await add('100/2/b.mp3', album: 'Hits', albumArtist: 'Various Artists');
    Future<int> albums(AlbumGrouping grouping) async {
      await albumResolvePass(db, grouping: grouping);
      final row = await db
          .customSelect(
            'SELECT COUNT(DISTINCT album_artist_key) AS n FROM tracks '
            'WHERE source_id = ?',
            variables: [Variable.withInt(source)],
          )
          .getSingle();
      return row.read<int>('n');
    }

    expect(await albums(AlbumGrouping.defaults), 2);
    expect(await albums(const AlbumGrouping(songsDirectlyKinds: {'chats'})), 1);
  });
}
