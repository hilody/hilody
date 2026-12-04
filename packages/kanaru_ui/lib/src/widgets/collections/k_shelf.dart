import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../layout/form_factor.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';
import '../k_icon_button.dart';

/// Titled row of fixed-width items that scrolls sideways. The title row ends
/// with a `›` that opens the full list ([onSeeAll]). On the desktop shell a
/// shelf of more than four items with both scroll labels also ends with `‹ ›`
/// buttons that scroll the row by 70 % of its width.
class KShelf extends StatefulWidget {
  const KShelf({
    super.key,
    required this.title,
    required this.itemCount,
    required this.itemBuilder,
    required this.itemWidth,
    required this.height,
    this.onSeeAll,
    this.seeAllLabel,
    this.scrollBackLabel,
    this.scrollForwardLabel,
    this.padding = const EdgeInsets.symmetric(horizontal: KSpace.x4),
  });

  final String title;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double itemWidth;

  /// Height of the item row (the caller includes its text scale).
  final double height;
  final VoidCallback? onSeeAll;

  /// Screen-reader text of the title row, for example "See all: Albums".
  final String? seeAllLabel;
  final EdgeInsetsGeometry padding;

  /// Tooltip and screen-reader text of the `‹` / `›` scroll buttons. They show
  /// only when both are given.
  final String? scrollBackLabel;
  final String? scrollForwardLabel;

  @override
  State<KShelf> createState() => _KShelfState();
}

class _KShelfState extends State<KShelf> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  // A press at an end clamps to the end, so it does nothing.
  void _scrollBy(int direction) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final target =
        (position.pixels + direction * 0.7 * position.viewportDimension).clamp(
          0.0,
          position.maxScrollExtent,
        );
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(
        target,
        duration: KMotion.normal,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final widget = this.widget;
    final onSeeAll = widget.onSeeAll;
    final title = widget.title;
    final arrows =
        FormFactor.of(context) == FormFactor.desktop &&
        widget.itemCount > 4 &&
        widget.scrollBackLabel != null &&
        widget.scrollForwardLabel != null;
    final scheme = Theme.of(context).colorScheme;
    final titleRow = Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        if (onSeeAll != null)
          Icon(KIcons.chevronRight, color: scheme.onSurfaceVariant),
      ],
    );
    const minRow = BoxConstraints(minHeight: KLayout.minTarget);
    Widget seeAll(Widget child) => Semantics(
      button: true,
      label: widget.seeAllLabel ?? title,
      excludeSemantics: true,
      child: InkWell(borderRadius: KRadius.sm, onTap: onSeeAll, child: child),
    );
    final header = arrows
        ? Padding(
            padding: widget.padding,
            child: ConstrainedBox(
              constraints: minRow,
              child: Row(
                children: [
                  Expanded(
                    child: onSeeAll == null ? titleRow : seeAll(titleRow),
                  ),
                  KIconButton(
                    icon: KIcons.chevronLeft,
                    size: KIconSize.sm,
                    tooltip: widget.scrollBackLabel!,
                    onPressed: () => _scrollBy(-1),
                  ),
                  KIconButton(
                    icon: KIcons.chevronRight,
                    size: KIconSize.sm,
                    tooltip: widget.scrollForwardLabel!,
                    onPressed: () => _scrollBy(1),
                  ),
                ],
              ),
            ),
          )
        : Padding(
            padding: widget.padding,
            child: ConstrainedBox(constraints: minRow, child: titleRow),
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (onSeeAll == null || arrows) header else seeAll(header),
        SizedBox(
          height: widget.height,
          child: ListView.separated(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: widget.padding,
            itemCount: widget.itemCount,
            separatorBuilder: (_, _) => const KGap(KSpace.x3),
            itemBuilder: (context, i) => SizedBox(
              width: widget.itemWidth,
              child: widget.itemBuilder(context, i),
            ),
          ),
        ),
      ],
    );
  }
}
