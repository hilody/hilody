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

/// "Listen on another source…": always at the top of Advanced.
MenuItemSpec otherSourceRow(
  AppLocalizations l10n,
  Future<void> Function(BuildContext context) open,
) => MenuItemSpec(
  MenuItemId.otherSource,
  icon: KIcons.compare,
  title: l10n.onlineOtherSourceRow,
  action: MenuAction.run(open),
);
