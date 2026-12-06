import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/ui/states/paged_list_skeleton.dart';

import 'online_playlist_genre_rig.dart';
import 'online_playlist_genre_shots.dart';
import 'online_section_more_data.dart';
import 'online_section_more_steps.dart';

/// The more page's states: skeletons (rows, grid), next-page failure, first
/// load busy / offline, empty, and a refresh (F5 on desktop, pull down on the
/// phone). Fixture-only: no live source fails on demand.
Future<void> walkMoreStates(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final shot = PgShots(tester, shell, b);
  final rig = await openPgRig(
    tester,
    shell,
    b,
    scripted: SmScript(),
    scripts: smScripts,
  );
  final script = scriptOf(rig);
  await pumpUntilFound(tester, find.text('Top Songs'));

  // First load: the skeleton of rows, then of a grid, until the plugin
  // answers.
  script.hold = Completer<void>();
  await pushMore(tester, rig, 'held');
  await pumpFor(tester, 300);
  expect(find.byKey(PagedListSkeleton.rowKey), findsWidgets);
  await shot('more-skeleton-rows');
  script.hold!.complete();
  await pumpFor(tester, 600);
  await back(tester, rig, '/online');
  script.hold = Completer<void>();
  await pushMore(
    tester,
    rig,
    'heldgrid',
    script: 'moreplaylists',
    title: 'Featured Playlists',
    grid: true,
  );
  await pumpFor(tester, 300);
  expect(find.byKey(PagedListSkeleton.tileKey), findsWidgets);
  await shot('more-skeleton-grid');
  script.hold!.complete();
  await pumpFor(tester, 600);
  await back(tester, rig, '/online');

  // Next page fails: rows stay, the band offers Thử lại.
  await pushMore(tester, rig, 'nextfail');
  await pumpUntilFound(tester, songRows);
  await scrollToEnd(tester);
  expect(find.text('Không tải được trang tiếp theo.'), findsOneWidget);
  expect(songRows, findsWidgets);
  await shot('more-next-failed');
  await back(tester, rig, '/online');

  // First load fails or is empty.
  for (final (input, text, name) in const [
    ('busy', 'Thử lại', 'more-first-busy'),
    ('offline', 'Không có mạng.', 'more-first-offline'),
    ('empty', 'Trang này chưa có nội dung.', 'more-empty'),
  ]) {
    await pushMore(tester, rig, input);
    await pumpUntilFound(tester, find.text(text));
    await pumpFor(tester, 300);
    await shot(name);
    await back(tester, rig, '/online');
  }

  // Refresh: rows stay, page 1 is read again.
  await pushMore(tester, rig, 'top');
  await pumpUntilFound(tester, songRows);
  await pumpFor(tester, 600);
  final before = rig.runs('moretracks');
  if (shot.desktop) {
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
  } else {
    await tester.fling(topScroll, const Offset(0, 500), 800);
  }
  await pumpFor(tester, 1200);
  expect(rig.runs('moretracks'), before + 1);
  expect(songRows, findsWidgets);
  await shot('more-refreshed');
  await back(tester, rig, '/online');
  await pumpFor(tester, 3000);
}
