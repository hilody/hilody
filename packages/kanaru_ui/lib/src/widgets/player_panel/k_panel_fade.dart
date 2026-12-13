import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../tokens/k_panel_feel.dart';

/// Fades [child] according to [KPanelFeel.windowOpacity] driven by [progress],
/// without rebuilding, laying out, or repainting [child] or the enclosing page
/// boundary per frame. When [progress] is null, renders [child] directly at
/// full opacity.
class KPanelFade extends StatelessWidget {
  const KPanelFade({
    super.key,
    required this.progress,
    required this.fadeInStart,
    this.fadeOutEnd = KPanelFeel.queueFadeOutEnd,
    required this.child,
  });

  final ValueListenable<double>? progress;
  final double fadeInStart;
  final double fadeOutEnd;
  final Widget child;

  /// Returns the current painted opacity if [object] belongs to a [KPanelFade],
  /// or null otherwise.
  static double? opacityOfRenderObject(RenderObject? object) {
    if (object is _RenderPanelFade) return object.opacity;
    if (object is RenderRepaintBoundary && object.child is _RenderPanelFade) {
      return (object.child! as _RenderPanelFade).opacity;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final listenable = progress;
    if (listenable == null) return child;
    return RepaintBoundary(
      child: _PanelFadeRenderObjectWidget(
        progress: listenable,
        fadeInStart: fadeInStart,
        fadeOutEnd: fadeOutEnd,
        child: RepaintBoundary(child: child),
      ),
    );
  }
}

class _PanelFadeRenderObjectWidget extends SingleChildRenderObjectWidget {
  const _PanelFadeRenderObjectWidget({
    required this.progress,
    required this.fadeInStart,
    required this.fadeOutEnd,
    required super.child,
  });

  final ValueListenable<double> progress;
  final double fadeInStart;
  final double fadeOutEnd;

  @override
  _RenderPanelFade createRenderObject(BuildContext context) =>
      _RenderPanelFade(progress, fadeInStart, fadeOutEnd);

  @override
  void updateRenderObject(BuildContext context, _RenderPanelFade renderObject) {
    renderObject
      ..progress = progress
      ..fadeInStart = fadeInStart
      ..fadeOutEnd = fadeOutEnd;
  }
}

/// Repaint boundary with a constant [alwaysNeedsCompositing] bit so crossing
/// alpha 0 or 255 never dirties the enclosing page boundary.
class _RenderPanelFade extends RenderProxyBox {
  _RenderPanelFade(this._progress, this._fadeInStart, this._fadeOutEnd) {
    _alpha = _computeAlpha();
  }

  ValueListenable<double> _progress;
  double _fadeInStart;
  double _fadeOutEnd;
  late int _alpha;

  double get opacity => _alpha / 255.0;

  set progress(ValueListenable<double> value) {
    if (_progress == value) return;
    if (attached) _progress.removeListener(_onProgress);
    _progress = value;
    if (attached) _progress.addListener(_onProgress);
    _onProgress();
  }

  set fadeInStart(double value) {
    if (_fadeInStart == value) return;
    _fadeInStart = value;
    _onProgress();
  }

  set fadeOutEnd(double value) {
    if (_fadeOutEnd == value) return;
    _fadeOutEnd = value;
    _onProgress();
  }

  int _computeAlpha() => ui.Color.getAlphaFromOpacity(
    KPanelFeel.windowOpacity(
      _progress.value,
      fadeInStart: _fadeInStart,
      fadeOutEnd: _fadeOutEnd,
    ),
  );

  void _onProgress() {
    final next = _computeAlpha();
    if (next == _alpha) return;
    _alpha = next;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(_onProgress);
    _onProgress();
  }

  @override
  void detach() {
    _progress.removeListener(_onProgress);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null || _alpha == 0) {
      layer = null;
      return;
    }
    layer = context.pushOpacity(
      offset,
      _alpha,
      super.paint,
      oldLayer: layer as OpacityLayer?,
    );
  }
}
