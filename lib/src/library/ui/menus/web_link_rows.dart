import 'package:flutter/widgets.dart' show BuildContext;
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'menu_model.dart';

/// The two rows of a menu that touch an item's web page: "Sao chép link" and
/// "Mở trên <source>". One definition for the menus of online songs, albums,
/// playlists and artists, so they cannot drift. The caller decides whether
/// the link may be shown (it passes the rows only then) and what each does.
List<MenuItemSpec> webLinkRows(
  AppLocalizations l10n, {
  required String sourceName,
  required Future<void> Function(BuildContext context) copy,
  required Future<void> Function(BuildContext context) open,
}) => [
  MenuItemSpec(
    MenuItemId.copyLink,
    icon: KIcons.installLink,
    title: l10n.onlineMenuCopyLink,
    action: MenuAction.run(copy),
  ),
  MenuItemSpec(
    MenuItemId.openOnSource,
    icon: KIcons.openInNew,
    title: l10n.libraryInfoOpenOn(sourceName),
    action: MenuAction.run(open),
  ),
];
