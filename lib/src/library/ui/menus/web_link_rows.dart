import 'package:flutter/widgets.dart' show BuildContext;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'menu_model.dart';

/// "Mở trên <source>" row for an online item's web page.
MenuItemSpec openOnSourceRow(
  AppLocalizations l10n, {
  required String sourceName,
  required Future<void> Function(BuildContext context)? open,
  bool enabled = true,
  String? subtitle,
}) => MenuItemSpec(
  MenuItemId.openOnSource,
  icon: KIcons.openInNew,
  title: l10n.libraryInfoOpenOn(sourceName),
  subtitle: subtitle,
  enabled: enabled,
  action: open == null ? null : MenuAction.run(open),
);

/// The two rows of a menu that touch an item's web page: "Sao chép link" and
/// "Mở trên <source>". Used by online album/artist/playlist card menus.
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
  openOnSourceRow(l10n, sourceName: sourceName, open: open),
];
