import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/domain/history/history_models.dart';
import 'package:hilody/src/library/domain/history/history_ranges.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/state/playlists/playlist_providers.dart';
import 'package:hilody/src/library/state/saved_queues/saved_queue_providers.dart';
import 'package:hilody/src/library/ui/add_to_playlist/add_to_playlist.dart';
import 'package:hilody/src/library/ui/history/history_menus.dart';
import 'package:hilody/src/library/ui/most_played/most_played_menus.dart';
import 'package:hilody/src/library/ui/playlists/menu/playlist_menu.dart';
import 'package:hilody/src/library/ui/saved_queues/saved_queue_menu.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import '../saved_queues/support/fake_saved_queue_store.dart';
import '../support/detail_fixture.dart';
import '../support/library_harness.dart';
import '../support/ui_harness.dart';
import 'menu_pump.dart';

Future<LibraryHarness> _pump(
  WidgetTester tester, {
  double width = 390,
  double height = 844,
  FakePlaybackCommands? playback,
  List<Override> overrides = const [],
}) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/songs',
    width: width,
    height: width > 1000 ? 900 : height,
    playback: playback,
    overrides: overrides,
  );
  await addAlbum(h, 'After Hours', 'The Weeknd', year: 2020);
  await tester.runAsync(() async {
    await h.container
        .read(playlistStoreProvider)
        .createPlaylist(name: 'Road Trip');
  });
  await h.settle(tester);
  return h;
}

Finder _firstMore() => find.descendant(
  of: find.byType(SongTile).first,
  matching: find.byIcon(KIcons.moreVert),
);

List<ModalBarrier> _dimBarriers(WidgetTester tester) => tester
    .widgetList<ModalBarrier>(find.byType(ModalBarrier))
    .where((b) => (b.color?.a ?? 0) > 0.01)
    .toList();

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  testWidgets('M3 song menu opens whole, caps after rotation', (tester) async {
    await _pump(tester, width: 360, height: 640);
    await tester.tap(_firstMore());
    await pumpMenu(tester);
    final sheet = find.byType(BottomSheet);
    final whole = tester.getSize(sheet).height;
    expect(whole, lessThan(640 * .75));
    final body = find.descendant(of: sheet, matching: find.byType(Scrollable));
    double overflow() =>
        tester.state<ScrollableState>(body).position.maxScrollExtent;
    expect(overflow(), 0);
    tester.view.physicalSize = const Size(873, 500);
    await tester.pumpAndSettle();
    expect(tester.getSize(sheet).height, 500 * .75);
    expect(overflow(), greaterThan(0));
    // In a short window the sheet can use all but the top gap.
    tester.view.physicalSize = const Size(873, 393);
    await tester.pumpAndSettle();
    expect(tester.getSize(sheet).height, 393 - 32);
    expect(find.text('Playlist').hitTestable(), findsOneWidget);
  });

  testWidgets(
    '1c mobile: Playlist action bar opens stacked over menu, New playlist stacks over picker, Back returns to menu, Add closes all',
    (tester) async {
      final h = await _pump(tester);
      await tester.tap(_firstMore());
      await pumpMenu(tester);

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);
      final menuWidthBefore = tester.getRect(sheets.first).width;

      // Tap "Playlist" on the sticky action bar.
      await tester.tap(find.text('Playlist'));
      await h.settle(tester);
      await tester.pumpAndSettle();

      // Picker opens as a stacked child sheet: menu recedes 0.9, 1 scrim.
      expect(find.text('Add to playlist'), findsOneWidget);
      expect(sheets, findsNWidgets(2));
      expect(
        tester.getRect(sheets.first).width,
        closeTo(menuWidthBefore * KModal.sheetRecedeScale, 0.5),
      );
      expect(_dimBarriers(tester), hasLength(1));

      // "New playlist…" stays a centred input dialog over the picker:
      // picker recedes Mochy-style (0.9) with a single dim barrier across the stack.
      // Few playlists: the sheet is as tall as its content.
      expect(tester.getSize(sheets.at(1)).height, lessThan(844 * .75));
      final pickerWidthBefore = tester.getRect(sheets.at(1)).width;
      await tester.tap(find.text('New playlist…'));
      await tester.pumpAndSettle();
      expect(find.byType(KInputDialog), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      final card = find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(Material),
          )
          .first;
      final viewport = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(
        tester.getCenter(card),
        offsetMoreOrLessEquals(viewport.center(Offset.zero), epsilon: 1),
      );
      final menuOpacity = tester.widget<Opacity>(
        find.ancestor(of: sheets.first, matching: find.byType(Opacity)).first,
      );
      expect(menuOpacity.opacity, 0);
      expect(find.text('Add to playlist'), findsOneWidget);
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.at(1)).width,
        closeTo(pickerWidthBefore * KModal.sheetRecedeScale, 0.5),
      );

      // Cancel "New playlist" returns to the picker (menu still underneath).
      await tester.tap(find.widgetWithText(TextButton, 'Cancel').last);
      await tester.pumpAndSettle();
      expect(find.byType(KInputDialog), findsNothing);
      expect(find.text('Add to playlist'), findsOneWidget);
      expect(sheets, findsNWidgets(2));
      expect(
        tester.getRect(sheets.at(1)).width,
        closeTo(pickerWidthBefore, 0.5),
      );
      expect(_dimBarriers(tester), hasLength(1));

      // Back on picker returns to the menu (un-receding it).
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Add to playlist'), findsNothing);
      expect(sheets, findsOneWidget);
      expect(tester.getRect(sheets.first).width, closeTo(menuWidthBefore, 0.5));

      // Reopen picker, select "Road Trip", tap Add -> closes BOTH picker and menu.
      await tester.tap(find.text('Playlist'));
      await h.settle(tester);
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(2));

      await tester.tap(find.text('Road Trip'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await h.settle(tester);
      await tester.pumpAndSettle();

      expect(find.text('Add to playlist'), findsNothing);
      expect(sheets, findsNothing);

      final summaries = (await tester.runAsync(
        () => h.container.read(playlistStoreProvider).watchSummaries().first,
      ))!;
      final roadTrip = summaries.playlists.firstWhere(
        (p) => p.name == 'Road Trip',
      );
      expect(roadTrip.trackCount, 1);
      await unmountApp(tester);
    },
  );

  testWidgets(
    'P1: pressing Back while Add to playlist is loading cancels pushing an orphan picker',
    (tester) async {
      addTearDown(resetAddToPlaylistGuard);
      final h = await _pump(tester);
      await tester.tap(_firstMore());
      await pumpMenu(tester);

      // Tap "Playlist" on the sticky action bar, then immediately press Back
      // before the database reads finish.
      await tester.tap(find.text('Playlist'));
      await tester.binding.handlePopRoute();
      await h.settle(tester);
      await tester.pumpAndSettle();

      expect(find.text('Add to playlist'), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
      expect(_dimBarriers(tester), isEmpty);
      await unmountApp(tester);
    },
  );

  testWidgets(
    '1c mobile: Next, Queue end, and Select still close the menu first then run once',
    (tester) async {
      final playback = FakePlaybackCommands();
      final h = await _pump(tester, playback: playback);

      // 1. Next ("Play next").
      await tester.tap(_firstMore());
      await pumpMenu(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(KMenuActionBar),
          matching: find.text('Next'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(playback.calls, hasLength(1));
      ScaffoldMessenger.of(tester.element(find.byType(SongTile).first))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // 2. Queue end ("Add to queue").
      await tester.tap(_firstMore());
      await pumpMenu(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(KMenuActionBar),
          matching: find.text('Queue'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(playback.calls, hasLength(2));
      ScaffoldMessenger.of(tester.element(find.byType(SongTile).first))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // 3. Select.
      await tester.tap(_firstMore());
      await pumpMenu(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Select'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(h.container.read(librarySelectionProvider).ids, hasLength(1));
      await unmountApp(tester);
    },
  );

  testWidgets(
    '1c desktop: menu dialog -> playlist picker -> New playlist stacks Type B with 1 dim scrim and Esc steps back',
    (tester) async {
      final h = await _pump(tester, width: 1400);
      final scheme = Theme.of(tester.element(find.byType(SongTile).first))
          .colorScheme;

      // Hover first song row to reveal ⋮ and open the desktop menu dialog.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byType(SongTile).first));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(_firstMore());
      await pumpMenu(tester);
      expect(find.byType(Dialog), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(KMenuActionBar),
          matching: find.text('Playlist'),
        ),
      );
      await pumpMenu(tester);
      await h.settle(tester);
      await tester.pumpAndSettle();

      expect(find.text('Add to playlist'), findsOneWidget);
      expect(find.byType(Dialog), findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));

      // Menu dialog receded to 0.95 & surfaceContainerHighest.
      final menuDialog = tester.widget<Dialog>(find.byType(Dialog).first);
      expect(
        menuDialog.backgroundColor,
        equals(KModal.dialogRecedeSurface(scheme)),
      );

      // Open "New playlist…" over picker: still 1 dim scrim.
      await tester.tap(find.text('New playlist…'));
      await tester.pumpAndSettle();
      expect(find.byType(KInputDialog), findsOneWidget);
      expect(_dimBarriers(tester), hasLength(1));

      // Esc closes New playlist -> picker -> menu.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(KInputDialog), findsNothing);
      expect(find.text('Add to playlist'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Add to playlist'), findsNothing);
      expect(find.byType(Dialog), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      await unmountApp(tester);
    },
  );

  testWidgets(
    '4.6 confirmation dialog opened from a menu still closes the menu first',
    (tester) async {
      final h = await _pump(tester);
      final summaries = (await tester.runAsync(
        () => h.container.read(playlistStoreProvider).watchSummaries().first,
      ))!;
      final roadTripUid = summaries.playlists
          .firstWhere((p) => p.name == 'Road Trip')
          .uid;

      final hostContext = tester.element(find.byType(SongTile).first);
      unawaited(openPlaylistMenu(hostContext, roadTripUid, onOwnPage: false));
      await h.settle(tester);
      await pumpMenu(tester);
      expect(find.byType(BottomSheet), findsOneWidget);

      await tester.ensureVisible(find.text('Advanced'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Advanced'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNWidgets(2));

      await tester.tap(find.text('Delete playlist'));
      await tester.pumpAndSettle();

      // Confirmation dialog opens after the menu (and its sub-sheet) closes.
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
      await unmountApp(tester);
    },
  );

  testWidgets(
    'I3 mobile: "Add to playlist…" tile (menu_renderer) stacks over Most played menu, Back returns, Add closes both',
    (tester) async {
      final h = await _pump(tester);
      final tracks = (await tester.runAsync(
        () => h.db.select(h.db.tracks).get(),
      ))!;
      final infos = (await tester.runAsync(
        () => h.container.read(trackRowLoaderProvider)([
          TrackId(tracks.first.id),
        ]),
      ))!;
      final now = DateTime.now();

      final ctx = tester.element(find.byType(SongTile).first);
      unawaited(
        openMostPlayedMenu(
          ctx,
          data: MostPlayed(
            entries: [
              TopEntry(
                rank: 1,
                track: infos.first,
                count: 3,
                lastPlayedAt: now.millisecondsSinceEpoch,
              ),
            ],
            songs: 1,
            plays: 3,
          ),
          range: const MostPlayedRange(preset: MostPlayedPreset.all),
          today: now,
          stale: false,
        ),
      );
      await h.settle(tester);
      await pumpMenu(tester);

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);
      final menuWidth = tester.getRect(sheets.first).width;

      // Tap the "Add to playlist…" tile (AddToPlaylistAction in menu_renderer).
      await tester.tap(byMenuAction('Add to playlist…'));
      await h.settle(tester);
      await tester.pumpAndSettle();

      expect(find.text('Add to playlist'), findsOneWidget);
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.first).width,
        closeTo(menuWidth * KModal.sheetRecedeScale, 0.5),
      );

      // Back returns to the menu.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Add to playlist'), findsNothing);
      expect(sheets, findsOneWidget);
      expect(tester.getRect(sheets.first).width, closeTo(menuWidth, 0.5));

      // Reopen via tile, pick Road Trip, tap Add -> closes both.
      await tester.tap(byMenuAction('Add to playlist…'));
      await h.settle(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Road Trip'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await h.settle(tester);
      await tester.pumpAndSettle();

      expect(find.text('Add to playlist'), findsNothing);
      expect(sheets, findsNothing);
      final summaries = (await tester.runAsync(
        () => h.container.read(playlistStoreProvider).watchSummaries().first,
      ))!;
      expect(
        summaries.playlists.firstWhere((p) => p.name == 'Road Trip').trackCount,
        1,
      );
      await unmountApp(tester);
    },
  );

  testWidgets(
    'I3 mobile: History menu runOver "Add to playlist…" stacks over menu, Back returns, Add closes both',
    (tester) async {
      final h = await _pump(tester);
      final tracks = (await tester.runAsync(
        () => h.db.select(h.db.tracks).get(),
      ))!;
      final now = DateTime.now().millisecondsSinceEpoch;
      await tester.runAsync(() async {
        await h.db
            .into(h.db.playLog)
            .insert(
              PlayLogCompanion.insert(
                uid: 'play-1',
                trackId: tracks.first.id,
                playedAt: now,
                deviceId: 'test-dev',
                updatedAt: now,
              ),
            );
      });
      await h.settle(tester);

      final ctx = tester.element(find.byType(SongTile).first);
      unawaited(openHistoryPageMenu(ctx));
      await h.settle(tester);
      await pumpMenu(tester);

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);
      final menuWidth = tester.getRect(sheets.first).width;

      await tester.tap(byMenuAction('Add to playlist…'));
      await h.settle(tester);
      await tester.pumpAndSettle();

      expect(find.text('Add to playlist'), findsOneWidget);
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.first).width,
        closeTo(menuWidth * KModal.sheetRecedeScale, 0.5),
      );

      // Back returns to the history menu.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Add to playlist'), findsNothing);
      expect(sheets, findsOneWidget);

      // Reopen, pick Road Trip, tap Add -> closes both.
      await tester.tap(byMenuAction('Add to playlist…'));
      await h.settle(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Road Trip'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await h.settle(tester);
      await tester.pumpAndSettle();

      expect(find.text('Add to playlist'), findsNothing);
      expect(sheets, findsNothing);
      final summaries = (await tester.runAsync(
        () => h.container.read(playlistStoreProvider).watchSummaries().first,
      ))!;
      expect(
        summaries.playlists.firstWhere((p) => p.name == 'Road Trip').trackCount,
        1,
      );
      await unmountApp(tester);
    },
  );

  testWidgets(
    'I3 mobile: Saved queue menu runOver "Save as playlist…" stacks over menu, Back returns, Add closes both',
    (tester) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final store = FakeSavedQueueStore([
        savedQueue('sq-1', savedAt: now, ids: [1, 2]),
      ]);
      final h = await _pump(
        tester,
        overrides: [savedQueueStoreProvider.overrideWithValue(store)],
      );

      final ctx = tester.element(find.byType(SongTile).first);
      unawaited(openSavedQueueMenu(ctx, 'sq-1'));
      await h.settle(tester);
      await pumpMenu(tester);

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);
      final menuWidth = tester.getRect(sheets.first).width;

      await tester.tap(byMenuAction('Save as playlist…'));
      await h.settle(tester);
      await tester.pumpAndSettle();

      expect(find.text('Add to playlist'), findsOneWidget);
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.first).width,
        closeTo(menuWidth * KModal.sheetRecedeScale, 0.5),
      );

      // Back returns to the saved queue menu.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Add to playlist'), findsNothing);
      expect(sheets, findsOneWidget);

      // Reopen, pick Road Trip, tap Add -> closes both.
      await tester.tap(byMenuAction('Save as playlist…'));
      await h.settle(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Road Trip'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await h.settle(tester);
      await tester.pumpAndSettle();

      expect(find.text('Add to playlist'), findsNothing);
      expect(sheets, findsNothing);
      final summaries = (await tester.runAsync(
        () => h.container.read(playlistStoreProvider).watchSummaries().first,
      ))!;
      expect(
        summaries.playlists.firstWhere((p) => p.name == 'Road Trip').trackCount,
        2,
      );
      await unmountApp(tester);
    },
  );
}
