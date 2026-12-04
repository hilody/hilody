import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../layout/form_factor.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_motion.dart';
import '../k_icon_button.dart';

/// Width of the fade on each cut edge of the tab row.
const double kSecondaryTabFade = 32;

/// Wraps the scrolling tab row: fades each edge that still has tabs behind
/// it and, on the desktop shell, puts a `‹` / `›` button there that scrolls by
/// 70 % of the viewport. Metrics come from [controller] and from
/// [ScrollMetricsNotification], so a resize updates both.
class KSecondaryTabBarEdges extends StatefulWidget {
  const KSecondaryTabBarEdges({
    super.key,
    required this.controller,
    required this.backTooltip,
    required this.backLabel,
    required this.forwardTooltip,
    required this.forwardLabel,
    required this.child,
  });

  final ScrollController controller;
  final String backTooltip;
  final String backLabel;
  final String forwardTooltip;
  final String forwardLabel;
  final Widget child;

  @override
  State<KSecondaryTabBarEdges> createState() => _KSecondaryTabBarEdgesState();
}

class _KSecondaryTabBarEdgesState extends State<KSecondaryTabBarEdges> {
  bool _overflows = false;

  // Keeps the scroll state when the fade mask is added or removed around it.
  final _childKey = GlobalKey();

  // Runs after layout: overflow is only known once the extents are.
  bool _onMetrics(ScrollMetricsNotification n) {
    final overflows = n.metrics.maxScrollExtent > 0;
    if (overflows != _overflows) setState(() => _overflows = overflows);
    return false;
  }

  void _scrollBy(int direction) {
    final c = widget.controller;
    if (!c.hasClients) return;
    final p = c.position;
    final target = (p.pixels + direction * 0.7 * p.viewportDimension).clamp(
      0.0,
      p.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      c.jumpTo(target);
    } else {
      c.animateTo(target, duration: KMotion.normal, curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final surface = Theme.of(context).colorScheme.surface;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, child) {
          if (!_overflows || !widget.controller.hasClients) return child!;
          final p = widget.controller.position;
          final canBack = p.pixels > 0;
          final canForward = p.pixels < p.maxScrollExtent;
          final fade = kSecondaryTabFade / p.viewportDimension;
          const opaque = Color(0xFFFFFFFF);
          const clear = Color(0x00FFFFFF);
          final masked = ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => LinearGradient(
              colors: [
                canBack ? clear : opaque,
                opaque,
                opaque,
                canForward ? clear : opaque,
              ],
              stops: [0, fade, 1 - fade, 1],
            ).createShader(rect),
            child: child,
          );
          if (!desktop) return masked;
          return Stack(
            children: [
              Positioned.fill(child: masked),
              if (canBack)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: _Arrow(
                    surface: surface,
                    icon: KIcons.chevronLeft,
                    tooltip: widget.backTooltip,
                    label: widget.backLabel,
                    onPressed: () => _scrollBy(-1),
                  ),
                ),
              if (canForward)
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: _Arrow(
                    surface: surface,
                    icon: KIcons.chevronRight,
                    tooltip: widget.forwardTooltip,
                    label: widget.forwardLabel,
                    onPressed: () => _scrollBy(1),
                  ),
                ),
            ],
          );
        },
        child: KeyedSubtree(key: _childKey, child: widget.child),
      ),
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({
    required this.surface,
    required this.icon,
    required this.tooltip,
    required this.label,
    required this.onPressed,
  });

  final Color surface;
  final IconData icon;
  final String tooltip;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    // Out of the Tab order: keys of the bar already move between tabs.
    return ExcludeFocus(
      child: ColoredBox(
        color: surface,
        child: Center(
          child: KIconButton(
            icon: icon,
            size: KIconSize.sm,
            tooltip: tooltip,
            semanticLabel: label,
            onPressed: onPressed,
          ),
        ),
      ),
    );
  }
}
