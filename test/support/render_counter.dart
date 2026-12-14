import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Holds layout and paint counts observed by [RenderCounter].
class RenderCounts {
  int layouts = 0;
  int paints = 0;

  void reset() {
    layouts = 0;
    paints = 0;
  }
}

/// Counts `performLayout` and `paint` calls on its subtree without altering
/// layout or painting.
class RenderCounter extends SingleChildRenderObjectWidget {
  const RenderCounter({super.key, required this.counts, required super.child});

  final RenderCounts counts;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCounterBox(counts);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) {
    (renderObject as _RenderCounterBox).counts = counts;
  }
}

class _RenderCounterBox extends RenderProxyBox {
  _RenderCounterBox(this.counts);

  RenderCounts counts;

  @override
  void performLayout() {
    counts.layouts++;
    super.performLayout();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    counts.paints++;
    super.paint(context, offset);
  }
}
