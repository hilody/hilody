import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// The line being sung with the lines around it, in [limit] of height.
///
/// [sung] stands first, then, [gap] under it, the lines of [after] that end
/// within [limit]. The next one runs on past it, under [fade], which reaches
/// from the end of the last whole line to [reach]. Where all of [after] fits,
/// the lines of [before] (nearest first) fill what is left above.
class KSungStack extends StatelessWidget {
  const KSungStack({
    super.key,
    required this.limit,
    required this.reach,
    required this.gap,
    required this.sung,
    this.after = const [],
    this.before = const [],
    required this.fade,
  });

  final double limit;
  final double reach;
  final double gap;
  final Widget sung;
  final List<Widget> after;
  final List<Widget> before;
  final Widget fade;

  @override
  Widget build(BuildContext context) => _Stack(
    limit: limit,
    reach: reach,
    gap: gap,
    afterCount: after.length,
    children: [sung, ...after, ...before, fade],
  );
}

class _Stack extends MultiChildRenderObjectWidget {
  const _Stack({
    required this.limit,
    required this.reach,
    required this.gap,
    required this.afterCount,
    super.children,
  });

  final double limit;
  final double reach;
  final double gap;
  final int afterCount;

  @override
  _RenderSungStack createRenderObject(BuildContext context) =>
      _RenderSungStack(limit, reach, gap, afterCount);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSungStack renderObject,
  ) => renderObject
    ..limit = limit
    ..reach = reach
    ..gap = gap
    ..afterCount = afterCount
    ..markNeedsLayout();
}

class _LineData extends ContainerBoxParentData<RenderBox> {
  bool shown = false;
}

class _RenderSungStack extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _LineData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _LineData> {
  _RenderSungStack(this.limit, this.reach, this.gap, this.afterCount);

  double limit;
  double reach;
  double gap;
  int afterCount;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _LineData) child.parentData = _LineData();
  }

  static _LineData _data(RenderBox child) => child.parentData! as _LineData;

  static void _place(RenderBox child, double y, {bool shown = true}) {
    _data(child)
      ..offset = Offset(0, y)
      ..shown = shown;
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final boxes = <RenderBox>[];
    for (var child = firstChild; child != null; child = childAfter(child)) {
      boxes.add(child);
    }
    final line = BoxConstraints(minWidth: width, maxWidth: width);
    for (final child in boxes.take(boxes.length - 1)) {
      child.layout(line, parentUsesSize: true);
    }
    final sung = boxes.first;
    final after = boxes.sublist(1, 1 + afterCount);
    final before = boxes.sublist(1 + afterCount, boxes.length - 1);
    final fade = boxes.last;

    var end = sung.size.height + gap;
    var cut = false;
    for (final child in after) {
      if (!cut && end + child.size.height <= limit + 0.5) {
        end += child.size.height;
        _place(child, end - child.size.height);
      } else {
        // Only the first that does not fit runs on.
        _place(child, end, shown: !cut);
        cut = true;
      }
    }

    var above = 0.0;
    final fitting = <RenderBox>[];
    for (final child in before) {
      _place(child, 0, shown: false);
      if (cut || end + above + child.size.height > limit + 0.5) continue;
      above += child.size.height;
      fitting.add(child);
    }
    var y = 0.0;
    for (final child in fitting.reversed) {
      _place(child, y);
      y += child.size.height;
    }
    _place(sung, above);
    if (above > 0) {
      for (final child in after) {
        _data(child).offset += Offset(0, above);
      }
    }

    fade.layout(
      BoxConstraints.tightFor(width: width, height: math.max(0, reach - end)),
    );
    _place(fade, end, shown: cut);
    size = constraints.constrain(Size(width, limit));
  }

  void _visitShown(void Function(RenderBox child, Offset offset) visit) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (_data(child).shown) visit(child, _data(child).offset);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      _visitShown((child, at) => context.paintChild(child, offset + at));

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      _visitShown((child, _) => visitor(child));
}
