import 'dart:ui';

import '../media/k_queue_strip.dart';
import '../../tokens/k_panel_feel.dart';

/// Pure geometry for the mobile player panel between its collapsed and open bounds.
class KPanelGeometry {
  const KPanelGeometry({
    required this.window,
    this.collapsed,
    this.topInset = 0,
    required this.radiusOpen,
    required this.radiusCollapsed,
  });

  final Size window;
  final double topInset;
  double get stripHeight =>
      KQueueStripGeometry(width: window.width, topInset: topInset).height;
  double sheetTopAt(double value) =>
      window.height - dpPerStep(1) * (value - 1).clamp(0.0, 1.0);
  final Rect? collapsed;
  final double radiusOpen;
  final double radiusCollapsed;

  Rect get _closedRect =>
      collapsed ?? Rect.fromLTWH(0, window.height, window.width, 0);

  Rect get _openRect => Offset.zero & window;

  /// Progress of side-margin and corner-radius collapse: 0 until
  /// [KPanelFeel.cardEdgeCollapseStart], then linear to 1 at v = 1.
  static double _edgeProgress(double value) {
    final t = value.clamp(0.0, 1.0);
    const start = KPanelFeel.cardEdgeCollapseStart;
    if (t <= start) return 0.0;
    return ((t - start) / (1.0 - start)).clamp(0.0, 1.0);
  }

  /// Panel bounds at [value] in 0..1. Top and bottom follow [value] linearly;
  /// side margins stay unchanged until [KPanelFeel.cardEdgeCollapseStart].
  Rect rectAt(double value) {
    final t = value.clamp(0.0, 1.0);
    final edge = _edgeProgress(value);
    final closed = _closedRect;
    final open = _openRect;
    return Rect.fromLTRB(
      lerpDouble(closed.left, open.left, edge)!,
      lerpDouble(closed.top, open.top, t)!,
      lerpDouble(closed.right, open.right, edge)!,
      lerpDouble(closed.bottom, open.bottom, t)!,
    );
  }

  /// Panel corner radius at [value] in 0..1. Unchanged until
  /// [KPanelFeel.cardEdgeCollapseStart], then collapses to [radiusOpen].
  double radiusAt(double value) {
    return lerpDouble(radiusCollapsed, radiusOpen, _edgeProgress(value))!;
  }

  /// Opacity of the solid ground veil over the page: 1 at 0, 0 from
  /// [KPanelFeel.pageFadedInAt] onwards.
  double veilAlphaAt(double value) {
    final t = (value / KPanelFeel.pageFadedInAt).clamp(0.0, 1.0);
    return 1.0 - t;
  }

  /// Distance in logical pixels that the panel's top edge travels across the
  /// step starting at [lowerStage].
  double dpPerStep(int lowerStage) {
    if (lowerStage == 1) return window.height - stripHeight;
    return collapsed?.top ?? window.height;
  }
}
