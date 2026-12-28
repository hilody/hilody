import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/ui/flight_source.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/shell/ui/mobile_player_panel_layers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'bubble_support.dart';

/// The pill, the panel and the three places a cover can be drawn.
final flightCover = find.byType(StripCover);

final pageCover = find.descendant(
  of: find.descendant(
    of: find.byType(MobileNowPlaying),
    matching: find.byWidgetPredicate(
      (w) => w is FlightPieceHost && w.piece == FlightPiece.cover,
    ),
  ),
  matching: find.byType(KeyedSubtree),
);

final pillBlock = find.descendant(
  of: bubblePlayer,
  matching: find.byType(KFloatingBlock),
);

/// Whether any of [finder] is painted.
bool drawn(Finder finder) => finder.evaluate().any((e) {
  var drawn = true;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Opacity && w.opacity == 0) drawn = false;
    if (w is FadeTransition && w.opacity.value == 0) drawn = false;
    return drawn;
  });
  return drawn;
});

Set<String> covers() => {
  if (drawn(flightCover)) 'flight',
  if (drawn(pageCover)) 'page',
  if (drawn(pillBlock)) 'pill',
};

/// Exactly one cover on each of [frames] frames.
Future<void> oneCover(WidgetTester tester, int frames, String when) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    expect(covers(), hasLength(1), reason: '$when, frame $i');
  }
}

/// The panel as it is cut now; null while it is down.
Rect? panelRect(WidgetTester tester) => _cutOf(tester, PanelSurfaceLayer);

/// What of the flying pieces can be seen: nothing is drawn outside it.
Rect? flightRect(WidgetTester tester) => _cutOf(tester, PanelFlightClip);

Rect? _cutOf(WidgetTester tester, Type cutter) {
  final layer = find.byType(cutter);
  if (layer.evaluate().isEmpty) return null;
  final clip = find
      .descendant(of: layer, matching: find.byType(ClipRRect))
      .first;
  final box = tester.renderObject<RenderBox>(clip);
  return tester
      .widget<ClipRRect>(clip)
      .clipper!
      .getClip(box.size)
      .outerRect
      .shift(box.localToGlobal(Offset.zero));
}

/// Closes with Back and returns where the panel was on its last frame.
Future<Rect> closeWithBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  var last = Rect.zero;
  for (var i = 0; i < 80; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    expect(covers(), hasLength(1), reason: 'closing, frame $i');
    final rect = panelRect(tester);
    if (rect == null) break;
    last = rect;
  }
  expect(panelRect(tester), isNull);
  return last;
}

/// The settle stops within a dp of its end.
Matcher nearRect(Rect rect) => rectMoreOrLessEquals(rect, epsilon: 3);

Future<void> tapCover(WidgetTester tester) =>
    tester.tapAt(pillBox(tester).center);
