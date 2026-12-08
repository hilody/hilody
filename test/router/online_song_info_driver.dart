import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/songs/song_tile.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Axis, Scrollable, ScrollableState;

import '../support/icon_button_finders.dart';
import 'online_over_tabs_support.dart';

/// Driving Favorites and the song info from the real app's widgets.

/// The vertical scrollable that holds the song rows of Favorites.
Finder listScrollable(OverTabsRig rig) => find
    .ancestor(
      of: find.byType(SongTile).first,
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axis == Axis.vertical,
        description: 'a vertical Scrollable',
      ),
    )
    .first;

double listOffset(WidgetTester tester, OverTabsRig rig) =>
    tester.state<ScrollableState>(listScrollable(rig)).position.pixels;

/// Scrolls Favorites until [title] shows; returns the offset it ended at.
Future<double> scrollToSong(
  WidgetTester tester,
  OverTabsRig rig,
  String title,
) async {
  await tester.scrollUntilVisible(
    find.text(title),
    300,
    scrollable: listScrollable(rig),
  );
  await tester.pumpAndSettle();
  return listOffset(tester, rig);
}

Finder songTile(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(SongTile));

/// ⋮ of the row of [title], then the `›` of the menu header: the song info
/// opens over the menu.
Future<void> openInfoFromMenu(
  WidgetTester tester,
  OverTabsRig rig,
  String title, {
  bool mouse = false,
}) async {
  await tester.tap(
    find.descendant(
      of: songTile(title),
      matching: byIconButton('More options'),
    ),
    kind: mouse ? PointerDeviceKind.mouse : PointerDeviceKind.touch,
  );
  await tester.pumpAndSettle();
  await tester.tap(
    find.byIcon(KIcons.chevronRight).first,
    kind: mouse ? PointerDeviceKind.mouse : PointerDeviceKind.touch,
  );
  await tester.pumpAndSettle();
}
