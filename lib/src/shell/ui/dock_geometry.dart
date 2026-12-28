import 'dart:math' as math;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:hilody_ui/hilody_ui.dart';

/// Gap between two blocks of the mobile dock, and the least gap between the
/// last block and the bottom edge.
const double dockGap = KSpace.x2;

/// Distance of every dock block from the left and right edges, on top of the
/// system insets.
const double dockSideMargin = KSpace.x4;

/// Room the dock leaves above itself for the page header and a two-line
/// SnackBar (56 + 83): an expanded selection panel never takes it.
const double dockRoomAbove = 56 + 83;

/// Distance from the last dock block to the bottom screen edge for a system
/// bottom inset of [systemInset].
///
/// Android and others: the inset, at least [dockGap] (0 gives 8, 24 gives 24,
/// 48 gives 48). iOS: the home indicator's inset capped at 20 (34 gives 20),
/// at least [dockGap].
double dockBottomGap(TargetPlatform platform, double systemInset) {
  final inset = platform == TargetPlatform.iOS
      ? math.min(systemInset, 20.0)
      : systemInset;
  return math.max(inset, dockGap);
}

/// Whether the dock shows the bottom bar: the width left after the left and
/// right system insets is under [KBreakpoints.compactSheet]. From there the
/// bar is gone and the mini player has the row, shared only with the
/// minimised button; every destination is reached from the sidebar.
bool dockHasBar(double width, double insetLeft, double insetRight) =>
    width - insetLeft - insetRight < KBreakpoints.compactSheet;

/// How far the bar, and the button beside it, sink in a folded dock.
double dockFoldDrop(TargetPlatform platform, double systemInset) =>
    KLayout.bottomBar + dockBottomGap(platform, systemInset);

/// Side of the round button of what is minimised.
const double dockButton = 56;
