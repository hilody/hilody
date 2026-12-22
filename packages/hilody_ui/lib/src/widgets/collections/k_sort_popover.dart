import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_modal.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import '../k_anchored_panel.dart';
import '../k_modal_close_once.dart';
import '../k_modal_esc_scope.dart';
import '../k_modal_surface.dart';
import '../selection_row.dart';
import 'k_sort_pick.dart';
import '../k_row_edges.dart';

export 'k_sort_pick.dart';

/// Share of a short screen the dropdown may take.
const double _maxHeightShare = 0.7;

/// Under this height at 100 % text, "Nâng cao…", the divider and two rows do
/// not fit: the whole panel scrolls, not the criteria alone.
const double _shortHeight = 160;

/// Sort dropdown anchored under [anchor] on both shells (never a sheet).
///
/// Content: the "Nâng cao…" row ([advancedLabel], left out when null), a
/// divider, then the criteria as compact icon rows; the criteria scroll when
/// they do not fit and "Nâng cao…" stays put (in a very low window the whole
/// panel scrolls). The width follows the content
/// ([KLayout.dropdownMinWidth] to [KLayout.dropdownMaxWidth], long names are
/// ellipsized) and the height stops at [KLayout.dropdownMaxHeight] or 70 % of
/// the screen. The criterion in use ([selected]) is tinted and bold, with no
/// tick. Resolves to [KSortPicked] (a criterion, closes), [KSortAdvanced]
/// ("Nâng cao…", closes) or null (dismissed by Esc, Back or a tap outside).
/// Opens on the root navigator so the app's shortcut guard sees it. [onRoute]
/// gets the pushed route, so a caller can remove exactly this route later.
Future<KSortPick<T>?> showKSortPopover<T>(
  BuildContext context, {
  required GlobalKey anchor,
  required List<KSortCriterion<T>> criteria,
  required T selected,
  String? advancedLabel,
  ValueChanged<Route<dynamic>>? onRoute,
  FocusNode? returnFocus,
}) {
  final box = anchor.currentContext?.findRenderObject();
  final rect = box is RenderBox && box.attached
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<KSortPick<T>>(
    context: context,
    animationStyle: KMotion.routeAnimationStyle(context),
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    // The panel position is in global coordinates; a SafeArea would shift it.
    useSafeArea: false,
    barrierColor: KModalScrim.of(
      Theme.of(context).colorScheme,
      KModalScrim.none,
    ),
    builder: (context) => KModalEscScope(
      child: KRowEdgesScope(
        edges: KRowEdges.inset,
        child: CustomSingleChildLayout(
          delegate: _PopoverLayout(rect, MediaQuery.viewPaddingOf(context)),
          child: kAnchoredPanelMaterial(
            context,
            LayoutBuilder(
              builder: (context, constraints) => IntrinsicWidth(
                child: _PopoverBody<T>(
                  criteria: criteria,
                  selected: selected,
                  advancedLabel: advancedLabel,
                  height: constraints.maxHeight,
                  short:
                      constraints.maxHeight <
                      MediaQuery.textScalerOf(context).scale(_shortHeight),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  onRoute?.call(route);
  return kReturnFocusAfter<KSortPick<T>>(navigator.push(route), returnFocus);
}

/// Under the anchor, horizontally centred on it (symmetric, so RTL needs no
/// special case), shifted inward to keep [KSpace.x4] from both screen edges;
/// above the anchor when there is no room below.
class _PopoverLayout extends SingleChildLayoutDelegate {
  _PopoverLayout(this.anchor, this.system);

  final Rect? anchor;

  /// The system bars: the panel keeps clear of them, over the usual margin.
  final EdgeInsets system;

  double get _top => math.max(KSpace.x4, system.top + KSpace.x1);
  double get _bottom => math.max(KSpace.x4, system.bottom + KSpace.x1);
  double get _left => math.max(KSpace.x4, system.left + KSpace.x1);
  double get _right => math.max(KSpace.x4, system.right + KSpace.x1);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxWidth = math.max(0.0, constraints.maxWidth - _left - _right);
    return BoxConstraints(
      minWidth: math.min(KLayout.dropdownMinWidth, maxWidth),
      maxWidth: math.min(KLayout.dropdownMaxWidth, maxWidth),
      maxHeight: math.max(
        0.0,
        math.min(
          KLayout.dropdownMaxHeight,
          math.min(
            constraints.maxHeight * _maxHeightShare,
            constraints.maxHeight - _top - _bottom,
          ),
        ),
      ),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final rect = anchor;
    if (rect == null) {
      return Offset(
        (size.width - childSize.width) / 2,
        (size.height - childSize.height) / 2,
      );
    }
    // A window smaller than the margins (being resized) must not turn a
    // clamp's bounds round.
    final left = math.min(_left, size.width / 2);
    final right = math.min(_right, size.width / 2);
    final top = math.min(_top, size.height / 2);
    final bottom = math.min(_bottom, size.height / 2);
    final maxX = math.max(left, size.width - childSize.width - right);
    final x = (rect.center.dx - childSize.width / 2).clamp(left, maxX);
    final below = rect.bottom + KSpace.x1;
    // The anchor was read at open time: the window may have shrunk since.
    final maxY = math.max(top, size.height - childSize.height - bottom);
    final y = below + childSize.height <= size.height - bottom
        ? math.max(below, top)
        : (rect.top - KSpace.x1 - childSize.height).clamp(top, maxY);
    return Offset(x.toDouble(), y.toDouble());
  }

  @override
  bool shouldRelayout(_PopoverLayout old) =>
      anchor != old.anchor || system != old.system;
}

class _PopoverBody<T> extends StatefulWidget {
  const _PopoverBody({
    required this.criteria,
    required this.selected,
    required this.advancedLabel,
    required this.height,
    required this.short,
  });

  final List<KSortCriterion<T>> criteria;
  final T selected;
  final String? advancedLabel;

  /// Room the window leaves the panel.
  final double height;
  final bool short;

  @override
  State<_PopoverBody<T>> createState() => _PopoverBodyState<T>();
}

/// Closes once: a second tap before the next frame must not pop the page.
class _PopoverBodyState<T> extends State<_PopoverBody<T>>
    with KModalCloseOnce<_PopoverBody<T>> {
  // Keep the rows, and the focus in them, when [_PopoverBody.short] flips.
  final _advancedKey = GlobalKey();
  final _rowsKey = GlobalKey();

  @override
  void didUpdateWidget(_PopoverBody<T> old) {
    super.didUpdateWidget(old);
    if (old.height == widget.height && old.short == widget.short) return;
    // A shorter window, or a new scroll view ([short] flipped), can leave the
    // focused row out of sight: bring it back.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = FocusManager.instance.primaryFocus?.context;
      if (!mounted || row == null || !row.mounted) return;
      if (row.findAncestorStateOfType<_PopoverBodyState<T>>() != this) return;
      Scrollable.ensureVisible(row, alignment: 0.5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final _PopoverBody(:criteria, :selected, :advancedLabel, :short) = widget;
    final scheme = Theme.of(context).colorScheme;
    // The chosen row takes keyboard focus; the first row when none is chosen.
    final hasSelected = criteria.any((c) => c.value == selected);
    final listPadding = EdgeInsets.only(
      top: advancedLabel == null ? KSpace.x2 : 0,
      bottom: KSpace.x2,
    );
    final rows = Column(
      key: _rowsKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < criteria.length; i++) ...[
          SelectionRow(
            dense: true,
            autofocus:
                criteria[i].value == selected ||
                (!hasSelected && advancedLabel == null && i == 0),
            leading: criteria[i].icon == null
                ? null
                : Icon(criteria[i].icon, size: KIconSize.sm),
            title: _RowText(criteria[i].label),
            selected: criteria[i].value == selected,
            onTap: () => requestModalClose(KSortPicked<T>(criteria[i].value)),
          ),
        ],
      ],
    );
    final panel = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (advancedLabel != null) ...[
          Padding(
            key: _advancedKey,
            padding: const EdgeInsets.only(top: KSpace.x2),
            child: SelectionRow(
              dense: true,
              autofocus: !hasSelected,
              leading: const Icon(KIcons.sortAdvanced, size: KIconSize.sm),
              title: _RowText(advancedLabel),
              selected: false,
              onTap: () => requestModalClose(KSortAdvanced<T>()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.x2,
              vertical: KSpace.x1,
            ),
            child: Divider(
              height: 1,
              thickness: 1,
              color: scheme.outlineVariant,
            ),
          ),
        ],
        // SingleChildScrollView (not a ListView) so the dropdown can size to
        // its content: a viewport has no intrinsic width.
        if (short)
          Padding(padding: listPadding, child: rows)
        else
          Flexible(
            child: SingleChildScrollView(padding: listPadding, child: rows),
          ),
      ],
    );
    return short ? SingleChildScrollView(child: panel) : panel;
  }
}

class _RowText extends StatelessWidget {
  const _RowText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, maxLines: 1, overflow: TextOverflow.ellipsis);
}
