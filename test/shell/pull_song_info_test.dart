import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/menus/menu_header.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody/src/playback/ui/queue/queue_row.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/menus/menu_fakes.dart';
import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../router/online_song_info_driver.dart';
import '../router/online_song_info_support.dart';
import '../screens/now_playing/support/song_menu_pump.dart';
import '../support/async_settle.dart';
import '../support/icon_button_finders.dart';
import 'support/player_panel_harness.dart';
import 'support/pull_page_walk.dart';

final _page = find.byType(KOverlayPageScope);

/// The first one of the menu, not the one of the pages under Now Playing.
final _chevron = find
    .byElementPredicate(
      (e) =>
          e.widget is Icon &&
          (e.widget as Icon).icon == KIcons.chevronRight &&
          e.findAncestorWidgetOfExactType<KBottomDeck>() == null,
      description: 'a chevron of the menu',
    )
    .first;

Future<void> _openInfo(WidgetTester t, Finder trigger) async {
  await t.tap(trigger);
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  await settleIo(t);
  expect(_page, findsOneWidget);
}

void main() {
  for (final swipe in [false, true]) {
    testWidgets(
      'Favorites ${swipe ? "swipe" : "menu"} restores its opener after a pull',
      (t) async {
        final app = await pumpSongInfoApp(t, wide: false);
        await app.seedFavorites(await app.install());
        await app.openFavorites();
        final at = await scrollToSong(t, app.rig, songTitle);
        if (swipe) {
          final more = find.descendant(
            of: songTile(songTitle),
            matching: byIconButton('More options'),
          );
          await t.timedDrag(
            songTile(songTitle),
            const Offset(200, 0),
            const Duration(milliseconds: 200),
          );
          await t.pumpAndSettle();
          showAppSnackBar(t.element(find.text('Song info').first), 'Copied');
          await t.pumpAndSettle();
          expect(find.text('Copied'), findsOneWidget);
          await pullInfoAway(t, more);
          expect(find.text('Copied'), findsNothing);
          expect(listOffset(t, app.rig), at);
          await t.tap(more);
          await t.pumpAndSettle();
          expect(byMenuAction('Play next'), findsOneWidget);
          expect(find.text('Next'), findsOneWidget);
        } else {
          await openInfoFromMenu(t, app.rig, songTitle);
          final page = t.element(_page);
          for (final width in [599.0, 600.0, 1200.0, 600.0, 599.0]) {
            t.view.physicalSize = Size(width, 850);
            await t.pumpAndSettle();
            expect(t.element(_page), same(page));
            expect(
              find.descendant(
                of: _page,
                matching: find.byIcon(
                  width < 600 ? KIcons.collapse : KIcons.close,
                ),
              ),
              findsOneWidget,
            );
          }
          await pullInfoAway(t, find.byType(MenuHeaderView));
          await _openInfo(t, _chevron);
        }
        await unmountApp(t);
      },
    );
  }

  for (final queue in [false, true]) {
    testWidgets(
      'Song info returns to the ${queue ? "queue row" : "Now Playing"} menu',
      (t) async {
        await pumpPlayerPanel(
          t,
          overrides: [fileManagerProvider.overrideWithValue(FakeFileManager())],
        );
        await openNowPlaying(t);
        if (queue) {
          await t.ensureVisible(byQueueCard());
          await t.pump();
          await t.tap(byQueueCard());
          await t.pump();
          await settlePanel(t);
          await settleIo(t);
          await t.tap(
            find
                .descendant(
                  of: find.byType(QueueRow).first,
                  matching: find.byIcon(KIcons.moreVert),
                )
                .first,
          );
        } else {
          await t.tap(byIconButton('More').first);
        }
        await menuLoads(t, until: find.byType(MenuHeaderView));
        await _openInfo(t, _chevron);
        await pullInfoAway(t, find.byType(MenuHeaderView));
        expect(panelState(t).stage, queue ? 2 : 1);
        await _openInfo(t, _chevron);
      },
    );
  }

  testWidgets('format opens directly over Now Playing', (t) async {
    final host = await pumpPlayerPanel(
      t,
      overrides: [fileManagerProvider.overrideWithValue(FakeFileManager())],
    );
    await host.run(t, () async {
      await host.h.db.customUpdate(
        "UPDATE tracks SET codec = 'FLAC', sample_rate = 44100, bitrate = 900 WHERE title = 'T0'",
        updates: {host.h.db.tracks},
      );
    });
    await openNowPlaying(t);
    final format = find.descendant(
      of: find.byType(KTimeRow),
      matching: find.textContaining('FLAC'),
    );
    await _openInfo(t, format);
    await pullInfoAway(t, format);
    expect(panelState(t).stage, 1);
    await _openInfo(t, format);
  });
}
