import 'package:flutter/painting.dart' show BorderRadius;

import '../tokens/k_shape.dart';
import 'form_factor.dart';

/// Corners and height of every text chip and text button, decided once by the
/// shell (the window width), never by the platform or at a call site: 40 dp
/// tall with 12 dp corners on the touch shell, 32 dp with 8 dp on desktop.
abstract final class KButtonMetrics {
  static const double touchHeight = 40;
  static const double desktopHeight = 32;

  static double height(FormFactor shell) =>
      shell == FormFactor.desktop ? desktopHeight : touchHeight;

  static BorderRadius radius(FormFactor shell) =>
      shell == FormFactor.desktop ? KRadius.xs : KRadius.sm;
}
