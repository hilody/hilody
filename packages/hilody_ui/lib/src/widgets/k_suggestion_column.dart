import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The measured height of one row, shared by [KRowProbe] and
/// [KSuggestionColumn].
class KRowHeight {
  double value = 0;
}

/// Writes the height of [child] to [height]; null measures nothing.
class KRowProbe extends SingleChildRenderObjectWidget {
  const KRowProbe({super.key, required this.height, required super.child});

  final KRowHeight? height;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderProbe(height);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderProbe).height = height;
}

class _RenderProbe extends RenderProxyBox {
  _RenderProbe(this._height);

  KRowHeight? _height;

  set height(KRowHeight? value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    super.performLayout();
    _height?.value = size.height;
  }
}

/// Title, rows and button, in that order. The rows take what the other two
/// leave; when that is less than one row the button goes, then the title.
class KSuggestionColumn extends MultiChildRenderObjectWidget {
  const KSuggestionColumn({
    super.key,
    required this.rowHeight,
    required this.rowExtent,
    required this.maxRowsExtent,
    required super.children,
  });

  /// What a row really takes, known once the rows are laid out.
  final KRowHeight rowHeight;
  final double rowExtent;
  final double maxRowsExtent;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderColumn(rowHeight, rowExtent, maxRowsExtent);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderColumn).update(
        rowHeight,
        rowExtent,
        maxRowsExtent,
      );
}

class _ColumnParentData extends ContainerBoxParentData<RenderBox> {
  bool shown = true;
}

class _RenderColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ColumnParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ColumnParentData> {
  _RenderColumn(this._rowHeight, this._rowExtent, this._maxRowsExtent);

  KRowHeight _rowHeight;
  double _rowExtent;
  double _maxRowsExtent;

  void update(KRowHeight rowHeight, double rowExtent, double maxRowsExtent) {
    if (rowHeight == _rowHeight &&
        rowExtent == _rowExtent &&
        maxRowsExtent == _maxRowsExtent) {
      return;
    }
    _rowHeight = rowHeight;
    _rowExtent = rowExtent;
    _maxRowsExtent = maxRowsExtent;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ColumnParentData) {
      child.parentData = _ColumnParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final title = firstChild!;
    final rows = childAfter(title)!;
    final footer = lastChild!;
    final loose = BoxConstraints.tightFor(width: width);
    title.layout(loose, parentUsesSize: true);
    footer.layout(loose, parentUsesSize: true);
    final room = constraints.maxHeight;
    void layoutRows(double taken) => rows.layout(
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: math.max(0, math.min(_maxRowsExtent, room - taken)),
      ),
      parentUsesSize: true,
    );
    // The rows are laid out first as if all fits: only then is the height of
    // one known (large text makes it taller than the minimum).
    layoutRows(title.size.height + footer.size.height);
    final row = math.max(_rowExtent, _rowHeight.value);
    final withFooter = title.size.height + footer.size.height + row <= room;
    final withTitle = withFooter || title.size.height + row <= room;
    final titleHeight = withTitle ? title.size.height : 0.0;
    if (!withFooter) layoutRows(titleHeight);
    var y = 0.0;
    for (final (child, shown) in [
      (title, withTitle),
      (rows, true),
      (footer, withFooter),
    ]) {
      final data = child.parentData! as _ColumnParentData
        ..shown = shown
        ..offset = Offset(0, y);
      if (data.shown) y += child.size.height;
    }
    size = constraints.constrain(Size(width, y));
  }

  Iterable<RenderBox> get _shown sync* {
    for (var c = firstChild; c != null; c = childAfter(c)) {
      if ((c.parentData! as _ColumnParentData).shown) yield c;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final c in _shown) {
      context.paintChild(
        c,
        offset + (c.parentData! as _ColumnParentData).offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final c in _shown) {
      final hit = result.addWithPaintOffset(
        offset: (c.parentData! as _ColumnParentData).offset,
        position: position,
        hitTest: (result, local) => c.hitTest(result, position: local),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      _shown.forEach(visitor);
}
