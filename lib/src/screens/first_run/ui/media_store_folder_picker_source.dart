import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/scan/folder_paths.dart';
import '../../../library/domain/scan/folder_picker_tree.dart';
import '../../../library/ui/scan/folder_display_path.dart';
import '../../../platform/domain/storage_volumes.dart';

/// Feeds [KFolderPickerBody] from a [FolderPickerTree] (one MediaStore read).
/// Answers at once (no loading frame); ids are absolute paths, plus [topId]
/// for the list above the volumes or the music folders. One object lives as
/// long as the picker: the sheet swaps [tree] and [l10n] when they change and
/// asks the picker to reload.
class MediaStoreFolderPickerSource implements KFolderPickerSource {
  MediaStoreFolderPickerSource({required this.mode, required this.l10n});

  /// Id of the top level (volume list / music folders). Not an absolute path,
  /// so it never meets a folder id.
  static const topId = 'top';

  final FolderPickerMode mode;
  AppLocalizations l10n;

  /// Null while the list is loading, failed or empty: the level has no rows.
  FolderPickerTree? tree;

  bool get _add => mode == FolderPickerMode.add;

  String get _topLabel =>
      _add ? l10n.scanFolderPickerStorage : l10n.libraryFoldersAll;

  @override
  KFolderLevel level(String? id, {required bool Function() cancelled}) {
    final t = tree;
    if (t == null || t.topIds.isEmpty) {
      return KFolderLevel(id: topId, title: _topLabel);
    }
    if (id == null || (id == topId && !t.hasTopLevel)) return _start(t);
    if (id == topId) return _top(t);
    final node = t.nearest(id);
    return node == null ? _start(t) : _open(t, node);
  }

  KFolderLevel _start(FolderPickerTree t) =>
      t.hasTopLevel ? _top(t) : _open(t, t.node(t.topIds.first)!);

  KFolderLevel _top(FolderPickerTree t) => KFolderLevel(
    id: topId,
    title: _topLabel,
    entries: [for (final n in t.tops) _entry(t, n)],
  );

  KFolderLevel _open(FolderPickerTree t, PickerNode node) {
    final ancestors = t.ancestorsOf(node.id);
    final top = node.parentId == null;
    final String? parentPath;
    if (!top) {
      // The exclude picker's ancestors start at the music folder: say which
      // volume it is on first, like the add picker's volume ancestor does.
      final first = ancestors.first;
      parentPath = [
        if (first.kind == PickerNodeKind.root && first.volume != null)
          _volumeWord(first.volume!),
        for (final a in ancestors) _plainName(a),
      ].join(' › ');
    } else if (t.hasTopLevel) {
      parentPath = _topLabel;
    } else {
      // Straight into the only volume / music folder: a music folder says
      // which volume it is on, a volume has nothing above it.
      parentPath = node.kind == PickerNodeKind.root
          ? _volumeWord(node.volume!)
          : null;
    }
    return KFolderLevel(
      id: node.id,
      title: top ? _titleOf(t, node) : _plainName(node),
      parentPath: parentPath,
      kind: _kindOf(node),
      parentId: top ? (t.hasTopLevel ? topId : null) : node.parentId,
      trail: [
        if (t.hasTopLevel) KFolderCrumb(id: topId, label: _topLabel),
        for (final a in ancestors) KFolderCrumb(id: a.id, label: _plainName(a)),
      ],
      fullPath: node.kind == PickerNodeKind.volume ? null : node.id,
      entries: [for (final c in t.childrenOf(node.id)) _entry(t, c)],
    );
  }

  KFolderEntry _entry(FolderPickerTree t, PickerNode n) {
    if (n.excluded) {
      return KFolderEntry(
        id: n.id,
        name: n.name,
        blocked: l10n.scanFolderPickerExcluded,
      );
    }
    final already = _add && t.verdict(n.id).kind == AddVerdictKind.alreadyRoot;
    final counts = already
        ? l10n.scanFolderPickerAlreadyMusicLine(n.songs, n.folders)
        : l10n.libraryFolderRowCounts(n.songs, n.folders);
    // "All folders" lists music folders from several places: each says which
    // volume it is on.
    final onVolume = !_add && n.kind == PickerNodeKind.root && n.volume != null;
    return KFolderEntry(
      id: n.id,
      name: _titleOf(t, n),
      kind: _kindOf(n),
      detail: onVolume ? '${_volumeWord(n.volume!)} · $counts' : counts,
    );
  }

  /// The name shown for a top entry or a level: a volume by its word, a
  /// music folder named like another one with where it is.
  String _titleOf(FolderPickerTree t, PickerNode n) {
    if (n.kind == PickerNodeKind.root && t.isAmbiguous(n.id)) {
      final where = folderDisplayPath(
        folderParentPath(n.id),
        n.volume!,
        VolumeLabels.of(l10n),
      );
      return '$where · ${n.name}';
    }
    return _plainName(n);
  }

  String _plainName(PickerNode n) =>
      n.kind == PickerNodeKind.volume ? _volumeWord(n.volume!) : n.name;

  String _volumeWord(StorageVolume v) =>
      folderDisplayPath(v.root, v, VolumeLabels.of(l10n));

  KFolderKind _kindOf(PickerNode n) {
    if (n.kind != PickerNodeKind.volume) return KFolderKind.folder;
    return switch (n.volume!.kind) {
      StorageVolumeKind.internal => KFolderKind.internal,
      StorageVolumeKind.sdCard => KFolderKind.sdCard,
      StorageVolumeKind.usb => KFolderKind.usb,
      StorageVolumeKind.home || StorageVolumeKind.other => KFolderKind.folder,
    };
  }
}
