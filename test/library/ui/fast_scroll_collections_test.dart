import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/list_view_prefs.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';
import 'package:kanaru/src/library/state/browse/list_prefs_providers.dart';
import 'package:kanaru/src/library/ui/collections/album_tile.dart';
import 'package:kanaru/src/library/ui/collections/artist_tile.dart';
import 'package:kanaru/src/library/ui/collections/genre_tile.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../browse/support/library_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

const _desktop = 1300.0;

/// 15 "Alpha" albums by "Zoe" and 15 "Beta" albums by "Amy", one song each,
/// each in its own genre ("Rock NN" / "Soul NN"); every artist name differs.
Future<LibraryHarness> _pump(
  WidgetTester tester,
  String tab, {
  double width = _desktop,
}) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/$tab',
    width: width,
    height: width > 1000 ? 800 : 844,
  );
  Future<void> add(String album, String artist, String genre, int n) =>
      addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: '$album/$n.flac',
        title: '$album song',
        artists: [artist],
        album: album,
        albumArtist: artist,
        genre: genre,
        year: 2000 + n,
        durationMs: 120000,
      );
  for (var i = 1; i <= 15; i++) {
    final n = i.toString().padLeft(2, '0');
    await add('Alpha $n', 'Zoe $n', 'Rock $n', i);
    await add('Beta $n', 'Amy $n', 'Soul $n', i);
  }
  await h.settle(tester);
  return h;
}

KFastScroller _scroller(WidgetTester tester) =>
    tester.widget<KFastScroller>(find.byType(KFastScroller));

List<String> _labels(WidgetTester tester) => [
  for (final s
      in _scroller(tester).sections?.sections ?? const <KFastScrollSection>[])
    s.label,
];

Future<void> _type(
  WidgetTester tester,
  String ch,
  LogicalKeyboardKey key,
) async {
  await tester.sendKeyEvent(key, character: ch);
  await tester.pump();
}

Future<void> _view(LibraryHarness h, BrowseList list, CollectionView v) async {
  await h.container.read(libraryListViewsProvider.notifier).setView(list, v);
}

void main() {
  group('albums', () {
    testWidgets('groups follow the sort; the grid is covered too', (
      tester,
    ) async {
      final h = await _pump(tester, 'albums');
      // The page opens as a grid.
      expect(find.byType(AlbumCard), findsWidgets);
      expect(_scroller(tester).targets.single.columns, greaterThan(1));
      expect(_labels(tester), ['A', 'B']);
      expect(_scroller(tester).jumpSheet?.subtitle, startsWith('Sorted by'));

      await h.container
          .read(libraryListViewsProvider.notifier)
          .setSort(BrowseList.albums, SortOrder.by(SortCriterion.artist));
      await h.settle(tester);
      // By artist: "Amy" albums first, then "Zoe".
      expect(_labels(tester), ['A', 'Z']);
      await unmountApp(tester);
    });

    testWidgets('type to jump in the grid and the list, by the sorted column', (
      tester,
    ) async {
      final h = await _pump(tester, 'albums');
      await _type(tester, 'b', LogicalKeyboardKey.keyB);
      final grid = _scroller(tester).targets.single;
      final c = _scroller(tester).controller;
      expect(c.offset, grid.rowTop(15).clamp(0, c.position.maxScrollExtent));
      expect(find.text('Jump to name: b'), findsOneWidget);
      await tester.pump(KMotion.typeAheadReset);

      await _view(h, BrowseList.albums, CollectionView.list);
      await h.settle(tester);
      expect(find.byType(AlbumTile), findsWidgets);
      expect(_scroller(tester).targets.single.columns, 1);
      await h.container
          .read(libraryListViewsProvider.notifier)
          .setSort(BrowseList.albums, SortOrder.by(SortCriterion.artist));
      await h.settle(tester);
      await _type(tester, 'z', LogicalKeyboardKey.keyZ);
      final list = _scroller(tester).targets.single;
      final l = _scroller(tester).controller;
      expect(l.offset, list.rowTop(15).clamp(0, l.position.maxScrollExtent));
      expect(find.text('Jump to artist: z'), findsOneWidget);
      await tester.pump(KMotion.typeAheadReset);
      await unmountApp(tester);
    });

    testWidgets('M, [ and ] do not jump', (tester) async {
      await _pump(tester, 'albums');
      for (final (ch, key) in [
        ('m', LogicalKeyboardKey.keyM),
        ('[', LogicalKeyboardKey.bracketLeft),
        (']', LogicalKeyboardKey.bracketRight),
      ]) {
        await _type(tester, ch, key);
      }
      expect(_scroller(tester).controller.offset, 0);
      expect(find.textContaining('No name'), findsNothing);
      await unmountApp(tester);
    });
  });

  group('artists', () {
    testWidgets('list and grid are covered and type-ahead finds a name', (
      tester,
    ) async {
      final h = await _pump(tester, 'artists');
      await _view(h, BrowseList.artists, CollectionView.grid);
      await h.settle(tester);
      expect(_labels(tester), ['A', 'Z']);
      await _type(tester, 'z', LogicalKeyboardKey.keyZ);
      final grid = _scroller(tester).targets.single;
      expect(grid.columns, greaterThan(1));
      final c = _scroller(tester).controller;
      expect(c.offset, grid.rowTop(15).clamp(0, c.position.maxScrollExtent));
      await tester.pump(KMotion.typeAheadReset);

      await _view(h, BrowseList.artists, CollectionView.list);
      await h.settle(tester);
      expect(find.byType(ArtistTile), findsWidgets);
      await _type(tester, 'z', LogicalKeyboardKey.keyZ);
      final list = _scroller(tester).targets.single;
      expect(list.itemCount, 30);
      expect(find.text('Jump to name: z'), findsOneWidget);
      await tester.pump(KMotion.typeAheadReset);
      await unmountApp(tester);
    });

    testWidgets('sorted by song count the groups are count bands', (
      tester,
    ) async {
      final h = await _pump(tester, 'artists');
      await h.container
          .read(libraryListViewsProvider.notifier)
          .setSort(BrowseList.artists, SortOrder.by(SortCriterion.trackCount));
      await h.settle(tester);
      // Every artist has one song: one band, no letter grid.
      expect(_labels(tester), ['1']);
      expect(_scroller(tester).sections?.alphabet, isFalse);
      await unmountApp(tester);
    });
  });

  group('genres', () {
    testWidgets('list and grid are covered and type-ahead finds a name', (
      tester,
    ) async {
      final h = await _pump(tester, 'genres');
      await _view(h, BrowseList.genres, CollectionView.grid);
      await h.settle(tester);
      expect(_labels(tester), ['R', 'S']);
      await _type(tester, 's', LogicalKeyboardKey.keyS);
      final grid = _scroller(tester).targets.single;
      expect(grid.columns, greaterThan(1));
      final c = _scroller(tester).controller;
      expect(c.offset, grid.rowTop(15).clamp(0, c.position.maxScrollExtent));
      await tester.pump(KMotion.typeAheadReset);

      await _view(h, BrowseList.genres, CollectionView.list);
      await h.settle(tester);
      expect(find.byType(GenreTile), findsWidgets);
      expect(_scroller(tester).targets.single.itemCount, 30);
      await unmountApp(tester);
    });

    testWidgets('the phone shows the thumb on a long list', (tester) async {
      final handle = tester.ensureSemantics();
      final h = await _pump(tester, 'genres', width: 390);
      await _view(h, BrowseList.genres, CollectionView.list);
      await h.settle(tester);
      expect(find.bySemanticsLabel('Fast scroll'), findsOneWidget);
      handle.dispose();
      await unmountApp(tester);
    });
  });
}
