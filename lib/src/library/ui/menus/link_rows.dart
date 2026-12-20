import 'package:flutter/widgets.dart' show IconData;
import 'package:hilody_ui/hilody_ui.dart';

import '../../domain/browse/menu_targets.dart';
import '../folders/folder_locations.dart';
import 'go_to_menu.dart';
import 'menu_model.dart';

/// From this many targets a link row opens a sub-page instead of unfolding
/// its chips.
const int linkPageFrom = 4;

/// One place a "Go to" row can lead to.
class LinkTarget {
  const LinkTarget(this.label, this.location, {this.subtitle, this.cover});

  final String label;

  /// Library location opened by a push.
  final String location;

  /// Second line on the sub-page.
  final String? subtitle;

  /// Album cover for the page row.
  final MenuCover? cover;
}

/// A heading and its targets on a link sub-page.
class LinkSection {
  const LinkSection(this.targets, {this.title});

  final List<LinkTarget> targets;
  final String? title;
}

/// A "Go to ..." row and the sub-page it may open.
class LinkRow {
  const LinkRow(this.item, [this.page]);

  final MenuItemSpec item;

  /// Set when [item] opens it (under [MenuItemSpec.page]).
  final MenuPageSpec? page;
}

/// One "Go to ..." row for a list of targets, by how many there are:
/// none -> a dimmed row saying [noneText]; one -> a plain row with its name;
/// several -> a count line with the names as chips, open while fewer than
/// [linkPageFrom]; [linkPageFrom] or more -> a sub-page, unless [chipsOnly].
LinkRow linkRow({
  required MenuItemId id,
  required IconData icon,
  IconData? manyIcon,
  required String title,
  required List<LinkTarget> targets,
  required String manyText,
  required String noneText,
  required String pageKey,
  String? pageTitle,
  IconData? targetIcon,
  List<LinkSection>? sections,
  bool chipsOnly = false,
}) {
  final count = targets.length;
  if (count == 0) {
    return LinkRow(
      MenuItemSpec(
        id,
        icon: icon,
        title: title,
        subtitle: noneText,
        enabled: false,
      ),
    );
  }
  if (count == 1) {
    final only = targets.single;
    return LinkRow(
      MenuItemSpec(
        id,
        icon: icon,
        title: title,
        subtitle: only.label,
        action: MenuAction.go(only.location),
      ),
    );
  }
  if (!chipsOnly && count >= linkPageFrom) {
    return LinkRow(
      MenuItemSpec(
        id,
        icon: manyIcon ?? icon,
        title: title,
        subtitle: manyText,
        page: pageKey,
      ),
      MenuPageSpec(
        title: pageTitle ?? title,
        groups: [
          for (final s in sections ?? [LinkSection(targets)])
            [
              for (final (i, t) in s.targets.indexed)
                MenuItemSpec(
                  MenuItemId.link,
                  key: (pageKey, s.title, i),
                  icon: targetIcon ?? icon,
                  title: t.label,
                  subtitle: t.subtitle,
                  action: MenuAction.go(t.location),
                  cover: t.cover,
                ),
            ],
        ],
        groupTitles: [
          for (final s in sections ?? [LinkSection(targets)]) s.title,
        ],
      ),
    );
  }
  return LinkRow(
    MenuItemSpec(
      id,
      icon: manyIcon ?? icon,
      title: title,
      subtitle: manyText,
      chips: [
        for (final t in targets)
          MenuChipSpec(t.label, MenuAction.go(t.location)),
      ],
      chipsOpen: count < linkPageFrom,
    ),
  );
}

/// The folder a [FolderRef] opens in the Folders tab.
String folderLocation(FolderRef folder) =>
    FolderLocation(sourceUid: folder.sourceUid, key: folder.folderKey).path;

/// `Music › Lossless`: the path of a folder as one line, the music folder's
/// own name for the root.
String folderLine(FolderRef folder) => folder.folderKey.isEmpty
    ? folder.name
    : folder.folderKey.replaceAll('/', ' › ');

/// Trailing "Show in file manager" icon button for a local folder when the
/// platform supports it and the folder path is known.
MenuTrailingSpec? folderRevealTrailing(MenuEnv env, FolderRef folder) {
  final path = env.pathOf(folder);
  if (!env.canReveal || path == null) return null;
  return MenuTrailingSpec(
    icon: KIcons.openInNew,
    tooltip: env.l10n.libraryMenuReveal,
    action: MenuAction.reveal(path),
  );
}

/// Builds a [GoDestination] for a library folder, keeping its trailing
/// file-manager button when supported.
GoDestination folderDestination(
  MenuEnv env,
  FolderRef folder, {
  bool withReveal = true,
}) => GoDestination(
  kind: GoDestKind.folder,
  name: folderLine(folder),
  action: MenuAction.go(folderLocation(folder)),
  trailing: withReveal ? folderRevealTrailing(env, folder) : null,
);

/// "Show in file manager" as a row of its own (in Advanced › Source). Dimmed
/// with "coming soon" where the platform has no file manager integration, inert
/// without a path.
MenuItemSpec revealRow(MenuEnv env, String? path) => MenuItemSpec(
  MenuItemId.reveal,
  icon: KIcons.folderOpen,
  title: env.l10n.libraryMenuReveal,
  action: path == null ? null : MenuAction.reveal(path),
  enabled: path != null,
  soon: !env.canReveal,
);
