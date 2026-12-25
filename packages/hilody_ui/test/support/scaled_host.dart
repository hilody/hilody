import 'package:material_ui/material_ui.dart';

import 'host.dart';

/// `host()` under the name its callers use.
Widget scaledHost(
  Widget child, {
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  bool reduceMotion = false,
}) => host(
  child,
  brightness: brightness,
  textScale: textScale,
  reduceMotion: reduceMotion,
);
