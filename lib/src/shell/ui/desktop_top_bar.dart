import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../ai/state/chat_core_provider.dart';
import '../../extension/state/extension_providers.dart';
import '../../library/domain/scan_status.dart';
import '../../library/state/scan_providers.dart';
import '../state/nav_history.dart';
import '../state/right_panel.dart';

/// Height of the bar; what lies under it has the window's height less this.
const double desktopTopBarHeight = KLayout.minTargetDesktop;

/// 40 dp bar above everything: navigation on the left, app name in the middle,
/// extension actions on the right.
class DesktopTopBar extends ConsumerWidget {
  const DesktopTopBar({
    super.key,
    required this.history,
    required this.onToggleSidebar,
    required this.onHome,
  });

  final NavHistory history;

  /// Null while the sidebar is forced to the rail: the toggle is dimmed.
  final VoidCallback? onToggleSidebar;
  final VoidCallback onHome;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final actions = ref.watch(extensionRegistryProvider).topBarActions;
    final scanning = ref.watch(scanStatusProvider).value is ScanRunning;
    final soon = l10n.appComingSoon;
    final panel = ref.watch(rightPanelProvider);
    void toggle(RightPanelKind kind) =>
        ref.read(rightPanelProvider.notifier).toggle(kind);
    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: SizedBox(
        height: desktopTopBarHeight,
        child: ListenableBuilder(
          listenable: history,
          builder: (context, _) => Row(
            children: [
              const SizedBox(width: KSpace.x2),
              _BarButton(
                icon: KIcons.sidebarToggle,
                tooltip: l10n.tooltipToggleSidebar,
                onPressed: onToggleSidebar,
              ),
              _BarButton(
                icon: KIcons.back,
                tooltip: l10n.tooltipBack,
                onPressed: history.canGoBack ? history.back : null,
              ),
              _BarButton(
                icon: KIcons.forward,
                tooltip: l10n.tooltipForward,
                onPressed: history.canGoForward ? history.forward : null,
              ),
              _BarButton(
                icon: KIcons.home,
                tooltip: l10n.tooltipHome,
                onPressed: onHome,
              ),
              _BarButton(
                icon: KIcons.rescan,
                tooltip: l10n.appRescan,
                onPressed: scanning
                    ? null
                    : () => unawaited(
                        ref.read(libraryScanCommandsProvider).rescan(),
                      ),
              ),
              // Target is outside this release: shown dimmed, does nothing.
              _BarButton(
                icon: KIcons.keymap,
                tooltip: '${l10n.appKeymap} · $soon',
                onPressed: null,
              ),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: KSpace.x2,
                  children: [
                    const HilodyLogo(size: KIconSize.md),
                    Text(
                      'Hilody',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ],
                ),
              ),
              _BarButton(
                icon: KIcons.queueMusic,
                tooltip: '${l10n.playbackNavQueue} (Ctrl+Shift+Q)',
                selected: panel == RightPanelKind.queue,
                onPressed: () => toggle(RightPanelKind.queue),
              ),
              if (ref.watch(chatCoreProvider) != null)
                _BarButton(
                  icon: KIcons.ai,
                  tooltip: '${l10n.appAiChat} (Ctrl+J)',
                  selected: panel == RightPanelKind.chat,
                  onPressed: () => toggle(RightPanelKind.chat),
                ),
              for (final action in actions) action.builder(context),
              const SizedBox(width: KSpace.x2),
            ],
          ),
        ),
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Whether the panel this button toggles is open (tonal background); null
  /// for a button that toggles nothing.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final selected = this.selected;
    if (selected == null) {
      return KIconButton(
        icon: icon,
        tooltip: tooltip,
        size: KIconSize.sm,
        onPressed: onPressed,
      );
    }
    return KTonalToggleButton(
      icon: icon,
      tooltip: tooltip,
      selected: selected,
      onPressed: onPressed,
    );
  }
}
