import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/browse/folder_tree.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/domain/browse/list_view_prefs.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/ui/folders/folder_locations.dart';
import 'package:hilody/src/library/ui/folders/folder_place.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';

MusicFolder _folder(int id, String name) => MusicFolder(
  sourceId: id,
  sourceUid: 'uid$id',
  root: '/m/$name',
  volume: otherVolume,
  name: name,
);

List<FolderRoot> _roots(List<MusicFolder> folders, List<FolderRow> rows) =>
    buildFolderTrees(folders, rows);

FolderRow _row(int source, String locator) =>
    (sourceId: source, locator: locator, coverKey: null);

void main() {
  group('FolderLocation', () {
    test('the top has no query', () {
      expect(FolderLocation.top.path, '/library/folders');
      expect(FolderLocation.parse(Uri.parse('/library/folders')).isTop, isTrue);
    });

    test('a level round trips, keys with slashes and non-ASCII included', () {
      for (final key in ['', 'a', 'Lossless/Hi-Res/Bùi Lan Hương']) {
        final location = FolderLocation(sourceUid: 'uid-1', key: key);
        final parsed = FolderLocation.parse(Uri.parse(location.path));
        expect(parsed, location, reason: key);
      }
    });

    test('the flat flag survives', () {
      const location = FolderLocation(sourceUid: 'u', key: 'a', flat: true);
      expect(location.path, contains('view=flat'));
      expect(FolderLocation.parse(Uri.parse(location.path)), location);
      expect(
        FolderLocation.parse(Uri.parse('/library/folders?view=flat')),
        FolderLocation.flatList,
      );
    });

    test('anything malformed is the top', () {
      for (final bad in [
        '/library/folders?at=',
        '/library/folders?at=!!!',
        // base64url of "nouid" (no slash) and of "/x" (empty uid).
        '/library/folders?at=${encodeKey('nouid')}',
        '/library/folders?at=${encodeKey('/x')}',
      ]) {
        expect(FolderLocation.parse(Uri.parse(bad)).isTop, isTrue, reason: bad);
      }
    });

    test('slashes around the key are dropped', () {
      final at = encodeKey('uid//a/b/');
      expect(
        FolderLocation.parse(Uri.parse('/library/folders?at=$at')).key,
        'a/b',
      );
    });
  });

  group('resolveFolderPlace', () {
    final one = [_folder(1, 'Music')];
    final two = [_folder(1, 'Music'), _folder(2, 'Other')];
    final rows = [
      _row(1, 'A/B/C/x.flac'),
      _row(1, 'A/y.flac'),
      _row(2, 'z.flac'),
    ];

    test('one music folder opens straight into it', () {
      final place = resolveFolderPlace(
        _roots(one, rows),
        FolderLocation.top,
        FolderView.tree,
      );
      expect(place, isA<LevelPlace>());
      expect((place as LevelPlace).node.key, '');
      expect(place.parent, isNull);
    });

    test('several music folders list them first', () {
      final place = resolveFolderPlace(
        _roots(two, rows),
        FolderLocation.top,
        FolderView.tree,
      );
      expect(place, isA<RootsPlace>());
    });

    test('a level inside a root climbs through its real parents', () {
      final roots = _roots(two, rows);
      final deep = resolveFolderPlace(
        roots,
        const FolderLocation(sourceUid: 'uid1', key: 'A/B/C'),
        FolderView.tree,
      );
      // "B" holds no file and only "C": a link of a chain row, still a level
      // of its own, so Back goes through it.
      expect(deep.parent, const FolderLocation(sourceUid: 'uid1', key: 'A/B'));
      final root = resolveFolderPlace(
        roots,
        const FolderLocation(sourceUid: 'uid1'),
        FolderView.tree,
      );
      expect(root.parent, FolderLocation.top);
    });

    test('Back to the only music folder goes to the top of the tab', () {
      const root = FolderLocation(sourceUid: 'uid1');
      FolderLocation? back(
        List<MusicFolder> folders,
        String key, {
        FolderView view = FolderView.tree,
        FolderLocation entry = FolderLocation.top,
      }) => backOf(
        resolveFolderPlace(
          _roots(folders, rows),
          FolderLocation(sourceUid: 'uid1', key: key),
          view,
        ),
        view: view,
        entry: entry,
      );

      expect(back(one, 'A'), FolderLocation.top);
      expect(
        back(one, 'A/B'),
        const FolderLocation(sourceUid: 'uid1', key: 'A'),
      );
      // The top is another place: the list of music folders, the flat list.
      expect(back(two, 'A'), root);
      expect(back(one, 'A', view: FolderView.flat), root);
      // Opened at the folder itself: the page leaves there.
      expect(back(one, 'A', entry: root), root);
    });

    test('Back to the flat list goes to the top of the tab', () {
      FolderLocation? back(
        FolderView view, {
        FolderLocation entry = FolderLocation.top,
      }) => backOf(
        resolveFolderPlace(
          _roots(two, rows),
          const FolderLocation(sourceUid: 'uid1', key: 'A', flat: true),
          view,
        ),
        view: view,
        entry: entry,
      );

      expect(back(FolderView.flat), FolderLocation.top);
      // In the tree view the top is another place.
      expect(back(FolderView.tree), FolderLocation.flatList);
      expect(
        back(FolderView.flat, entry: FolderLocation.flatList),
        FolderLocation.flatList,
      );
    });

    test('a level that is gone opens its nearest ancestor', () {
      final place = resolveFolderPlace(
        _roots(two, rows),
        const FolderLocation(sourceUid: 'uid1', key: 'A/B/Gone/Deeper'),
        FolderView.tree,
      );
      expect((place as LevelPlace).node.key, 'A/B');
    });

    test('an unknown music folder is the top', () {
      final place = resolveFolderPlace(
        _roots(two, rows),
        const FolderLocation(sourceUid: 'nope', key: 'A'),
        FolderView.tree,
      );
      expect(place, isA<RootsPlace>());
    });

    test(
      'the flat view lists folders with songs; a level opened from it is flat',
      () {
        final roots = _roots(two, rows);
        final list = resolveFolderPlace(
          roots,
          FolderLocation.top,
          FolderView.flat,
        );
        expect(list, isA<FlatListPlace>());
        expect((list as FlatListPlace).folders.length, 3);
        final open = resolveFolderPlace(
          roots,
          const FolderLocation(sourceUid: 'uid1', key: 'A', flat: true),
          FolderView.flat,
        );
        expect(open, isA<FlatOpenPlace>());
        expect(open.parent, FolderLocation.flatList);
      },
    );

    test('no music folder, no place', () {
      expect(
        resolveFolderPlace(const [], FolderLocation.top, FolderView.tree),
        isA<NoFoldersPlace>(),
      );
    });
  });

  group('rows', () {
    final roots = _roots(
      [_folder(1, 'Music')],
      [
        _row(1, 'Disc 10/a.flac'),
        _row(1, 'Disc 2/a.flac'),
        _row(1, 'Disc 2/b.flac'),
        _row(1, 'Chain/One/Two/a.flac'),
      ],
    );
    final node = roots.single.node;

    test('natural order, compact chains, sorted by song count', () {
      final byName = levelRows(
        node,
        compact: true,
        sort: SortOrder.by(SortCriterion.title),
        filter: '',
      );
      expect(
        [for (final r in byName) r.label],
        ['Chain › One › Two', 'Disc 2', 'Disc 10'],
      );
      expect(byName.first.target.key, 'Chain/One/Two');
      final plain = levelRows(
        node,
        compact: false,
        sort: SortOrder.by(SortCriterion.title, descending: true),
        filter: '',
      );
      expect([for (final r in plain) r.label], ['Disc 10', 'Disc 2', 'Chain']);
      final byCount = levelRows(
        node,
        compact: true,
        sort: SortOrder.by(SortCriterion.trackCount, descending: true),
        filter: '',
      );
      expect(byCount.first.label, 'Disc 2');
    });

    test('several criteria: song count, then name descending', () {
      final rows = levelRows(
        node,
        compact: true,
        sort: SortOrder([
          const SortSpec(SortCriterion.trackCount),
          const SortSpec(SortCriterion.title, descending: true),
        ]),
        filter: '',
      );
      // Chain and Disc 10 have one song each, Disc 2 has two.
      expect(
        [for (final r in rows) r.label],
        ['Disc 10', 'Chain › One › Two', 'Disc 2'],
      );
    });

    test('the filter ignores accents and matches the whole chain', () {
      final rows = levelRows(
        node,
        compact: true,
        sort: SortOrder.by(SortCriterion.title),
        filter: 'ONE tw',
      );
      expect([for (final r in rows) r.label], ['Chain › One › Two']);
    });
  });
}
