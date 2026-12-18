import 'package:hilody_ui/hilody_ui.dart';

import '../../../platform/domain/storage_volumes.dart';
import '../../domain/browse/folder_tree.dart';
import '../../domain/music_folder.dart';
import 'folder_locations.dart';
import 'folder_place.dart';

/// What the two-line header of the mobile Folders tab shows for a place: the
/// open folder, the folders above it, where a tap goes. Pure; the words come
/// in as arguments.
class FolderHeaderModel {
  const FolderHeaderModel({
    required this.title,
    this.parents = const [],
    this.kind = KFolderKind.folder,
    this.up,
    this.canJump = true,
  });

  /// The open folder.
  final String title;

  /// Folders above it, nearest last.
  final List<String> parents;

  /// What the open folder is; picks the icon when there is no way up.
  final KFolderKind kind;

  /// One real level up; null at the top of the tab.
  final FolderLocation? up;

  /// "Go to folder" has more than one level to show.
  final bool canJump;

  /// The small line, parents joined with ` › `; null when there are none.
  String? get parentPath => parents.isEmpty ? null : parents.join(' › ');

  /// The same for a screen reader: `›` is read as a symbol name, so the
  /// parents are joined with a comma.
  String? get spokenParents => parents.isEmpty ? null : parents.join(', ');
}

/// The header of [place]; null where the tab has none (the flat list, no
/// music folder). [allFolders] is the word for the top; [locationOf] names
/// where a music folder lives ("Internal storage", or its path on a desktop
/// file system).
FolderHeaderModel? folderHeaderModel(
  FolderPlace place, {
  required String allFolders,
  required String Function(MusicFolder) locationOf,
}) {
  switch (place) {
    case NoFoldersPlace() || FlatListPlace():
      return null;
    case RootsPlace():
      return FolderHeaderModel(title: allFolders, canJump: false);
    case FlatOpenPlace(:final root, :final node):
      return FolderHeaderModel(
        title: node.key == root.node.key ? root.node.name : node.name,
        parents: [allFolders],
        up: place.parent,
      );
    case LevelPlace(:final root, :final node, :final multiRoot):
      switch (root.source) {
        case CloudFolderRoot cloud:
          if (node.key == root.node.key) {
            final parent = cloud.isWholeAccount
                ? (cloud.host.isEmpty ? cloud.accountName : cloud.host)
                : cloud.accountName;
            return FolderHeaderModel(
              title: root.node.name,
              parents: [parent],
              kind: KFolderKind.cloud,
              up: place.parent,
            );
          }
          final parts = root.relativeKey(node.key).split('/');
          return FolderHeaderModel(
            title: node.name,
            parents: [
              cloud.accountName,
              if (!cloud.isWholeAccount) root.node.name,
              for (var i = 0; i < parts.length - 1; i++)
                root
                        .nodeAt(root.fullKey(parts.sublist(0, i + 1).join('/')))
                        ?.name ??
                    parts[i],
            ],
            up: place.parent,
          );
        case LocalFolderRoot(:final local):
          final rootName = root.ambiguous
              ? '${locationOf(local)} · ${root.node.name}'
              : root.node.name;
          if (node.key == root.node.key) {
            return FolderHeaderModel(
              title: rootName,
              parents: multiRoot
                  ? [allFolders]
                  : [?_locationLine(local, locationOf)],
              kind: _kindOf(local.volume),
              up: place.parent,
            );
          }
          final parts = root.relativeKey(node.key).split('/');
          return FolderHeaderModel(
            title: node.name,
            parents: [
              rootName,
              for (var i = 0; i < parts.length - 1; i++)
                root
                        .nodeAt(root.fullKey(parts.sublist(0, i + 1).join('/')))
                        ?.name ??
                    parts[i],
            ],
            up: place.parent,
          );
      }
  }
}

KFolderKind _kindOf(StorageVolume volume) => switch (volume.kind) {
  StorageVolumeKind.sdCard => KFolderKind.sdCard,
  StorageVolumeKind.usb => KFolderKind.usb,
  _ => KFolderKind.folder,
};

/// The small line over the only music folder: the volume's name on a phone;
/// on a desktop file system the directory that holds it (`~`, `/tmp/x`), so
/// the folder's own name is not shown twice.
String? _locationLine(
  MusicFolder folder,
  String Function(MusicFolder) locationOf,
) {
  final label = locationOf(folder);
  final kind = folder.volume.kind;
  if (kind != StorageVolumeKind.home && kind != StorageVolumeKind.other) {
    return label;
  }
  final slash = label.lastIndexOf('/');
  if (slash < 0) return null;
  return slash == 0 ? '/' : label.substring(0, slash);
}
