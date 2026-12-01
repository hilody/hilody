import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'swap_title.dart';

/// `[←] · title · actions` of the plugin page. The title is "Chi tiết plugin"
/// and changes to [name] while the head card's name has scrolled out (read
/// from the enclosing [KDetailTitleHost]). While [pinnedName] is set the
/// header keeps the state it had when the pin started. A page in a state
/// (loading, error, gone) passes a null [name] and keeps the first title.
class PluginPageHeader extends StatefulWidget {
  const PluginPageHeader({
    super.key,
    required this.name,
    this.pinnedName,
    required this.onBack,
    this.actions = const [],
  });

  final String? name;

  /// Shown as the second title and freezes the collapsed state: the page is
  /// blank for a removal, so the head card is gone and the host cannot tell.
  final String? pinnedName;
  final VoidCallback? onBack;
  final List<Widget> actions;

  @override
  State<PluginPageHeader> createState() => _PluginPageHeaderState();
}

class _PluginPageHeaderState extends State<PluginPageHeader> {
  /// The host's collapsed state at the last build that was not pinned.
  bool _collapsed = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scope = PageHeaderScope.of(context);
    if (widget.pinnedName == null) {
      _collapsed = KDetailTitleHost.collapsedOf(context);
    }
    return SizedBox(
      height: KLayout.minTarget + KSpace.x2,
      child: Row(
        spacing: KSpace.x2,
        children: [
          if (widget.onBack != null)
            KIconButton(
              icon: KIcons.back,
              tooltip: l10n.tooltipBack,
              onPressed: widget.onBack,
            ),
          Expanded(
            child: SwapTitle(
              first: l10n.pluginsPageTitle,
              second: widget.pinnedName ?? widget.name,
              showSecond: _collapsed,
            ),
          ),
          ...widget.actions,
          ...?scope?.trailing,
        ],
      ),
    );
  }
}
