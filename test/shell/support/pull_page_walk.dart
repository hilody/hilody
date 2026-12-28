import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../support/async_settle.dart';

/// Check the exposed route before release and its input and animation state
/// after the page has finished leaving.
Future<void> pullPageAway(
  WidgetTester t,
  Finder page,
  Finder header,
  Finder behind,
) async {
  expect(page, findsOneWidget);
  expect(behind, findsNothing);
  final finger = await t.startGesture(t.getCenter(header));
  await finger.moveBy(const Offset(0, KPanelFeel.commitDistance + 40));
  await t.pump();
  expect(t.getTopLeft(page).dy, greaterThan(0));
  expect(behind, findsOneWidget);
  final exposed = t.element(behind);
  await finger.up();
  await t.pump();
  // The way out starts at its first moving frame.
  await t.pump(const Duration(milliseconds: 16));
  await t.pump(const Duration(seconds: 1));
  await settleIo(t);
  expect(page, findsNothing);
  expect(t.element(behind), same(exposed));
  expect(TickerMode.valuesOf(exposed).enabled, isTrue);
  expect(FocusScope.of(exposed).hasFocus, isTrue);
}

Future<void> pullInfoAway(WidgetTester t, Finder behind) => pullPageAway(
  t,
  find.byType(KOverlayPageScope),
  find.text('Song info').first,
  behind,
);
