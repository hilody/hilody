import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Keep the page instance fixed while the player covers or reveals it.
class TickerCover extends ValueNotifier<bool> {
  TickerCover() : super(true) {
    addTearDown(dispose);
  }

  Widget wrap(Widget page) => ValueListenableBuilder<bool>(
    valueListenable: this,
    child: page,
    builder: (_, enabled, child) => TickerMode(enabled: enabled, child: child!),
  );
}

Future<void> expectNoRowBuilds(
  WidgetTester tester, {
  required Type row,
  required VoidCallback change,
  Type? host,
}) async {
  expect(find.byType(row), findsWidgets);
  if (host != null) expect(find.byType(host), findsOneWidget);
  final previous = debugOnRebuildDirtyWidget;
  var rows = 0;
  var hosts = 0;
  try {
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget.runtimeType == row) rows++;
      if (element.widget.runtimeType == host) hosts++;
      previous?.call(element, builtOnce);
    };
    change();
    await tester.pump();
    expect(rows, 0, reason: '$row builds');
    expect(hosts, 0, reason: '$host builds');
  } finally {
    debugOnRebuildDirtyWidget = previous;
  }
}
