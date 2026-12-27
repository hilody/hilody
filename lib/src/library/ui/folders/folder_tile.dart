import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/browse/folder_tree.dart';
import '../../domain/music_folder.dart';
import '../../../platform/domain/storage_volumes.dart';
import '../menus/more_button.dart';
import 'folder_art.dart';

/// Row of a folder: [FolderArt], name (two lines for a chain), a dim line
/// and the counts. The row ends with ▶ and the ⋮ button when it has them.
class FolderTile extends StatelessWidget {
  const FolderTile({
    super.key,
    required this.title,
    required this.onTap,
    this.dimLine,
    this.countLine,
    this.coverKey,
    this.seed = '',
    this.chain = false,
    this.leading,
    this.onMenu,
    this.onPlay,
    this.playEnabled = true,
    this.dimmed = false,
  });

  /// Folder name, or a chain's names joined with ` › `.
  final String title;

  /// Folders above (flat view) or the full path (roots with the same name).
  final String? dimLine;
  final String? countLine;
  final String? coverKey;
  final String seed;

  /// A merged chain: the name may take two lines and [dimLine] is dropped.
  final bool chain;

  /// Replaces the folder picture (the root list shows a volume icon).
  final Widget? leading;
  final VoidCallback onTap;

  /// Opens the folder's menu (⋮ and right click); null = no menu.
  final void Function({bool viaKeyboard})? onMenu;

  /// Plays the folder (the round ▶); null = no play button.
  final VoidCallback? onPlay;

  /// False dims the ▶ (a music folder with no songs yet).
  final bool playEnabled;

  /// Dims the whole row (an unreachable or signed-out cloud root).
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final menu = onMenu;
    final card = KMediaCard(
      title: title,
      titleLines: chain ? 2 : 1,
      line2: dimLine,
      line3: countLine,
      leading: leading ?? FolderArt(coverKey: coverKey, seed: seed),
      trailing: menu == null ? null : LibraryMoreButton(onPressed: menu),
      onAction: onPlay,
      actionEnabled: playEnabled,
      actionLabel: AppLocalizations.of(context).libraryPlayAll,
      dimmed: dimmed,
      onTap: onTap,
    );
    return menu == null
        ? card
        : KContextRegion(
            onOpen: (at) => menu(viaKeyboard: at == null),
            child: card,
          );
  }
}

/// Icon of a music folder or cloud root in the root list.
class RootIcon extends StatelessWidget {
  const RootIcon({super.key, required StorageVolume this.volume})
    : _icon = null;

  const RootIcon.cloud({super.key}) : volume = null, _icon = KIcons.cloud;

  final StorageVolume? volume;
  final IconData? _icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final icon =
        _icon ??
        (volume?.kind == StorageVolumeKind.sdCard
            ? KIcons.sdCard
            : KIcons.folders);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: SizedBox.square(
        dimension: FolderArt.size,
        child: Icon(icon, color: scheme.onSecondaryContainer),
      ),
    );
  }
}

/// Where a cloud root lives, for line 2 of the root list. Mobile shows the
/// account name (or host for a whole-account root); desktop shows the host
/// followed by the segments of `displayPath` (only the host for a whole
/// account). Falls back to the account name when the host is empty.
String cloudRootLocationLabel(CloudFolderRoot source, {required bool mobile}) {
  final head = source.host.isEmpty ? source.accountName : source.host;
  if (source.isWholeAccount) return head;
  if (mobile) return source.accountName;
  return [
    head,
    for (final part
        in source.songsDirectly
            ? [source.displayPath]
            : source.displayPath.split('/'))
      if (part.isNotEmpty) part,
  ].join(' › ');
}

/// Where a music folder lives, for the second line of the root list and the
/// breadcrumb. The mobile shell names the volume ("Internal storage", "SD
/// card"); the desktop shell shows the path with the home folder as `~`.
String folderLocationLabel(
  AppLocalizations l10n,
  MusicFolder folder, {
  required bool mobile,
}) {
  final volume = folder.volume;
  if (mobile) {
    switch (volume.kind) {
      case StorageVolumeKind.internal:
        return l10n.libraryVolumeInternal;
      case StorageVolumeKind.sdCard:
        return l10n.libraryVolumeSdCard;
      case StorageVolumeKind.usb:
        return l10n.libraryVolumeUsb;
      case StorageVolumeKind.home:
      case StorageVolumeKind.other:
        break;
    }
  }
  return _pathLabel(folder.root, volume);
}

/// The path of [root] with the home folder shortened to `~`.
String _pathLabel(String root, StorageVolume volume) {
  if (volume.kind != StorageVolumeKind.home) return root;
  final rest = root.substring(volume.root.length);
  return '~$rest';
}

/// `N songs · M folders` of a folder node.
String folderCounts(AppLocalizations l10n, FolderNode node) =>
    l10n.libraryFolderCounts(node.deepSongs, node.subfolders);

/// The count line of a level row: a part that is zero is left out
/// (`2 songs`, `3 folders`, `2 songs · 3 folders`).
String folderRowCounts(AppLocalizations l10n, FolderNode node) =>
    l10n.libraryFolderRowCounts(node.deepSongs, node.subfolders);
