import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_modal.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import '../k_modal_surface.dart';
import '../k_sheet_grip.dart';
import 'k_menu_panel.dart';
import 'k_menu_row.dart';

class MenuLevel {
  MenuLevel(this.page, {this.openerId});
  final KMenuPage page;
  final Object? openerId;
  double? lastAnchorTop;
  final panelKey = GlobalKey<KMenuPanelState>();
  final Map<Object, MenuRowFocusNode> _nodes = {};

  void attachRow(Object rowId, MenuRowFocusNode node) => _nodes[rowId] = node;

  void detachRow(Object rowId, MenuRowFocusNode node) {
    if (identical(_nodes[rowId], node)) _nodes.remove(rowId);
  }

  MenuRowFocusNode? rowNode(Object? rowId) =>
      rowId == null ? null : _nodes[rowId];

  KMenuRow? rowById(Object? rowId) {
    if (rowId == null) return null;
    for (final group in page.groups) {
      for (final row in group) {
        if (menuRowId(row) == rowId) return row;
      }
    }
    return null;
  }
}

class KMenuLayers extends StatelessWidget {
  const KMenuLayers({
    super.key,
    required this.desktop,
    required this.levels,
    required this.panel,
    required this.back,
    required this.width,
    required this.maxHeight,
  });

  static const double submenuWidth = 300;

  final bool desktop;
  final List<MenuLevel> levels;
  final IndexedWidgetBuilder panel;
  final VoidCallback back;
  final double width;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = desktop ? 0.0 : KSheetBottomInset.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    Widget layer(int i) {
      final covered = i < levels.length - 1;
      final page = ExcludeSemantics(
        excluding: covered,
        child: ExcludeFocus(
          excluding: covered,
          child: IgnorePointer(
            ignoring: !desktop && covered,
            child: panel(context, i),
          ),
        ),
      );
      if (desktop) {
        if (i == 0) {
          return Dialog(
            backgroundColor: scheme.surfaceContainerHigh,
            shape: KModal.dialogShape,
            insetPadding: const EdgeInsets.all(KSpace.x8),
            clipBehavior: Clip.antiAlias,
            child: Container(
              width: width,
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: page,
            ),
          );
        }
        return Material(
          shape: KModal.panelShape,
          clipBehavior: Clip.antiAlias,
          elevation: 4,
          color: scheme.surfaceContainerHigh,
          child: page,
        );
      }
      if (i == 0) {
        return Padding(
          padding: EdgeInsets.only(top: KSheetGrip.height, bottom: bottomInset),
          child: page,
        );
      }
      return Padding(
        padding: const EdgeInsets.only(top: KSheetGrip.height),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 1, end: 0),
          duration: reduce ? Duration.zero : KMotion.normal,
          curve: KMotion.dialogCurve,
          builder: (_, y, child) =>
              FractionalTranslation(translation: Offset(0, y), child: child),
          child: Material(
            shape: KModal.sheetShape,
            clipBehavior: Clip.antiAlias,
            elevation: 2,
            color: KModal.sheetSurface(scheme),
            child: Padding(
              padding: EdgeInsets.only(bottom: bottomInset),
              child: page,
            ),
          ),
        ),
      );
    }

    if (desktop) {
      // A list can scroll inside its own repaint boundary without otherwise
      // invalidating the placement of the submenus.
      return NotificationListener<LayoutChangedNotification>(
        onNotification: (_) {
          if (levels.length > 1) context.findRenderObject()?.markNeedsPaint();
          return false;
        },
        child: Flow.unwrapped(
          delegate: _BesideRow(
            context,
            List.of(levels),
            maxHeight,
            Directionality.of(context),
          ),
          children: [for (var i = 0; i < levels.length; i++) layer(i)],
        ),
      );
    }
    // All mobile panels participate in sizing. The tallest determines the
    // sheet height and smaller panels sit flush against its lower edge.
    // The grip sits under the scrim so the 32 % dim covers the whole sheet,
    // while the tap-to-retreat zone starts below the grip so dragging the
    // grip still dismisses the whole menu.
    return Stack(
      alignment: Alignment.bottomCenter,
      children: [
        layer(0),
        const Positioned(top: 0, left: 0, right: 0, child: KSheetGrip()),
        for (var i = 1; i < levels.length; i++) ...[
          Positioned.fill(
            child: IgnorePointer(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: reduce ? Duration.zero : KMotion.normal,
                curve: KMotion.dialogCurve,
                builder: (_, t, _) => ColoredBox(
                  color: scheme.scrim.withValues(alpha: KModalScrim.light * t),
                ),
              ),
            ),
          ),
          Positioned(
            top: KSheetGrip.height,
            left: 0,
            right: 0,
            bottom: 0,
            child: GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onTap: back,
            ),
          ),
          layer(i),
        ],
      ],
    );
  }
}

/// Flow applies each parent's transform before measuring the next opener.
/// Reading the actual panel and row after layout avoids stale centre offsets
/// when a dialog hits its height limit or the window changes direction.
class _BesideRow extends FlowDelegate {
  const _BesideRow(this.host, this.levels, this.maxHeight, this.direction);
  final BuildContext host;
  final List<MenuLevel> levels;
  final double maxHeight;
  final TextDirection direction;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      i == 0
      ? constraints
      : BoxConstraints.tightFor(width: KMenuLayers.submenuWidth)
            .copyWith(maxHeight: math.min(maxHeight, constraints.maxHeight));

  @override
  void paintChildren(FlowPaintingContext context) {
    final flow = host.findRenderObject()!;
    context.paintChild(0);
    for (var i = 1; i < context.childCount; i++) {
      final panel =
          levels[i - 1].panelKey.currentContext!.findRenderObject()!
              as RenderBox;
      final parent =
          panel.localToGlobal(Offset.zero, ancestor: flow) & panel.size;
      final node = levels[i - 1].rowNode(levels[i].openerId);
      final rowContext = node?.context;
      final row = rowContext != null && rowContext.mounted
          ? rowContext.findRenderObject() as RenderBox?
          : null;
      double? measuredTop;
      if (row != null && row.attached && row.hasSize) {
        final viewport =
            RenderAbstractViewport.maybeOf(row) as RenderBox? ?? panel;
        final clip =
            viewport.localToGlobal(Offset.zero, ancestor: flow) & viewport.size;
        final rowRect =
            row.localToGlobal(Offset.zero, ancestor: flow) & row.size;
        if (rowRect.bottom > clip.top && rowRect.top < clip.bottom) {
          measuredTop = rowRect.top;
          levels[i].lastAnchorTop = measuredTop;
        }
      }
      final top = measuredTop ?? levels[i].lastAnchorTop ?? parent.top;
      final size = context.getChildSize(i)!;
      final right = parent.right + KSpace.x2;
      final left = parent.left - KSpace.x2 - size.width;
      final fitsRight = right + size.width <= context.size.width;
      final fitsLeft = left >= 0;
      final rtl = direction == TextDirection.rtl;
      // If neither side fits, keep the whole elevated child inside the parent
      // edge. Clamping it to the window would hide an arbitrary strip of rows.
      final x = fitsRight && (!rtl || !fitsLeft)
          ? right
          : fitsLeft
          ? left
          : rtl
          ? parent.left
          : parent.right - size.width;
      final y = top.clamp(
        0.0,
        math.max<double>(0.0, context.size.height - size.height),
      );
      context.paintChild(i, transform: Matrix4.translationValues(x, y, 0));
    }
  }

  @override
  bool shouldRelayout(_BesideRow oldDelegate) =>
      maxHeight != oldDelegate.maxHeight;

  @override
  bool shouldRepaint(_BesideRow oldDelegate) => true;
}
