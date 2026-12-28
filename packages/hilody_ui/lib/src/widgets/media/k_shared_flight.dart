import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

/// One piece that flies between two rects (a cover, a title block, a button).
class KFlightLayer {
  const KFlightLayer({
    required this.from,
    required this.to,
    this.fromVisible,
    this.toVisible,
    this.horizontalCurve,
    this.reaches,
    this.waits,
    required this.builder,
  });

  /// The piece draws past its box (it turns): it is clipped only where the
  /// visible rect cuts its top or bottom, never at the sides. Read every
  /// tick: the surface that says so may not be built when the flight is.
  final bool Function()? reaches;

  /// While true at progress `t`, a piece that only fades in at [to] is not
  /// drawn yet: its place is still taken. Ignored with reduced motion.
  final bool Function(double t)? waits;

  /// Read every tick, in the flight's own coordinates. Null when the start
  /// surface is gone: the piece fades in at [to] instead of flying.
  final Rect? Function() from;

  /// Read every tick, in the flight's own coordinates. Null when the end
  /// surface is not laid out yet: the piece stays at [from] until it appears.
  final Rect? Function() to;

  /// The visible part of the piece at [from] (e.g. clipped by a scroll
  /// viewport); null means the whole piece. An empty rect is treated as
  /// missing (fade mode).
  final Rect? Function()? fromVisible;

  /// The visible part of the piece at [to]; null means the whole piece. An
  /// empty rect is treated as missing (fade mode).
  final Rect? Function()? toVisible;

  /// Optional curve mapping progress `t` in 0..1 to horizontal center progress
  /// (null = linear `t`).
  final double Function(double t)? horizontalCurve;

  /// Builds the piece for the current [rect] and progress `t` (0 = at
  /// [from], 1 = at [to]), so sizes and looks can follow.
  final Widget Function(BuildContext context, Rect rect, double t) builder;
}

/// Shared-element flight: every layer moves from its [KFlightLayer.from] rect
/// to its [KFlightLayer.to] rect as [progress] goes 0 to 1 (and back). The
/// caller drives [progress] (an animation or any listenable value): a timed
/// animation, or a drag.
///
/// Layers fade at both ends when an end is missing, wholly out of sight, or
/// when the platform asks for reduced motion. Each layer repaints on its own.
class KSharedFlight extends StatelessWidget {
  const KSharedFlight({
    super.key,
    required this.progress,
    required this.layers,
  });

  final ValueListenable<double> progress;
  final List<KFlightLayer> layers;

  static Rect _lerpRect(KFlightLayer layer, Rect from, Rect to, double t) {
    final c = t.clamp(0.0, 1.0);
    final curve = layer.horizontalCurve;
    if (curve == null) return Rect.lerp(from, to, c)!;
    final tx = curve(c).clamp(0.0, 1.0);
    final cx = lerpDouble(from.center.dx, to.center.dx, tx)!;
    final cy = lerpDouble(from.center.dy, to.center.dy, c)!;
    final w = lerpDouble(from.width, to.width, c)!;
    final h = lerpDouble(from.height, to.height, c)!;
    return Rect.fromCenter(center: Offset(cx, cy), width: w, height: h);
  }

  /// The rect of [layer] at progress [t]; stays at `from` when `to` is not
  /// laid out yet, or `to` when `from` is missing or [fade] is set.
  static Rect? rectAt(KFlightLayer layer, double t, {bool fade = false}) {
    final from = layer.from();
    final to = layer.to();
    if (from == null && to == null) return null;
    if (from == null || fade) return to;
    if (to == null) return from;
    return _lerpRect(layer, from, to, t);
  }

  /// Opacity of [layer] at progress [t]: 1 while it flies, `t` while it fades.
  static double opacityAt(KFlightLayer layer, double t, {bool fade = false}) =>
      layer.from() == null || fade ? t.clamp(0.0, 1.0) : 1;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: progress,
      builder: (context, _) {
        final t = progress.value.clamp(0.0, 1.0);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            for (final layer in layers)
              ..._buildLayer(context, layer, t, reduced),
          ],
        );
      },
    );
  }

  List<Widget> _buildLayer(
    BuildContext context,
    KFlightLayer layer,
    double t,
    bool reduced,
  ) {
    final fromRaw = layer.from();
    final toRaw = layer.to();
    final fromVisRaw = layer.fromVisible?.call();
    final toVisRaw = layer.toVisible?.call();
    final fromEmpty = fromVisRaw != null && fromVisRaw.isEmpty;
    final toEmpty = toVisRaw != null && toVisRaw.isEmpty;

    final from = fromEmpty ? null : fromRaw;
    final to = toEmpty ? null : toRaw;
    final fromVis = fromEmpty ? null : fromVisRaw;
    final toVis = toEmpty ? null : toVisRaw;

    if (from == null && to == null) return const [];

    // Destination not laid out yet (first frame): hold the piece at its start.
    if (!reduced && from != null && toRaw == null) {
      return [
        _positioned(
          rect: from,
          visible: fromVis ?? from,
          reaches: layer.reaches?.call() ?? false,
          child: RepaintBoundary(child: layer.builder(context, from, 0)),
        ),
      ];
    }

    // Opacity zero still hit-tests. Keep the layers mounted, but never
    // let a faded-out source or destination intercept the surface below.
    if (reduced || from == null || to == null) {
      return [
        if (from != null)
          _positioned(
            rect: from,
            visible: fromVis ?? from,
            child: RepaintBoundary(
              child: IgnorePointer(
                ignoring: t == 1,
                child: Opacity(
                  opacity: 1 - t,
                  child: layer.builder(context, from, 0),
                ),
              ),
            ),
          ),
        if (to != null &&
            (reduced || from != null || !(layer.waits?.call(t) ?? false)))
          _positioned(
            rect: to,
            visible: toVis ?? to,
            child: RepaintBoundary(
              child: IgnorePointer(
                ignoring: t == 0,
                child: Opacity(
                  opacity: t,
                  child: layer.builder(context, to, 1),
                ),
              ),
            ),
          ),
      ];
    }

    // Flying mode: interpolate both bounds and visible clip rect.
    final rect = _lerpRect(layer, from, to, t);
    final vis = _lerpRect(layer, fromVis ?? from, toVis ?? to, t);
    return [
      _positioned(
        rect: rect,
        visible: vis,
        reaches: layer.reaches?.call() ?? false,
        child: RepaintBoundary(child: layer.builder(context, rect, t)),
      ),
    ];
  }

  Widget _positioned({
    required Rect rect,
    required Rect visible,
    bool reaches = false,
    required Widget child,
  }) {
    final local = visible.shift(-rect.topLeft);
    final top = local.top > 0.01;
    final bottom = local.bottom < rect.height - 0.01;
    final Rect? clip;
    if (reaches) {
      // Only where the page scrolls: the screen itself cuts the sides. Always
      // clipped, so that the piece keeps its state as a cut comes and goes.
      final reach = rect.longestSide;
      clip = Rect.fromLTRB(
        -reach,
        top ? local.top : -reach,
        rect.width + reach,
        bottom ? local.bottom : rect.height + reach,
      );
    } else {
      final sides = local.left > 0.01 || local.right < rect.width - 0.01;
      clip = sides || top || bottom ? local : null;
    }
    return Positioned.fromRect(
      rect: rect,
      child: clip == null
          ? child
          : ClipRect(clipper: _RectClipper(clip), child: child),
    );
  }
}

class _RectClipper extends CustomClipper<Rect> {
  const _RectClipper(this.rect);

  final Rect rect;

  @override
  Rect getClip(Size size) => rect;

  @override
  bool shouldReclip(_RectClipper oldClipper) => oldClipper.rect != rect;
}
