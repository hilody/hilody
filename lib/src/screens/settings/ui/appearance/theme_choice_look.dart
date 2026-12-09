import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../state/appearance_settings.dart';

/// How a [ThemeChoice] looks wherever the app lets the user pick it: the
/// Settings picker and the sidebar. One place, so a name or an icon changes
/// once.
String themeChoiceName(AppLocalizations l10n, ThemeChoice c) => switch (c) {
  ThemeChoice.system => l10n.scanSetupThemeSystem,
  ThemeChoice.dark => l10n.scanSetupThemeDark,
  ThemeChoice.light => l10n.scanSetupThemeLight,
};

IconData themeChoiceIcon(ThemeChoice c) => switch (c) {
  ThemeChoice.system => KIcons.themeSystem,
  ThemeChoice.dark => KIcons.themeDark,
  ThemeChoice.light => KIcons.themeLight,
};

/// The filled icon, for the chosen segment.
IconData themeChoiceSelectedIcon(ThemeChoice c) => switch (c) {
  ThemeChoice.system => KIcons.themeSystemSelected,
  ThemeChoice.dark => KIcons.themeDarkSelected,
  ThemeChoice.light => KIcons.themeLightSelected,
};

/// The order of the sidebar's three buttons and of the desktop row's cycle:
/// follow the system, light, dark. The enum's own order (the Settings picker's)
/// is not this one and stays as it is.
const sidebarThemeOrder = [
  ThemeChoice.system,
  ThemeChoice.light,
  ThemeChoice.dark,
];

/// The choice a click on the desktop row moves to, in [sidebarThemeOrder].
ThemeChoice nextThemeChoice(ThemeChoice c) =>
    sidebarThemeOrder[(sidebarThemeOrder.indexOf(c) + 1) %
        sidebarThemeOrder.length];
