import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';

/// The controls row under the seek band: a [cluster] of transport buttons
/// centred in the row, with [start] and [end] (shuffle, repeat) each centred in
/// the space left between the row's edge and the outer icon of the cluster.
///
/// The outer buttons of the cluster carry [clusterInset] of padding around
/// their glyph, so the side spaces reach into the cluster by that much and end
/// at the glyph, not at the padding. The cluster keeps [clusterGap] between its
/// buttons. When the row is too narrow for the cluster plus both sides, the
/// whole row is laid out at its natural width and scaled down to fit, so
/// nothing overlaps and nothing overflows.
///
/// It reports no intrinsic sizes or baselines; the sides are placed at the left
/// and right, never by text direction.
///
/// Its height is the tallest of its parts (scaled with the row). Reading the
/// width to place the parts is allowed only in this package.
class KTransportRow extends MultiChildRenderObjectWidget {
  KTransportRow({
    super.key,
    required Widget start,
    required List<Widget> cluster,
    required Widget end,
    this.clusterGap = KSpace.x3,
    this.clusterInset = KSpace.x2,
  }) : assert(cluster.isNotEmpty, 'the cluster needs at least one button'),
       super(
         children: [
           start,
           Row(
             mainAxisSize: MainAxisSize.min,
             spacing: clusterGap,
             children: cluster,
           ),
           end,
         ],
       );

  /// Space between the buttons of the cluster.
  final double clusterGap;

  /// Padding around the glyph of the cluster's outer buttons.
  final double clusterInset;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTransportRow(clusterInset);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderTransportRow).clusterInset = clusterInset;
  }
}

class _SlotData extends ContainerBoxParentData<RenderBox> {}

class _RenderTransportRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SlotData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SlotData> {
  _RenderTransportRow(this._clusterInset);

  double _clusterInset;
  double get clusterInset => _clusterInset;
  set clusterInset(double value) {
    if (_clusterInset == value) return;
    _clusterInset = value;
    markNeedsLayout();
  }

  /// Scale of the laid-out row; 1 unless it is too narrow.
  double _scale = 1;

  RenderBox get _start => firstChild!;
  RenderBox get _cluster => childAfter(_start)!;
  RenderBox get _end => childAfter(_cluster)!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SlotData) {
      child.parentData = _SlotData();
    }
  }

  /// The row at its natural size: (width needed, height).
  ///
  /// A side widget sits centred between the edge and the outer glyph, so it
  /// ends [_clusterInset] short of the glyph's padding at least: the room is
  /// the cluster, both sides and twice the inset.
  Size _natural(Size start, Size cluster, Size end) => Size(
    cluster.width + 2 * _clusterInset + 2 * math.max(start.width, end.width),
    math.max(start.height, math.max(cluster.height, end.height)),
  );

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    const loose = BoxConstraints();
    final natural = _natural(
      _start.getDryLayout(loose),
      _cluster.getDryLayout(loose),
      _end.getDryLayout(loose),
    );
    final width = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : natural.width;
    final scale = _scaleFor(width, natural.width);
    return constraints.constrain(Size(width, natural.height * scale));
  }

  static double _scaleFor(double width, double needed) =>
      needed <= 0 || needed <= width ? 1 : width / needed;

  @override
  void performLayout() {
    const loose = BoxConstraints();
    _start.layout(loose, parentUsesSize: true);
    _cluster.layout(loose, parentUsesSize: true);
    _end.layout(loose, parentUsesSize: true);
    final natural = _natural(_start.size, _cluster.size, _end.size);
    final width = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : natural.width;
    _scale = _scaleFor(width, natural.width);
    size = constraints.constrain(Size(width, natural.height * _scale));
    // Laid out at the width the scale undoes, so the scaled row is `width`.
    // No width at all scales to nothing; keep the offsets finite.
    final design = _scale == 0 ? natural.width : width / _scale;
    final height = natural.height;
    final side = (design - _cluster.size.width) / 2 + _clusterInset;
    double middle(RenderBox child) => (height - child.size.height) / 2;
    (_start.parentData! as _SlotData).offset = Offset(
      (side - _start.size.width) / 2,
      middle(_start),
    );
    (_cluster.parentData! as _SlotData).offset = Offset(
      (design - _cluster.size.width) / 2,
      middle(_cluster),
    );
    (_end.parentData! as _SlotData).offset = Offset(
      design - side + (side - _end.size.width) / 2,
      middle(_end),
    );
  }

  Matrix4 get _scaleMatrix => Matrix4.diagonal3Values(_scale, _scale, 1);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_scale == 0) return;
    if (_scale == 1) {
      defaultPaint(context, offset);
      return;
    }
    context.pushTransform(needsCompositing, offset, _scaleMatrix, defaultPaint);
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final offset = (child.parentData! as _SlotData).offset;
    transform
      ..multiply(_scaleMatrix)
      ..translateByDouble(offset.dx, offset.dy, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (_scale == 1) {
      return defaultHitTestChildren(result, position: position);
    }
    return result.addWithPaintTransform(
      transform: _scaleMatrix,
      position: position,
      hitTest: (result, position) =>
          defaultHitTestChildren(result, position: position),
    );
  }
}
