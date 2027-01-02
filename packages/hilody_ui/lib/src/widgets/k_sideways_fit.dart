import 'dart:math';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter/widgets.dart';

/// Lays [child] out at most as wide as the space there is, so its text wraps,
/// but never narrower than its longest words need: then it scrolls sideways,
/// by finger, trackpad or a mouse drag. For a table or other wide content in a
/// page that scrolls down.
class KSidewaysFit extends StatelessWidget {
  const KSidewaysFit({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = ScrollConfiguration.of(context);
    return LayoutBuilder(
      builder: (context, box) => ScrollConfiguration(
        behavior: base.copyWith(
          dragDevices: {...base.dragDevices, PointerDeviceKind.mouse},
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: _FitWords(width: box.maxWidth, child: child),
        ),
      ),
    );
  }
}

class _FitWords extends SingleChildRenderObjectWidget {
  const _FitWords({required this.width, required super.child});

  final double width;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFitWords(width);

  @override
  void updateRenderObject(BuildContext context, _RenderFitWords renderObject) =>
      renderObject.width = width;
}

class _RenderFitWords extends RenderProxyBox {
  _RenderFitWords(this._width);

  double _width;
  set width(double value) {
    if (value == _width) return;
    _width = value;
    markNeedsLayout();
  }

  BoxConstraints get _limits => BoxConstraints(
    maxWidth: max(_width, child!.getMinIntrinsicWidth(double.infinity)),
  );

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      child!.getDryLayout(_limits);

  @override
  void performLayout() {
    child!.layout(_limits, parentUsesSize: true);
    size = child!.size;
  }
}
