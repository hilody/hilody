import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../test/online/ui/online_ui_support.dart' show iconButton;
import 'online_source_page_fixture.dart';
import 'online_source_page_shots.dart';

const _tab2 = 'Bảng xếp hạng';

double _pixels(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(of: tabScroll, matching: find.byType(Scrollable)).first,
    )
    .position
    .pixels;

/// The whole walk on one shell and mode: open, scroll, tabs, a lazy section
/// in flight while the tab changes, paging to the end, play, refresh,
/// restart. Prints `MEASURE tap-to-play` and `MEASURE tab-switch-wait`.
Future<void> walkSourcePage(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final snap = PageShots(tester, shell, b).call;
  final rig = await openSourcePage(
    tester,
    shell,
    b,
    variant: PageVariant.lazyHeld,
  );
  await pumpUntilFound(tester, find.text('Thịnh hành hôm nay'));
  expect(find.byType(KSecondaryTabBar), findsOneWidget);
  expect(iconButton(KIcons.search), findsOneWidget);
  expect(rig.runs('music.home'), 1);
  expect(rig.runs('tab1'), 1);
  expect(rig.runs('tab2'), 0, reason: 'a tab not shown is not loaded');
  await snap('tab1-sections');

  // The lazy section scrolls into view and asks for its cards.
  for (var i = 0; i < 6 && rig.runs('more') == 0; i++) {
    await scrollTab(tester, -500);
  }
  expect(rig.runs('more'), 1);
  await snap('lazy-loading');

  // Switch tab while the lazy run is in flight: the first load of tab 2
  // waits for its turn (one run at a time), then shows.
  final wait = Stopwatch()..start();
  await tapTab(tester, _tab2);
  expect(rig.runs('tab2'), 0, reason: 'tab 2 waits behind the lazy run');
  await snap('tab-waiting');
  rig.releaseLazy();
  await pumpUntilFound(tester, songRows);
  // ignore: avoid_print
  print(
    'MEASURE tab-switch-wait ms=${wait.elapsedMilliseconds} '
    'shell=${shell.name} mode=${modeName(b)} (the lazy run is held until the waiting shot)',
  );
  expect(rig.runs('tab2'), 1);
  await snap('tab2-ranked');

  // Page to the end: the second page loads once, then no more.
  for (var i = 0; i < 25 && rig.runs('tab2') < 2; i++) {
    await scrollTab(tester, -3000);
  }
  await pumpFor(tester, 600);
  for (var i = 0; i < 6; i++) {
    await scrollTab(tester, -3000);
  }
  expect(rig.runs('tab2'), 2, reason: 'one next page, then the end');
  await snap('tab2-end');

  // Scroll away, change tab and come back: the place is kept.
  await scrollTab(tester, 1500);
  final place = _pixels(tester);
  expect(place, greaterThan(0));
  await tapTab(tester, 'Playlist');
  await snap('tab3-grid');
  await tapTab(tester, 'Podcast');
  expect(find.text('Không tải được “Podcast”.'), findsOneWidget);
  await snap('tab4-failed');
  await tapTab(tester, _tab2);
  // Rows are built lazily, so the extent (and the offset) is an estimate.
  expect(_pixels(tester), closeTo(place, place * 0.1));
  expect(rig.runs('tab2'), 2, reason: 'a loaded tab is not loaded again');

  // Play a row.
  for (var i = 0; i < 6 && _pixels(tester) > 0; i++) {
    await scrollTab(tester, 4000);
  }
  final tap = Stopwatch()..start();
  await tester.tap(songRows.first);
  while (rig.play.calls.isEmpty && tap.elapsedMilliseconds < 5000) {
    await tester.pump(const Duration(milliseconds: 5));
  }
  expect(rig.play.calls, hasLength(1));
  // ignore: avoid_print
  print(
    'MEASURE tap-to-play ms=${tap.elapsedMilliseconds} '
    'cards=${rig.play.calls.first.cards.length} tapped=${rig.play.calls.first.tapped} '
    'shell=${shell.name} (the page up to the play action; the track write '
    'is measured by online_search_selfcheck_test)',
  );

  // Refresh the shown tab.
  final before = rig.runs('tab2');
  if (shell.name == 'mobile') {
    await tester.fling(tabScroll, const Offset(0, 500), 1000);
    await pumpFor(tester, 800);
  } else {
    await pressRefresh(tester);
  }
  expect(rig.runs('tab2'), before + 1);
  await snap('tab2-refreshed');

  // Mobile only: a swipe goes to the next tab. It starts on the grid: a song
  // row takes the drag for itself.
  if (shell.name == 'mobile') {
    await tapTab(tester, 'Playlist');
    expect(find.text('Không tải được “Podcast”.'), findsNothing);
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await pumpFor(tester, 800);
    expect(find.text('Không tải được “Podcast”.'), findsOneWidget);
  }
  await tapTab(tester, _tab2);
  await pumpFor(tester, 800);

  // Restart: same settings, new app. The last tab opens first, and the
  // first tab is never loaded.
  final again = await openSourcePage(tester, shell, b, settings: rig.settings);
  await pumpUntilFound(tester, songRows);
  expect(again.runs('tab2'), 1);
  expect(again.runs('tab1'), 0, reason: 'the saved tab opens, not the first');
  await snap('restart-last-tab');
}
