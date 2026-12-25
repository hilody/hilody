import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Layout for a child that may draw at zero size: the space around it exists
/// only when it draws something, decided by its laid-out size.

enum KLineSlot { leading, separator, text }

/// [leading], then [separator] and [text] on one line. A [leading] of zero
/// width takes no room and no separator. When less than a separator's width is
/// left after the separator, neither it nor [text] is drawn; [text] is still
/// read out. The separator is never read out.
class KLeadingLine
    extends SlottedMultiChildRenderObjectWidget<KLineSlot, RenderBox> {
  const KLeadingLine({
    super.key,
    required this.leading,
    this.separator,
    this.text,
  }) : assert((separator == null) == (text == null));

  final Widget leading;
  final Widget? separator;
  final Widget? text;

  @override
  Iterable<KLineSlot> get slots => KLineSlot.values;

  @override
  Widget? childForSlot(KLineSlot slot) => switch (slot) {
    KLineSlot.leading => leading,
    KLineSlot.separator => separator,
    KLineSlot.text => text,
  };

  @override
  SlottedContainerRenderObjectMixin<KLineSlot, RenderBox> createRenderObject(
    BuildContext context,
  ) => _RenderLeadingLine();
}

// shortcut: left to right only (the app ships en and vi); mirror the offsets
// when a right-to-left language is added.
class _RenderLeadingLine extends RenderBox
    with SlottedContainerRenderObjectMixin<KLineSlot, RenderBox> {
  bool _separated = false;
  bool _textDrawn = false;

  Iterable<RenderBox> get _painted => [
    ?childForSlot(KLineSlot.leading),
    if (_separated) ?childForSlot(KLineSlot.separator),
    if (_textDrawn) ?childForSlot(KLineSlot.text),
  ];

  @override
  bool paintsChild(RenderBox child) => _painted.contains(child);

  @override
  void performLayout() {
    Size measure(RenderBox? child, double maxWidth) {
      if (child == null) return Size.zero;
      child.layout(
        BoxConstraints(
          maxWidth: math.max(0, maxWidth),
          maxHeight: constraints.maxHeight,
        ),
        parentUsesSize: true,
      );
      return child.size;
    }

    final max = constraints.maxWidth;
    final leading = measure(childForSlot(KLineSlot.leading), max);
    final separator = measure(childForSlot(KLineSlot.separator), max);
    final wanted = leading.width > 0 && childForSlot(KLineSlot.text) != null;
    _separated = wanted && max - leading.width >= 2 * separator.width;
    _textDrawn = _separated || !wanted;
    final start = _separated ? leading.width + separator.width : 0.0;
    // Text that is not drawn is laid out over the mark, inside the line, so a
    // screen reader still gets it.
    final text = measure(childForSlot(KLineSlot.text), max - start);
    final height = [
      leading.height,
      text.height,
      if (_separated) separator.height,
    ].reduce(math.max);
    final width = _textDrawn ? start + text.width : leading.width;
    size = constraints.constrain(Size(width, height));
    void place(KLineSlot slot, double x) {
      final child = childForSlot(slot);
      if (child == null) return;
      (child.parentData! as BoxParentData).offset = Offset(
        x,
        (size.height - child.size.height) / 2,
      );
    }

    place(KLineSlot.leading, 0);
    place(KLineSlot.separator, leading.width);
    place(KLineSlot.text, start);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in _painted) {
      context.paintChild(
        child,
        offset + (child.parentData! as BoxParentData).offset,
      );
    }
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (final slot in const [KLineSlot.leading, KLineSlot.text]) {
      final child = childForSlot(slot);
      if (child != null) visitor(child);
    }
  }
}

/// [child] with [gap] above it, or nothing at all when it has no height.
class KGapWhenDrawn extends SingleChildRenderObjectWidget {
  const KGapWhenDrawn({super.key, required this.gap, required super.child});

  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGapWhenDrawn(gap);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderGapWhenDrawn).gap = gap;
}

class _RenderGapWhenDrawn extends RenderShiftedBox {
  _RenderGapWhenDrawn(this._gap) : super(null);

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(
      constraints.deflate(EdgeInsets.only(top: _gap)),
      parentUsesSize: true,
    );
    final above = child.size.height > 0 ? _gap : 0.0;
    (child.parentData! as BoxParentData).offset = Offset(0, above);
    size = constraints.constrain(
      Size(child.size.width, child.size.height + above),
    );
  }
}
