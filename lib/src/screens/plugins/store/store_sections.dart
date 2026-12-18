import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/state/store_view_models.dart';
import '../updates/update_all_button.dart';
import 'store_actions.dart';
import 'store_empty.dart';
import 'store_rows.dart';

/// The three blocks of Kho plugin, in order Cập nhật → Đã cài → Chưa cài (an
/// empty one is hidden by [buildKStoreSectionSlivers]). A store with no
/// repository shows its guide card in place of Chưa cài.
List<KStoreSection> storeSections(
  AppLocalizations l10n,
  StoreView view,
  StoreActions actions,
) => [
  KStoreSection.rows(
    title: l10n.pluginsSectionUpdates(view.updates.length),
    hint: l10n.pluginsUpdatesHint,
    hintTooltip: l10n.pluginsUpdatesHintTooltip,
    hintTitle: l10n.pluginsSectionUpdates(view.updates.length),
    action: UpdateAllButton(count: view.updateAllCount, actions: actions),
    itemCount: view.updates.length,
    itemKey: (i) => ValueKey(view.updates[i].installId),
    itemBuilder: (context, i) =>
        UpdateRow(row: view.updates[i], actions: actions),
  ),
  KStoreSection.rows(
    title: l10n.pluginsSectionInstalled(view.installed.length),
    itemCount: view.installed.length,
    itemKey: (i) => ValueKey(view.installed[i].installId),
    itemBuilder: (context, i) =>
        InstalledRow(row: view.installed[i], actions: actions),
  ),
  KStoreSection.rows(
    title: l10n.pluginsSectionAvailable(view.notInstalled.length),
    itemCount: view.notInstalled.length,
    itemKey: (i) => ValueKey(view.notInstalled[i].installId),
    itemBuilder: (context, i) =>
        AvailableRow(row: view.notInstalled[i], actions: actions),
    emptyReplacement: view.repoCount == 0
        ? NoRepositoryCard(actions: actions)
        : null,
  ),
];
