import 'dart:math' as math;

import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../extension/state/registry_entries.dart';
import 'nav_groups.dart';

/// Builds the row of one nav item. [focusNode] goes to the row's button when
/// the caller needs to move focus to it later.
typedef SidebarRowBuilder = Widget Function(
  NavItem item, {
  FocusNode? focusNode,
});

/// The scrolling body of both sidebars: an optional head, the nav items with a
/// hairline between groups, and [tail] (theme, sleep timer, footer items).
///
/// The whole block scrolls as one. When it is shorter than the space, the spare
/// height goes between the items and [tail], so the tail stays at the bottom;
/// when it is taller, everything scrolls and the last row ends above the
/// bottom padding.
///
/// The layout is a `Column` in a scroll view with a minimum height. No
/// `IntrinsicHeight`, `Spacer`, `Expanded` or `SliverFillRemaining` around the
/// list: those ask the children for intrinsic sizes, and the segmented control
/// in the tail measures its labels with a `LayoutBuilder`, which refuses.
class SidebarList extends StatelessWidget {
  const SidebarList({
    super.key,
    required this.items,
    required this.rowBuilder,
    required this.tail,
    required this.padding,
    this.head,
  });

  /// Nav items without the footer ones, in nav order.
  final List<NavItem> items;
  final SidebarRowBuilder rowBuilder;
  final Widget tail;

  /// Inside the scroll, so the last row can stop above a system inset.
  final EdgeInsets padding;

  /// Before the first item (the mobile logo and name).
  final Widget? head;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        // Never negative: a window shorter than the padding still lays out.
        final minHeight = math.max(0.0, box.maxHeight - padding.vertical);
        // The mockup shows no scrollbar; the platform one would sit over the
        // right padding on desktop.
        final behavior = ScrollConfiguration.of(context)
            .copyWith(scrollbars: false);
        return ScrollConfiguration(
          behavior: behavior,
          child: SingleChildScrollView(
            padding: padding,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: minHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ?head,
                      for (var i = 0; i < items.length; i++) ...[
                        if (startsNavGroup(items, i)) const SidebarDivider(),
                        rowBuilder(items[i]),
                      ],
                    ],
                  ),
                  tail,
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The hairline between groups, also before the tail.
class SidebarDivider extends StatelessWidget {
  const SidebarDivider({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: KSpace.x1, horizontal: KSpace.x3),
    child: Divider(height: 1),
  );
}

/// A tooltip to the right of the icon, vertically centred on it: the rail's
/// rows are stacked, and one below the icon would cover the next row. Kept off
/// the semantics tree: the row names itself. An empty [message] shows nothing.
///
/// A `Tooltip` with an empty message returns its child bare, which would move
/// the row in the tree whenever the message turns empty or not (rail change,
/// a row turning dim) and drop its keyboard focus. The child sits under a
/// `GlobalKey` so it keeps its state across that move.
class SidebarTip extends StatefulWidget {
  const SidebarTip({super.key, required this.message, required this.child});

  final String message;
  final Widget child;

  /// Space between the row and the tooltip.
  static const double gap = 8;

  @override
  State<SidebarTip> createState() => _SidebarTipState();

  /// Right of the target, centred on it, when it fits; otherwise the
  /// default below / above placement, which keeps the tooltip on screen.
  @visibleForTesting
  static Offset rightOfTarget(TooltipPositionContext context) {
    final x = context.target.dx + context.targetSize.width / 2 + gap;
    if (x + context.tooltipSize.width > context.overlaySize.width) {
      return positionDependentBox(
        size: context.overlaySize,
        childSize: context.tooltipSize,
        target: context.target,
        verticalOffset: context.targetSize.height / 2 + gap,
        preferBelow: true,
      );
    }
    final y = context.target.dy - context.tooltipSize.height / 2;
    final maxY = context.overlaySize.height - context.tooltipSize.height;
    return Offset(x, maxY.isFinite ? y.clamp(0, math.max(0, maxY)) : y);
  }
}

class _SidebarTipState extends State<SidebarTip> {
  final _childKey = GlobalKey();

  @override
  Widget build(BuildContext context) => Tooltip(
    message: widget.message,
    excludeFromSemantics: true,
    positionDelegate: SidebarTip.rightOfTarget,
    child: KeyedSubtree(key: _childKey, child: widget.child),
  );
}

/// One nav item as a sidebar row, with the bottom gap rows keep.
class SidebarNavRow extends StatelessWidget {
  const SidebarNavRow({
    super.key,
    required this.item,
    required this.selected,
    required this.expanded,
    required this.leadingInset,
    required this.onSelect,
    this.soonAsText = false,
    this.focusNode,
  });

  final NavItem item;
  final bool selected;
  final bool expanded;
  final double leadingInset;
  final ValueChanged<NavItem> onSelect;

  /// A coming-soon item says so at the end of its row (mobile) instead of in a
  /// tooltip (desktop).
  final bool soonAsText;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final label = item.label(context);
    final soon = l10n.appComingSoon;
    final enabled = !item.comingSoon;
    final tooltip = !expanded
        ? (enabled ? label : '$label · $soon')
        : (!enabled && !soonAsText ? soon : '');
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.x1),
      child: SidebarTip(
        message: tooltip,
        child: KNavRow(
          icon: item.icon,
          selectedIcon: item.selectedIcon,
          label: label,
          semanticLabel: enabled ? null : '$label, $soon',
          selected: selected,
          expanded: expanded,
          leadingInset: leadingInset,
          focusNode: focusNode,
          onTap: enabled ? () => onSelect(item) : null,
          trailing: enabled || !soonAsText
              ? null
              : Padding(
                  padding: const EdgeInsets.only(right: KSpace.x3),
                  child: Text(
                    soon,
                    style: textTheme.labelSmall?.copyWith(
                      color: scheme.onSurface.withValues(alpha: 0.38),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
