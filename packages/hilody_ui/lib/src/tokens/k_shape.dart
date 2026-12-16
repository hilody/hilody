import 'package:flutter/painting.dart';

/// Corner radii by role (xxs 4 ... xl 28, full = stadium).
abstract final class KRadius {
  /// Small marks around text, such as a link's focus ring.
  static const BorderRadius xxs = BorderRadius.all(Radius.circular(4));
  static const BorderRadius xs = BorderRadius.all(Radius.circular(8));
  static const BorderRadius sm = BorderRadius.all(Radius.circular(12));
  static const BorderRadius md = BorderRadius.all(Radius.circular(16));
  static const BorderRadius lg = BorderRadius.all(Radius.circular(20));
  static const BorderRadius xl = BorderRadius.all(Radius.circular(28));

  /// Cards of the mobile dock: the mini player and the docked selection
  /// panel. The bottom bar is a stadium ([full]).
  static const BorderRadius floating = BorderRadius.all(Radius.circular(24));

  /// Large enough to read as a stadium on any control height.
  static const BorderRadius full = BorderRadius.all(Radius.circular(999));
}

/// Builds shapes from [KRadius] values so widgets never write radius literals.
abstract final class KShape {
  /// Rounded rectangle; [continuous] gives the squircle corner of large
  /// surfaces such as dialogs.
  static ShapeBorder of(
    BorderRadius radius, {
    bool continuous = false,
    BorderSide side = BorderSide.none,
  }) => continuous
      ? RoundedSuperellipseBorder(borderRadius: radius, side: side)
      : RoundedRectangleBorder(borderRadius: radius, side: side);
}
