import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// The ⋮ menu of the web page.
Future<void> showWebPageMenu(
  BuildContext context, {
  required VoidCallback onOpenBrowser,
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
            title: l10n.pluginsWebOpenBrowser,
            icon: KIcons.openInNew,
            onTap: onOpenBrowser,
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
          KMenuRow(
            title: l10n.pluginsWebShare,
            icon: KIcons.share,
            soonLabel: l10n.appComingSoon,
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
