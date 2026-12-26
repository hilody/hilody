import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/k_motion.dart';

/// What a [KRollText] holds; [KRollRows] hands out its rows by this.
enum KRollKind { words, translation, reading, original }

/// The height of one row of rolling text of font size [size] (scaled): [ratio]
/// of it, or what a ruby annotation of size [ruby] needs above it. Whole dp:
/// the engine rounds line heights, and rows that roll must not drift.
double kRollRowHeight(double size, {double ratio = 1.3, double ruby = 0}) {
  var row = size * ratio;
  if (ruby > 0) {
    // Only about four fifths of a row are above the baseline, hence 1.25.
    row = math.max(row, math.max(42 / 22 * size, 1.3 * size + 1.25 * ruby));
  }
  return (row - 1e-6).ceilToDouble();
}

/// How far under its row's top a text of font size [size] (scaled) is drawn in
/// rows of [row], so the accents of a capital stay in the row: what reaches
/// above it, but no more than the room under the descenders. None where the row
/// is generous, as one with ruby is.
// shortcut: fitted to Nunito Bold (23 in 30 is exact). A face taller than the
// row (Inter; any at 34 in 39) still loses 2 to 4 px of the highest accent or
// the dot below; only a taller row would hold both.
double _drop(double size, double row) => math.max(
  0,
  math.min(
    (.76 * size - .48 * row).ceilToDouble(),
    (.15 * size).floorToDouble(),
  ),
);

/// The strut that holds every row of [style] at [row] (scaled by [scaler]),
/// whatever fonts the text falls back to. Give the text itself `height: 1`,
/// so a ruby cluster is no taller than its row.
StrutStyle kRollStrut(TextStyle style, double row, TextScaler scaler) =>
    StrutStyle.fromTextStyle(
      style,
      height: row / scaler.scale(style.fontSize!),
      forceStrutHeight: true,
    );

/// One text of a [KRollRows]: whole rows of height [row].
class KRollText extends ParentDataWidget<_RollData> {
  const KRollText({
    super.key,
    required this.kind,
    required this.row,
    this.size = 0,
    this.most,
    required this.sung,
    required super.child,
  });

  final KRollKind kind;
  final double row;

  /// The font size (scaled), for accents that reach above a row ([_drop]).
  final double size;

  /// Most rows it may take; null: as many as there is room for.
  final int? most;

  /// The row being sung, of the [int] rows the text has. Asked whenever
  /// [KRollRows.moves] notifies.
  final int Function(int rows) sung;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as _RollData;
    final parent = renderObject.parent! as _RenderRollRows;
    final sized = data.kind != kind || data.row != row || data.most != most;
    data
      ..kind = kind
      ..drop = _drop(size, row)
      ..row = row
      ..most = most
      ..sung = sung;
    if (sized) {
      parent.markNeedsLayout();
    } else {
      parent.retargetLater();
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => KRollRows;
}

/// Stacks [children] as a column does, within [limit]: the [KRollText]s share
/// it row by row (one of the words, one of the translation, a second of the
/// words, the reading, the original, a second of the translation, then the
/// rest), and one that has more rows than it got rolls them, a whole row at a
/// time, to keep the sung one in sight. A text with no row is left out. Any
/// other child belongs to the text after it and goes with it.
///
/// Rolling only paints: nothing is laid out again.
class KRollRows extends StatefulWidget {
  const KRollRows({
    super.key,
    required this.limit,
    this.moves,
    this.onRolls,
    required this.children,
  });

  final double limit;

  /// Notifies when the sung row of a text may have changed.
  final Listenable? moves;

  /// Told after a layout whether any text has rows out of sight, when that
  /// changes.
  final ValueChanged<bool>? onRolls;

  final List<Widget> children;

  @override
  State<KRollRows> createState() => _KRollRowsState();
}

class _KRollRowsState extends State<KRollRows>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: KMotion.lyricStep,
    value: 1,
  );

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Rows(
    limit: widget.limit,
    moves: widget.moves,
    onRolls: widget.onRolls,
    slide: _slide,
    still: MediaQuery.disableAnimationsOf(context),
    children: widget.children,
  );
}

class _Rows extends MultiChildRenderObjectWidget {
  const _Rows({
    required this.limit,
    required this.moves,
    required this.onRolls,
    required this.slide,
    required this.still,
    super.children,
  });

  final double limit;
  final Listenable? moves;
  final ValueChanged<bool>? onRolls;
  final AnimationController slide;
  final bool still;

  @override
  _RenderRollRows createRenderObject(BuildContext context) =>
      _RenderRollRows(limit, slide)
        ..moves = moves
        ..onRolls = onRolls
        ..still = still;

  @override
  void updateRenderObject(BuildContext context, _RenderRollRows renderObject) =>
      renderObject
        ..limit = limit
        ..moves = moves
        ..onRolls = onRolls
        ..still = still;
}

class _RollData extends ContainerBoxParentData<RenderBox> {
  KRollKind? kind;
  double row = 0;
  double drop = 0;
  int? most;
  int Function(int rows)? sung;

  /// Rows the text has, and rows of them in sight.
  int rows = 0;
  int shown = 0;

  /// Where the text is scrolled from and to.
  double from = 0;
  double to = 0;

  final LayerHandle<ClipRectLayer> clip = LayerHandle<ClipRectLayer>();

  @override
  void detach() {
    clip.layer = null;
    super.detach();
  }
}

/// The order in which the first rows are handed out.
const List<KRollKind> _first = [
  KRollKind.words,
  KRollKind.translation,
  KRollKind.words,
  KRollKind.reading,
  KRollKind.original,
  KRollKind.translation,
];

const List<KRollKind> _rest = [
  KRollKind.words,
  KRollKind.translation,
  KRollKind.reading,
];

/// What one child of a layout gets: its height and rows.
typedef _Share = ({double height, int rows, int shown});

class _RenderRollRows extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _RollData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _RollData> {
  _RenderRollRows(this._limit, this._slide);

  final AnimationController _slide;
  bool still = false;
  ValueChanged<bool>? onRolls;
  bool? _rolls;
  bool _placed = false;

  double _limit;
  set limit(double value) {
    if (value == _limit) return;
    _limit = value;
    markNeedsLayout();
  }

  Listenable? _moves;
  set moves(Listenable? value) {
    if (value == _moves) return;
    if (attached) {
      _moves?.removeListener(_retarget);
      value?.addListener(_retarget);
    }
    _moves = value;
    retargetLater();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _RollData) child.parentData = _RollData();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _moves?.addListener(_retarget);
    _slide.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _moves?.removeListener(_retarget);
    _slide.removeListener(markNeedsPaint);
    super.detach();
  }

  Iterable<RenderBox> get _boxes sync* {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      yield child;
    }
  }

  static _RollData _data(RenderBox child) => child.parentData! as _RollData;

  /// Lays every child out and hands out the rows of [_limit].
  List<_Share> _share(double width, ChildLayouter layoutChild) {
    final boxes = _boxes.toList();
    final heights = [
      for (final child in boxes)
        layoutChild(
          child,
          BoxConstraints(minWidth: width, maxWidth: width),
        ).height,
    ];
    final rows = [
      for (final (i, child) in boxes.indexed)
        _data(child).kind == null
            ? 0
            : math.max(1, (heights[i] / _data(child).row).round()),
    ];
    // What stands before a text and goes with it.
    final before = List<double>.filled(boxes.length, 0);
    var waiting = 0.0;
    for (final (i, child) in boxes.indexed) {
      if (_data(child).kind == null) {
        waiting += heights[i];
      } else {
        before[i] = waiting;
        waiting = 0;
      }
    }
    final shown = List<int>.filled(boxes.length, 0);
    var used = 0.0;
    bool give(KRollKind kind) {
      for (final (i, child) in boxes.indexed) {
        final data = _data(child);
        if (data.kind != kind) continue;
        if (shown[i] >= math.min(rows[i], data.most ?? rows[i])) continue;
        final cost = data.row + (shown[i] == 0 ? before[i] : 0);
        if (used + cost > _limit + 0.5) continue;
        used += cost;
        shown[i]++;
        return true;
      }
      return false;
    }

    _first.forEach(give);
    for (final kind in _rest) {
      while (give(kind)) {}
    }
    return [
      for (var i = 0; i < boxes.length; i++)
        (height: heights[i], rows: rows[i], shown: shown[i]),
    ];
  }

  /// The height taken and where each child starts; a child left out has null.
  (double, List<double?>) _stack(List<_Share> shares) {
    final boxes = _boxes.toList();
    final at = List<double?>.filled(boxes.length, null);
    var y = 0.0;
    var waiting = <int>[];
    for (final (i, child) in boxes.indexed) {
      final data = _data(child);
      if (data.kind == null) {
        waiting.add(i);
        continue;
      }
      if (shares[i].shown > 0) {
        for (final j in waiting) {
          at[j] = y;
          y += shares[j].height;
        }
        at[i] = y;
        y += shares[i].shown * data.row;
      }
      waiting = [];
    }
    return (y, at);
  }

  @override
  void performLayout() {
    final shares = _share(constraints.maxWidth, ChildLayoutHelper.layoutChild);
    final (height, at) = _stack(shares);
    var rolls = false;
    for (final (i, child) in _boxes.indexed) {
      final data = _data(child)
        ..offset = Offset(0, at[i] ?? 0)
        ..rows = shares[i].rows
        ..shown = shares[i].shown;
      if (data.kind == null) {
        data.shown = at[i] == null ? 0 : 1;
        continue;
      }
      rolls = rolls || data.shown > 0 && data.shown < data.rows;
    }
    size = constraints.constrain(Size(constraints.maxWidth, height));
    // A new layout stands where it belongs at once.
    _slide.value = 1;
    for (final child in _boxes) {
      final data = _data(child);
      data.from = data.to = _want(data);
    }
    _placed = true;
    if (rolls != _rolls) {
      _rolls = rolls;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (attached) onRolls?.call(rolls);
      });
    }
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      constraints.constrain(
        Size(
          constraints.maxWidth,
          _stack(_share(constraints.maxWidth, ChildLayoutHelper.dryLayoutChild))
              .$1,
        ),
      );

  @override
  double computeMinIntrinsicWidth(double height) => _boxes.fold(
    0,
    (width, child) => math.max(width, child.getMinIntrinsicWidth(height)),
  );

  @override
  double computeMaxIntrinsicWidth(double height) => _boxes.fold(
    0,
    (width, child) => math.max(width, child.getMaxIntrinsicWidth(height)),
  );

  /// The scroll that keeps the sung row of [data] last of two rows in sight,
  /// second to last of more.
  double _want(_RollData data) {
    final shown = data.shown;
    if (data.kind == null || shown == 0 || shown >= data.rows) return 0;
    final row = data.sung!(data.rows).clamp(0, data.rows - 1);
    final lead = shown < 2 ? 0 : math.max(1, shown - 2);
    return (row - lead).clamp(0, data.rows - shown) * data.row;
  }

  double _scroll(_RollData data) =>
      data.from +
      (data.to - data.from) * KMotion.lyricStepCurve.transform(_slide.value);

  void _retarget() {
    if (!_placed) return;
    final wants = {for (final child in _boxes) child: _want(_data(child))};
    if (wants.entries.every((e) => _data(e.key).to == e.value)) return;
    for (final MapEntry(key: child, value: want) in wants.entries) {
      final data = _data(child);
      data
        ..from = _scroll(data)
        ..to = want;
    }
    if (still) {
      _slide.value = 1;
    } else {
      _slide.forward(from: 0);
    }
    markNeedsPaint();
  }

  bool _later = false;

  /// [_retarget] from where the tree builds, where no ticker may start.
  void retargetLater() {
    if (_later || !_placed) return;
    _later = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _later = false;
      if (attached) _retarget();
    });
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // Glyphs and the soft edge of a sweep may reach past the sides.
    const bleed = 24.0;
    for (final child in _boxes) {
      final data = _data(child);
      if (data.kind == null) {
        if (data.shown > 0) context.paintChild(child, offset + data.offset);
        continue;
      }
      if (data.shown == 0) continue;
      final at = data.offset + Offset(0, data.drop - _scroll(data));
      if (data.shown >= data.rows) {
        data.clip.layer = null;
        context.paintChild(child, offset + at);
        continue;
      }
      data.clip.layer = context.pushClipRect(
        needsCompositing,
        offset,
        Rect.fromLTWH(
          -bleed,
          data.offset.dy,
          size.width + 2 * bleed,
          data.shown * data.row,
        ),
        (context, offset) => context.paintChild(child, offset + at),
        oldLayer: data.clip.layer,
      );
    }
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final data = _data(child);
    transform.translateByDouble(
      0,
      data.offset.dy + (data.kind == null ? 0 : data.drop - _scroll(data)),
      0,
      1,
    );
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (final child in _boxes) {
      if (_data(child).shown > 0) visitor(child);
    }
  }
}
