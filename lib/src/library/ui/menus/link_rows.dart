import 'package:hilody_ui/hilody_ui.dart';

import '../../domain/browse/menu_targets.dart';
import '../folders/folder_locations.dart';
import 'go_to_menu.dart';
import 'menu_model.dart';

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
