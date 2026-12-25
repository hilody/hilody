import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/playback/data/track_info_rows.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, ScrollableState;
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/list_view_prefs.dart';
import 'package:hilody/src/library/state/browse/list_prefs_providers.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/ui/songs/song_grid_card.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../support/fake_playback_commands.dart';
import '../../support/icon_button_finders.dart';
import '../browse/support/library_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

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

Future<(LibraryHarness, List<int>)> _pumpGrid(
  WidgetTester tester, {
  FakePlaybackCommands? playback,
}) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/songs',
    playback: playback,
  );
  final ids = await _addSongs(h, ['Charlie', 'Alpha', 'Bravo']);
  await h.settle(tester);
  await tester.tap(byIconButton('Grid'));
  await h.settle(tester);
  return (h, ids);
}

void main() {
  testWidgets('songs start as rows; the switch shows cards and is kept', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/library/songs');
    await _addSongs(h, ['Alpha']);
    await h.settle(tester);
    expect(find.byType(SongTile), findsOneWidget);
    expect(find.byType(SongGridCard), findsNothing);

    await tester.tap(byIconButton('Grid'));
    await h.settle(tester);
    expect(find.byType(SongTile), findsNothing);
    expect(find.byType(SongGridCard), findsOneWidget);
    expect(find.text('Artist Alpha'), findsOneWidget);
    expect(find.text('Album Alpha • 3:05'), findsOneWidget);
    expect(
      h.container.read(libraryListViewsProvider).of(BrowseList.songs).view,
      CollectionView.grid,
    );
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('a card of a song without artist says the artist is unknown', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, initial: '/library/songs');
    await addLibraryTrack(
      h.db,
      source: h.sourceId,
      locator: 'Lone.flac',
      title: 'Lone',
      durationMs: 185000,
    );
    await h.settle(tester);
    await tester.tap(byIconButton('Grid'));
    await h.settle(tester);
    expect(find.byType(SongGridCard), findsOneWidget);
    expect(find.text('Unknown artist'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('a playing card has no bars while a selection is active', (
    tester,
  ) async {
    final (h, ids) = await _pumpGrid(tester);
    h.setNowPlaying(
      NowPlaying(entryId: 1, trackId: TrackId(ids[0]), playing: true),
    );
    await h.settle(tester);
    expect(find.byType(KEqualizerIcon), findsOneWidget);
    // Another card is selected: the playing one is not, and shows no bars.
    h.container.read(librarySelectionProvider.notifier).toggle(TrackId(ids[1]));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(KEqualizerIcon), findsNothing);
    // Selecting the playing card itself: still none.
    h.container.read(librarySelectionProvider.notifier).toggle(TrackId(ids[0]));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(KEqualizerIcon), findsNothing);
    // The selection ends: the bars are back.
    h.container.read(librarySelectionProvider.notifier).toggle(TrackId(ids[1]));
    h.container.read(librarySelectionProvider.notifier).toggle(TrackId(ids[0]));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(KEqualizerIcon), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('a tap plays the list from that card', (tester) async {
    final playback = FakePlaybackCommands();
    final (_, ids) = await _pumpGrid(tester, playback: playback);
    await tester.tap(find.text('Bravo'));
    await tester.pump();
    final call = playback.calls.single as PlayTracksCall;
    expect(call.startIndex, 1);
    expect(call.tracks, [
      for (final i in [ids[1], ids[2], ids[0]]) TrackId(i),
    ]);
    await unmountApp(tester);
  });

  testWidgets('long press selects; then a tap toggles, the heart hides', (
    tester,
  ) async {
    final (h, ids) = await _pumpGrid(tester);
    expect(byIconButton('Add to favorites'), findsNWidgets(3));
    await tester.longPress(find.text('Alpha'));
    await tester.pump();
    expect(h.container.read(librarySelectionProvider).ids, [TrackId(ids[1])]);
    expect(byIconButton('Add to favorites'), findsNothing);
    await tester.tap(find.text('Charlie'));
    await tester.pump();
    expect(h.container.read(librarySelectionProvider).ids.toSet(), {
      TrackId(ids[1]),
      TrackId(ids[0]),
    });
    final card = find.ancestor(
      of: find.text('Charlie'),
      matching: find.byType(KGridCard),
    );
    expect(tester.widget<KGridCard>(card).selected, isTrue);
    await unmountApp(tester);
  });

  testWidgets('the heart on the cover toggles the favorite', (tester) async {
    final (h, ids) = await _pumpGrid(tester);
    final heart = find.descendant(
      of: find.ancestor(
        of: find.text('Alpha'),
        matching: find.byType(SongGridCard),
      ),
      matching: find.byType(SongFavoriteButton),
    );
    await tester.tap(heart);
    await h.settle(tester, rounds: 1);
    expect(h.container.read(favoriteTrackIdsProvider).value, {TrackId(ids[1])});
    expect(byIconButton('Remove from favorites'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('a page that cannot be read shows retry cards', (tester) async {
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
    await h.container
        .read(libraryListViewsProvider.notifier)
        .setView(BrowseList.songs, CollectionView.grid);
    await _addSongs(h, ['Alpha', 'Bravo']);
    await h.settle(tester);
    expect(find.byType(SongGridCard), findsNothing);
    expect(byIconButton('Try again'), findsNWidgets(2));
    await tester.tap(byIconButton('Try again').first);
    await h.settle(tester);
    expect(byIconButton('Try again'), findsNothing);
    expect(find.byType(SongGridCard), findsNWidgets(2));
    await unmountApp(tester);
  });

  testWidgets('scrolling the grid loads far pages; a failed one retries', (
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
    await tester.tap(byIconButton('Grid'));
    await h.settle(tester);
    final list = find.byType(Scrollable).last;
    final position = tester.state<ScrollableState>(list).position;
    failLast = true;
    position.jumpTo(position.maxScrollExtent);
    await h.settle(tester);
    expect(byIconButton('Try again'), findsWidgets);
    expect(find.text('Song 0259'), findsNothing);
    failLast = false;
    await tester.tap(byIconButton('Try again').last);
    await h.settle(tester);
    expect(byIconButton('Try again'), findsNothing);
    expect(find.text('Song 0259'), findsOneWidget);
    await unmountApp(tester);
  });
}
