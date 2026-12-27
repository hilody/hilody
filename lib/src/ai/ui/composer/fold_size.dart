import 'dart:ui' show lerpDouble;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';

/// Animates the height of [child] from one form to the other, its bottom edge
/// still. Only a change of [folded] moves: any other change of height is
/// immediate, and so is a form change while [animation] rests at 1.
///
/// Not `AnimatedSize`: it cannot be told to skip one change (a zero duration
/// asserts during layout).
class FoldSize extends SingleChildRenderObjectWidget {
  const FoldSize({
    super.key,
    required this.folded,
    required this.animation,
    super.child,
  });

  final bool folded;

  /// 0 → 1 while a change of form runs.
  final Animation<double> animation;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFoldSize(folded, animation);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderFoldSize).folded = folded;
}

class _RenderFoldSize extends RenderShiftedBox {
  _RenderFoldSize(this._folded, this._animation) : super(null);

  bool _folded;
  final Animation<double> _animation;

  /// The height shown when the form last changed.
  double? _from;

  set folded(bool value) {
    if (value == _folded) return;
    _folded = value;
    _from = hasSize ? size.height : null;
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _animation.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _animation.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(constraints, parentUsesSize: true);
    final to = child.size.height;
    final from = _from;
    final height = from == null
        ? to
        : lerpDouble(
            from,
            to,
            KMotion.emphasizedDecelerate.transform(_animation.value),
          )!;
    size = constraints.constrain(Size(child.size.width, height));
    (child.parentData! as BoxParentData).offset = Offset(0, size.height - to);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child!.size.height <= size.height) return super.paint(context, offset);
    context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      super.paint,
    );
  }
}
