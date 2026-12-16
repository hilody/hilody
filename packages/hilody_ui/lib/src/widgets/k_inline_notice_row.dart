import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/k_space.dart';

enum KInlineNoticeSlot { icon, text, action, trailing }

/// First-line arrangement of a `KInlineNotice` that has no buttons under the
/// text: icon, message, optional icon action and optional text action.
///
/// The action sits at the end of the first line only when
/// `width(message on one line) + 12 + width(action)` fits in the width left
/// after the icon and its gap; otherwise it takes its own row under the
/// message, aligned to the end edge. Both widths are the children's real
/// intrinsic widths (text scale, font and button style included), measured
/// against the incoming constraints in the render object itself, so the widget
/// works under any parent, intrinsic-sizing ones included. Used by the notice
/// only; not exported.
class KInlineNoticeRow
    extends SlottedMultiChildRenderObjectWidget<KInlineNoticeSlot, RenderBox> {
  const KInlineNoticeRow({
    super.key,
    required this.icon,
    required this.text,
    required this.forceStacked,
    this.action,
    this.trailing,
  });

  final Widget icon;
  final Widget text;
  final Widget? action;
  final Widget? trailing;

  /// The action goes on its own row whatever the measure says (a title line,
  /// or a large text scale).
  final bool forceStacked;

  @override
  Iterable<KInlineNoticeSlot> get slots => KInlineNoticeSlot.values;

  @override
  Widget? childForSlot(KInlineNoticeSlot slot) => switch (slot) {
    KInlineNoticeSlot.icon => icon,
    KInlineNoticeSlot.text => text,
    KInlineNoticeSlot.action => action,
    KInlineNoticeSlot.trailing => trailing,
  };

  @override
  SlottedContainerRenderObjectMixin<KInlineNoticeSlot, RenderBox>
  createRenderObject(BuildContext context) =>
      RenderKInlineNoticeRow(Directionality.of(context), forceStacked);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderKInlineNoticeRow renderObject,
  ) {
    renderObject
      ..textDirection = Directionality.of(context)
      ..forceStacked = forceStacked;
  }
}

class RenderKInlineNoticeRow extends RenderBox
    with SlottedContainerRenderObjectMixin<KInlineNoticeSlot, RenderBox> {
  RenderKInlineNoticeRow(this._textDirection, this._forceStacked);

  static const double _gap = KSpace.x3;

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  bool _forceStacked;
  set forceStacked(bool value) {
    if (_forceStacked == value) return;
    _forceStacked = value;
    markNeedsLayout();
  }

  RenderBox get _icon => childForSlot(KInlineNoticeSlot.icon)!;
  RenderBox get _text => childForSlot(KInlineNoticeSlot.text)!;
  RenderBox? get _action => childForSlot(KInlineNoticeSlot.action);
  RenderBox? get _trailing => childForSlot(KInlineNoticeSlot.trailing);

  /// Plan of one layout: sizes of the parts, whether the action is stacked.
  ({
    Size size,
    bool stacked,
    Size icon,
    Size text,
    Size? action,
    Size? trailing,
  })
  _plan(
    BoxConstraints constraints,
    Size Function(RenderBox, BoxConstraints) measure,
  ) {
    final width = constraints.maxWidth;
    final icon = measure(_icon, const BoxConstraints());
    final trailingBox = _trailing;
    final trailing = trailingBox == null
        ? null
        : measure(trailingBox, const BoxConstraints());
    final actionBox = _action;
    final action = actionBox == null
        ? null
        : measure(actionBox, const BoxConstraints());
    final afterIcon = width - icon.width - _gap;
    final trailingW = trailing == null ? 0.0 : trailing.width;

    var stacked = false;
    if (action != null) {
      final oneLine = _text.getMaxIntrinsicWidth(double.infinity);
      stacked =
          _forceStacked ||
          oneLine + _gap + action.width > afterIcon - trailingW;
    }
    final textMax = stacked || action == null
        ? afterIcon - trailingW
        : afterIcon - trailingW - _gap - action.width;
    final text = measure(
      _text,
      BoxConstraints(maxWidth: textMax < 0 ? 0 : textMax),
    );
    var top = icon.height > text.height ? icon.height : text.height;
    if (trailing != null && trailing.height > top) top = trailing.height;
    final double height;
    if (action == null) {
      height = top;
    } else if (stacked) {
      height = top + action.height;
    } else {
      height = top > action.height ? top : action.height;
    }
    return (
      size: constraints.constrain(Size(width, height)),
      stacked: stacked,
      icon: icon,
      text: text,
      action: action,
      trailing: trailing,
    );
  }

  @override
  void performLayout() {
    final plan = _plan(constraints, (child, c) {
      child.layout(c, parentUsesSize: true);
      return child.size;
    });
    size = plan.size;
    final width = size.width;
    final rtl = _textDirection == TextDirection.rtl;
    // Places [child] at logical start offset [start] (mirrored for RTL).
    void place(RenderBox child, double start, double y) {
      final x = rtl ? width - start - child.size.width : start;
      (child.parentData! as BoxParentData).offset = Offset(x, y);
    }

    place(_icon, 0, 0);
    place(_text, plan.icon.width + _gap, 0);
    final trailing = _trailing;
    if (trailing != null) {
      place(trailing, width - trailing.size.width, 0);
    }
    final action = _action;
    if (action != null) {
      if (plan.stacked) {
        final top = [
          plan.icon.height,
          plan.text.height,
          plan.trailing?.height ?? 0.0,
        ].reduce((a, b) => a > b ? a : b);
        place(action, width - action.size.width, top);
      } else {
        place(action, width - action.size.width, 0);
      }
    }
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _plan(constraints, (child, c) => child.getDryLayout(c)).size;

  @override
  double computeMinIntrinsicWidth(double height) => _intrinsicWidth(height);

  @override
  double computeMaxIntrinsicWidth(double height) => _intrinsicWidth(height);

  double _intrinsicWidth(double height) {
    final action = _action;
    final trailing = _trailing;
    return _icon.getMaxIntrinsicWidth(height) +
        _gap +
        _text.getMaxIntrinsicWidth(height) +
        (trailing?.getMaxIntrinsicWidth(height) ?? 0) +
        (action == null ? 0 : _gap + action.getMaxIntrinsicWidth(height));
  }

  @override
  double computeMinIntrinsicHeight(double width) => _intrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _intrinsicHeight(width);

  double _intrinsicHeight(double width) => getDryLayout(
    BoxConstraints(maxWidth: width.isFinite ? width : double.infinity),
  ).height;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in children) {
      final offset = (child.parentData! as BoxParentData).offset;
      final hit = result.addWithPaintOffset(
        offset: offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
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
}
