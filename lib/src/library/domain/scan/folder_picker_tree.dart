import '../../../foundation/path/posix_path.dart';
import '../../../platform/domain/local_audio_catalog.dart';
import '../../../platform/domain/storage_volumes.dart';
import '../browse/natural_compare.dart';
import '../music_folder.dart';
import 'folder_paths.dart';
import 'root_rules.dart';

/// Which step picker a tree feeds.
enum FolderPickerMode { add, exclude }

/// What a node is: a storage volume (add picker), a music folder (exclude
/// picker, always a top entry) or a plain folder.
enum PickerNodeKind { volume, root, folder }

/// One level entry of a [FolderPickerTree].
class PickerNode {
  PickerNode._({
    required this.id,
    required this.name,
    required this.kind,
    this.parentId,
    this.volume,
    this.orphan = false,
  });

  /// Absolute path: unique inside one tree.
  final String id;

  /// Last path segment; the music folder's name for a root; the full path for
  /// an orphan. A volume has no name of its own (the UI words it by [volume]).
  final String name;
  final PickerNodeKind kind;

  /// The node one level up; null for a top entry.
  final String? parentId;

  /// The volume itself ([PickerNodeKind.volume]) or the one that holds a
  /// music folder ([PickerNodeKind.root]); null otherwise.
  final StorageVolume? volume;

  /// Add picker: a listed folder on no known volume, shown at the top with
  /// its full path.
  final bool orphan;

  /// Exclude picker: already excluded (cannot be opened or chosen).
  bool get excluded => _excluded;
  bool _excluded = false;

  /// Songs in the folder and everything below it that the library keeps.
  int get songs => _songs;
  int _songs = 0;

  /// Direct sub-folders, in natural name order.
  List<String> get children => _children;
  List<String> _children = const [];
  final Set<String> _childSet = {};

  int get folders => _children.length;
}

/// Why a folder can or cannot be used as a new music folder.
enum AddVerdictKind {
  /// Can be added.
  ok,

  /// A volume root or the volume list: never added (plain label).
  notHere,

  /// Already a music folder.
  alreadyRoot,

  /// Inside a music folder.
  insideRoot,

  /// Contains a music folder, named by [AddVerdict.rootName].
  containsRoot,
}

class AddVerdict {
  const AddVerdict(this.kind, [this.rootName]);

  final AddVerdictKind kind;
  final String? rootName;

  bool get canAdd => kind == AddVerdictKind.ok;
}

/// The folders a step picker walks, built once from one MediaStore read
/// (pure: no I/O, no Flutter). Every folder MediaStore lists is reachable
/// from the top by [childrenOf] steps, so the picker never hides a folder the
/// old flat sheets offered:
///
/// - Add picker: each listed folder gets its ancestors up to the root of its
///   known volume (deep counts summed). A folder on no known volume is an
///   orphan: a top entry titled by its full path.
/// - Exclude picker: each listed folder gets its ancestors up to the deepest
///   music folder that strictly contains it; folders outside every music
///   folder are dropped. Music folders are always top entries, even when
///   MediaStore lists nothing under them; excluded folders are blocked nodes
///   and what they hold counts nowhere.
class FolderPickerTree {
  FolderPickerTree._(this.mode, this._nodes, this.topIds, this._roots)
    : _ambiguous = _ambiguousRoots(_nodes, topIds, mode);

  /// The add picker over [raw] (as listed), with the live music folder
  /// paths [liveRoots] for the verdicts.
  factory FolderPickerTree.forAdd({
    required List<AudioFolderSummary> raw,
    required StorageVolumes volumes,
    required Iterable<String> liveRoots,
  }) {
    final nodes = <String, PickerNode>{};
    final volumeIds = <String>[];
    final orphanIds = <String>[];
    for (final f in raw) {
      final path = normalizeRootPath(f.path);
      final volume = volumes.volumeOf(path);
      if (volume.kind == StorageVolumeKind.other) {
        final node = nodes.putIfAbsent(path, () {
          orphanIds.add(path);
          return PickerNode._(
            id: path,
            name: path,
            kind: PickerNodeKind.folder,
            orphan: true,
          );
        });
        node._songs += f.audioCount;
        continue;
      }
      final volumeRoot = normalizeRootPath(volume.root);
      final volumeNode = nodes.putIfAbsent(volumeRoot, () {
        volumeIds.add(volumeRoot);
        return PickerNode._(
          id: volumeRoot,
          name: volumeRoot,
          kind: PickerNodeKind.volume,
          volume: volume,
        );
      });
      volumeNode._songs += f.audioCount;
      _addChain(nodes, path, volumeRoot, f.audioCount);
    }
    volumeIds.sort((a, b) {
      final byKind =
          nodes[a]!.volume!.kind.index - nodes[b]!.volume!.kind.index;
      return byKind != 0 ? byKind : a.compareTo(b);
    });
    orphanIds.sort(naturalCompare);
    _finish(nodes);
    return FolderPickerTree._(
      FolderPickerMode.add,
      nodes,
      [...volumeIds, ...orphanIds],
      [for (final r in liveRoots) normalizeRootPath(r)],
    );
  }

  /// The exclude picker over [raw] inside the live music folders [roots],
  /// with the absolute paths already [excluded].
  factory FolderPickerTree.forExclude({
    required List<AudioFolderSummary> raw,
    required List<MusicFolder> roots,
    required Iterable<String> excluded,
  }) {
    final nodes = <String, PickerNode>{};
    final rootIds = <String>[];
    for (final r in roots) {
      final path = normalizeRootPath(r.root);
      if (nodes.containsKey(path)) continue;
      nodes[path] = PickerNode._(
        id: path,
        name: r.name,
        kind: PickerNodeKind.root,
        volume: r.volume,
      );
      rootIds.add(path);
    }
    final excludedPaths = [for (final e in excluded) normalizeRootPath(e)];
    for (final f in raw) {
      final path = normalizeRootPath(f.path);
      final root = _deepestRoot(rootIds, path, strictly: false);
      if (root == null) continue;
      if (excludedPaths.any((e) => isPathInside(path, e))) continue;
      nodes[root]!._songs += f.audioCount;
      _addChain(nodes, path, root, f.audioCount);
    }
    for (final e in excludedPaths) {
      final root = _deepestRoot(rootIds, e, strictly: true);
      if (root == null) continue;
      _addChain(nodes, e, root, 0);
      nodes[e]!._excluded = true;
    }
    rootIds.sort((a, b) {
      final byName = naturalCompare(nodes[a]!.name, nodes[b]!.name);
      return byName != 0 ? byName : a.compareTo(b);
    });
    _finish(nodes);
    return FolderPickerTree._(
      FolderPickerMode.exclude,
      nodes,
      rootIds,
      rootIds,
    );
  }

  final FolderPickerMode mode;
  final Map<String, PickerNode> _nodes;

  /// Ids of the top entries: volumes then orphans (add), music folders
  /// (exclude).
  final List<String> topIds;

  /// Live music folder paths (add: for verdicts; exclude: the roots).
  final List<String> _roots;
  final Set<String> _ambiguous;

  /// A top that is one volume and nothing else (add), or one music folder
  /// (exclude): the picker opens straight in it and has no top level.
  bool get hasTopLevel => topIds.length != 1 || _top(topIds.first).orphan;

  PickerNode _top(String id) => _nodes[id]!;

  /// The node [id], or null.
  PickerNode? node(String id) => _nodes[id];

  /// The top entries as nodes.
  List<PickerNode> get tops => [for (final id in topIds) _nodes[id]!];

  /// The sub-folders of [id] as nodes, in natural name order.
  List<PickerNode> childrenOf(String id) => [
    for (final c in _nodes[id]?.children ?? const <String>[]) _nodes[c]!,
  ];

  /// The nodes from the top entry down to [id], excluding [id] itself.
  List<PickerNode> ancestorsOf(String id) {
    final out = <PickerNode>[];
    var parent = _nodes[id]?.parentId;
    while (parent != null) {
      final node = _nodes[parent];
      if (node == null) break;
      out.insert(0, node);
      parent = node.parentId;
    }
    return out;
  }

  /// The node for [path], or for its nearest ancestor that exists.
  PickerNode? nearest(String path) {
    var current = normalizeRootPath(path);
    while (true) {
      final hit = _nodes[current];
      if (hit != null) return hit;
      if (current == '/' || current.isEmpty) return null;
      current = folderParentPath(current);
    }
  }

  /// Exclude picker: another music folder has the same name, so the UI shows
  /// where this one is.
  bool isAmbiguous(String rootId) => _ambiguous.contains(rootId);

  /// Add picker: whether [id] can become a music folder. The volume list
  /// (null / not a node) and volume roots are never addable.
  AddVerdict verdict(String? id) {
    final node = id == null ? null : _nodes[id];
    if (node == null || node.kind == PickerNodeKind.volume) {
      return const AddVerdict(AddVerdictKind.notHere);
    }
    final path = node.id;
    switch (checkNewRoot(path, _roots)) {
      case RootTooBroad():
        return const AddVerdict(AddVerdictKind.notHere);
      case RootInsideExisting(:final root):
        return normalizeRootPath(root) == path
            ? const AddVerdict(AddVerdictKind.alreadyRoot)
            : const AddVerdict(AddVerdictKind.insideRoot);
      case RootContainsExisting():
        final inside = [
          for (final r in _roots)
            if (isPathInside(r, path)) folderBaseName(r),
        ]..sort(naturalCompare);
        return AddVerdict(AddVerdictKind.containsRoot, inside.first);
      case RootOk():
        return const AddVerdict(AddVerdictKind.ok);
    }
  }

  /// The music folder strictly inside which [path] lies (deepest), exclude
  /// picker; null when none.
  String? rootOf(String path) =>
      _deepestRoot(topIds, normalizeRootPath(path), strictly: true);
}

String? _deepestRoot(
  List<String> roots,
  String path, {
  required bool strictly,
}) {
  String? best;
  for (final r in roots) {
    if (!isPathInside(path, r) || (strictly && path == r)) continue;
    if (best == null || r.length > best.length) best = r;
  }
  return best;
}

/// Creates the nodes from [path] up to (excluding) [anchor], linked to their
/// parents, and adds [songs] to each of them.
void _addChain(
  Map<String, PickerNode> nodes,
  String path,
  String anchor,
  int songs,
) {
  var current = path;
  while (current != anchor && isPathInside(current, anchor)) {
    final parent = folderParentPath(current);
    final node = nodes.putIfAbsent(
      current,
      () => PickerNode._(
        id: current,
        name: folderBaseName(current),
        kind: PickerNodeKind.folder,
        parentId: parent,
      ),
    );
    node._songs += songs;
    current = parent;
  }
}

/// Links every node to its parent and sorts each node's children.
void _finish(Map<String, PickerNode> nodes) {
  for (final node in nodes.values) {
    final parent = node.parentId;
    if (parent != null) nodes[parent]?._childSet.add(node.id);
  }
  for (final node in nodes.values) {
    node._children = [...node._childSet]
      ..sort((a, b) {
        final byName = naturalCompare(nodes[a]!.name, nodes[b]!.name);
        return byName != 0 ? byName : a.compareTo(b);
      });
  }
}

Set<String> _ambiguousRoots(
  Map<String, PickerNode> nodes,
  List<String> topIds,
  FolderPickerMode mode,
) {
  if (mode != FolderPickerMode.exclude) return const {};
  final count = <String, int>{};
  for (final id in topIds) {
    final name = nodes[id]!.name;
    count[name] = (count[name] ?? 0) + 1;
  }
  return {
    for (final id in topIds)
      if (count[nodes[id]!.name]! > 1) id,
  };
}

/// What a read of MediaStore turned into for a picker.
sealed class FolderPickerResult {
  const FolderPickerResult();
}

/// The index could not be read.
final class FolderPickerFailed extends FolderPickerResult {
  const FolderPickerFailed();
}

/// The index was read and holds no usable audio (add picker only: the
/// exclude picker still shows its music folders).
final class FolderPickerNoMusic extends FolderPickerResult {
  const FolderPickerNoMusic();
}

final class FolderPickerLoaded extends FolderPickerResult {
  const FolderPickerLoaded(this.tree);

  final FolderPickerTree tree;
}
