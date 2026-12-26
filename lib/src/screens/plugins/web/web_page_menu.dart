import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// The ⋮ menu of the web page.
Future<void> showWebPageMenu(
  BuildContext context, {
  required bool loading,
  required VoidCallback onReload,
  required VoidCallback onStop,
  required VoidCallback onCopy,
  required VoidCallback onClear,
  VoidCallback? onMinimise,
}) {
  final l10n = AppLocalizations.of(context);
  return showKLayeredMenu(
    context,
    root: KMenuPage(
      groups: [
        [
          KMenuRow(
            title: loading ? l10n.pluginsWebStop : l10n.pluginsWebReload,
            icon: loading ? KIcons.stopLoading : KIcons.refresh,
            onTap: loading ? onStop : onReload,
          ),
          if (onMinimise != null)
            KMenuRow(
              title: l10n.pluginsWebMinimise,
              icon: KIcons.collapse,
              onTap: onMinimise,
            ),
          KMenuRow(
            title: l10n.pluginsWebCopyLink,
            icon: KIcons.copy,
            onTap: onCopy,
          ),
        ],
        [
          KMenuRow(
            title: l10n.pluginsWebClear,
            icon: KIcons.delete,
            onTap: onClear,
          ),
        ],
      ],
    ),
  );
}
