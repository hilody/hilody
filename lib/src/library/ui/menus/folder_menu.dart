import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../media/domain/track_id.dart';
import '../../domain/browse/folder_tree.dart';
import '../folders/folder_locations.dart';
import '../folders/folder_play.dart';
import '../browse/library_labels.dart';
import 'link_rows.dart';
import 'menu_items.dart';
import 'menu_model.dart';
import 'menu_origin.dart';

/// Everything the menu of one folder shows. [key] is the folder's relative
/// path inside [folder] (`''` = the music folder itself).
class FolderMenuData {
  const FolderMenuData({
    required this.folder,
    required this.key,
    required this.name,
    required this.ids,
    required this.directIds,
    required this.subfolders,
    required this.durationMs,
    this.excludeKey,
    this.flat = false,
  });

  final FolderRootSource folder;
  final String key;
  final String name;

  /// What Play takes: the folder with its subfolders (tree view), or only
  /// its own songs ([flat], the flat list).
  final List<TrackId> ids;

  /// The songs that sit directly in the folder.
  final List<TrackId> directIds;
  final int subfolders;

  /// Total length of [ids].
  final int durationMs;

  /// The folder "Exclude" takes when it is not [key]: a merged chain row
  /// (`A › B`) excludes its first folder. Null = [key].
  final String? excludeKey;

  /// The flat view: every operation counts the folder's own songs only.
  final bool flat;

  /// Absolute path of the folder.
  String get path {
    final folder = this.folder.local;
    if (folder == null) {
      return key.isEmpty ? this.folder.accountName : key;
    }
    final root = folder.root.endsWith('/')
        ? folder.root.substring(0, folder.root.length - 1)
        : folder.root;
    return key.isEmpty ? root : '$root/$key';
  }

  bool get isRoot => key == folder.folderKey;

  /// Key of the folder "Exclude" takes (never `''`: that is the root).
  String get _excluded => excludeKey ?? key;
}

/// Menu of a folder. On the folder's own page ([OwnOrigin]) "Show in file
/// manager" replaces "Go to folder" and Play / Shuffle are left out.
MenuSpec buildFolderMenu(FolderMenuData data, MenuOrigin origin, MenuEnv env) {
  final l10n = env.l10n;
  final own = origin is OwnOrigin;
  final withSub = !data.flat && data.subfolders > 0;
  final context = folderPlayContext(data.folder.sourceUid, data.key, data.name);
  final songsAndLength = l10n.libraryFolderMenuNote(
    data.ids.length,
    formatTotalDuration(l10n, data.durationMs),
  );
  final advanced = [
    [
      MenuItemSpec(
        MenuItemId.copyPath,
        icon: KIcons.copy,
        title: l10n.libraryMenuCopyPath,
        subtitle: data.path,
        action: MenuAction.copy(data.path),
      ),
    ],
    [
      if (!data.isRoot && data.folder.local != null)
        MenuItemSpec(
          MenuItemId.exclude,
          icon: KIcons.folderOff,
          title: data.excludeKey == null
              ? l10n.libraryMenuExclude
              : l10n.libraryMenuExcludeNamed(data._excluded.split('/').last),
          subtitle: l10n.libraryMenuExcludeNote,
          action: MenuAction.exclude(
            data.folder.local!,
            data._excluded,
            displayPath: '${data.folder.name}/${data._excluded}',
          ),
        ),
    ],
  ];
  return MenuSpec(
    header: MenuHeader(
      image: MenuImage.folder,
      title: data.name,
      subtitle: data.flat
          ? songsAndLength
          : data.subfolders == 0
          ? l10n.libraryFolderNoSubfolders
          : l10n.libraryFolderCount(data.subfolders),
      note: data.flat ? null : songsAndLength,
    ),
    groups: withAdvanced(
      [
        [
          if (own && data.folder.local != null)
            revealRow(env, data.path)
          else if (!own)
            MenuItemSpec(
              MenuItemId.goFolder,
              icon: KIcons.folders,
              title: l10n.libraryMenuGoFolder,
              subtitle: data.path,
              action: MenuAction.go(
                FolderLocation(
                  sourceUid: data.folder.sourceUid,
                  key: data.key,
                  flat: data.flat,
                ).path,
              ),
              trailing: data.folder.local != null && env.canReveal
                  ? MenuTrailingSpec(
                      icon: KIcons.openInNew,
                      tooltip: l10n.libraryMenuReveal,
                      action: MenuAction.reveal(data.path),
                    )
                  : null,
            ),
        ],
        [
          ...playRows(
            l10n,
            data.ids,
            context,
            own: own,
            playSubtitle: withSub ? l10n.libraryMenuIncludesSubfolders : null,
          ),
          if (withSub && data.directIds.isNotEmpty)
            MenuItemSpec(
              MenuItemId.playDirect,
              icon: KIcons.playlistPlay,
              title: l10n.libraryMenuPlayDirect,
              subtitle: l10n.libraryMenuPlayDirectNote(data.directIds.length),
              action: MenuAction.play(
                data.directIds,
                shuffle: false,
                context: context,
              ),
            ),
          addToPlaylistRow(l10n, data.ids, l10n.playlistPickerFrom(data.name)),
        ],
      ],
      advanced,
      l10n.libraryMenuAdvanced,
    ),
    advanced: advanced,
    queueIds: data.ids,
  );
}
