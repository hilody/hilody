import 'package:flutter/widgets.dart' show VoidCallback;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/menus/menu_loaders.dart' show ItemGoneException;
import '../../../plugins/state/plugin_store_providers.dart';

/// The name of the source [installId] for a menu header. Throws
/// [ItemGoneException] when the plugin is no longer installed.
String onlineSourceName(ProviderContainer container, String installId) {
  final row = container.read(installedPluginProvider(installId)).value;
  if (row == null) throw ItemGoneException('plugin $installId');
  return row.name;
}

/// One of the two queue buttons of a menu footer.
KMenuButton onlineQueueButton(
  AppLocalizations l10n, {
  required bool next,
  required VoidCallback press,
}) => KMenuButton(
  label: next ? l10n.libraryMenuPlayNext : l10n.libraryMenuAddToQueue,
  icon: next ? KIcons.playlistPlay : KIcons.queueMusic,
  onPressed: press,
);

/// [page] with its footer replaced: the rows of an online queue button are
/// written when it is pressed, not when the menu opens.
KMenuPage menuPageWithFooter(KMenuPage page, List<KMenuButton> footer) =>
    KMenuPage(
      title: page.title,
      header: page.header,
      groups: page.groups,
      footer: footer,
      note: page.note,
      groupTitles: page.groupTitles,
      onHeaderTap: page.onHeaderTap,
      headerHint: page.headerHint,
    );
