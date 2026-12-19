import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/browse/folder_tree.dart';
import 'package:hilody/src/library/domain/browse/list_view_prefs.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/ui/folders/folder_header_model.dart';
import 'package:hilody/src/library/ui/folders/folder_locations.dart';
import 'package:hilody/src/library/ui/folders/folder_place.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody_ui/hilody_ui.dart';

const _home = StorageVolume(root: '/home/u', kind: StorageVolumeKind.home);
const _sd = StorageVolume(
  root: '/storage/ABCD',
  kind: StorageVolumeKind.sdCard,
);
const _internal = StorageVolume(
  root: '/storage/emulated/0',
  kind: StorageVolumeKind.internal,
);

MusicFolder _folder(int id, String root, StorageVolume volume) => MusicFolder(
  sourceId: id,
  sourceUid: 'uid$id',
  root: root,
  volume: volume,
  name: root.split('/').last,
);

FolderRow _row(int source, String locator) =>
    (sourceId: source, locator: locator, coverKey: null);

/// What the mobile header calls a location: the volume's word, or the path.
String _locationOf(MusicFolder f) => switch (f.volume.kind) {
  StorageVolumeKind.internal => 'Internal storage',
  StorageVolumeKind.sdCard => 'SD card',
  StorageVolumeKind.usb => 'USB drive',
  StorageVolumeKind.home => '~${f.root.substring(f.volume.root.length)}',
  StorageVolumeKind.other => f.root,
};

FolderHeaderModel? _model(
  List<MusicFolder> folders,
  List<FolderRow> rows,
  FolderLocation at, {
  FolderView view = FolderView.tree,
}) => folderHeaderModel(
  resolveFolderPlace(buildFolderTrees(folders, rows), at, view),
  allFolders: 'All folders',
  locationOf: _locationOf,
);

void main() {
  final one = [_folder(1, '/storage/emulated/0/Music', _internal)];
  final oneRows = [
    _row(1, 'Pop/The Weeknd/After Hours/a.flac'),
    _row(1, 'Hi-Res/24bit-96kHz/Adele/25/b.flac'),
    _row(1, 'Hi-Res/24bit-96kHz/Adele/c.flac'),
    _row(1, 'loose.flac'),
  ];

  test('the only music folder: volume word, folder icon, no way up', () {
    final m = _model(one, oneRows, FolderLocation.top)!;
    expect(m.title, 'Music');
    expect(m.parentPath, 'Internal storage');
    expect(m.kind, KFolderKind.folder);
    expect(m.up, isNull);
    expect(m.canJump, isTrue);
  });

  test('an SD card folder has the SD card icon', () {
    final m = _model(
      [_folder(1, '/storage/ABCD/Music', _sd)],
      [_row(1, 'a.flac')],
      FolderLocation.top,
    )!;
    expect(m.kind, KFolderKind.sdCard);
    expect(m.parentPath, 'SD card');
  });

  test('a desktop home or other folder: the line is its parent directory', () {
    final home = _model(
      [_folder(1, '/home/u/Music', _home)],
      [_row(1, 'a.flac')],
      FolderLocation.top,
    )!;
    expect(home.title, 'Music');
    expect(home.parentPath, '~');
    final other = _model(
      [_folder(1, '/tmp/x/music', otherVolume)],
      [_row(1, 'a.flac')],
      FolderLocation.top,
    )!;
    expect(other.parentPath, '/tmp/x');
    final atRoot = _model(
      [_folder(1, '/music', otherVolume)],
      [_row(1, 'a.flac')],
      FolderLocation.top,
    )!;
    expect(atRoot.parentPath, '/');
  });

  test('a deeper level: the parents run from the music folder', () {
    final m = _model(
      one,
      oneRows,
      const FolderLocation(
        sourceUid: 'uid1',
        key: 'Pop/The Weeknd/After Hours',
      ),
    )!;
    expect(m.title, 'After Hours');
    expect(m.parents, ['Music', 'Pop', 'The Weeknd']);
    expect(m.parentPath, 'Music › Pop › The Weeknd');
    expect(
      m.up,
      const FolderLocation(sourceUid: 'uid1', key: 'Pop/The Weeknd'),
    );
  });

  test('the screen reader line joins the parents with commas, never ›', () {
    final m = _model(
      one,
      oneRows,
      const FolderLocation(
        sourceUid: 'uid1',
        key: 'Pop/The Weeknd/After Hours',
      ),
    )!;
    expect(m.spokenParents, 'Music, Pop, The Weeknd');
    expect(m.spokenParents, isNot(contains('›')));
  });

  test('a folder opened through a merged row: the real parent is up', () {
    final m = _model(
      one,
      oneRows,
      const FolderLocation(
        sourceUid: 'uid1',
        key: 'Hi-Res/24bit-96kHz/Adele/25',
      ),
    )!;
    expect(m.title, '25');
    expect(m.parentPath, 'Music › Hi-Res › 24bit-96kHz › Adele');
    expect(
      m.up,
      const FolderLocation(sourceUid: 'uid1', key: 'Hi-Res/24bit-96kHz/Adele'),
    );
  });

  test('several music folders: the root has "All folders" above and up', () {
    final two = [
      _folder(1, '/storage/emulated/0/Music', _internal),
      _folder(2, '/storage/ABCD/Other', _sd),
    ];
    final rows = [_row(1, 'a/1.flac'), _row(2, '2.flac')];
    final root = _model(two, rows, const FolderLocation(sourceUid: 'uid2'))!;
    expect(root.title, 'Other');
    expect(root.parents, ['All folders']);
    expect(root.up, FolderLocation.top);
    expect(root.kind, KFolderKind.sdCard);
    final deep = _model(
      two,
      rows,
      const FolderLocation(sourceUid: 'uid1', key: 'a'),
    )!;
    expect(deep.parents, ['Music']);
    expect(deep.up, const FolderLocation(sourceUid: 'uid1'));
  });

  test('music folders with one name are told apart by their location', () {
    final two = [
      _folder(1, '/storage/emulated/0/Music', _internal),
      _folder(2, '/storage/ABCD/Music', _sd),
    ];
    final rows = [_row(1, 'a.flac'), _row(2, 'b/1.flac')];
    final root = _model(two, rows, const FolderLocation(sourceUid: 'uid2'))!;
    expect(root.title, 'SD card · Music');
    final deep = _model(
      two,
      rows,
      const FolderLocation(sourceUid: 'uid2', key: 'b'),
    )!;
    expect(deep.parents, ['SD card · Music']);
  });

  test('the list of music folders: a title only, nothing to go up or to', () {
    final two = [
      _folder(1, '/storage/emulated/0/Music', _internal),
      _folder(2, '/storage/ABCD/Other', _sd),
    ];
    final m = _model(two, [
      _row(1, 'a.flac'),
      _row(2, 'b.flac'),
    ], FolderLocation.top)!;
    expect(m.title, 'All folders');
    expect(m.parentPath, isNull);
    expect(m.up, isNull);
    expect(m.canJump, isFalse);
  });

  test('a folder opened from the flat list goes up to the flat list', () {
    final m = _model(
      one,
      oneRows,
      const FolderLocation(sourceUid: 'uid1', key: 'Pop', flat: true),
      view: FolderView.flat,
    )!;
    expect(m.title, 'Pop');
    expect(m.parents, ['All folders']);
    expect(m.up, FolderLocation.flatList);
    final root = _model(
      one,
      oneRows,
      const FolderLocation(sourceUid: 'uid1', flat: true),
      view: FolderView.flat,
    )!;
    expect(root.title, 'Music');
  });

  test('the flat list and an empty library have no header', () {
    expect(
      _model(one, oneRows, FolderLocation.flatList, view: FolderView.flat),
      isNull,
    );
    expect(_model(const [], const [], FolderLocation.top), isNull);
  });

  group('cloud roots', () {
    FolderHeaderModel? cloudModel(
      List<FolderRootSource> sources,
      List<FolderRow> rows,
      FolderLocation at, {
      FolderView view = FolderView.tree,
    }) => folderHeaderModel(
      resolveFolderPlace(buildSourceTrees(sources, rows), at, view),
      allFolders: 'All folders',
      locationOf: _locationOf,
    );

    const albumsCloud = CloudFolderRoot(
      sourceId: 10,
      sourceUid: 'dav1',
      kind: 'webdav',
      accountName: 'Nextcloud',
      host: '192.168.1.20',
      folderKey: 'Music/Albums',
      displayPath: 'Music/Albums',
    );
    const wholeCloud = CloudFolderRoot(
      sourceId: 11,
      sourceUid: 'dav2',
      kind: 'webdav',
      accountName: 'Nextcloud',
      host: '192.168.1.20',
      folderKey: '',
      displayPath: '',
    );
    final cloudRows = [
      _row(10, 'Music/Albums/Adele/21/a.flac'),
      _row(11, 'Adele/21/b.flac'),
    ];

    test('single cloud folder root: cloud kind, account as parent, no up', () {
      final m = cloudModel([albumsCloud], cloudRows, FolderLocation.top)!;
      expect(m.title, 'Albums');
      expect(m.parents, ['Nextcloud']);
      expect(m.parentPath, 'Nextcloud');
      expect(m.spokenParents, 'Nextcloud');
      expect(m.kind, KFolderKind.cloud);
      expect(m.up, isNull);
      expect(m.canJump, isTrue);
    });

    test('cloud folder root with multiple roots keeps account as parent and plain folder title', () {
      final localAlbums = LocalFolderRoot(
        _folder(1, '/storage/emulated/0/Albums', _internal),
      );
      final rows = [_row(1, 'x.flac'), ...cloudRows];
      final m = cloudModel(
        [localAlbums, albumsCloud],
        rows,
        const FolderLocation(sourceUid: 'dav1', key: 'Music/Albums'),
      )!;
      expect(m.title, 'Albums');
      expect(m.parents, ['Nextcloud']);
      expect(m.kind, KFolderKind.cloud);
      expect(m.up, FolderLocation.top);
    });

    test('deeper under a cloud folder root: parents start with account then root name', () {
      final localAlbums = LocalFolderRoot(
        _folder(1, '/storage/emulated/0/Albums', _internal),
      );
      final rows = [_row(1, 'x.flac'), ...cloudRows];
      final child = cloudModel(
        [localAlbums, albumsCloud],
        rows,
        const FolderLocation(sourceUid: 'dav1', key: 'Music/Albums/Adele'),
      )!;
      expect(child.title, 'Adele');
      expect(child.parents, ['Nextcloud', 'Albums']);
      expect(child.parentPath, 'Nextcloud › Albums');
      expect(child.spokenParents, 'Nextcloud, Albums');

      final deep = cloudModel(
        [localAlbums, albumsCloud],
        rows,
        const FolderLocation(sourceUid: 'dav1', key: 'Music/Albums/Adele/21'),
      )!;
      expect(deep.title, '21');
      expect(deep.parents, ['Nextcloud', 'Albums', 'Adele']);
      expect(deep.parentPath, 'Nextcloud › Albums › Adele');
      expect(deep.spokenParents, 'Nextcloud, Albums, Adele');
      expect(deep.spokenParents, isNot(contains('›')));
      expect(
        deep.up,
        const FolderLocation(sourceUid: 'dav1', key: 'Music/Albums/Adele'),
      );
    });

    test('whole-account cloud root uses host at root and account below', () {
      final root = cloudModel([wholeCloud], cloudRows, FolderLocation.top)!;
      expect(root.title, 'Nextcloud');
      expect(root.parents, ['192.168.1.20']);
      expect(root.kind, KFolderKind.cloud);
      expect(root.up, isNull);

      final child = cloudModel(
        [wholeCloud],
        cloudRows,
        const FolderLocation(sourceUid: 'dav2', key: 'Adele'),
      )!;
      expect(child.title, 'Adele');
      expect(child.parents, ['Nextcloud']);
      expect(child.spokenParents, 'Nextcloud');

      final deep = cloudModel(
        [wholeCloud],
        cloudRows,
        const FolderLocation(sourceUid: 'dav2', key: 'Adele/21'),
      )!;
      expect(deep.title, '21');
      expect(deep.parents, ['Nextcloud', 'Adele']);
      expect(deep.spokenParents, 'Nextcloud, Adele');

      const noHost = CloudFolderRoot(
        sourceId: 12,
        sourceUid: 'dav3',
        kind: 'webdav',
        accountName: 'Nextcloud',
        folderKey: '',
        displayPath: '',
      );
      final fallback = cloudModel(
        [noHost],
        [_row(12, 'a.flac')],
        FolderLocation.top,
      )!;
      expect(fallback.parents, ['Nextcloud']);
    });
  });
}
