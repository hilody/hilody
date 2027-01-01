import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../test/online/ui/online_ui_support.dart' show iconButton;
import 'online_source_page_data.dart';
import 'online_source_page_fixture.dart';
import 'online_source_page_shots.dart';
import 'online_source_page_variants_tabs.dart';

Finder get _search => iconButton(KIcons.search);

Future<PageRig> _open(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
  PageVariant v, {
  List<String> history = const [],
  List<String> configMissing = const [],
}) async {
  final rig = await openSourcePage(
    tester,
    shell,
    b,
    variant: v,
    history: history,
    configMissing: configMissing,
  );
  await pumpFor(tester, 1200);
  return rig;
}

/// Every failure and edge state of the page, one screenshot each.
Future<void> sourcePageVariants(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final snap = PageShots(tester, shell, b).call;
  Future<PageRig> open(
    PageVariant v, {
    List<String> history = const [],
    List<String> configMissing = const [],
  }) => _open(
    tester,
    shell,
    b,
    v,
    history: history,
    configMissing: configMissing,
  );

  // Plugin-wide states (no tab list is known).
  var rig = await open(PageVariant.homeRateLimited);
  expect(find.byType(KSecondaryTabBar), findsNothing);
  expect(_search, findsOneWidget);
  await snap('home-429');

  rig = await open(PageVariant.offline);
  expect(find.text('Không có mạng.'), findsOneWidget);
  expect(_search, findsNothing, reason: 'offline hides the search button');
  await snap('offline');

  rig = await open(PageVariant.serverDown);
  expect(_search, findsNothing, reason: 'server down hides it too');
  await snap('server-down');

  rig = await open(PageVariant.normal, configMissing: ['API key']);
  expect(rig.runs('music.home'), 0, reason: 'a missing setting runs nothing');
  expect(_search, findsOneWidget);
  await snap('needs-config');

  rig = await open(PageVariant.singlePage);
  expect(find.byType(KSecondaryTabBar), findsNothing);
  expect(rig.runs('music.home'), 1);
  await snap('single-page');

  // In a tab.
  rig = await open(PageVariant.tabRateLimited);
  expect(find.byType(KSecondaryTabBar), findsOneWidget);
  await snap('tab-429');

  rig = await open(PageVariant.emptyTab);
  await tapTab(tester, 'Playlist');
  expect(find.text('Tab này chưa có nội dung.'), findsOneWidget);
  await snap('tab-empty');

  // The four states the mockup round draws.
  rig = await open(PageVariant.lazyFails);
  for (var i = 0; i < 6 && rig.runs('more') == 0; i++) {
    await scrollTab(tester, -500);
  }
  await pumpFor(tester, 800);
  expect(rig.runs('more'), 1);
  await snap('lazy-failed');

  rig = await open(PageVariant.refreshFails);
  expect(rig.runs('tab1'), 1);
  await pressRefresh(tester);
  expect(rig.runs('tab1'), 2);
  expect(
    find.text('Thịnh hành hôm nay'),
    findsOneWidget,
    reason: 'the content stays under a failed refresh',
  );
  await snap('refresh-failed');
  await tester.tap(find.text('Thử lại'));
  await pumpFor(tester, 800);
  expect(rig.runs('tab1'), 3, reason: 'Thử lại reloads the tab');
  expect(find.text('Thịnh hành hôm nay'), findsOneWidget);

  rig = await open(PageVariant.nextFails);
  await tapTab(tester, 'Bảng xếp hạng');
  await pumpUntilFound(tester, songRows);
  for (var i = 0; i < 25 && rig.runs('tab2') < 2; i++) {
    await scrollTab(tester, -3000);
  }
  await pumpFor(tester, 800);
  // More scrolling near the end asks nothing until the user taps Thử lại.
  for (var i = 0; i < 3; i++) {
    await scrollTab(tester, -3000);
  }
  await pumpFor(tester, 800);
  expect(rig.runs('tab2'), 2, reason: 'one failed page run, no re-ask');
  expect(songRows, findsWidgets, reason: 'the rows stay under a failed page');
  await snap('next-page-failed');

  // A source with no home keeps the search root and its title row.
  rig = await open(PageVariant.searchOnly, history: recentSearches);
  expect(rig.runs('music.home'), 0);
  expect(find.text('Tìm gần đây'), findsOneWidget);
  expect(find.text('Xoá tất cả'), findsOneWidget);
  await snap('search-only-recent');

  await sourcePageTabVariants(tester, shell, b, open);
}
