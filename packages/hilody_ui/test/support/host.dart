import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Light, dark and 150 % text: every widget is checked in all three.
const hostVariants = <(String, Brightness, double)>[
  ('light', Brightness.light, 1.0),
  ('dark', Brightness.dark, 1.0),
  ('text 150%', Brightness.light, 1.5),
];

Widget host(
  Widget child, {
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  bool reduceMotion = false,
  bool boldText = false,
}) {
  // Above the Navigator, so dialogs, sheets and other routes inherit it.
  return MaterialApp(
    theme: buildHilodyTheme(brightness: brightness),
    builder: (context, app) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
        disableAnimations: reduceMotion,
        boldText: boldText,
      ),
      child: KButtonStyleScope(child: app!),
    ),
    home: Scaffold(body: child),
  );
}

/// Sets a logical window size for the test and restores it afterwards.
void useWindow(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
