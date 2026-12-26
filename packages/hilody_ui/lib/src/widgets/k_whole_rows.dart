import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Stacks [children] as a column does, and shows only those that end within
/// [limit]: one that would be cut is left out, with everything under it. The
/// first is always shown, cut at the height the parent gives when it is taller,
/// [shift] of it scrolled away.
class KWholeRows extends MultiChildRenderObjectWidget {
  const KWholeRows({
    super.key,
    required this.limit,
    this.shift = 0,
    super.children,
  });

  final double limit;
  final double shift;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderWholeRows(limit, shift);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderWholeRows).update(limit, shift);
}

class _RowData extends ContainerBoxParentData<RenderBox> {
  bool shown = true;
}

class _RenderWholeRows extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _RowData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _RowData> {
  _RenderWholeRows(this._limit, this._shift);

  double _limit;
  double _shift;
  double _height = 0;

  void update(double limit, double shift) {
    if (limit != _limit) {
      _limit = limit;
      markNeedsLayout();
    }
    if (shift != _shift) {
      _shift = shift;
      markNeedsPaint();
      markNeedsSemanticsUpdate();
    }
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _RowData) child.parentData = _RowData();
  }

  @override
  void performLayout() {
    var y = 0.0;
    var full = false;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(
        BoxConstraints.tightFor(width: constraints.maxWidth),
        parentUsesSize: true,
      );
      final data = child.parentData! as _RowData;
      data.offset = Offset(0, y);
      full = full || child != firstChild && y + child.size.height > _limit;
      data.shown = !full;
      if (!full) y += child.size.height;
    }
    _height = y;
    size = constraints.constrain(Size(constraints.maxWidth, y));
  }

  void _visitShown(void Function(RenderBox child, Offset offset) visit) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as _RowData;
      if (data.shown) visit(child, data.offset - Offset(0, _shift));
    }
  }

  final LayerHandle<ClipRectLayer> _clip = LayerHandle<ClipRectLayer>();

  @override
  void paint(PaintingContext context, Offset offset) {
    void rows(PaintingContext context, Offset offset) => _visitShown(
      (child, at) => context.paintChild(child, offset + at),
    );
    if (_shift == 0 && _height <= size.height) {
      _clip.layer = null;
      rows(context, offset);
      return;
    }
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      rows,
      oldLayer: _clip.layer,
    );
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final at = (child.parentData! as _RowData).offset;
    transform.translateByDouble(at.dx, at.dy - _shift, 0, 1);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      _visitShown((child, _) => visitor(child));
}
