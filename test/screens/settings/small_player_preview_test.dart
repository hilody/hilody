import 'package:flutter/rendering.dart'
    show RenderAnimatedOpacity, RenderObject;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/ui/transport_buttons.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../shell/support/bubble_support.dart';

/// The whole app on the page, the pill over it.
Future<void> _open(WidgetTester tester, {int hideAfter = 0}) async {
  final c = await pumpBubbleApp(
    tester,
    height: 1200,
    hideAfter: hideAfter,
    place: 0,
  );
  c.read(routerProvider).go(SettingsPaths.smallPlayer);
  await tester.pumpAndSettle();
}

/// The opacity the pill is drawn with.
double _seen(WidgetTester tester) {
  var opacity = 1.0;
  RenderObject? node = tester.renderObject(
    find
        .descendant(of: bubblePlayer, matching: find.byType(RepaintBoundary))
        .first,
  );
  while (node != null) {
    if (node case final RenderAnimatedOpacity o) opacity *= o.opacity.value;
    node = node.parent;
  }
  return opacity;
}

/// Whether half the cover is past the right edge of the 400 wide screen.
bool _tucked(WidgetTester tester) => pillBox(tester).right > 400;

Finder _segment(String name) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == name);

Finder _slider(int index) => find.byType(KSlider).at(index);

void main() {
  testWidgets('dragging the fade tucks the real pill and fades it under the '
      'finger', (tester) async {
    await _open(tester);
    expect(_tucked(tester), isFalse);
    expect(_seen(tester), 1);
    final gesture = await tester.startGesture(tester.getCenter(_slider(1)));
    // The first move only starts the drag.
    await gesture.moveBy(const Offset(30, 0));
    await gesture.moveBy(const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(_tucked(tester), isTrue);
    expect(_seen(tester), closeTo(0.2, 0.001));
    await gesture.moveBy(const Offset(-800, 0));
    await tester.pumpAndSettle();
    expect(_seen(tester), 1);
    await gesture.moveBy(const Offset(800, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_seen(tester), closeTo(0.2, 0.001), reason: 'stored now');
  });

  testWidgets('leaving the page mid-drag gives the pill its stored fade back', (
    tester,
  ) async {
    final c = await pumpBubbleApp(tester, height: 1200, hideAfter: 0, place: 0);
    c.read(routerProvider).go(SettingsPaths.smallPlayer);
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(tester.getCenter(_slider(1)));
    await gesture.moveBy(const Offset(30, 0));
    await gesture.moveBy(const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(_seen(tester), closeTo(0.2, 0.001));
    c.read(routerProvider).go(SettingsPaths.appearance);
    await tester.pumpAndSettle();
    expect(_seen(tester), closeTo(0.6, 0.001));
    await gesture.up();
  });

  testWidgets('a new delay brings a tucked pill back and counts it anew', (
    tester,
  ) async {
    await _open(tester, hideAfter: 2);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(_tucked(tester), isTrue);
    final slider = tester.getRect(_slider(0));
    final gesture = await tester.startGesture(slider.center);
    await gesture.moveBy(const Offset(30, 0));
    // Five of the seven gaps up from 2 seconds: 10 seconds.
    await gesture.moveBy(Offset((slider.width - 20) * 5 / 7, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('10 seconds'), findsOneWidget);
    expect(_tucked(tester), isFalse);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(_tucked(tester), isFalse);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(_tucked(tester), isTrue);
  });

  testWidgets('the buttons chosen here are the pill\'s', (tester) async {
    await _open(tester);
    expect(find.byType(NextButton), findsNothing);
    await tester.tap(_segment('Previous, play, next, close'));
    await tester.pumpAndSettle();
    expect(find.byType(NextButton), findsOneWidget);
    expect(find.byType(PreviousButton), findsOneWidget);
  });
}
