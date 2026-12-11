import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';
import 'package:kanaru/src/library/state/browse/selection_providers.dart';
import 'package:kanaru/src/library/state/playlists/playlist_prefs_providers.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/library/ui/songs/song_tile.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
import '../browse/support/library_fixture.dart';
import 'playlists/support/playlist_page_support.dart';
import 'playlists/support/playlist_ui_harness.dart' show PlaylistUiHarness;
import 'support/detail_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

const _desktop = 1300.0;

KFastScroller _scroller(WidgetTester tester) =>
    tester.widget<KFastScroller>(find.byType(KFastScroller));

List<String> _labels(WidgetTester tester) => [
  for (final s
      in _scroller(tester).sections?.sections ?? const <KFastScrollSection>[])
    s.label,
];

Finder get _bar => find.bySemanticsLabel('Fast scroll');

/// A library page at [location] over [fill] (desktop shell).
Future<LibraryHarness> _library(
  WidgetTester tester,
  String location,
  Future<void> Function(LibraryHarness h) fill,
) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/songs',
    width: _desktop,
    height: 800,
  );
  await fill(h);
  await h.settle(tester);
  h.router.push(location);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await h.settle(tester);
  return h;
}

/// [count] songs of one album, numbered, on disc [disc] (null: no disc tag).
Future<void> _discTracks(
  LibraryHarness h,
  String album,
  String artist, {
  required int count,
  int? disc,
  int from = 1,
}) async {
  for (var n = from; n < from + count; n++) {
    await addLibraryTrack(
      h.db,
      source: h.sourceId,
      locator: '$album/${disc ?? 0}-$n.flac',
      title: '$album $n',
      artists: [artist],
      album: album,
      albumArtist: artist,
      year: 2001,
      trackNo: n,
      discNo: disc,
      durationMs: 60000,
    );
  }
}

void main() {
  group('album page', () {
    testWidgets('two discs: Disc 1 and Disc 2 groups, bar under the sticky '
        'list bar', (tester) async {
      final handle = tester.ensureSemantics();
      await _library(
        tester,
        LibraryLocations.album(AlbumKey.decode(albumId('Blue', 'Zed'))!),
        (h) async {
          await _discTracks(h, 'Blue', 'Zed', count: 12, disc: 1);
          await _discTracks(h, 'Blue', 'Zed', count: 12, disc: 2, from: 13);
        },
      );
      expect(_bar, findsOneWidget);
      expect(_labels(tester), ['Disc 1', 'Disc 2']);
      expect(_scroller(tester).jumpSheet, isNotNull);
      expect(
        _scroller(tester).targets.single.pinnedExtent,
        KListSortFilterBar.height,
      );
      handle.dispose();
      await unmountApp(tester);
    });

    testWidgets('one disc: no groups, no sheet, the bar still drags', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _library(
        tester,
        LibraryLocations.album(AlbumKey.decode(albumId('Blue', 'Zed'))!),
        (h) => _discTracks(h, 'Blue', 'Zed', count: 24, disc: 1),
      );
      expect(_bar, findsOneWidget);
      expect(_scroller(tester).sections, isNull);
      expect(_scroller(tester).jumpSheet, isNull);
      handle.dispose();
      await unmountApp(tester);
    });

    testWidgets('songs with no disc tag at all: no groups either', (
      tester,
    ) async {
      await _library(
        tester,
        LibraryLocations.album(AlbumKey.decode(albumId('Blue', 'Zed'))!),
        (h) => _discTracks(h, 'Blue', 'Zed', count: 24),
      );
      expect(_scroller(tester).sections, isNull);
      await unmountApp(tester);
    });

    testWidgets('a jump from the top of the page lands under the sticky bar', (
      tester,
    ) async {
      await _library(
        tester,
        LibraryLocations.album(AlbumKey.decode(albumId('Blue', 'Zed'))!),
        (h) async {
          await _discTracks(h, 'Blue', 'Zed', count: 12, disc: 1);
          await _discTracks(h, 'Blue', 'Zed', count: 12, disc: 2, from: 13);
        },
      );
      final scroller = _scroller(tester);
      final scroll = scroller.controller;
      expect(scroll.offset, 0);
      final target = scroller.targets.single;
      final viewportTop = tester.getTopLeft(find.byType(KFastScroller)).dy;
      scroll.jumpTo(
        scroller.targets.offsetOf(8, scroll.position.maxScrollExtent)!,
      );
      await tester.pump();
      // The 9th song sits right below the pinned bar.
      expect(
        tester
            .getTopLeft(
              find.ancestor(
                of: find.text('Blue 9'),
                matching: find.byType(SongTile),
              ),
            )
            .dy,
        viewportTop + target.pinnedExtent,
      );
      await unmountApp(tester);
    });
  });

  group('artist and genre pages', () {
    testWidgets('artist: scroller over the songs', (tester) async {
      final handle = tester.ensureSemantics();
      await _library(
        tester,
        LibraryLocations.artist(ArtistKey('zed')),
        (h) => addAlbum(h, 'Blue', 'Zed', tracks: 24),
      );
      expect(_bar, findsOneWidget);
      expect(_labels(tester), isNotEmpty);
      handle.dispose();
      await unmountApp(tester);
    });

    testWidgets('genre: scroller over the songs', (tester) async {
      final handle = tester.ensureSemantics();
      await _library(
        tester,
        LibraryLocations.genre('rock'),
        (h) => addAlbum(h, 'Blue', 'Zed', tracks: 24, genre: 'Rock'),
      );
      expect(_bar, findsOneWidget);
      expect(_labels(tester), isNotEmpty);
      handle.dispose();
      await unmountApp(tester);
    });

    testWidgets('language: scroller over the songs', (tester) async {
      final handle = tester.ensureSemantics();
      await _library(
        tester,
        LibraryLocations.language('vie'),
        (h) => addAlbum(h, 'Blue', 'Zed', tracks: 24, language: 'vi'),
      );
      expect(_bar, findsOneWidget);
      handle.dispose();
      await unmountApp(tester);
    });
  });

  group('playlist page', () {
    final titles = [
      for (var i = 1; i <= 12; i++) 'Ann ${i.toString().padLeft(2, '0')}',
      for (var i = 1; i <= 12; i++) 'Bob ${i.toString().padLeft(2, '0')}',
      'Zed*',
    ];

    Future<(PlaylistUiHarness, String)> open(WidgetTester t) async {
      final h = await pumpPlaylistPage(t, uid: 'x', width: _desktop);
      final uid = await seedTracks(t, h, titles);
      h.router.go('/');
      await settlePlaylistPage(t);
      unawaited(h.router.push<void>('/playlists/$uid'));
      await settlePlaylistPage(t);
      return (h, uid);
    }

    Future<void> sortByTitle(
      WidgetTester t,
      PlaylistUiHarness h,
      String uid,
    ) async {
      await t.runAsync(
        () => h.container
            .read(playlistTrackSortsProvider.notifier)
            .set(uid, SortOrder.by(SortCriterion.title)),
      );
      await settlePlaylistPage(t);
    }

    pageTest('the playlist order has no groups: drags, no bubble, no sheet', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      await open(t);
      expect(_bar, findsOneWidget);
      expect(_scroller(t).sections, isNull);
      expect(_scroller(t).jumpSheet, isNull);
      handle.dispose();
    });

    pageTest('sorted by name: A, B and the missing row on the shown rows', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      final (h, uid) = await open(t);
      await sortByTitle(t, h, uid);
      expect(_labels(t), ['A', 'B', 'Z']);
      expect(_scroller(t).sections!.sections.map((s) => s.count), [12, 12, 1]);
      handle.dispose();
    });

    pageTest('a filter narrows the groups to the shown rows', (t) async {
      final handle = t.ensureSemantics();
      final (h, uid) = await open(t);
      await sortByTitle(t, h, uid);
      await t.tap(byIconButton(pageL10n(t).libraryFilter));
      await settlePlaylistPage(t);
      await t.enterText(find.byType(TextField), 'bob');
      await settlePlaylistPage(t);
      expect(_labels(t), ['B']);
      handle.dispose();
    });

    pageTest('type-ahead finds the first shown row by its folded name', (
      t,
    ) async {
      final (h, uid) = await open(t);
      await sortByTitle(t, h, uid);
      expect(await _scroller(t).onTypeAhead!('bob'), 12);
      expect(await _scroller(t).onTypeAhead!('zed'), 24);
      expect(await _scroller(t).onTypeAhead!('nobody'), isNull);
    });

    pageTest('edit mode switches the scroller off, the handles stay', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      await open(t);
      final l10n = pageL10n(t);
      expect(_bar, findsOneWidget);
      await t.tap(byAnyIconButton(l10n.plScreensEditList));
      await settlePlaylistPage(t);
      expect(_bar, findsNothing);
      expect(find.byType(KDragHandle), findsWidgets);
      await t.tap(byAnyIconButton(l10n.plScreensEditDone));
      await settlePlaylistPage(t);
      expect(_bar, findsOneWidget);
      handle.dispose();
    });

    pageTest('selecting songs keeps the scroller', (t) async {
      final handle = t.ensureSemantics();
      final (h, _) = await open(t);
      await t.longPress(find.text('Ann 03'));
      await settlePlaylistPage(t);
      expect(h.container.read(librarySelectionProvider).ids, isNotEmpty);
      expect(_bar, findsOneWidget);
      handle.dispose();
    });
  });
}
