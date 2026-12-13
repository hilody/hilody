import 'package:flutter/physics.dart';

import 'k_motion.dart';

/// Every number of how the player panel and pull-down pages feel.
/// Tuned on the phone; tests read these, never copies.
abstract final class KPanelFeel {
  /// A slow release commits past this, in every direction. From queueSheetCloseDistance.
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
}
