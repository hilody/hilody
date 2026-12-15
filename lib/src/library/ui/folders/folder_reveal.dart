import '../../domain/browse/folder_tree.dart';
import 'folder_locations.dart';
import 'folder_place.dart';

/// The location a [place] stands for, as the tree resolved it: a stale link
/// opens its nearest ancestor, and that ancestor is what a move up leaves.
/// Null where there is no folder to leave (the top lists, no music folder).
FolderLocation? placeLocation(FolderPlace place) => switch (place) {
  LevelPlace(:final sourceUid, :final node) => FolderLocation(
    sourceUid: sourceUid,
    key: node.key,
  ),
  FlatOpenPlace(:final root, :final node) => FolderLocation(
    sourceUid: root.source.sourceUid,
    key: node.key,
    flat: true,
  ),
  _ => null,
};

/// Row of a level to tint after leaving [left]: the one whose chain holds the
/// folder [left] or an ancestor of it (a jump up several levels tints the
/// sub-folder on the way back down). Null: no such row (filtered out, gone, or
/// [left] is in another music folder or the flat view).
int? levelRevealIndex(
  List<FolderRowItem> rows,
  FolderLocation? left, {
  required String sourceUid,
}) {
  if (left == null || left.flat || left.sourceUid != sourceUid) return null;
  final key = left.key;
  for (var i = 0; i < rows.length; i++) {
    for (final n in rows[i].chain) {
      if (n.key == key || key.startsWith('${n.key}/')) return i;
    }
  }
  return null;
}

/// Row of the list of music folders to tint after leaving [left].
int? rootsRevealIndex(List<FolderRoot> roots, FolderLocation? left) {
  final uid = left?.sourceUid;
  if (uid == null) return null;
  final root = rootForKey(
    roots.where((r) => r.source.sourceUid == uid),
    left!.key,
  );
  if (root == null) {
    return null;
  }
  final i = roots.indexOf(root);
  return i < 0 ? null : i;
}

/// Row of the flat list to tint after leaving [left], a folder opened from it.
int? flatRevealIndex(List<FlatFolder> folders, FolderLocation? left) {
  if (left == null || !left.flat) return null;
  final i = folders.indexWhere(
    (f) => f.root.source.sourceUid == left.sourceUid && f.node.key == left.key,
  );
  return i < 0 ? null : i;
}
