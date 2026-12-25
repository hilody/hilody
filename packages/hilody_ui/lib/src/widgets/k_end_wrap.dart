import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// [start] and [end] on one line ([end] at the far side) while both fit at
/// their own width; otherwise [end] goes to a second line, still at the far
/// side. Neither is squeezed by the other.
class KEndWrap
    extends SlottedMultiChildRenderObjectWidget<KEndWrapSlot, RenderBox> {
  const KEndWrap({
    super.key,
    required this.start,
    required this.end,
    this.spacing = 0,
  });

  final Widget start;
  final Widget end;
  final double spacing;

  @override
  Iterable<KEndWrapSlot> get slots => KEndWrapSlot.values;

  @override
  Widget childForSlot(KEndWrapSlot slot) =>
      slot == KEndWrapSlot.start ? start : end;

  @override
  SlottedContainerRenderObjectMixin<KEndWrapSlot, RenderBox> createRenderObject(
    BuildContext context,
  ) => _RenderEndWrap(spacing, Directionality.of(context));

  @override
  void updateRenderObject(
    BuildContext context,
    SlottedContainerRenderObjectMixin<KEndWrapSlot, RenderBox> renderObject,
  ) {
    (renderObject as _RenderEndWrap)
      ..spacing = spacing
      ..direction = Directionality.of(context);
  }
}

enum KEndWrapSlot { start, end }

class _RenderEndWrap extends RenderBox
    with SlottedContainerRenderObjectMixin<KEndWrapSlot, RenderBox> {
  _RenderEndWrap(this._spacing, this._direction);

  double _spacing;
  set spacing(double value) {
    if (value == _spacing) return;
    _spacing = value;
    markNeedsLayout();
  }

  TextDirection _direction;
  set direction(TextDirection value) {
    if (value == _direction) return;
    _direction = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final start = childForSlot(KEndWrapSlot.start)!;
    final end = childForSlot(KEndWrapSlot.end)!;
    final width = constraints.maxWidth;
    final loose = BoxConstraints(maxWidth: width);
    start.layout(loose, parentUsesSize: true);
    end.layout(loose, parentUsesSize: true);
    final oneLine = start.size.width + _spacing + end.size.width <= width;
    final height = oneLine
        ? math.max(start.size.height, end.size.height)
        : start.size.height + end.size.height;
    size = constraints.constrain(Size(width, height));
    final rtl = _direction == TextDirection.rtl;
    (start.parentData! as BoxParentData).offset = Offset(
      rtl ? width - start.size.width : 0,
      oneLine ? (size.height - start.size.height) / 2 : 0,
    );
    (end.parentData! as BoxParentData).offset = Offset(
      rtl ? 0 : width - end.size.width,
      oneLine ? (size.height - end.size.height) / 2 : start.size.height,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in children) {
      context.paintChild(
        child,
        offset + (child.parentData! as BoxParentData).offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in children) {
      final hit = result.addWithPaintOffset(
        offset: (child.parentData! as BoxParentData).offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }
}
