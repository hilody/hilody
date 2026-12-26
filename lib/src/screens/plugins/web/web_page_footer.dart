import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// ← · ⌂ (not built yet) · 🧩 · ⋮, above the system bar.
class WebPageFooter extends StatelessWidget {
  const WebPageFooter({
    super.key,
    required this.onBack,
    required this.openInApp,
    required this.onMenu,
  });

  final VoidCallback? onBack;
  final Widget openInApp;
  final VoidCallback? onMenu;

  static const double _height = 56;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: Border(top: BorderSide(color: scheme.outlineVariant)),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: _height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.x1),
            child: Row(
              spacing: KSpace.x1,
              children: [
                KIconButton(
                  icon: KIcons.back,
                  tooltip: l10n.pluginsWebBack,
                  onPressed: onBack,
                ),
                KIconButton(
                  icon: KIcons.home,
                  tooltip: l10n.pluginsWebHome,
                  onPressed: null,
                ),
                const Spacer(),
                openInApp,
                KIconButton(
                  // reuse-ok: more-button: footer padding; KMoreButton's would change the height
                  icon: KIcons.moreVert,
                  tooltip: l10n.pluginsWebMenu,
                  onPressed: onMenu,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
