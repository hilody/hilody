import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/ui/flight_source.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import 'support/bubble_support.dart';
import 'support/now_playing_route_support.dart';

/// Whether the piece's host draws [piece] (the page fading as a whole is
/// above the host).
bool _pageDraws(WidgetTester tester, FlightPiece piece) {
  final host = find.byWidgetPredicate(
    (w) => w is FlightPieceHost && w.piece == piece,
  );
  final child = find.descendant(of: host, matching: find.byType(KeyedSubtree));
  var drawn = true;
  tester.element(child.first).visitAncestorElements((a) {
    final w = a.widget;
    if (w is Opacity && w.opacity == 0) drawn = false;
    return drawn && w is! FlightPieceHost;
  });
  return drawn;
}

void main() {
  testWidgets('only the cover leaves the page while it flies: the song texts, '
      'Play and Next stay', (tester) async {
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();

    Future<void> check(String when) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        for (final piece in [
          FlightPiece.text,
          FlightPiece.play,
          FlightPiece.next,
        ]) {
          expect(_pageDraws(tester, piece), isTrue, reason: '$when $piece $i');
        }
      }
    }

    await tester.tapAt(pillBox(tester).centerLeft + const Offset(28, 0));
    await tester.pump();
    await check('opening');
    expect(find.byType(KSharedFlight), findsOneWidget);
    expect(_pageDraws(tester, FlightPiece.cover), isFalse);
    await tester.pumpAndSettle();

    final finger = await tester.startGesture(const Offset(200, 120));
    await finger.moveBy(const Offset(0, 30));
    await finger.moveBy(const Offset(0, 200));
    await check('pulled half way');
    expect(find.byType(KSharedFlight), findsOneWidget);
    await finger.moveBy(const Offset(0, -230));
    await finger.up();
    await tester.pumpAndSettle();
    expect(routePage, findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await check('closing');
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });
}
