import 'dart:math' as math;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:kanaru_ui/kanaru_ui.dart';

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

/// Whether the dock puts the mini player and the bottom bar on one row: the
/// width left after the left and right system insets is at least
/// [KBreakpoints.compactSheet].
bool dockIsWide(double width, double insetLeft, double insetRight) =>
    width - insetLeft - insetRight >= KBreakpoints.compactSheet;

/// Least and most width of the bottom bar in the one-row layout.
const double dockBarMinWidth = 270;
const double dockBarMaxWidth = 360;

/// Room the mini player's title and artist keep before the bar takes more.
const double dockMiniTextMin = 120;

/// Width of the bottom bar in the one-row layout: as wide as possible
/// ([dockBarMaxWidth] at most) while the mini player's text area keeps
/// [dockMiniTextMin], never under [dockBarMinWidth].
///
/// [rowWidth] is the width of the row (both blocks and the [dockGap] between
/// them); [miniChromeWidth] is the mini player's width without its text area.
double dockBarWidth(double rowWidth, double miniChromeWidth) =>
    (rowWidth - dockGap - miniChromeWidth - dockMiniTextMin).clamp(
      dockBarMinWidth,
      dockBarMaxWidth,
    );
