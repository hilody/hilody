import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../tokens/k_layout.dart';

/// Which shell the window is big enough for. Reading the width to pick a
/// layout is allowed only here, in hilody_ui and in `shell/`.
enum FormFactor {
  mobile,
  desktop;

  static FormFactor fromWidth(double width) =>
      width >= KBreakpoints.desktop ? desktop : mobile;

  static FormFactor of(BuildContext context) =>
      fromWidth(MediaQuery.sizeOf(context).width);
}

/// A phone held sideways: Android or iOS, wider than high and lower than
/// [KBreakpoints.lowHeight]. A keyboard does not change the answer.
bool isLowLandscape(BuildContext context) {
  final platform = defaultTargetPlatform;
  if (platform != TargetPlatform.android && platform != TargetPlatform.iOS) {
    return false;
  }
  final size = MediaQuery.sizeOf(context);
  return size.height < KBreakpoints.lowHeight && size.width > size.height;
}

/// The width of the window in physical pixels: nothing in it is wider.
double kWindowPixelWidth(BuildContext context) =>
    MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context);
