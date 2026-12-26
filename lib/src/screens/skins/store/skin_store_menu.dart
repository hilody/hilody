import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../store_frame/store_menu_rows.dart';
import '../skin_paths.dart';

/// Opens the ⋮ menu of the skin store: Cài từ tệp .zip… · Repository (N) ·
/// Làm mới tất cả.
Future<void> showSkinStoreMenu(
  BuildContext context, {
  required VoidCallback? onInstallFromFile,
  required int repoCount,
  required VoidCallback onRefreshAll,
  required bool viaKeyboard,
}) {
  final l10n = AppLocalizations.of(context);
  return showKLayeredMenu(
    context,
    viaKeyboard: viaKeyboard,
    root: KMenuPage(
      groups: [
        [
          KMenuRow(
            title: l10n.skinsMenuInstallFile,
            icon: KIcons.installFile,
            onTap: onInstallFromFile,
            enabled: onInstallFromFile != null,
          ),
        ],
        storeRepositoryRows(
          l10n,
          repoCount: repoCount,
          onRepositories: () => context.push(SkinPaths.repositories),
          onRefreshAll: onRefreshAll,
        ),
      ],
    ),
  );
}
