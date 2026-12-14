import 'package:flutter/physics.dart';

import 'k_motion.dart';

/// Every number of how the player panel and pull-down pages feel.
/// Tuned on the phone; tests read these, never copies.
abstract final class KPanelFeel {
  /// A slow release commits past this, in every direction. From the original queue pull threshold.
  static const double commitDistance = 100;

  /// A flick commits at any distance and wins over the distance. From miniDropFling (0.5 px/ms).
  static const double commitFling = 500; // dp per second

  /// Open and close: arrives in about 300 ms; the settle stops on arrival, so it never passes the target.
  static final SpringDescription openClose = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 200,
    ratio: 0.8,
  );

  /// Now Playing <-> queue.
  static SpringDescription get queue => KSpring.snappy;

  /// Largest dip of the card on landing; less than the dock gap (8).
  static const double landingDip = 6;

  /// The card's dip: critically damped (ratio 1), so it comes back without bouncing.
  static SpringDescription get landing => KSpring.gentle;

  /// Panel value at which Now Playing has faded in fully over the veil.
  static const double pageFadedInAt = 0.6;

  /// A settle has arrived within this many dp of its target.
  static const double arriveTolerance = 1;

  /// Maximum black dim behind a moving page. Starting value to tune on the phone.
  static const double pageDimMax = 0.25;

  /// Matches KRadius.xl on the app's sheets.
  static const double pageCornerMax = 28;

  /// Panel value where the Now Playing seek bar begins fading in (0.75..1). Starting value to tune on the phone.
  static const double seekFadeInStart = 0.75;

  /// Panel value where the row of four tiles begins fading in (0.80..1). Starting value to tune on the phone.
  static const double tilesFadeInStart = 0.80;

  /// Panel value where heart, time labels and lyric line begin fading in (0.90..1). Starting value to tune on the phone.
  static const double detailFadeInStart = 0.90;

  /// Panel value where Now Playing controls finish fading out into the queue (1..1.25). Starting value to tune on the phone.
  static const double queueFadeOutEnd = 1.25;

  /// Clear the line before the title crosses it (from the effects check 14/12).
  static const double queueLyricFadeOutEnd = 1.08;

  /// Panel value where time labels finish fading out into the queue (1..1.10). Starting value to tune on the phone.
  static const double queueTimeFadeOutEnd = 1.10;

  /// Panel value until which mini card side margins and rounded corners stay unchanged (collapse over 0.90..1). Starting value to tune on the phone.
  static const double cardEdgeCollapseStart = 0.90;

  /// Scale of the page behind at panel value 1 (scales 1.0 -> 0.95 over 0..1). Starting value to tune on the phone.
  static const double pageBehindMinScale = 0.95;

  /// Eased-in horizontal progress (t^2) for Play and Next so they clear the growing cover first. Starting value to tune on the phone.
  static double controlsHorizontalProgress(double t) {
    final c = t.clamp(0.0, 1.0);
    return c * c;
  }

  /// Opacity for a Now Playing element that fades in over [fadeInStart]..1 and
  /// fades out over 1..[fadeOutEnd] in the queue stage.
  static double windowOpacity(
    double value, {
    required double fadeInStart,
    double fadeOutEnd = queueFadeOutEnd,
  }) {
    if (value <= 1.0) {
      final span = 1.0 - fadeInStart;
      if (span <= 0) return value >= 1.0 ? 1.0 : 0.0;
      return ((value - fadeInStart) / span).clamp(0.0, 1.0);
    }
    final span = fadeOutEnd - 1.0;
    if (span <= 0) return 0.0;
    return (1.0 - (value - 1.0) / span).clamp(0.0, 1.0);
  }
}
