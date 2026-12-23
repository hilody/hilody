import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A label with an optional short value.
///
/// When both fit on one line (natural widths + [spacing] <= max width) the
/// label sits at the start, the value at the end, and they share one
/// alphabetic baseline. Otherwise the value goes under the label, start
/// aligned (at the end with [valueAtEnd]), with no gap, and the label may
/// wrap. The decision rule and the
/// stacked layout are those of `OverflowBar`; only the one-line vertical
/// placement differs (baseline instead of centring each box).
class KLabelValueBar extends MultiChildRenderObjectWidget {
  KLabelValueBar({
    super.key,
    required this.spacing,
    required Widget label,
    Widget? value,
    this.valueAtEnd = false,
  }) : super(children: [label, ?value]);

  /// Least gap between label and value on one line.
  final double spacing;

  /// Keeps the value at the end when it goes under the label.
  final bool valueAtEnd;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLabelValueBar(
    spacing: spacing,
    textDirection: Directionality.of(context),
    valueAtEnd: valueAtEnd,
  );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderLabelValueBar)
      ..spacing = spacing
      ..textDirection = Directionality.of(context)
      ..valueAtEnd = valueAtEnd;
  }
}

class _ParentData extends ContainerBoxParentData<RenderBox> {}

/// Result of one layout pass: box size and the child offsets (x already
/// mirrored for RTL), plus the baseline of the row when there is one.
typedef _Plan = ({Size size, List<Offset> offsets, double? baseline});

class _RenderLabelValueBar extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ParentData> {
  _RenderLabelValueBar({
    required double spacing,
    required TextDirection textDirection,
    required bool valueAtEnd,
  }) : // Named parameters cannot initialise private fields directly.
       // ignore: prefer_initializing_formals
       _spacing = spacing,
       // ignore: prefer_initializing_formals
       _textDirection = textDirection,
       // ignore: prefer_initializing_formals
       _valueAtEnd = valueAtEnd;

  bool _valueAtEnd;
  set valueAtEnd(bool v) {
    if (v == _valueAtEnd) return;
    _valueAtEnd = v;
    markNeedsLayout();
  }

  double _spacing;
  set spacing(double v) {
    if (v == _spacing) return;
    _spacing = v;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection v) {
    if (v == _textDirection) return;
    _textDirection = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ParentData) child.parentData = _ParentData();
  }

  List<RenderBox> get _kids {
    final out = <RenderBox>[];
    for (var c = firstChild; c != null; c = childAfter(c)) {
      out.add(c);
    }
    return out;
  }

  /// Plans the layout. [layout] sizes a child under the given constraints and
  /// returns its size and alphabetic baseline (null = none).
  _Plan _plan(
    BoxConstraints constraints,
    (Size, double?) Function(RenderBox, BoxConstraints) layout,
  ) {
    final kids = _kids;
    final maxW = constraints.maxWidth;
    final loose = BoxConstraints(maxWidth: maxW);
    final label = layout(kids[0], loose);
    final value = kids.length > 1 ? layout(kids[1], loose) : null;
    final rtl = _textDirection == TextDirection.rtl;
    double startX(double width, double childW) => rtl ? width - childW : 0;

    if (value == null || label.$1.width + _spacing + value.$1.width <= maxW) {
      final width = maxW.isFinite
          ? maxW
          : label.$1.width + (value == null ? 0 : _spacing + value.$1.width);
      if (value == null) {
        return (
          size: constraints.constrain(Size(width, label.$1.height)),
          offsets: [Offset(startX(width, label.$1.width), 0)],
          baseline: label.$2,
        );
      }
      final lb = label.$2 ?? label.$1.height;
      final vb = value.$2 ?? value.$1.height;
      final above = math.max(lb, vb);
      final below = math.max(label.$1.height - lb, value.$1.height - vb);
      final vx = rtl ? 0.0 : width - value.$1.width;
      return (
        size: constraints.constrain(Size(width, above + below)),
        offsets: [
          Offset(startX(width, label.$1.width), above - lb),
          Offset(vx, above - vb),
        ],
        baseline: above,
      );
    }
    // Stacked: value under the label, no gap.
    final width = maxW.isFinite
        ? maxW
        : math.max(label.$1.width, value.$1.width);
    return (
      size: constraints.constrain(
        Size(width, label.$1.height + value.$1.height),
      ),
      offsets: [
        Offset(startX(width, label.$1.width), 0),
        Offset(
          _valueAtEnd == rtl ? 0 : width - value.$1.width,
          label.$1.height,
        ),
      ],
      baseline: label.$2,
    );
  }

  (Size, double?) _dryChild(RenderBox c, BoxConstraints k) =>
      (c.getDryLayout(k), c.getDryBaseline(k, TextBaseline.alphabetic));

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _plan(constraints, _dryChild).size;

  @override
  double? computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) => baseline == TextBaseline.alphabetic
      ? _plan(constraints, _dryChild).baseline
      : null;

  @override
  void performLayout() {
    final plan = _plan(constraints, (c, k) {
      c.layout(k, parentUsesSize: true);
      return (
        c.size,
        c.getDistanceToBaseline(TextBaseline.alphabetic, onlyReal: true),
      );
    });
    size = plan.size;
    final kids = _kids;
    for (var i = 0; i < kids.length; i++) {
      (kids[i].parentData! as _ParentData).offset = plan.offsets[i];
    }
    _baseline = plan.baseline;
  }

  double? _baseline;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      baseline == TextBaseline.alphabetic ? _baseline : null;

  @override
  double computeMinIntrinsicWidth(double height) => _kids.fold(
    0.0,
    (m, c) => math.max(m, c.getMinIntrinsicWidth(double.infinity)),
  );

  @override
  double computeMaxIntrinsicWidth(double height) {
    final kids = _kids;
    final sum = kids.fold(
      0.0,
      (s, c) => s + c.getMaxIntrinsicWidth(double.infinity),
    );
    return kids.length > 1 ? sum + _spacing : sum;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeDryLayout(BoxConstraints(maxWidth: width)).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
