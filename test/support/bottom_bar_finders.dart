import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'icon_button_finders.dart';

/// The mobile bottom bar. The only place that knows which widget it is, so a
/// change of its look touches this file and nothing else.
Finder bottomBar() => find.byType(NavigationBar);

/// The button of the bottom bar named [label].
Finder bottomBarButton(String label) => find.descendant(
  of: bottomBar(),
  matching: find.byWidgetPredicate(
    (widget) => widget is NavigationDestination && widget.label == label,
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
