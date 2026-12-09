import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/ui/rows/online_card_tile.dart';
import 'package:kanaru/src/online/ui/rows/section_see_all_title.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:kanaru/src/online/ui/see_all/online_see_all_page.dart';
import 'package:kanaru/src/plugins/state/streaming_slot_preference.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';
import 'online_playlist_genre_shots.dart';

import 'online_playlist_genre_install.dart';

/// What one live step did, in the log: `STEP <plugin> <step> live ok|MISSING`.
void _step(List<String> problems, String plugin, String step, bool ok) {
  // ignore: avoid_print
  print('STEP $plugin $step live ${ok ? 'ok' : 'MISSING'}');
  if (!ok) problems.add('$plugin $step');
}

/// The real app with the plugin [slug] (named [name]) on the Khám phá page:
/// [playlist] opens a playlist card and pages it, [shelfTrack] taps a track
/// card, [seeAll] opens the first `›`, [genre] opens Thể loại and its first
/// genre. A step whose data the plugin does not give today is logged
/// `MISSING` and fails the check at the end (a plugin task, not an app one).
Future<void> _liveSource(
  WidgetTester tester,
  ProviderContainer c,
  PgShots shot,
  List<String> problems,
  String slug, {
  bool playlist = false,
  bool shelfTrack = false,
  bool seeAll = false,
  bool genre = false,
}) async {
  final installId = await installPlugin(c, slug);
  await c.read(streamingSlotPreferenceNotifierProvider.notifier).set([
    installId,
  ]);
  final router = c.read(routerProvider);
  router.go('/online');
  await pumpFor(tester, 3000);
  await pumpUntilFound(
    tester,
    find.byType(OnlineCardTile),
    timeout: const Duration(seconds: 90),
  ).catchError((Object _) {});
  await shot('live-$slug-khampha');

  if (playlist) {
    final card = cardOf(tester, OnlineCardKind.playlist);
    var ok = card != null;
    if (card != null) {
      await tester.ensureVisible(tileOf(card).first);
      await tester.tap(tileOf(card).first);
      await pumpUntilFound(
        tester,
        songRows,
        timeout: const Duration(seconds: 60),
      ).catchError((Object _) {});
      ok = songRows.evaluate().isNotEmpty;
      await pumpFor(tester, 800);
      await shot('live-$slug-playlist');
      final before = songRows.evaluate().length;
      await scrollToEnd(tester, flings: 6);
      await pumpFor(tester, 2000);
      // ignore: avoid_print
      print(
        'LIVE $slug playlist rows built $before -> ${songRows.evaluate().length}',
      );
      await shot('live-$slug-playlist-end');
      router.pop();
      await pumpFor(tester, 800);
    }
    _step(problems, slug, 'playlist-card', ok);
  }
  if (shelfTrack) {
    final card = cardOf(tester, OnlineCardKind.track);
    if (card != null) {
      await tester.ensureVisible(tileOf(card).first);
      await tester.tap(tileOf(card).first);
      await pumpFor(tester, 2000);
      await shot('live-$slug-shelf-track');
    }
    _step(problems, slug, 'shelf-track-tap', card != null);
  }
  if (seeAll) {
    final title = find.byType(SectionSeeAllTitle);
    final ok = title.evaluate().isNotEmpty;
    if (ok) {
      await tester.ensureVisible(title.first);
      await tester.tap(title.first);
      await pumpUntilFound(tester, find.byType(OnlineSeeAllPage));
      await pumpFor(tester, 1000);
      await shot('live-$slug-seeall');
      router.pop();
      await pumpFor(tester, 800);
    }
    _step(problems, slug, 'see-all', ok);
  }
  if (genre) {
    router.push(OnlineLocations.genres(installId));
    await pumpFor(tester, 3000);
    final tiles = find.byType(KColorTile);
    var ok = tiles.evaluate().isNotEmpty;
    await shot('live-$slug-genres');
    if (ok) {
      await tester.tap(tiles.first);
      await pumpFor(tester, 6000);
      final rows = songRows.evaluate().length;
      // ignore: avoid_print
      print('LIVE $slug first genre rows built=$rows');
      await shot('live-$slug-genre');
      router.pop();
      await pumpFor(tester, 800);
    }
    router.pop();
    await pumpFor(tester, 800);
    _step(problems, slug, 'genres', ok);
  }
}

/// The real app and the real Audius, YouTube and ZingMP3 plugins (Linux
/// only): the steps of [_liveSource], each logged as live.
Future<void> livePlaylistGenre(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = desktopShell.size;
  addTearDown(tester.view.reset);
  final app = await startKanaru(tester);
  final shot = PgShots(tester, desktopShell, Brightness.light);
  final problems = <String>[];
  await _liveSource(
    tester,
    app.container,
    shot,
    problems,
    'audius',
    playlist: true,
    genre: true,
  );
  await _liveSource(
    tester,
    app.container,
    shot,
    problems,
    'youtube',
    playlist: true,
    shelfTrack: true,
    genre: true,
  );
  await _liveSource(
    tester,
    app.container,
    shot,
    problems,
    'zingmp3',
    seeAll: true,
    genre: true,
  );
  expect(problems, isEmpty, reason: 'live steps without data: $problems');
}
