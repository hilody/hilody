import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'swap_title.dart';

/// `[←] · title · actions` of the plugin page. The title is "Chi tiết plugin"
/// and changes to [name] while the head card's name has scrolled out (read
/// from the enclosing [KDetailTitleHost]) or while [pinnedName] is set. A
/// page in a state (loading, error, gone) passes a null [name] and keeps the
/// first title.
class PluginPageHeader extends StatelessWidget {
  const PluginPageHeader({
    super.key,
    required this.name,
    this.pinnedName,
    required this.onBack,
    this.actions = const [],
  });

  final String? name;

  /// Shown as the title, collapsed, whatever the host says: the page is blank
  /// for a removal, so the head card is gone and the host cannot tell.
  final String? pinnedName;
  final VoidCallback? onBack;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scope = PageHeaderScope.of(context);
    return SizedBox(
      height: KLayout.minTarget + KSpace.x2,
      child: Row(
        spacing: KSpace.x2,
        children: [
          if (onBack != null)
            KIconButton(
              icon: KIcons.back,
              tooltip: l10n.tooltipBack,
              onPressed: onBack,
            ),
          Expanded(
            child: SwapTitle(
              first: l10n.pluginsPageTitle,
              second: pinnedName ?? name,
              showSecond:
                  pinnedName != null || KDetailTitleHost.collapsedOf(context),
            ),
          ),
          ...actions,
          ...?scope?.trailing,
        ],
      ),
    );
  }
}
