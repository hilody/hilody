import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/state/browse/list_prefs_providers.dart';
import 'package:hilody/src/library/ui/collections/artist_tile.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';

import '../../support/async_settle.dart';
import '../../support/fake_playback_commands.dart';
import '../browse/support/library_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';
import '../../support/icon_button_finders.dart';

const _coverOld = 'aaaaaaaaaaaaaaaa';
const _coverNew = 'bbbbbbbbbbbbbbbb';

Future<LibraryHarness> _pump(
  WidgetTester tester, {
  FakePlaybackCommands? playback,
}) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/artists',
    playback: playback,
  );
  Future<void> add(String title, String album, int year, String cover) =>
      addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: '$album/$title.flac',
        title: title,
        artists: ['Mai'],
        album: album,
        albumArtist: 'Mai',
        year: year,
        durationMs: 3600000,
        coverKey: cover,
      );
  await add('Old 1', 'Old', 1990, _coverOld);
  await add('New 1', 'New', 2020, _coverNew);
  await add('New 2', 'New', 2020, _coverNew);
  await addLibraryTrack(
    h.db,
    source: h.sourceId,
    locator: 'solo.flac',
    title: 'Solo',
    artists: ['Bao'],
    durationMs: 60000,
  );
  await h.settle(tester);
  return h;
}

void main() {
  testWidgets('artists are round photos in a grid with song counts', (
    tester,
  ) async {
    final h = await _pump(tester);
    // Artists open as rows; the switch makes them a grid.
    expect(find.byType(ArtistCard), findsNothing);
    await tester.tap(byIconButton('Grid'));
    await h.settle(tester, rounds: 1);
    expect(find.text('2 artists'), findsOneWidget);
    expect(find.byType(ArtistCard), findsNWidgets(2));
    expect(find.text('3 songs'), findsOneWidget);
    expect(find.text('1 song'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets(
    'rows give albums, songs and length; the photo is the newest album cover',
    (tester) async {
      await _pump(tester);
      expect(find.byType(ArtistTile), findsNWidgets(2));
      expect(find.text('2 albums'), findsOneWidget);
      expect(find.text('3 songs • 3 h'), findsOneWidget);
      expect(find.text('1 song • 1 min'), findsOneWidget);
      final covers = [
        for (final c in tester.widgetList<TrackCover>(find.byType(TrackCover)))
          (c.art.coverKey, c.circle),
      ];
      // Bao (no cover) then Mai (newest own album with a cover); both round.
      expect(covers, [(null, true), (_coverNew, true)]);
      await unmountApp(tester);
    },
  );

  testWidgets('play on a row plays every song of the artist', (tester) async {
    final playback = FakePlaybackCommands();
    await _pump(tester, playback: playback);
    expect(playback.calls, isEmpty);
    await tester.tap(byIconButton('Play all songs').last);
    await pumpUntil(
      tester,
      () => playback.calls.isNotEmpty,
      what: 'play request',
    );
    await settleIo(tester, rounds: 1); // a duplicate play would land here
    final call = playback.calls.single as PlayTracksCall;
    expect(call.tracks.length, 3);
    expect(call.context.kind, PlayContextKind.artist);
    expect(call.context.label, 'Mai');
    await unmountApp(tester);
  });

  testWidgets('play on a row follows the sort chosen on the artist page', (
    tester,
  ) async {
    final playback = FakePlaybackCommands();
    final h = await _pump(tester, playback: playback);
    final key = ArtistKey(groupKey('Mai'));
    await h.container.read(detailSortOverridesProvider.notifier).set((
      list: BrowseList.detailSongs,
      item: key.encode(),
    ), SortOrder.by(SortCriterion.title, descending: true));
    await tester.pump();
    await tester.tap(byIconButton('Play all songs').last);
    await pumpUntil(
      tester,
      () => playback.calls.isNotEmpty,
      what: 'play request',
    );
    await settleIo(tester, rounds: 1);
    final call = playback.calls.single as PlayTracksCall;
    expect(call.context.label, 'Mai');
    final ascending = await songIds(
      h.db,
      SongScope.artist(key),
      SortOrder.by(SortCriterion.title),
      '',
    );
    expect(ascending.length, 3);
    expect(call.tracks, ascending.reversed.toList());
    await unmountApp(tester);
  });

  testWidgets('play on an album artist row plays what its page plays', (
    tester,
  ) async {
    final playback = FakePlaybackCommands();
    final h = await _pump(tester, playback: playback);
    Future<void> add(String title, String artist, String album, String owner) =>
        addLibraryTrack(
          h.db,
          source: h.sourceId,
          locator: '$album/$title.flac',
          title: title,
          artists: [artist],
          album: album,
          albumArtist: owner,
        );
    // Band owns an album and has no song of its own.
    await add('A', 'Xuan', 'Hits', 'Band');
    await add('B', 'Yen', 'Hits', 'Band');
    // Mai owns "New" and "Old" and also sings on another owner's album; her
    // page lists what she sings, not what she owns.
    await add('Guest', 'Mai', 'Duets', 'Zed');
    await add('Intro', 'Zed', 'New', 'Mai');
    await h.container
        .read(artistTabRoleProvider.notifier)
        .set(ArtistRole.albumArtist);
    final band = ArtistKey(groupKey('Band'));
    final mai = ArtistKey(groupKey('Mai'));
    final byTitle = SortOrder.by(SortCriterion.title, descending: true);
    await h.container.read(detailSortOverridesProvider.notifier).set((
      list: BrowseList.detailSongs,
      item: band.encode(),
    ), byTitle);
    await h.settle(tester);

    Future<PlayTracksCall> play(String name) async {
      playback.calls.clear();
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ArtistTile, name),
          matching: byIconButton('Play all songs'),
        ),
      );
      await pumpUntil(
        tester,
        () => playback.calls.isNotEmpty,
        what: 'play request for $name',
      );
      await settleIo(tester, rounds: 1);
      return playback.calls.single as PlayTracksCall;
    }

    final owned = await songIds(h.db, SongScope.albumArtist(band), byTitle, '');
    expect(owned.length, 2);
    final call = await play('Band');
    expect(call.tracks, owned);
    expect(call.context.label, 'Band');

    final sung = await songIds(
      h.db,
      SongScope.artist(mai),
      defaultSortOf(BrowseList.detailSongs),
      '',
    );
    expect(sung.length, 4);
    expect((await play('Mai')).tracks, sung);
    await unmountApp(tester);
  });

  testWidgets('a tap pushes the artist location', (tester) async {
    final h = await _pump(tester);
    await tester.tap(find.text('Mai'));
    await tester.pump();
    expect(
      h.location,
      '/library/artists/${ArtistKey(groupKey('Mai')).encode()}',
    );
    await unmountApp(tester);
  });
}
