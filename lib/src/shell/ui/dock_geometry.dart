import 'dart:math' as math;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:kanaru_ui/kanaru_ui.dart';

/// Gap between two blocks of the mobile dock, and the least gap between the
/// last block and the side or bottom edges.
const double dockGap = KSpace.x2;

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
