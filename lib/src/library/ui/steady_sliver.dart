import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// A sliver that keeps what is below it where it is when its length changes
/// together with [content] and the list is scrolled.
class SteadySliver extends SingleChildRenderObjectWidget {
  const SteadySliver({
    super.key,
    required this.content,
    this.growsAtEnd = false,
    super.child,
  });

  final String content;

  /// Rows only come and go at its end: while what stays of it still reaches
  /// the top of the view, nothing has to be made up for.
  final bool growsAtEnd;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSteadySliver(content, growsAtEnd);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderSteadySliver).content = content;
}

class _RenderSteadySliver extends RenderProxySliver {
  _RenderSteadySliver(this._content, this._growsAtEnd);

  final bool _growsAtEnd;
  String _content;
  bool _changed = false;
  double? _extent;

  set content(String value) {
    if (value == _content) return;
    _content = value;
    _changed = true;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    super.performLayout();
    final extent = geometry!.scrollExtent;
    final last = _extent;
    _extent = extent;
    final scrolled = constraints.scrollOffset;
    if (!_changed) return;
    _changed = false;
    if (last == null || last == extent || scrolled <= 0) return;
    if (_growsAtEnd && scrolled < math.min(last, extent)) return;
    geometry = SliverGeometry(
      scrollOffsetCorrection: math.max(extent - last, -scrolled),
    );
  }
}
