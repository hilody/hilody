import 'package:flutter/foundation.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../l10n/gen/app_localizations.dart';

/// Repository (N) and Làm mới tất cả of a store's ⋮ menu.
List<KMenuRow> storeRepositoryRows(
  AppLocalizations l10n, {
  required int repoCount,
  required VoidCallback onRepositories,
  required VoidCallback onRefreshAll,
}) => [
  KMenuRow(
    title: l10n.pluginsMenuRepositories(repoCount),
    icon: KIcons.repository,
    onTap: onRepositories,
  ),
  KMenuRow(
    title: l10n.pluginsMenuRefreshAll,
    icon: KIcons.refresh,
    onTap: onRefreshAll,
    enabled: repoCount > 0,
  ),
];
