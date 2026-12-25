import 'dart:math' as math;
import 'dart:ui' show GestureSettings, SemanticsAction;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:drift/drift.dart' show Variable;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' show SourceKind, TrackStatus;
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/playback/data/track_info_rows.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/state/browse/list_prefs_providers.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/ui/browse/play_shuffle_buttons.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/library/ui/songs/song_list.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/async_settle.dart';
import '../../support/fake_playback_commands.dart';
import '../browse/support/library_fixture.dart';
import '../../database/support/test_db.dart' show addSource;
import 'support/library_harness.dart';
import 'support/ticker_cover.dart';
import 'support/ui_harness.dart';
import '../../support/icon_button_finders.dart';
import '../../support/row_fill_finders.dart';

Future<List<int>> _addSongs(LibraryHarness h, List<String> titles) async => [
  for (final t in titles)
    await addLibraryTrack(
      h.db,
      source: h.sourceId,
      locator: '$t.flac',
      title: t,
      artists: ['Artist $t'],
      album: 'Album $t',
      year: 2020,
      durationMs: 185000,
    ),
];

PlayTracksCall _only(FakePlaybackCommands playback) =>
    playback.calls.single as PlayTracksCall;

/// Placeholder rows (a page that is not read yet) among the built rows.
Finder _placeholders() => find.byWidgetPredicate(
  (w) => w.runtimeType.toString() == 'SongRowPlaceholder',
);

void main() {
  Future<LibraryHarness> pumpSongs(WidgetTester t, TickerCover cover) async {
    final h = await pumpLibrary(
      t,
      initial: '/library/songs',
      header: cover.wrap,
    );
    await _addSongs(h, ['One', 'Two']);
    await h.settle(t);
    await t.pumpAndSettle();
    return h;
  }

  testWidgets('covering SongSlivers skips row builds', (t) async {
    final cover = TickerCover();
    await pumpSongs(t, cover);
    await expectNoRowBuilds(
      t,
      row: SongTile,
      host: SongSlivers,
      change: () => cover.value = false,
    );
    await unmountApp(t);
  });

  testWidgets('covering SongSlivers releases select all until revealed', (
    t,
  ) async {
    final cover = TickerCover();
    final h = await pumpSongs(t, cover);
    final ids = h.container.read(activeTrackListProvider);
    expect(ids, hasLength(2));
    cover.value = false;
    await t.pump();
    expect(h.container.read(activeTrackListProvider), isNull);
    cover.value = true;
    await t.pump();
    expect(h.container.read(activeTrackListProvider), same(ids));
    await unmountApp(t);
  });

  testWidgets('rebuilding SongSlivers with unchanged inputs keeps rows', (
    t,
  ) async {
    await pumpSongs(t, TickerCover());
    await expectNoRowBuilds(
      t,
      row: SongTile,
      change: t.element(find.byType(SongSlivers)).markNeedsBuild,
    );
    await unmountApp(t);
  });

  swipeTests();
  testWidgets('lists the songs by title with their count and plays a tap', (
    tester,
  ) async {
    final playback = FakePlaybackCommands();
    final h = await pumpLibrary(
      tester,
      initial: '/library/songs',
      playback: playback,
    );
    final ids = await _addSongs(h, ['Charlie', 'Alpha', 'Bravo']);
    await h.settle(tester);
    expect(find.text('3 songs'), findsOneWidget);
    expect(h.songTitles(tester), ['Alpha', 'Bravo', 'Charlie']);
    expect(find.text('Artist Alpha'), findsOneWidget);
    expect(find.text('Album Alpha • 2020'), findsOneWidget);
    expect(find.text('3:05'), findsNWidgets(3));

    await tester.tap(find.text('Bravo'));
    await tester.pump();
    final call = _only(playback);
    expect(call.startIndex, 1);
    expect(call.shuffle, isFalse);
    expect(call.tracks, [
      for (final i in [ids[1], ids[2], ids[0]]) TrackId(i),
    ]);
    expect(call.context.kind, PlayContextKind.songs);
    await unmountApp(tester);
  });

  testWidgets('online, missing and hidden songs are not in the songs list', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/library/songs');
    await _addSongs(h, ['Blinding Lights']);
    final plugin = await addSource(
      h.db,
      kind: SourceKind.plugin,
      name: 'Audius',
      root: 'inst-1',
    );
    for (final (title, status, source) in [
      ('Shape of You', TrackStatus.remote, plugin),
      ('Levitating', TrackStatus.missing, h.sourceId),
      ('Watermelon Sugar', TrackStatus.hidden, h.sourceId),
    ]) {
      await addLibraryTrack(
        h.db,
        source: source,
        locator: '$title.flac',
        title: title,
        status: status,
      );
    }
    await h.settle(tester);
    expect(find.text('1 song'), findsOneWidget);
    expect(h.songTitles(tester), ['Blinding Lights']);
    await unmountApp(tester);
  });

  testWidgets('song rows paint the neutral row fill', (tester) async {
    final h = await pumpLibrary(tester, initial: '/library/songs');
    await _addSongs(h, ['Alpha', 'Bravo']);
    await h.settle(tester);
    expectRowFilled(tester, within: find.byType(SongTile));
    await unmountApp(tester);
  });

  testWidgets('a tap in a sorted and filtered list plays the visible rows', (
    tester,
  ) async {
    final playback = FakePlaybackCommands();
    final h = await pumpLibrary(
      tester,
      initial: '/library/songs',
      playback: playback,
    );
    final ids = await _addSongs(h, ['Aa', 'Ab', 'Ac', 'Ad', 'Zz']);
    await h.container
        .read(libraryListViewsProvider.notifier)
        .setSort(
          BrowseList.songs,
          SortOrder.by(SortCriterion.title, descending: true),
        );
    await h.settle(tester);
    await tester.tap(byIconButton('Filter'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'a');
    await h.settle(tester);
    // Descending, and "zz" has no "a" in title, artist or album... it does
    // ("Artist Zz"), so every row matches; the order is what is checked.
    expect(h.songTitles(tester), ['Zz', 'Ad', 'Ac', 'Ab', 'Aa']);
    await tester.tap(find.text('Ac'));
    await tester.pump();
    final call = _only(playback);
    expect(call.startIndex, 2);
    expect(call.tracks, [
      for (final i in [ids[4], ids[3], ids[2], ids[1], ids[0]]) TrackId(i),
    ]);
    await tester.enterText(find.byType(TextField), 'ac');
    await h.settle(tester);
    expect(h.songTitles(tester), ['Ac']);
    playback.calls.clear();
    await tester.tap(find.text('Ac'));
    await tester.pump();
    expect(_only(playback).tracks, [TrackId(ids[2])]);
    await unmountApp(tester);
  });

  testWidgets('a track inserted before the tapped row does not shift the tap', (
    tester,
  ) async {
    final playback = FakePlaybackCommands();
    final h = await pumpLibrary(
      tester,
      initial: '/library/songs',
      playback: playback,
    );
    final ids = await _addSongs(h, ['Bravo', 'Charlie']);
    await h.settle(tester);
    final extra = (await _addSongs(h, ['Aardvark'])).single;
    await h.settle(tester);
    expect(h.songTitles(tester), ['Aardvark', 'Bravo', 'Charlie']);
    await tester.tap(find.text('Bravo'));
    await tester.pump();
    final call = _only(playback);
    expect(call.tracks.length, 3);
    expect(call.tracks.first, TrackId(extra));
    expect(call.tracks[call.startIndex!], TrackId(ids[0]));
    await unmountApp(tester);
  });

  testWidgets('play all and shuffle send the visible ids once', (tester) async {
    final playback = FakePlaybackCommands();
    final h = await pumpLibrary(
      tester,
      initial: '/library/songs',
      playback: playback,
    );
    final ids = await _addSongs(h, ['Alpha', 'Bravo', 'Charlie']);
    await h.settle(tester);
    await tester.tap(byIconButton('Play'));
    await tester.pump();
    var call = _only(playback);
    expect(call.startIndex, isNull);
    expect(call.shuffle, isFalse);
    expect(call.tracks, [for (final i in ids) TrackId(i)]);
    playback.calls.clear();
    await tester.tap(byIconButton('Shuffle'));
    await tester.pump();
    call = _only(playback);
    expect(call.shuffle, isTrue);
    expect(call.tracks, [for (final i in ids) TrackId(i)]);
    expect(call.startIndex, inInclusiveRange(0, 2));
    await unmountApp(tester);
  });

  for (final (name, width) in [('mobile', 400.0), ('desktop', 1280.0)]) {
    testWidgets('$name: play all and shuffle are flat icons, shuffle on the '
        'right, no label', (tester) async {
      final h = await pumpLibrary(
        tester,
        initial: '/library/songs',
        width: width,
        height: 800,
      );
      await _addSongs(h, ['Alpha']);
      await h.settle(tester);
      expect(byIconButton('Play'), findsOneWidget);
      expect(find.text('Shuffle'), findsNothing);
      final play = byIconButton('Play');
      final shuffle = byIconButton('Shuffle');
      // 16 dp glyph with 8 dp around it; the two touch each other.
      expect(tester.getSize(play), const Size.square(32));
      expect(tester.getSize(shuffle), const Size.square(32));
      expect(tester.getRect(shuffle).left, tester.getRect(play).right);
      await unmountApp(tester);
    });
  }

  testWidgets('the heart toggles the favorite on the row', (tester) async {
    final h = await pumpLibrary(tester, initial: '/library/songs');
    final ids = await _addSongs(h, ['Alpha', 'Bravo']);
    await h.settle(tester);
    expect(byIconButton('Remove from favorites'), findsNothing);
    await tester.tap(byIconButton('Add to favorites').first);
    await h.settle(tester, rounds: 1);
    expect(byIconButton('Remove from favorites'), findsOneWidget);
    final favorites = h.container.read(favoriteTrackIdsProvider).value;
    expect(favorites, {TrackId(ids[0])});
    await tester.tap(byIconButton('Remove from favorites'));
    await h.settle(tester, rounds: 1);
    expect(h.container.read(favoriteTrackIdsProvider).value, isEmpty);
    await unmountApp(tester);
  });

  testWidgets('a tap at the heart edge toggles it, the gap beside it does '
      'nothing, neither plays the row', (tester) async {
    final playback = FakePlaybackCommands();
    final h = await pumpLibrary(
      tester,
      initial: '/library/songs',
      playback: playback,
    );
    final ids = await _addSongs(h, ['Alpha', 'Bravo']);
    await h.settle(tester);
    final heart = tester.getRect(byIconButton('Add to favorites').first);
    // The gap just left of the right column (the duration text or the heart
    // box, whichever is wider): absorbed, not the row.
    final duration = tester.getRect(find.text('3:05').first);
    await tester.tapAt(
      Offset(math.min(heart.left, duration.left) - 3, heart.center.dy),
    );
    await h.settle(tester, rounds: 1);
    expect(playback.calls, isEmpty);
    expect(h.container.read(favoriteTrackIdsProvider).value, isEmpty);
    // The very edge of the heart box is the heart.
    await tester.tapAt(heart.topLeft + const Offset(1, 1));
    await h.settle(tester, rounds: 1);
    expect(playback.calls, isEmpty);
    expect(h.container.read(favoriteTrackIdsProvider).value, {TrackId(ids[0])});
    // The ⋮ edge opens its own menu and plays nothing.
    final more = tester.getRect(byIconButton('More options').first);
    await tester.tapAt(more.topRight - const Offset(1, -1));
    await h.settle(tester, rounds: 1);
    expect(playback.calls, isEmpty);
    // The menu of the row is open: the tap reached the ⋮, not an absorber.
    expect(find.text('Go to'), findsOneWidget);
    expect(find.text('Album · Artist · Folder'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('a tap in the row padding right of the more button opens its '
      'menu and does not play the row', (tester) async {
    final playback = FakePlaybackCommands();
    final h = await pumpLibrary(
      tester,
      initial: '/library/songs',
      playback: playback,
    );
    await _addSongs(h, ['Alpha', 'Bravo']);
    await h.settle(tester);
    final more = tester.getRect(byIconButton('More options').first);
    await tester.tapAt(Offset(more.right + 6, more.center.dy));
    await h.settle(tester, rounds: 1);
    expect(playback.calls, isEmpty);
    expect(find.text('Go to'), findsOneWidget);
    expect(find.text('Album · Artist · Folder'), findsOneWidget);
    await unmountApp(tester);
  });

  for (final (name, width) in [('mobile', 400.0), ('desktop', 1280.0)]) {
    testWidgets('$name: the list bar lines up with the rows below it', (
      tester,
    ) async {
      final h = await pumpLibrary(
        tester,
        initial: '/library/songs',
        width: width,
        height: 800,
      );
      await _addSongs(h, ['Alpha', 'Bravo']);
      await h.settle(tester);
      // The bar's first control is at the first cover's left edge, its last
      // button (the filter) ends where the row's ⋮ ends.
      final cluster = tester.getRect(find.byType(PlayShuffleButtons));
      final cover = tester.getRect(find.byType(TrackCover).first);
      final filter = tester.getRect(byIconButton('Filter'));
      final more = tester.getRect(byIconButton('More options').first);
      expect(cluster.left, closeTo(cover.left, 0.5));
      expect(filter.right, closeTo(more.right, 0.5));
      // The filter field that opens under the bar is on the same edges.
      await tester.tap(byIconButton('Filter'));
      await h.settle(tester, rounds: 1);
      final field = tester.getRect(find.byType(KFilterField));
      expect(field.left, closeTo(cover.left, 0.5));
      expect(field.right, closeTo(more.right, 0.5));
      await unmountApp(tester);
    });
  }

  testWidgets('the playing row is tinted and shows the equalizer', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/library/songs');
    final ids = await _addSongs(h, ['Alpha', 'Bravo']);
    await h.settle(tester);
    expect(find.byType(KEqualizerIcon), findsNothing);
    h.setNowPlaying(
      NowPlaying(entryId: 1, trackId: TrackId(ids[1]), playing: true),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(KEqualizerIcon), findsOneWidget);
    final cards = tester.widgetList<KMediaCard>(find.byType(KMediaCard));
    expect(cards.map((c) => c.current), [false, true]);
    expect(cards.last.currentLabel, 'Now playing');
    await unmountApp(tester);
  });

  testWidgets('a change to a row that keeps the order reaches the screen', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/library/songs');
    final ids = await _addSongs(h, ['Alpha', 'Bravo']);
    await h.settle(tester);
    expect(find.text('Album Alpha • 2020'), findsOneWidget);
    await h.db.customUpdate(
      "UPDATE tracks SET album = 'Renamed' WHERE id = ?",
      variables: [Variable.withInt(ids[0])],
      updates: {h.db.tracks},
    );
    await h.settle(tester);
    expect(find.text('Renamed • 2020'), findsOneWidget);
    expect(find.text('Album Alpha • 2020'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('a long list builds a window of rows, not all of them', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/library/songs');
    await h.db.batch((b) {});
    for (var i = 0; i < 1500; i++) {
      await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: 's${i.toString().padLeft(4, '0')}.flac',
        title: 'Song ${i.toString().padLeft(4, '0')}',
      );
    }
    await h.settle(tester);
    expect(find.text('1,500 songs'), findsOneWidget);
    expect(find.byType(SongTile).evaluate().length, lessThan(60));
    expect(find.text('Song 0000'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('scrolling over a page boundary never shows a placeholder', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/library/songs');
    for (var i = 0; i < 260; i++) {
      await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: 's${i.toString().padLeft(4, '0')}.flac',
        title: 'Song ${i.toString().padLeft(4, '0')}',
      );
    }
    await h.settle(tester);
    final viewport = tester.view.physicalSize.height;
    final list = find.byType(Scrollable).last;
    var offset = 0.0;
    // Row 100 starts a page: walk across it in small steps.
    while (offset < 100 * 80 + 600) {
      offset += 120;
      tester.state<ScrollableState>(list).position.jumpTo(offset);
      await tester.pump();
      await tester.runAsync(
        // reuse-ok: test-real-sleep: setup: a beat per scroll step for the page reads in flight; the check below is about placeholders that must never be on screen, so there is no single result to wait for
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump();
      for (final p in _placeholders().evaluate()) {
        final box = p.renderObject! as RenderBox;
        final top = box.localToGlobal(Offset.zero).dy;
        expect(
          top > viewport || top + box.size.height < 0,
          isTrue,
          reason: 'a placeholder is on screen at offset $offset',
        );
      }
    }
    expect(find.textContaining('Song 01'), findsWidgets);
    await unmountApp(tester);
  });

  testWidgets(
    'a page under another one does not reload, and does again on return',
    (tester) async {
      final h = await pumpLibrary(tester, initial: '/library/songs');
      await _addSongs(h, ['Alpha', 'Bravo']);
      await h.settle(tester);
      final count = songCountProvider(const SongScope.all());
      expect(h.container.read(count).value, 2);
      h.router.push('/probe');
      await tester.pumpAndSettle();
      await _addSongs(h, ['Charlie']);
      await h.settle(tester);
      expect(h.container.read(count).value, 2);
      h.router.pop();
      await tester.pumpAndSettle();
      await h.settle(tester);
      expect(h.container.read(count).value, 3);
      expect(find.text('3 songs'), findsOneWidget);
      await unmountApp(tester);
    },
  );

  testWidgets('only the page on screen offers its ids to select all', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/library/songs');
    final ids = await _addSongs(h, ['Alpha', 'Bravo']);
    await h.settle(tester);
    expect(h.container.read(activeTrackListProvider), [
      for (final i in ids) TrackId(i),
    ]);
    h.router.push('/probe');
    await tester.pumpAndSettle();
    expect(h.container.read(activeTrackListProvider), isNull);
    h.router.pop();
    await tester.pumpAndSettle();
    expect(h.container.read(activeTrackListProvider)?.length, 2);
    await unmountApp(tester);
    expect(h.container.read(activeTrackListProvider), isNull);
  });

  testWidgets('a page that cannot be read says so in its rows and retries', (
    tester,
  ) async {
    var failures = 1;
    final h = await pumpLibrary(
      tester,
      initial: '/library/songs',
      overrides: [
        trackRowLoaderProvider.overrideWith((ref) {
          final db = ref.watch(appDatabaseProvider);
          return (ids) async {
            if (failures-- > 0) throw StateError('disk');
            return loadTrackInfos(db, ids);
          };
        }),
      ],
    );
    await _addSongs(h, ['Alpha', 'Bravo']);
    await h.settle(tester);
    // In the place of the two rows; nothing above the list.
    expect(find.text('Could not load the list'), findsNWidgets(2));
    expect(h.songTitles(tester), isEmpty);
    await tester.tap(find.text('Try again').first);
    await h.settle(tester);
    expect(find.text('Could not load the list'), findsNothing);
    expect(h.songTitles(tester), ['Alpha', 'Bravo']);
    await unmountApp(tester);
  });

  testWidgets('a far page that fails shows its retry in the rows on screen', (
    tester,
  ) async {
    var failLast = false;
    final h = await pumpLibrary(
      tester,
      initial: '/library/songs',
      overrides: [
        trackRowLoaderProvider.overrideWith((ref) {
          final db = ref.watch(appDatabaseProvider);
          return (ids) async {
            // The last page holds the 60 songs after the second hundred.
            if (failLast && ids.length == 60) throw StateError('disk');
            return loadTrackInfos(db, ids);
          };
        }),
      ],
    );
    for (var i = 0; i < 260; i++) {
      await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: 's${i.toString().padLeft(4, '0')}.flac',
        title: 'Song ${i.toString().padLeft(4, '0')}',
      );
    }
    await h.settle(tester);
    expect(find.text('Could not load the list'), findsNothing);
    final list = find.byType(Scrollable).last;
    final position = tester.state<ScrollableState>(list).position;
    failLast = true;
    position.jumpTo(position.maxScrollExtent);
    await h.settle(tester);
    expect(find.text('Could not load the list'), findsWidgets);
    failLast = false;
    await tester.tap(find.text('Try again').last);
    await h.settle(tester);
    expect(find.text('Could not load the list'), findsNothing);
    expect(find.text('Song 0259'), findsOneWidget);
    await unmountApp(tester);
  });
}

/// Songs page on the mobile shell with [titles], for the swipe tests.
Future<(LibraryHarness, FakePlaybackCommands, List<int>)> _pumpSwipe(
  WidgetTester tester,
  List<String> titles, {
  double width = 390,
}) async {
  final playback = FakePlaybackCommands();
  final h = await pumpLibrary(
    tester,
    width: width,
    initial: '/library/songs',
    playback: playback,
  );
  final ids = await _addSongs(h, titles);
  await h.settle(tester);
  return (h, playback, ids);
}

Future<void> _dragRow(
  WidgetTester tester,
  String title,
  double dx, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final from = tester.getCenter(find.text(title));
  final g = await tester.startGesture(from, kind: kind);
  for (var i = 1; i <= 10; i++) {
    await g.moveBy(Offset(dx / 10, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await g.up();
  await tester.pump(const Duration(milliseconds: 100));
}

void swipeTests() {
  group('song row swipes', () {
    testWidgets('left past the trigger plays the song next, once', (
      tester,
    ) async {
      final (h, playback, ids) = await _pumpSwipe(tester, ['Alpha', 'Bravo']);
      await _dragRow(tester, 'Bravo', -200);
      final call = playback.calls.single as PlayNextCall;
      expect(call.tracks, [TrackId(ids[1])]);
      await tester.pump();
      expect(find.text('Playing next'), findsOneWidget);
      expect(h.location, '/library/songs');
      await tester.pump(const Duration(seconds: 5));
      await unmountApp(tester);
    });

    testWidgets('right past the trigger opens the info of the song', (
      tester,
    ) async {
      final (h, playback, _) = await _pumpSwipe(tester, ['Alpha', 'Bravo']);
      expect(find.byType(KOverlayPageScope), findsNothing);
      await _dragRow(tester, 'Alpha', 200);
      await pumpUntil(
        tester,
        () => find.byType(KOverlayPageScope).evaluate().isNotEmpty,
        what: 'the info page of the song',
      );
      await tester.pumpAndSettle();
      // The info route straight over the list: no menu under it.
      expect(find.byType(KOverlayPageScope), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(playback.calls, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(KOverlayPageScope), findsNothing);
      expect(h.location, '/library/songs');
      await unmountApp(tester);
    });

    testWidgets('below the trigger nothing happens', (tester) async {
      final (_, playback, _) = await _pumpSwipe(tester, ['Alpha']);
      await _dragRow(tester, 'Alpha', -30);
      await _dragRow(tester, 'Alpha', 30);
      expect(playback.calls, isEmpty);
      expect(find.byType(BottomSheet), findsNothing);
      await unmountApp(tester);
    });

    testWidgets('a swipe still works while a selection is active', (
      tester,
    ) async {
      final (h, playback, ids) = await _pumpSwipe(tester, ['Alpha', 'Bravo']);
      h.container
          .read(librarySelectionProvider.notifier)
          .toggle(TrackId(ids[0]));
      await tester.pump();
      await _dragRow(tester, 'Bravo', -200);
      expect((playback.calls.single as PlayNextCall).tracks, [TrackId(ids[1])]);
      expect(h.container.read(librarySelectionProvider).ids, [TrackId(ids[0])]);
      await tester.pump(const Duration(seconds: 5));
      await unmountApp(tester);
    });

    testWidgets('a song leaving above the dragged row runs no action', (
      tester,
    ) async {
      final (h, playback, ids) = await _pumpSwipe(tester, [
        'Alpha',
        'Bravo',
        'Charlie',
      ]);
      final g = await tester.startGesture(tester.getCenter(find.text('Bravo')));
      for (var i = 0; i < 10; i++) {
        await g.moveBy(const Offset(-20, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      // Alpha goes missing: Bravo moves up and the already loaded Charlie
      // takes the index the drag began on.
      await h.db.customUpdate(
        'UPDATE tracks SET status = ?, missing_since = ? WHERE id = ?',
        variables: [
          Variable.withString(TrackStatus.missing),
          Variable.withInt(1),
          Variable.withInt(ids[0]),
        ],
        updates: {h.db.tracks},
      );
      await h.settle(tester);
      expect(h.songTitles(tester).first, 'Bravo');
      await g.up();
      await tester.pump(const Duration(milliseconds: 100));
      expect(playback.calls, isEmpty);
      await tester.pump(const Duration(seconds: 5));
      await unmountApp(tester);
    });

    for (final slop in [null, 8.0]) {
      testWidgets('a drag on a row keeps the sub-tab; off the row changes it '
          '(touch slop ${slop ?? 'default'})', (tester) async {
        final (h, _, _) = await _pumpSwipe(tester, ['Alpha']);
        if (slop != null) {
          tester.view.gestureSettings = GestureSettings(
            physicalTouchSlop: slop,
          );
          addTearDown(tester.view.resetGestureSettings);
        }
        await _dragRow(tester, 'Alpha', -150);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(h.location, '/library/songs');
        // The empty area under the only row is not a song row.
        await tester.dragFrom(const Offset(300, 700), const Offset(-200, 0));
        await tester.pumpAndSettle();
        expect(h.location, '/library/albums');
        await unmountApp(tester);
      });
    }

    testWidgets(
      'a mouse drag left past the trigger plays next once (desktop)',
      (tester) async {
        final (_, playback, ids) = await _pumpSwipe(tester, [
          'Alpha',
          'Bravo',
        ], width: 1280);
        await _dragRow(tester, 'Bravo', -300, kind: PointerDeviceKind.mouse);
        expect((playback.calls.single as PlayNextCall).tracks, [
          TrackId(ids[1]),
        ]);
        await tester.pump(const Duration(seconds: 5));
        await unmountApp(tester);
      },
    );

    testWidgets('the labelled row node carries both swipe actions', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final (_, playback, ids) = await _pumpSwipe(tester, ['Alpha', 'Bravo']);
      final node = tester.getSemantics(find.text('Alpha'));
      expect(node.label, contains('Alpha'));
      final labels = {
        for (final id
            in node.getSemanticsData().customSemanticsActionIds ?? <int>[])
          CustomSemanticsAction.getAction(id)!.label,
      };
      expect(labels, containsAll(['Play next', 'Song info']));
      tester.semantics.performAction(
        find.semantics.byPredicate((n) => n.id == node.id),
        SemanticsAction.customAction,
        args: CustomSemanticsAction.getIdentifier(
          const CustomSemanticsAction(label: 'Play next'),
        ),
      );
      await tester.pump();
      expect((playback.calls.single as PlayNextCall).tracks, [TrackId(ids[0])]);
      await tester.pump(const Duration(seconds: 5));
      handle.dispose();
      await unmountApp(tester);
    });

    testWidgets('holding still selects the row', (tester) async {
      final (h, _, ids) = await _pumpSwipe(tester, ['Alpha', 'Bravo']);
      await tester.longPress(find.text('Bravo'));
      await tester.pump();
      expect(h.container.read(librarySelectionProvider).ids, [TrackId(ids[1])]);
      await unmountApp(tester);
    });

    testWidgets(
      'a mouse click with 2 px of jitter still plays the song (desktop)',
      (tester) async {
        final (_, playback, _) = await _pumpSwipe(tester, [
          'Alpha',
          'Bravo',
        ], width: 1280);
        final g = await tester.startGesture(
          tester.getCenter(find.text('Alpha')),
          kind: PointerDeviceKind.mouse,
        );
        await g.moveBy(const Offset(2, 0));
        await g.up();
        await tester.pump();
        expect(playback.calls.single, isA<PlayTracksCall>());
        await unmountApp(tester);
      },
    );

    testWidgets('a mouse Shift-click with 2 px of jitter still selects', (
      tester,
    ) async {
      final (h, playback, ids) = await _pumpSwipe(tester, [
        'Alpha',
        'Bravo',
      ], width: 1280);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft));
      final g = await tester.startGesture(
        tester.getCenter(find.text('Bravo')),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(2, 0));
      await g.up();
      await tester.pump();
      expect(playback.calls, isEmpty);
      expect(h.container.read(librarySelectionProvider).set, {TrackId(ids[1])});
      await unmountApp(tester);
    });
  });
}
