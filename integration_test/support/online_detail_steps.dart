import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/ui/menus/more_button.dart';
import 'package:hilody/src/online/ui/detail/online_artist_page.dart';
import 'package:hilody/src/online/ui/detail/detail_hero_actions.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'online_search_shots.dart';

export 'online_search_shots.dart';

/// The Vietnamese strings the self-check taps and reads.
final l10n = lookupAppLocalizations(const Locale('vi'));

/// Pumps real time in small steps: a retry countdown ticks forever, so the
/// page never "settles".
Future<void> pumpFor(WidgetTester tester, [int ms = 600]) async {
  for (var spent = 0; spent < ms; spent += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Pumps until [finder] finds something or [timeout] passes.
Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final stop = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(stop)) {
      throw TestFailure('did not find $finder within $timeout');
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A screenshot named `<shell>/detail-<name>-<light|dark>.png`.
class DetailShots {
  DetailShots(this.tester, this.shell, this.brightness);

  final WidgetTester tester;
  final ShotShell shell;
  final Brightness brightness;

  bool get desktop => shell.name == 'desktop';

  Future<void> call(String name) =>
      saveShot(tester, shell, brightness, 'detail-$name', chunk: 900);
}

/// The icon button whose tooltip is [tip]: a `KIconButton` or the Material
/// `IconButton` of the play and shuffle pair.
Finder iconTip(String tip) => find.byWidgetPredicate(
  (w) =>
      (w is KIconButton && w.tooltip == tip) ||
      (w is IconButton && w.tooltip == tip),
);

/// Opens the ⋮ of the page's hero (the rows have their own).
Future<void> openPageMenu(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(DetailHeroActions),
      matching: find.byType(LibraryMoreButton),
    ),
  );
  await pumpFor(tester, 600);
}

Finder get songRows => find.byType(OnlineCardRow);

/// Opens the menu of [target] the way the shell does: right click on the
/// desktop, long press on the phone.
Future<void> openContextMenu(
  WidgetTester tester,
  DetailShots shot,
  Finder target,
) async {
  await tester.ensureVisible(target);
  await tester.pump();
  if (shot.desktop) {
    await tester.tap(target, buttons: kSecondaryButton);
  } else {
    await tester.longPress(target);
  }
  await pumpFor(tester, 500);
}

/// Closes a menu or dialog whose content [marker] finds: Esc, then a pop of
/// the root route when it stayed.
Future<void> closeOverlay(WidgetTester tester, Finder marker) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await pumpFor(tester, 400);
  if (marker.evaluate().isNotEmpty) {
    await tester.state<NavigatorState>(find.byType(Navigator).first).maybePop();
    await pumpFor(tester, 400);
  }
}

/// The vertical list of the page on top.
Finder get pageScroll => find
    .byWidgetPredicate(
      (w) => w is CustomScrollView && w.scrollDirection == Axis.vertical,
    )
    .last;

Future<void> scrollPage(WidgetTester tester, double dy) async {
  await tester.fling(pageScroll, Offset(0, dy), 3000, warnIfMissed: false);
  await pumpFor(tester, 500);
}

/// Opens the ⋮ of the song row [row], chooses "Đi tới nghệ sĩ: [artist]"
/// and returns once the artist page shows its hero and rows. Returns the hero
/// title, or null when none appeared within [timeout].
Future<String?> goToArtistFromRowMenu(
  WidgetTester tester,
  Finder row,
  String artist, {
  Duration timeout = const Duration(seconds: 60),
}) async {
  final more = find.descendant(of: row, matching: find.byType(KMoreButton));
  await tester.ensureVisible(more);
  await tester.pump();
  await tester.tap(more);
  await pumpFor(tester, 600);
  final direct = find.text(l10n.libraryMenuGoArtist);
  if (direct.evaluate().isNotEmpty) {
    await tester.tap(direct);
  } else {
    await tester.tap(find.text(l10n.libraryMenuGoTo));
    await pumpFor(tester, 400);
    await tester.tap(find.text(artist).last);
  }
  final page = find.byType(OnlineArtistPage);
  final hero = find.descendant(of: page, matching: find.byType(KDetailHero));
  final artistRows = find.descendant(of: page, matching: songRows);
  final stop = DateTime.now().add(timeout);
  // The album page's own hero is gone once the artist page replaces it.
  await pumpFor(tester, 600);
  while (DateTime.now().isBefore(stop)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (hero.evaluate().isNotEmpty && artistRows.evaluate().isNotEmpty) break;
  }
  await pumpFor(tester, 500);
  if (hero.evaluate().isEmpty) return null;
  return tester.widget<KDetailHero>(hero.last).title;
}
