import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Rect of one item in the scroll view. [left] / [width] null: spans the view.
typedef KFastScrollRect = ({
  double top,
  double height,
  double? left,
  double? width,
});

/// Where one list sliver sits in its scroll view and how its rows are laid
/// out. Written by [KFastScrollTarget] (and by `KCollectionGrid`) during
/// layout, so it never notifies: readers ask when they need a value.
class KFastScrollTargetController {
  KFastScrollTargetController({this.itemCount = 0, this.pinnedExtent = 0});

  /// Rows (grid: tiles) in the sliver.
  int itemCount;

  /// Height of the pinned headers that stay on top once the list has been
  /// scrolled to it (a sticky bar's `minExtent`), so a jump puts the row right
  /// under them.
  double pinnedExtent;

  /// Scroll extent of everything before the sliver.
  double start = 0;

  /// Main-axis distance between the starts of two rows.
  double step = 0;

  /// Items per row (1 for a list).
  int columns = 1;

  /// Padding before the first row inside the sliver (a padded grid).
  double leading = 0;

  /// Grid: distance from the sliver's left edge to the first cell, the cell
  /// width and the gap between cells. [cellWidth] null: rows span the sliver.
  double crossLeading = 0;
  double? cellWidth;
  double crossSpacing = 0;

  /// Rows are known: a step was reported and there are items.
  bool get ready => step > 0 && itemCount > 0;

  int get rowCount => columns <= 0 ? 0 : (itemCount + columns - 1) ~/ columns;

  /// Reports the grid geometry (called by `KCollectionGrid` in layout).
  void report({
    required int columns,
    required double step,
    double leading = 0,
    int? itemCount,
    double crossLeading = 0,
    double? cellWidth,
    double crossSpacing = 0,
  }) {
    this.crossLeading = crossLeading;
    this.cellWidth = cellWidth;
    this.crossSpacing = crossSpacing;
    this.leading = leading;
    this.columns = math.max(1, columns);
    this.step = step;
    if (itemCount != null) this.itemCount = itemCount;
  }

  /// Cross-axis start of the cell holding local item [i] (grid only).
  double cellLeft(int i) =>
      crossLeading + (i % columns) * (cellWidth! + crossSpacing);

  /// Layout position of the top of the row holding local item [i].
  double rowTop(int i) => start + leading + (i ~/ columns) * step;
}

/// Offsets and indexes across the targets of one scroll view, in order. A
/// global index counts the items of the targets before it.
extension KFastScrollTargets on List<KFastScrollTargetController> {
  /// Items over every target that has rows.
  int get itemTotal => fold(0, (n, t) => n + t.itemCount);

  /// Scroll offset that puts the row of global item [index] right under the
  /// pinned headers, clamped to `[0, maxScrollExtent]`. Null: no rows yet.
  double? offsetOf(int index, double maxScrollExtent) {
    final hit = _locate(index);
    if (hit == null) return null;
    final raw = hit.$1.rowTop(hit.$2) - hit.$1.pinnedExtent;
    return raw.clamp(0.0, math.max(0.0, maxScrollExtent));
  }

  /// Height of the pinned headers over the row of global item [index]; null:
  /// no rows yet.
  double? pinnedExtentOf(int index) => _locate(index)?.$1.pinnedExtent;

  /// Global index of the first item of the row at the top of the viewport,
  /// below the pinned part, when the scroll offset is [pixels]. Null: no rows.
  int? indexAt(double pixels, double maxScrollExtent) {
    final p = pixels.clamp(0.0, math.max(0.0, maxScrollExtent));
    var before = 0;
    int? found;
    for (final t in this) {
      if (!t.ready) {
        before += t.itemCount; // keeps later global indexes right
        continue;
      }
      if (found == null || p + t.pinnedExtent >= t.start) {
        final y = p + t.pinnedExtent - t.start - t.leading;
        // Nearest row: a half scrolled out row counts as gone.
        final row = ((y / t.step) + 0.5).floor().clamp(0, t.rowCount - 1);
        found = before + row * t.columns;
      }
      before += t.itemCount;
    }
    return found;
  }

  /// Layout-space rect of global item [index], for the flash and the ring.
  /// Not clamped. A list row has no [KFastScrollRect.left] / `width` (it spans
  /// the view); a grid item is its cell only, not the band of its row.
  KFastScrollRect? rowRectOf(int index) {
    final hit = _locate(index);
    if (hit == null) return null;
    final t = hit.$1;
    final cw = t.cellWidth;
    if (t.columns <= 1 || cw == null) {
      return (top: t.rowTop(hit.$2), height: t.step, left: null, width: null);
    }
    return (
      top: t.rowTop(hit.$2),
      // The step includes the gap below the cell.
      height: t.step - t.crossSpacing,
      left: t.cellLeft(hit.$2),
      width: cw,
    );
  }

  /// The target holding global item [index] and the item's local index; an
  /// index past the end lands on the last item.
  (KFastScrollTargetController, int)? _locate(int index) {
    var before = 0;
    KFastScrollTargetController? last;
    for (final t in this) {
      if (index < before + t.itemCount) {
        // Rows of a target that has not been laid out yet have no place.
        return t.ready ? (t, math.max(0, index - before)) : null;
      }
      if (!t.ready) {
        before += t.itemCount;
        continue;
      }
      last = t;
      before += t.itemCount;
    }
    return last == null ? null : (last, last.itemCount - 1);
  }
}

/// Wraps a list sliver so a [KFastScrollTargetController] learns where it
/// starts. Pass [itemExtent] for a fixed-extent list; a grid reports its own
/// geometry (`KCollectionGrid.fastScrollTarget`). The sliver child is kept
/// as is: no row is rebuilt because of the wrapper.
class KFastScrollTarget extends SingleChildRenderObjectWidget {
  const KFastScrollTarget({
    super.key,
    required this.controller,
    required Widget sliver,
    this.itemCount,
    this.itemExtent,
  }) : super(child: sliver);

  final KFastScrollTargetController controller;
  final int? itemCount;
  final double? itemExtent;

  void _apply(KFastScrollTargetController c) {
    if (itemCount != null) c.itemCount = itemCount!;
    if (itemExtent != null) {
      c.step = itemExtent!;
      c.columns = 1;
      c.cellWidth = null;
    }
  }

  @override
  RenderObject createRenderObject(BuildContext context) {
    _apply(controller);
    return _RenderFastScrollTarget(controller);
  }

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    _apply(controller);
    (renderObject as _RenderFastScrollTarget).controller = controller;
  }
}

class _RenderFastScrollTarget extends RenderProxySliver {
  _RenderFastScrollTarget(this._controller);

  KFastScrollTargetController _controller;

  set controller(KFastScrollTargetController value) {
    if (identical(value, _controller)) return;
    _controller = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    // Plain write: a notify here would rebuild widgets in the middle of layout.
    _controller.start = constraints.precedingScrollExtent;
    super.performLayout();
  }
}
