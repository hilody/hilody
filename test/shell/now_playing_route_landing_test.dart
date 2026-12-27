import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/playback/ui/flight_source.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../screens/now_playing/mobile/support/now_playing_cover_pixels.dart';
import '../support/async_settle.dart';
import 'support/bubble_support.dart';
import 'support/now_playing_route_support.dart';

const _red = Color(0xFFFF0000);

final _pageCover = find.descendant(
  of: find.byWidgetPredicate(
    (w) => w is FlightPieceHost && w.piece == FlightPiece.cover,
  ),
  matching: find.byType(TrackCover),
);

/// The pictures under [of] that are decoded.
int _decoded(WidgetTester tester, Finder of) => tester
    .widgetList<RawImage>(
      find.descendant(of: of, matching: find.byType(RawImage)),
    )
    .where((i) => i.image != null)
    .length;

/// The colour on screen in the middle of the page's cover.
Future<Color> _seen(WidgetTester tester) async =>
    (await windowPixels(tester, [tester.getCenter(_pageCover.first)])).single;

/// The chat page with the pill's picture read, as the pill has been on screen.
Future<void> _pumpChat(WidgetTester tester) async {
  String? key;
  final c = await pumpRouteApp(tester, coverKey: () => key);
  key = await writePlainCover(tester, c.read(appPathsProvider).cacheDir, _red);
  c.invalidate(trackInfoProvider);
  openChatPage(c.read(routerProvider));
  await tester.pumpAndSettle();
  await pumpUntil(
    tester,
    () => _decoded(tester, bubblePlayer) > 0,
    what: 'the pill cover',
  );
  await tester.pumpAndSettle();
}

/// The page's own picture arrives late: nothing reads it from disk until the
/// test lets time pass for real. The cover is the song's all along.
Future<void> _staysDrawn(WidgetTester tester) async {
  expect(await _seen(tester), _red, reason: 'before the full picture');
  await pumpUntil(
    tester,
    () => _decoded(tester, _pageCover) > 1,
    what: 'the full picture',
  );
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    expect(await _seen(tester), _red, reason: 'as it arrives, frame $i');
  }
}

void main() {
  testWidgets('the cover lands drawn, not on an empty box', (tester) async {
    await _pumpChat(tester);
    await tester.tapAt(pillBox(tester).centerLeft + const Offset(28, 0));
    await tester.pump();
    while (find.byType(KSharedFlight).evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    await _staysDrawn(tester);
    await unmountApp(tester);
  });

  testWidgets('with reduced motion the cover is drawn as the page opens', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpChat(tester);
    await tester.tapAt(pillBox(tester).centerLeft + const Offset(28, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    await _staysDrawn(tester);
    await unmountApp(tester);
  });
}
