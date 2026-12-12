import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/path/posix_path.dart';
import 'package:kanaru/src/library/domain/music_folder.dart';
import 'package:kanaru/src/library/domain/scan/folder_picker_tree.dart';
import 'package:kanaru/src/library/domain/scan/root_rules.dart';
import 'package:kanaru/src/library/state/scan/music_folder_editor_lists.dart';
import 'package:kanaru/src/platform/domain/local_audio_catalog.dart';
import 'package:kanaru/src/platform/domain/storage_volumes.dart';

const _internal = StorageVolume(
  root: '/storage/emulated/0',
  kind: StorageVolumeKind.internal,
);
const _sd = StorageVolume(
  root: '/storage/1234-ABCD',
  kind: StorageVolumeKind.sdCard,
);
const _usb = StorageVolume(root: '/storage/USB', kind: StorageVolumeKind.usb);

class _Volumes implements StorageVolumes {
  _Volumes(this.volumes);

  final List<StorageVolume> volumes;

  @override
  Future<List<StorageVolume>> list() async => volumes;

  @override
  StorageVolume volumeOf(String path) => volumeForPath(volumes, path);
}

AudioFolderSummary _f(String path, int n) =>
    AudioFolderSummary(path: path, audioCount: n);

MusicFolder _root(
  String path, {
  StorageVolume volume = _internal,
  int id = 1,
}) => MusicFolder(
  sourceId: id,
  sourceUid: 'uid$id',
  root: path,
  volume: volume,
  name: path.substring(path.lastIndexOf('/') + 1),
);

const _music = '/storage/emulated/0/Music';

/// Every node id reachable from the top by walking children, as the picker
/// does one level at a time.
Set<String> _reachable(FolderPickerTree tree) {
  final seen = <String>{};
  void walk(PickerNode node) {
    seen.add(node.id);
    for (final child in tree.childrenOf(node.id)) {
      walk(child);
    }
  }

  for (final top in tree.tops) {
    walk(top);
  }
  return seen;
}

void main() {
  group('add tree', () {
    FolderPickerTree add(
      List<AudioFolderSummary> raw, {
      List<StorageVolume> volumes = const [_internal],
      List<String> roots = const [],
    }) => FolderPickerTree.forAdd(
      raw: raw,
      volumes: _Volumes(volumes),
      liveRoots: roots,
    );

    test('one volume: no top level, ancestors up to the volume, deep counts '
        'and names in natural order', () {
      final tree = add([
        _f('$_music/Pop/The Weeknd/After Hours', 2),
        _f('$_music/Pop/Dua Lipa/Future Nostalgia', 2),
        _f('$_music/Pop', 1),
        _f('/storage/emulated/0/Download', 3),
        _f('$_music/Rock 10', 1),
        _f('$_music/Rock 2', 1),
      ]);
      expect(tree.hasTopLevel, isFalse);
      expect(tree.topIds, ['/storage/emulated/0']);
      final volume = tree.node('/storage/emulated/0')!;
      expect(volume.kind, PickerNodeKind.volume);
      expect(volume.songs, 10);
      expect(
        [for (final c in tree.childrenOf(volume.id)) c.name],
        ['Download', 'Music'],
      );
      final music = tree.node(_music)!;
      expect(music.songs, 7);
      expect(music.folders, 3);
      expect(
        [for (final c in tree.childrenOf(_music)) c.name],
        ['Pop', 'Rock 2', 'Rock 10'],
      );
      expect(tree.node('$_music/Pop')!.songs, 5);
      expect(tree.node('$_music/Pop')!.folders, 2);
      expect(tree.ancestorsOf('$_music/Pop').map((n) => n.id), [
        '/storage/emulated/0',
        _music,
      ]);
    });

    test('a folder listed at the volume root counts to the volume only', () {
      final tree = add([_f('/storage/emulated/0', 4), _f(_music, 1)]);
      expect(tree.node('/storage/emulated/0')!.songs, 5);
      expect(tree.node(_music)!.songs, 1);
    });

    test('two volumes make a list, internal before SD before USB', () {
      final tree = add(
        [
          _f('/storage/USB/Tapes', 1),
          _f('/storage/1234-ABCD/Albums', 2),
          _f(_music, 3),
        ],
        volumes: const [_usb, _sd, _internal],
      );
      expect(tree.hasTopLevel, isTrue);
      expect(tree.topIds, [
        '/storage/emulated/0',
        '/storage/1234-ABCD',
        '/storage/USB',
      ]);
      expect(tree.node('/storage/1234-ABCD')!.volume, _sd);
    });

    test('a volume with no listed folder is not offered', () {
      final tree = add([_f(_music, 3)], volumes: const [_internal, _sd]);
      expect(tree.topIds, ['/storage/emulated/0']);
      expect(tree.hasTopLevel, isFalse);
    });

    test('a folder on no known volume is an orphan at the top, titled by its '
        'full path, after the volumes', () {
      final tree = add([_f(_music, 3), _f('/mnt/disk/Music', 2)]);
      expect(tree.hasTopLevel, isTrue);
      expect(tree.topIds, ['/storage/emulated/0', '/mnt/disk/Music']);
      final orphan = tree.node('/mnt/disk/Music')!;
      expect(orphan.orphan, isTrue);
      expect(orphan.name, '/mnt/disk/Music');
      expect(orphan.parentId, isNull);
      expect(orphan.songs, 2);
    });

    test('a failed volume list leaves every folder an orphan', () {
      final tree = add([
        _f(_music, 3),
        _f('$_music/Rock', 1),
      ], volumes: const []);
      expect(tree.hasTopLevel, isTrue);
      expect(tree.topIds, [_music, '$_music/Rock']);
      expect(tree.tops.every((n) => n.orphan), isTrue);
    });

    test('one orphan alone still has a top level', () {
      final tree = add([_f('/mnt/disk/Music', 2)]);
      expect(tree.hasTopLevel, isTrue);
    });

    test('nearest gives the closest existing ancestor, null outside', () {
      final tree = add([_f('$_music/Pop', 1)]);
      expect(tree.nearest('$_music/Pop/Gone/Deeper')!.id, '$_music/Pop');
      expect(
        tree.nearest('/storage/emulated/0/Other')!.id,
        '/storage/emulated/0',
      );
      expect(tree.nearest('/nowhere'), isNull);
    });

    group('verdict', () {
      late FolderPickerTree tree;
      setUp(() {
        tree = add(
          [
            _f('$_music/Pop/Queen', 1),
            _f('$_music/Rock', 1),
            _f('/storage/emulated/0/Download', 1),
            _f('/storage/emulated/0/Podcasts/Tech', 1),
          ],
          roots: [_music, '/storage/emulated/0/Podcasts/Tech'],
        );
      });

      test('the volume, the volume list and unknown ids are not addable', () {
        expect(
          tree.verdict('/storage/emulated/0').kind,
          AddVerdictKind.notHere,
        );
        expect(tree.verdict(null).kind, AddVerdictKind.notHere);
        expect(tree.verdict('top').kind, AddVerdictKind.notHere);
      });

      test('a music folder, a folder inside one, a folder holding one', () {
        expect(tree.verdict(_music).kind, AddVerdictKind.alreadyRoot);
        expect(tree.verdict('$_music/Pop').kind, AddVerdictKind.insideRoot);
        final contains = tree.verdict('/storage/emulated/0/Podcasts');
        expect(contains.kind, AddVerdictKind.containsRoot);
        expect(contains.rootName, 'Tech');
        expect(contains.canAdd, isFalse);
      });

      test('a plain folder is addable', () {
        expect(
          tree.verdict('/storage/emulated/0/Download').kind,
          AddVerdictKind.ok,
        );
        expect(tree.verdict('/storage/emulated/0/Download').canAdd, isTrue);
      });

      test('with several music folders inside, the first by name is named', () {
        final t = add(
          [
            _f('/storage/emulated/0/A/Zeta', 1),
            _f('/storage/emulated/0/A/Alpha', 1),
          ],
          roots: ['/storage/emulated/0/A/Zeta', '/storage/emulated/0/A/Alpha'],
        );
        expect(t.verdict('/storage/emulated/0/A').rootName, 'Alpha');
      });
    });

    test('5000 folders build fast', () {
      final raw = [
        for (var a = 0; a < 250; a++)
          for (var b = 0; b < 20; b++) _f('$_music/Artist$a/Album$b', 2),
      ];
      final watch = Stopwatch()..start();
      final tree = add(raw);
      watch.stop();
      expect(tree.node(_music)!.songs, 10000);
      expect(tree.node('$_music/Artist7')!.songs, 40);
      expect(watch.elapsedMilliseconds, lessThan(1500));
    });
  });

  group('exclude tree', () {
    FolderPickerTree exclude(
      List<AudioFolderSummary> raw,
      List<MusicFolder> roots, {
      List<String> excluded = const [],
    }) =>
        FolderPickerTree.forExclude(raw: raw, roots: roots, excluded: excluded);

    test(
      'music folders are the top; folders outside every one are dropped',
      () {
        final tree = exclude(
          [
            _f('$_music/Rock/Queen', 2),
            _f('$_music/Ringtones', 3),
            _f('/storage/emulated/0/Download', 18),
          ],
          [_root(_music)],
        );
        expect(tree.hasTopLevel, isFalse);
        expect(tree.topIds, [_music]);
        expect(tree.node('/storage/emulated/0/Download'), isNull);
        expect(tree.node(_music)!.kind, PickerNodeKind.root);
        expect(tree.node(_music)!.songs, 5);
        expect(
          [for (final c in tree.childrenOf(_music)) c.name],
          ['Ringtones', 'Rock'],
        );
        expect(tree.node('$_music/Rock')!.songs, 2);
        expect(tree.rootOf('$_music/Rock/Queen'), _music);
        expect(tree.rootOf(_music), isNull);
      },
    );

    test('parents of listed folders are offered with the subtree count, '
        'inside a music folder only', () {
      final tree = exclude(
        [
          _f('$_music/Artist/Album1', 3),
          _f('$_music/Artist/Album2', 2),
          _f('/storage/emulated/0/Download', 5),
        ],
        [_root(_music)],
      );
      expect(tree.node('$_music/Artist')!.songs, 5);
      expect(tree.node('/storage/emulated/0/Download'), isNull);
      expect(_reachable(tree).every((id) => isPathInside(id, _music)), isTrue);
    });

    test('a music folder MediaStore lists nothing under is still a top entry '
        'with an empty level', () {
      final tree = exclude(
        [_f('/mnt/x', 1)],
        [_root(_music), _root('/storage/emulated/0/Podcasts', id: 2)],
      );
      expect(tree.hasTopLevel, isTrue);
      expect(tree.topIds, [_music, '/storage/emulated/0/Podcasts']);
      expect(tree.childrenOf(_music), isEmpty);
      expect(tree.node(_music)!.songs, 0);
    });

    test('an empty index still has the music folders', () {
      final tree = exclude(const [], [_root(_music)]);
      expect(tree.topIds, [_music]);
      expect(tree.childrenOf(_music), isEmpty);
    });

    test('the deepest music folder is the anchor', () {
      final tree = exclude(
        [_f('$_music/Pop/Queen', 1)],
        [_root(_music), _root('$_music/Pop', id: 2)],
      );
      // Both are tops; the nested one holds its folder and the outer one is
      // left without it.
      expect(tree.node('$_music/Pop')!.kind, PickerNodeKind.root);
      expect(tree.childrenOf('$_music/Pop').map((n) => n.name), ['Queen']);
      expect(tree.node(_music)!.songs, 0);
    });

    test('same-named music folders are ambiguous, others are not', () {
      final tree = exclude(const [], [
        _root('/storage/emulated/0/A/Music'),
        _root('/storage/1234-ABCD/Music', volume: _sd, id: 2),
        _root('/storage/emulated/0/Podcasts', id: 3),
      ]);
      expect(tree.isAmbiguous('/storage/emulated/0/A/Music'), isTrue);
      expect(tree.isAmbiguous('/storage/1234-ABCD/Music'), isTrue);
      expect(tree.isAmbiguous('/storage/emulated/0/Podcasts'), isFalse);
      expect(tree.node('/storage/1234-ABCD/Music')!.volume, _sd);
    });

    test('an excluded folder is a blocked node and counts nowhere; what it '
        'holds is dropped', () {
      final tree = exclude(
        [
          _f('$_music/Rock', 4),
          _f('$_music/Ringtones', 3),
          _f('$_music/Ringtones/Old', 2),
        ],
        [_root(_music)],
        excluded: ['$_music/Ringtones'],
      );
      final blocked = tree.node('$_music/Ringtones')!;
      expect(blocked.excluded, isTrue);
      expect(blocked.songs, 0);
      expect(tree.childrenOf('$_music/Ringtones'), isEmpty);
      expect(tree.node(_music)!.songs, 4);
      expect(tree.node('$_music/Rock')!.excluded, isFalse);
    });

    test('an excluded folder MediaStore does not list is still shown', () {
      final tree = exclude(
        [_f('$_music/Rock', 4)],
        [_root(_music)],
        excluded: ['$_music/Silent/Deep', '/elsewhere/x'],
      );
      expect(tree.node('$_music/Silent/Deep')!.excluded, isTrue);
      expect(tree.node('$_music/Silent')!.excluded, isFalse);
      expect(tree.node('/elsewhere/x'), isNull);
    });
  });

  group('every folder the old flat lists offered is reachable', () {
    final fixtures = <String, List<AudioFolderSummary>>{
      'one volume': [
        _f(_music, 10),
        _f('$_music/Rock', 4),
        _f('$_music/Pop/The Weeknd/After Hours', 2),
        _f('$_music/Pop/Dua Lipa/Future Nostalgia', 2),
        _f('$_music/Ringtones', 3),
        _f('/storage/emulated/0/Download', 18),
        _f('/storage/emulated/0/Podcasts/Tech', 2),
        _f('/storage/emulated/0', 1),
      ],
      'two volumes and an orphan': [
        _f('$_music/Pop', 1),
        _f('/storage/1234-ABCD/Albums/Adele/25', 2),
        _f('/mnt/disk/Music/Old', 3),
        _f('/mnt/disk/Music', 1),
      ],
      'same-named folders on two volumes': [
        _f('$_music/Pop', 1),
        _f('/storage/1234-ABCD/Music/Pop', 2),
        _f('/storage/1234-ABCD/Music', 1),
      ],
    };

    for (final MapEntry(key: name, value: raw) in fixtures.entries) {
      for (final volumes in [
        [_internal, _sd],
        const <StorageVolume>[],
      ]) {
        test('add: $name, ${volumes.length} known volumes', () {
          final roots = [_music, '/storage/emulated/0/Podcasts/Tech'];
          final tree = FolderPickerTree.forAdd(
            raw: raw,
            volumes: _Volumes(volumes),
            liveRoots: roots,
          );
          final reachable = _reachable(tree);
          // The old add list: every listed folder and its ancestors below
          // the volume root, minus chosen, nested and containing ones.
          final old = [
            for (final f in withAncestors(raw, _Volumes(volumes)))
              if (checkNewRoot(f.path, roots) is RootOk) f.path,
          ];
          for (final path in old) {
            expect(reachable, contains(path), reason: path);
          }
          // And every listed folder is reachable, chosen or not.
          for (final f in raw) {
            final path = normalizeRootPath(f.path);
            final onVolume = volumes.any(
              (v) => isPathInside(path, v.root) && path != v.root,
            );
            if (onVolume || volumes.isEmpty) {
              expect(reachable, contains(path), reason: path);
            }
          }
        });
      }
    }

    for (final MapEntry(key: name, value: raw) in fixtures.entries) {
      test('exclude: $name', () {
        final roots = [
          _root(_music),
          _root('/storage/emulated/0/Podcasts', id: 2),
        ];
        final excluded = ['$_music/Ringtones'];
        final tree = FolderPickerTree.forExclude(
          raw: raw,
          roots: roots,
          excluded: excluded,
        );
        final reachable = _reachable(tree);
        // The old exclusion list: folders with ancestors, strictly inside a
        // chosen folder, not inside an excluded one.
        final rootPaths = [for (final r in roots) r.root];
        final old = [
          for (final f in withAncestors(raw, _Volumes([_internal, _sd])))
            if (rootPaths.any((r) => f.path != r && isPathInside(f.path, r)) &&
                !excluded.any((e) => isPathInside(f.path, e)))
              f.path,
        ];
        for (final path in old) {
          expect(reachable, contains(path), reason: path);
        }
      });
    }
  });
}
