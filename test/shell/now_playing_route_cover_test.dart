import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/ui/current_track_cover.dart';
import 'package:hilody/src/playback/ui/flight_source.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/cover_turn.dart';
import 'support/bubble_support.dart';
import 'support/now_playing_route_support.dart';

final _flying = find.descendant(
  of: find.byType(KSharedFlight),
  matching: find.byType(CurrentTrackCover),
);

final _pageCover = find.descendant(
  of: find.byWidgetPredicate(
    (w) => w is FlightPieceHost && w.piece == FlightPiece.cover,
  ),
  matching: find.byType(KeyedSubtree),
);

final _pillCover = find.descendant(
  of: bubblePlayer,
  matching: find.byType(CurrentTrackCover),
);

/// Whether any of [finder] is painted and on screen.
bool _drawn(WidgetTester tester, Finder finder) => finder.evaluate().any((e) {
  var drawn = true;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Opacity && w.opacity == 0) drawn = false;
    if (w is FadeTransition && w.opacity.value == 0) drawn = false;
    return drawn;
  });
  if (!drawn) return false;
  final box = e.renderObject! as RenderBox;
  final rect = box.localToGlobal(Offset.zero) & box.size;
  return rect.overlaps(Offset.zero & tester.view.physicalSize);
});

/// The covers on screen, over [frames] frames: always exactly one.
Future<void> _oneCover(WidgetTester tester, int frames, String when) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    final seen = {
      if (_drawn(tester, _flying)) 'flight',
      if (_drawn(tester, _pageCover)) 'page',
      if (_drawn(tester, _pillCover)) 'pill',
    };
    expect(seen, hasLength(1), reason: '$when, frame $i');
  }
}

final _pill = find.byType(KFloatingPill);

void main() {
  testWidgets('one cover on every frame: opening, a pull that goes back, '
      'closing', (tester) async {
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();

    await tester.tapAt(pillBox(tester).centerLeft + const Offset(28, 0));
    await _oneCover(tester, 20, 'opening');

    final finger = await tester.startGesture(const Offset(200, 120));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, 30));
      await _oneCover(tester, 2, 'pulling $i');
    }
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, -30));
      await _oneCover(tester, 2, 'pushing back $i');
    }
    await finger.up();
    await _oneCover(tester, 30, 'let go');

    await tester.binding.handlePopRoute();
    await _oneCover(tester, 30, 'closing');
    await unmountApp(tester);
  });

  testWidgets('the flying cover heads for where the page cover will rest', (
    tester,
  ) async {
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    final from = tester.getRect(_pillCover);
    await tester.tapAt(from.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final value = ModalRoute.of(tester.element(routePage))!.animation!.value;
    final mid = tester.getRect(_flying);
    await tester.pumpAndSettle();
    final rest = tester.getRect(_pageCover);

    expect(value, inExclusiveRange(0.05, 0.95));
    expect(
      mid.center.dy,
      moreOrLessEquals(Rect.lerp(from, rest, value)!.center.dy, epsilon: 1),
    );
    await unmountApp(tester);
  });

  testWidgets('a turned pill cover flies to the page from its angle', (
    tester,
  ) async {
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    setCoverTurn(tester, bubblePlayer, 2);
    await tester.tapAt(tester.getCenter(_pillCover));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final value = ModalRoute.of(tester.element(routePage))!.animation!.value;
    expect(value, inExclusiveRange(0.05, 0.35));
    expect(
      drawnTurn(tester, _flying),
      moreOrLessEquals(
        2 * math.pow(math.max(0, 1 - value / 0.4), 2).toDouble(),
        epsilon: 0.01,
      ),
    );
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });

  testWidgets('with reduced motion a pull keeps the page cover', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await tapPill(tester);
    final finger = await tester.startGesture(const Offset(200, 120));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(_flying, findsNothing);
    expect(_drawn(tester, _pageCover), isTrue);
    await finger.up();
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });

  testWidgets('after a flight the pill fades again under a menu', (
    tester,
  ) async {
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await tapPill(tester);
    await systemBack(tester);

    await tester.tap(iconButton('Chat options'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(pillHidden(tester), isTrue);
    expect(tester.widget<KFloatingPill>(_pill).instant, isFalse);
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });

  testWidgets('with reduced motion the pill is gone in the first frame of '
      'whatever opens over it', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();

    await tester.tap(iconButton('Chat options'));
    await tester.pump();
    expect(pillHidden(tester), isTrue, reason: 'a menu');
    await systemBack(tester);
    expect(pillHidden(tester), isFalse);

    await tester.tapAt(pillBox(tester).centerLeft + const Offset(28, 0));
    await tester.pump();
    expect(pillHidden(tester), isTrue, reason: 'Now Playing');
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });
}
