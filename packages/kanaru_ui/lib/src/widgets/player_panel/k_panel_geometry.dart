import 'dart:ui';

import '../../tokens/k_panel_feel.dart';

/// Pure geometry for the mobile player panel between its collapsed and open bounds.
class KPanelGeometry {
  const KPanelGeometry({
    required this.window,
    this.collapsed,
    required this.radiusOpen,
    required this.radiusCollapsed,
  });

  final Size window;
  final Rect? collapsed;
  final double radiusOpen;
  final double radiusCollapsed;

  Rect get _closedRect =>
      collapsed ?? Rect.fromLTWH(0, window.height, window.width, 0);

  Rect get _openRect => Offset.zero & window;

  /// Panel bounds at [value] in 0..1.
  Rect rectAt(double value) {
    final t = value.clamp(0.0, 1.0);
    return Rect.lerp(_closedRect, _openRect, t)!;
  }

  /// Panel corner radius at [value] in 0..1.
  double radiusAt(double value) {
    final t = value.clamp(0.0, 1.0);
    return lerpDouble(radiusCollapsed, radiusOpen, t)!;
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
    assert(lowerStage == 0, 'Only step 0..1 is defined');
    return collapsed?.top ?? window.height;
  }
}
