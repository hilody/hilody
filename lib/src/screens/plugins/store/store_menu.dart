import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart'
    show ScaffoldMessenger, ScaffoldMessengerState;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/state/file_manager_provider.dart';
import '../../../plugins/state/plugin_logs_provider.dart';
import '../../store_frame/store_menu_rows.dart';
import '../plugin_paths.dart';
import 'store_actions.dart';

/// Opens the ⋮ menu of the store: the two install flows, the repositories,
/// refresh, and the plugin logs: with a file manager "Mở thư mục nhật ký", without one
/// the share entry, dimmed "Sắp có" until the share sheet exists.
Future<void> showStoreMenu(
  BuildContext context, {
  required StoreActions actions,
  required int repoCount,
  required VoidCallback onRefreshAll,
  required bool viaKeyboard,
}) {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final canReveal = container.read(fileManagerProvider).canReveal;
  return showKLayeredMenu(
    context,
    viaKeyboard: viaKeyboard,
    root: KMenuPage(
      groups: [
        [
          KMenuRow(
            title: l10n.pluginsMenuInstallFile,
            icon: KIcons.installFile,
            onTap: actions.onInstallFromFile == null
                ? null
                : () => actions.onInstallFromFile!(context),
            enabled: actions.onInstallFromFile != null,
          ),
          KMenuRow(
            title: l10n.pluginsMenuInstallLink,
            icon: KIcons.installLink,
            onTap: actions.onInstallFromLink == null
                ? null
                : () => actions.onInstallFromLink!(context),
            enabled: actions.onInstallFromLink != null,
          ),
        ],
        storeRepositoryRows(
          l10n,
          repoCount: repoCount,
          onRepositories: () => context.push(PluginPaths.repositories),
          onRefreshAll: onRefreshAll,
        ),
        [
          KMenuRow(
            title: canReveal
                ? l10n.pluginsMenuLogsDesktop
                : l10n.pluginsMenuLogsMobile,
            icon: KIcons.pluginLogs,
            onTap: canReveal
                ? () => unawaited(_openLogFolder(container, messenger, l10n))
                : null,
            soonLabel: canReveal ? null : l10n.appComingSoon,
          ),
        ],
      ],
    ),
  );
}

/// Shows the folder of the plugin logs in the file manager; says so when it
/// cannot.
Future<void> _openLogFolder(
  ProviderContainer container,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
) async {
  final folder = container.read(pluginLogFolderProvider);
  final result = await container.read(fileManagerProvider).reveal(folder.path);
  if (!result.isOk) showAppSnackBarOn(messenger, l10n.pluginsLogsOpenFailed);
}
