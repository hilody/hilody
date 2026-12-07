import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart' show Tooltip;

import 'icon_button_finders.dart';

/// The mobile bottom bar. The only place that knows which widget it is, so a
/// change of its look touches this file and nothing else.
Finder bottomBar() => find.byType(KBottomBar);

/// The button of the bottom bar named [label].
Finder bottomBarButton(String label) => find.descendant(
  of: bottomBar(),
  matching: find.byWidgetPredicate(
    (widget) => widget is Tooltip && widget.message == label,
    description: 'bottom bar button "$label"',
  ),
);

/// Opens Settings from the mobile shell (today the header button).
Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(byIconButton('Settings'));
  await tester.pumpAndSettle();
}

/// Opens Search from the mobile shell (today a bottom bar button).
Future<void> openSearch(WidgetTester tester) async {
  await tester.tap(bottomBarButton('Search'));
  await tester.pumpAndSettle();
}

/// The buttons of the bottom bar, left to right.
Finder bottomBarButtons() =>
    find.descendant(of: bottomBar(), matching: find.byType(Tooltip));

/// The names of the bottom bar buttons, left to right.
List<String> bottomBarLabels(WidgetTester tester) => [
  for (final t in tester.widgetList<Tooltip>(bottomBarButtons())) t.message!,
];
