import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show Tooltip;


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

/// Opens Settings from the mobile shell (a bottom bar button).
Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(bottomBarButton('Settings'));
  await tester.pumpAndSettle();
}

/// Opens Search from the mobile shell (the header's Search button, on a page
/// that shows it).
/// The header has no Search button while the page is empty: this switches to
/// its branch the way the button did.
Future<void> openSearch(WidgetTester tester) async {
  final shell = tester.widget<StatefulNavigationShell>(
    find.byType(StatefulNavigationShell),
  );
  shell.goBranch(
    shell.route.branches.indexWhere(
      (b) => (b.routes.first as GoRoute).path == '/search',
    ),
  );
  await tester.pumpAndSettle();
}

/// The buttons of the bottom bar, left to right.
Finder bottomBarButtons() =>
    find.descendant(of: bottomBar(), matching: find.byType(Tooltip));

/// The names of the bottom bar buttons, left to right.
List<String> bottomBarLabels(WidgetTester tester) => [
  for (final t in tester.widgetList<Tooltip>(bottomBarButtons())) t.message!,
];

/// The label of the highlighted bottom bar button, null when none is.
String? bottomBarSelectedLabel(WidgetTester tester) {
  final bar = tester.widget<KBottomBar>(bottomBar());
  final index = bar.selectedIndex;
  return index == null ? null : bar.items[index].label;
}
