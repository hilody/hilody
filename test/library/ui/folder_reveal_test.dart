import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/browse/folder_tree.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/list_view_prefs.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';
import 'package:kanaru/src/library/domain/music_folder.dart';
import 'package:kanaru/src/library/ui/folders/folder_locations.dart';
import 'package:kanaru/src/library/ui/folders/folder_place.dart';
import 'package:kanaru/src/library/ui/folders/folder_reveal.dart';
import 'package:kanaru/src/platform/domain/storage_volumes.dart';

const _home = StorageVolume(root: '/home/u', kind: StorageVolumeKind.home);

MusicFolder _folder(int id, String name) => MusicFolder(
  sourceId: id,
  sourceUid: 'uid$id',
  root: '/home/u/$name',
  volume: _home,
  name: name,
);

FolderRow _row(int source, String locator) =>
    (sourceId: source, locator: locator, coverKey: null);

FolderLocation _at(String key, {String uid = 'uid1', bool flat = false}) =>
    FolderLocation(sourceUid: uid, key: key, flat: flat);

void main() {
  final roots = buildFolderTrees(
    [_folder(1, 'Music'), _folder(2, 'Other')],
    [
      _row(1, 'Alb/a.flac'),
      _row(1, 'V-Pop/Singles/Deep/b.flac'),
      _row(1, 'V-Pop/Singles/Deep/Deeper/c.flac'),
      _row(1, 'Zed/d.flac'),
      _row(2, 'e.flac'),
    ],
  );
  final music = roots.first;
  final rows = levelRows(
    music.node,
    compact: true,
    sort: SortOrder.by(SortCriterion.title),
    filter: '',
  );

  test('rows are Alb, V-Pop › Singles › Deep, Zed', () {
    expect(rows.map((r) => r.label), ['Alb', 'V-Pop › Singles › Deep', 'Zed']);
  });

  group('levelRevealIndex', () {
    test('a child row is the row of the folder left', () {
      expect(levelRevealIndex(rows, _at('Zed'), sourceUid: 'uid1'), 2);
    });

    test('a folder inside a merged row tints the merged row', () {
      // Left "V-Pop/Singles/Deep/Deeper": a descendant of the chain's end.
      expect(
        levelRevealIndex(
          rows,
          _at('V-Pop/Singles/Deep/Deeper'),
          sourceUid: 'uid1',
        ),
        1,
      );
      // Left a link of the chain itself.
      expect(
        levelRevealIndex(rows, _at('V-Pop/Singles'), sourceUid: 'uid1'),
        1,
      );
    });

    test('a jump up several levels tints the folder on the way back down', () {
      expect(levelRevealIndex(rows, _at('Alb/x/y/z'), sourceUid: 'uid1'), 0);
    });

    test('a name that only starts the same does not match', () {
      expect(levelRevealIndex(rows, _at('Albany'), sourceUid: 'uid1'), isNull);
    });

    test('nothing for no left, the flat view, another music folder or a gone '
        'row', () {
      expect(levelRevealIndex(rows, null, sourceUid: 'uid1'), isNull);
      expect(
        levelRevealIndex(rows, _at('Zed', flat: true), sourceUid: 'uid1'),
        isNull,
      );
      expect(
        levelRevealIndex(rows, _at('Zed', uid: 'uid2'), sourceUid: 'uid1'),
        isNull,
      );
      expect(levelRevealIndex(rows, _at('Gone'), sourceUid: 'uid1'), isNull);
      expect(levelRevealIndex(const [], _at('Zed'), sourceUid: 'uid1'), isNull);
    });
  });

  test('rootsRevealIndex finds the music folder left', () {
    expect(rootsRevealIndex(roots, _at('A/B', uid: 'uid2')), 1);
    expect(rootsRevealIndex(roots, _at('', uid: 'uid1')), 0);
    expect(rootsRevealIndex(roots, _at('', uid: 'nope')), isNull);
    expect(rootsRevealIndex(roots, null), isNull);
    expect(rootsRevealIndex(roots, FolderLocation.top), isNull);
  });

  test('flatRevealIndex needs the same music folder and key, flat', () {
    final flat = flatFolders(roots);
    final i = flat.indexWhere((f) => f.node.key == 'Zed');
    expect(flatRevealIndex(flat, _at('Zed', flat: true)), i);
    expect(flatRevealIndex(flat, _at('Zed')), isNull);
    expect(flatRevealIndex(flat, _at('Gone', flat: true)), isNull);
    expect(flatRevealIndex(flat, null), isNull);
  });

  test('placeLocation is the folder the tree resolved, not the stale link', () {
    final stale = resolveFolderPlace(
      roots,
      _at('V-Pop/Gone/Deeper'),
      FolderView.tree,
    );
    expect(placeLocation(stale), _at('V-Pop'));
    expect(
      placeLocation(
        resolveFolderPlace(roots, _at('Zed', flat: true), FolderView.flat),
      ),
      _at('Zed', flat: true),
    );
    expect(
      placeLocation(
        resolveFolderPlace(roots, FolderLocation.top, FolderView.tree),
      ),
      isNull,
    );
  });
}
