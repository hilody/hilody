import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/search/online_search_controller.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/online/state/search/page_merge.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/online/ui/source/tab_play_bar.dart';
import 'package:hilody/src/online/ui/states/results_skeleton.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/online/ui/results/results_chips.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../screens/plugins/support/page_fixtures.dart';
import 'online_ui_support.dart';
import 'results_test_support.dart';

const _filters = [
  PageFilter(title: 'Songs & Videos', input: 'videos'),
  PageFilter(title: 'Playlists', input: 'playlists'),
];

/// Default answer shaped like YouTube's: top result, a list with its own
/// filter (8 rows), a shelf with its own.
SearchResults _defaultView({List<PageFilter> filters = _filters}) =>
    firstResults(
      OnlinePage(
        filters: filters,
        sections: [
          PageSection(
            title: 'Top result',
            layout: SectionLayout.top,
            cards: [topSong],
          ),
          PageSection(
            title: 'Songs',
            layout: SectionLayout.list,
            cards: songs(8),
            moreFilter: 'videos',
          ),
          PageSection(
            title: 'Mixes',
            layout: SectionLayout.shelf,
            cards: [playlistCard],
            moreFilter: 'playlists',
          ),
        ],
        next: 'n1',
      ),
    );

/// Only songs so far, with a filter for albums and one for artists.
SearchResults _songsOnlyView() => firstResults(
  OnlinePage(
    filters: const [
      PageFilter(title: 'Al', input: 'al', kind: OnlineCardKind.album),
      PageFilter(title: 'Ar', input: 'ar', kind: OnlineCardKind.artist),
    ],
    sections: [PageSection(layout: SectionLayout.list, cards: songs(3))],
  ),
);

OnlineCard _playlist(String id, String title) =>
    OnlineCard(kind: OnlineCardKind.playlist, id: id, title: title);

/// A source with an album shelf and no filter for it; its songs always have
/// a next page.
SearchResults _noFilterView({int rows = 3}) => firstResults(
  OnlinePage(
    sections: [
      PageSection(layout: SectionLayout.list, cards: songs(rows)),
      const PageSection(layout: SectionLayout.shelf, cards: [albumCard]),
    ],
    next: 'n1',
  ),
);

/// The chip line's own [label]: a part of "Tất cả" has the same title.
Finder _chip(String label) =>
    find.descendant(of: find.byType(ResultsChips), matching: find.text(label));

void _tall(WidgetTester tester) =>
    tester.view.physicalSize = const Size(412, 4000);

/// [_defaultView] with one filter that stands for no kind.
SearchResults _ownView() => _defaultView(
  filters: const [
    ..._filters,
    PageFilter(title: 'Radio', input: 'radio'),
  ],
);

/// Both bars of the first grey tile sit under the middle of its photo.
void _expectCentredBars(WidgetTester tester) {
  final tile = find.byType(KShelfSkeletonTile).first;
  final bars = find.descendant(
    of: find.descendant(of: tile, matching: find.byType(KSkeletonLine)),
    matching: find.byType(DecoratedBox),
  );
  expect(bars, findsNWidgets(2));
  for (var i = 0; i < 2; i++) {
    expect(
      tester.getCenter(bars.at(i)).dx,
      moreOrLessEquals(tester.getCenter(tile).dx, epsilon: 0.5),
    );
  }
}

SearchResults _gridView() => firstResults(
  OnlinePage(
    sections: [
      PageSection(
        layout: SectionLayout.shelf,
        cards: [
          for (var i = 0; i < 4; i++)
            OnlineCard(
              kind: OnlineCardKind.playlist,
              id: 'pl$i',
              title: 'Playlist $i',
            ),
        ],
      ),
    ],
  ),
  oneKind: true,
);

class _Page {
  _Page(this.harness, this.fakes, this.search, this.play);
  final OnlineHarness harness;
  final Map<String, FakeSearch> fakes;
  final FakeSearch search;
  final FakePlay play;
}

Future<_Page> _open(
  WidgetTester tester,
  OnlineSearchView view, {
  Map<String, OnlineSearchView> chips = const {},
}) async {
  final fakes = <String, FakeSearch>{};
  final play = FakePlay();
  final search = FakeSearch(view, searchKey);
  final h = await pumpOnline(
    tester,
    location: resultsLocation,
    search: search,
    overrides: [
      ...resultsOverrides(play),
      onlineFilteredSearchProvider.overrideWith2(
        (k) => fakes.putIfAbsent(
          k.filter,
          () => FakeSearch(
            chips[k.filter] ?? const SearchLoading(),
            k.search,
            k.filter,
          ),
        ),
      ),
    ],
  );
  return _Page(h, fakes, search, play);
}

Matcher get _selected => isSemantics(isSelected: true);

void _expectChip(WidgetTester tester, String label, {required bool on}) {
  final node = tester.getSemantics(_chip(label));
  expect(node, on ? _selected : isNot(_selected));
}

Future<void> _tap(WidgetTester tester, String text) async {
  // The test font is wide: the chip line may scroll sideways.
  await tester.ensureVisible(_chip(text));
  await tester.pumpAndSettle();
  await tester.tap(_chip(text));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('kind chips under the app names, then the source filters', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _open(
      tester,
      _defaultView(
        filters: const [
          PageFilter(title: 'Rock', input: 'rock'),
          ..._filters,
        ],
      ),
    );
    final labels = tester
        .widgetList<KChip>(find.byType(KChip))
        .map((c) => (c.label as Text).data);
    expect(labels, ['Tất cả', 'Bài hát', 'Playlist', 'Rock']);
    _expectChip(tester, 'Tất cả', on: true);
    _expectChip(tester, 'Playlist', on: false);
    semantics.dispose();
  });

  testWidgets('declared filters give their chips before any card of them', (
    tester,
  ) async {
    final page = await _open(
      tester,
      firstResults(
        OnlinePage(
          filters: const [
            PageFilter(
              title: 'Sets',
              input: 'sets',
              kind: OnlineCardKind.playlist,
            ),
            PageFilter(
              title: 'Creators',
              input: 'users',
              kind: OnlineCardKind.artist,
            ),
          ],
          sections: [PageSection(layout: SectionLayout.list, cards: songs(3))],
        ),
      ),
    );
    final labels = tester
        .widgetList<KChip>(find.byType(KChip))
        .map((c) => (c.label as Text).data);
    expect(labels, ['Tất cả', 'Bài hát', 'Nghệ sĩ', 'Playlist']);
    await _tap(tester, 'Nghệ sĩ');
    expect(page.fakes.keys, ['users']);
  });

  testWidgets('the chip line starts at the heading edge on a wide surface', (
    tester,
  ) async {
    await pumpOnline(
      tester,
      location: resultsLocation,
      width: 1400,
      search: FakeSearch(_defaultView(), searchKey),
      overrides: resultsOverrides(FakePlay()),
    );
    final heading = tester.getTopLeft(find.textContaining('Kết quả cho')).dx;
    final first = tester.getTopLeft(_chip('Tất cả')).dx;
    // The chip has inner padding: compare the chip's own box.
    final chipBox = tester.getTopLeft(
      find.ancestor(of: find.text('Tất cả'), matching: find.byType(KChip)),
    );
    expect(chipBox.dx, heading);
    expect(first, greaterThan(heading));
  });

  testWidgets('a source without filters still gets the chips of its kinds', (
    tester,
  ) async {
    await _open(tester, resultsOf());
    final labels = tester
        .widgetList<KChip>(find.byType(KChip))
        .map((c) => (c.label as Text).data);
    expect(labels, ['Tất cả', 'Bài hát', 'Album', 'Nghệ sĩ', 'Playlist']);
  });

  testWidgets('Tất cả cuts songs to 5 and each › picks the chip', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final page = await _open(tester, _defaultView());
    _tall(tester);
    await tester.pumpAndSettle();
    expect(find.byType(OnlineCardRow), findsNWidgets(5));
    // The plugin's titles give way to the app's.
    expect(find.text('Songs'), findsNothing);
    expect(find.text('Mixes'), findsNothing);
    expect(find.bySemanticsLabel('Chỉ bài hát'), findsOneWidget);
    expect(find.bySemanticsLabel('Chỉ playlist'), findsOneWidget);
    // Nothing on "Tất cả" asks for more.
    expect(page.search.loads, 0);
    expect(page.fakes, isEmpty);
    await tester.tap(find.bySemanticsLabel('Chỉ bài hát'));
    await tester.pumpAndSettle();
    _expectChip(tester, 'Bài hát', on: true);
    _expectChip(tester, 'Tất cả', on: false);
    expect(page.fakes.keys, ['videos']);
    semantics.dispose();
  });

  testWidgets('a kind chip keeps what was seen on top and adds under it', (
    tester,
  ) async {
    final page = await _open(tester, _defaultView());
    await _tap(tester, 'Playlist');
    // At once, with the filter still loading under it.
    expect(page.fakes['playlists']!.state, isA<SearchLoading>());
    expect(find.text("Today's Top Hits"), findsOneWidget);
    expect(find.byType(KShelfSkeletonTile), findsNWidgets(3));
    // A playlist card has no fill, so neither has its grey one: the cover is
    // as wide as the tile and the text starts where it does.
    final greyTile = find.byType(KShelfSkeletonTile).last;
    final greyCover = tester.getRect(
      find.descendant(of: greyTile, matching: find.byType(DecoratedBox)).first,
    );
    expect(greyCover.width, tester.getSize(greyTile).width);
    final greyBar = find.descendant(
      of: find.descendant(of: greyTile, matching: find.byType(KSkeletonLine)),
      matching: find.byType(DecoratedBox),
    );
    expect(tester.getTopLeft(greyBar.first).dx, greyCover.left);
    // The seen card and the last grey one, which is on the next row.
    final seen = tester.getRect(find.byType(OnlineCardTile));
    final below = tester.getRect(find.byType(KShelfSkeletonTile).last);
    expect(below.top, greaterThan(seen.bottom));
    page.fakes['playlists']!.emit(
      firstResults(
        OnlinePage(
          sections: [
            PageSection(
              layout: SectionLayout.list,
              cards: [
                for (final id in ['a', 'b', 'c']) _playlist(id, 'Mint $id'),
                playlistCard,
              ],
            ),
          ],
        ),
        oneKind: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(KShelfSkeletonTile), findsNothing);
    final titles = tester
        .widgetList<OnlineCardTile>(find.byType(OnlineCardTile))
        .map((t) => t.card.title);
    expect(titles, ["Today's Top Hits", 'Mint a', 'Mint b', 'Mint c']);
    // No card changes height or moves when the grey ones leave.
    expect(tester.getRect(find.byType(OnlineCardTile).first), seen);
    expect(tester.getRect(find.byType(OnlineCardTile).last), below);
  });

  for (final (chip, kind) in [
    ('Nghệ sĩ', KShelfSkeletonKind.artist),
    ('Album', KShelfSkeletonKind.album),
  ]) {
    testWidgets('$chip with nothing seen waits as a grid of its own cards', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _open(tester, _songsOnlyView());
      await _tap(tester, chip);
      final grey = tester
          .widgetList<KShelfSkeletonTile>(find.byType(KShelfSkeletonTile))
          .map((t) => t.kind);
      expect(grey, isNotEmpty);
      expect(grey.toSet(), {kind});
      if (kind == KShelfSkeletonKind.artist) _expectCentredBars(tester);
      expect(find.byType(ResultsSkeleton), findsNothing);
      expect(find.bySemanticsLabel('Đang tải'), findsOneWidget);
      semantics.dispose();
    });
  }

  testWidgets('the songs chip with nothing seen keeps the play bar room', (
    tester,
  ) async {
    final page = await _open(
      tester,
      firstResults(
        const OnlinePage(
          filters: [
            PageFilter(title: 'So', input: 'so', kind: OnlineCardKind.track),
          ],
          sections: [
            PageSection(layout: SectionLayout.shelf, cards: [albumCard]),
          ],
        ),
      ),
    );
    await _tap(tester, 'Bài hát');
    final bar = tester.widget<TabPlayBar>(find.byType(TabPlayBar));
    expect((bar.count, bar.onPlay, bar.onShuffle), (0, null, null));
    final waiting = tester.getTopLeft(find.byType(KMediaCardSkeletonList)).dy;
    page.fakes['so']!.emit(
      firstResults(
        OnlinePage(
          sections: [PageSection(layout: SectionLayout.list, cards: songs(3))],
        ),
        oneKind: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(OnlineCardRow).first).dy, waiting);
  });

  testWidgets('a source filter that declares its kind waits in that shape', (
    tester,
  ) async {
    // The first filter of a kind takes the app's chip; the second stays.
    await _open(
      tester,
      _defaultView(
        filters: const [
          PageFilter(title: 'So', input: 'so', kind: OnlineCardKind.track),
          PageFilter(title: 'Videos', input: 'v', kind: OnlineCardKind.track),
          PageFilter(title: 'Al', input: 'al', kind: OnlineCardKind.album),
          PageFilter(title: 'EPs', input: 'ep', kind: OnlineCardKind.album),
        ],
      ),
    );
    await _tap(tester, 'Videos');
    expect(find.byType(KMediaCardSkeletonList), findsOneWidget);
    expect(find.byType(KShelfSkeletonTile), findsNothing);
    expect(find.byType(ResultsSkeleton), findsNothing);
    expect(find.byType(TabPlayBar), findsNothing);
    await _tap(tester, 'EPs');
    final grey = tester
        .widgetList<KShelfSkeletonTile>(find.byType(KShelfSkeletonTile))
        .map((t) => t.kind);
    expect(grey.toSet(), {KShelfSkeletonKind.album});
    expect(find.byType(ResultsSkeleton), findsNothing);
  });

  testWidgets('back on Tất cả nothing changed and nothing runs again', (
    tester,
  ) async {
    final page = await _open(tester, _defaultView());
    await _tap(tester, 'Playlist');
    await _tap(tester, 'Tất cả');
    expect(find.text('Kết quả hàng đầu'), findsOneWidget);
    expect(find.text('Top result'), findsNothing);
    expect(find.byType(OnlineCardRow), findsWidgets);
    expect((page.search.loads, page.search.retries), (0, 0));
    final filtered = page.fakes['playlists']!;
    expect((filtered.loads, filtered.retries), (0, 0));
    expect((page.search.buildCount, filtered.buildCount), (1, 1));
  });

  // Offline drops the heading of a page with nothing seen; this one has cards.
  for (final kind in [OnlineFailureKind.server, OnlineFailureKind.network]) {
    testWidgets('a filter failed by ${kind.name} keeps what was seen and '
        'retries that search', (tester) async {
      final page = await _open(
        tester,
        _defaultView(),
        chips: {'playlists': SearchFailed(OnlineFailure(kind))},
      );
      await _tap(tester, 'Playlist');
      expect(find.text("Today's Top Hits"), findsOneWidget);
      expect(find.textContaining('Kết quả cho'), findsOneWidget);
      expect(find.byType(ResultsChips), findsOneWidget);
      await tester.tap(find.text('Thử lại'));
      expect(page.fakes['playlists']!.retries, 1);
      expect(page.search.retries, 0);
    });
  }

  testWidgets('offline on a chip with no card yet still leads back to Tất cả', (
    tester,
  ) async {
    final page = await _open(
      tester,
      firstResults(
        OnlinePage(
          sections: [
            PageSection(layout: SectionLayout.list, cards: [song('a', 'One')]),
          ],
          filters: const [
            PageFilter(
              title: 'Artists',
              input: 'users',
              kind: OnlineCardKind.artist,
            ),
          ],
        ),
        oneKind: false,
      ),
      chips: const {
        'users': SearchFailed(OnlineFailure(OnlineFailureKind.network)),
      },
    );
    await _tap(tester, 'Nghệ sĩ');
    expect(find.text('Thử lại'), findsOneWidget);
    await _tap(tester, 'Tất cả');
    expect(find.text('One'), findsOneWidget);
    expect(page.search.retries, 0);
  });

  testWidgets('a kind without a filter pages only when the user scrolls', (
    tester,
  ) async {
    final page = await _open(tester, _noFilterView());
    await _tap(tester, 'Album');
    expect(find.text('After Hours'), findsOneWidget);
    // Rebuilds, and the page it may get, ask for nothing.
    page.search.emit(_noFilterView(rows: 4));
    await tester.pumpAndSettle();
    page.search.emit(_noFilterView());
    await tester.pumpAndSettle();
    expect(page.search.loads, 0);
    expect(find.text('Đang tải thêm…'), findsNothing);
    expect(page.fakes, isEmpty);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(page.search.loads, 1);
  });

  testWidgets('a kind without a filter pages once for each scroll to the end, '
      'however it is made', (tester) async {
    final page = await _open(tester, _noFilterView(rows: 30));
    await _tap(tester, 'Bài hát');
    final list = find.byType(CustomScrollView);
    final controller = tester.widget<CustomScrollView>(list).controller!;
    var loads = 0;
    // The page asked for arrives, adding nothing.
    Future<void> arrive() async {
      page.search.emit(_noFilterView(rows: 30));
      await tester.pumpAndSettle();
    }

    Future<void> expectOneMore() async {
      await tester.pumpAndSettle();
      expect(page.search.loads, ++loads);
    }

    // One long drag from the top.
    await tester.drag(list, const Offset(0, -5000));
    await expectOneMore();
    expect(find.text('Đang tải thêm…'), findsOneWidget);
    await arrive();
    tester.view.physicalSize = const Size(412, 900);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(412, 800);
    await tester.pumpAndSettle();
    expect(page.search.loads, loads);

    // A wheel, coming down from above and then turned again at the end.
    final mouse = TestPointer(2, PointerDeviceKind.mouse)
      ..hover(tester.getCenter(list));
    Future<void> wheel(double dy) async {
      await tester.sendEventToBinding(mouse.scroll(Offset(0, dy)));
      await tester.pumpAndSettle();
    }

    await wheel(-2000);
    expect(page.search.loads, loads);
    await wheel(5000);
    await expectOneMore();
    await arrive();
    await wheel(100);
    await expectOneMore();
    await arrive();

    // A page key.
    controller.jumpTo(controller.position.maxScrollExtent - 900);
    await tester.pumpAndSettle();
    expect(page.search.loads, loads);
    final inRow = find.descendant(
      of: find.byType(OnlineCardRow).last,
      matching: find.byType(Text),
    );
    Focus.of(tester.element(inRow.first)).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await expectOneMore();
  });

  testWidgets('a page that lands while the finger is down starts no second '
      'one', (tester) async {
    final page = await _open(tester, _noFilterView(rows: 30));
    await _tap(tester, 'Bài hát');
    final list = find.byType(CustomScrollView);
    final position = tester.widget<CustomScrollView>(list).controller!.position;
    // Moving near the end asks once; that page arrives before the finger.
    position.jumpTo(position.maxScrollExtent - 300);
    await tester.pumpAndSettle();
    expect(page.search.loads, 1);
    page.search.emit(_noFilterView(rows: 30));
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(tester.getCenter(list));
    // The first move only wins the gesture, it scrolls nothing.
    await finger.moveBy(const Offset(0, -30));
    await finger.moveBy(const Offset(0, -60));
    await tester.pump();
    expect(page.search.loads, 2);
    page.search.emit(_noFilterView(rows: 30));
    await tester.pump();
    await finger.moveBy(const Offset(0, -60));
    await finger.up();
    await tester.pumpAndSettle();
    expect(page.search.loads, 2);
  });

  testWidgets('a filter that answers other kinds too pages only by scroll', (
    tester,
  ) async {
    final page = await _open(
      tester,
      _defaultView(),
      chips: {
        'videos': firstResults(
          OnlinePage(
            sections: [
              PageSection(
                layout: SectionLayout.list,
                cards: [...songs(2), playlistCard],
              ),
            ],
            next: 'v2',
          ),
          oneKind: true,
        ),
      },
    );
    _tall(tester);
    await _tap(tester, 'Bài hát');
    // Its pages may never lengthen the list: none is asked for on its own.
    expect(page.fakes['videos']!.loads, 0);
    expect(find.text('Đang tải thêm…'), findsNothing);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(page.fakes['videos']!.loads, 1);
  });

  testWidgets('a very long source name fits a narrow phone at 200 % text', (
    tester,
  ) async {
    final name = 'Nguồn nhạc ' * 20;
    await pumpOnline(
      tester,
      location: resultsLocation,
      width: 320,
      textScale: 2,
      plugin: AsyncData(pageRow(name: name, kind: 'streaming')),
      search: FakeSearch(_defaultView(), searchKey),
      overrides: [
        ...resultsOverrides(FakePlay()),
        onlineFilteredSearchProvider.overrideWith2(
          (k) => FakeSearch(
            const SearchFailed(OnlineFailure(OnlineFailureKind.server)),
            k.search,
            k.filter,
          ),
        ),
      ],
    );
    expect(tester.takeException(), isNull);
    // The failure band under the seen cards names the source.
    await _tap(tester, 'Playlist');
    await tester.scrollUntilVisible(
      find.text('Thử lại'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.textContaining(name.trim()), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the songs chip plays the rows on screen', (tester) async {
    final page = await _open(
      tester,
      _defaultView(),
      chips: {
        'videos': firstResults(
          OnlinePage(
            sections: [
              PageSection(
                layout: SectionLayout.list,
                cards: [song('new', 'Levitating'), ...songs(2)],
              ),
            ],
            next: 'v2',
          ),
          oneKind: true,
        ),
      },
    );
    await _tap(tester, 'Bài hát');
    _tall(tester);
    await tester.pumpAndSettle();
    // The top card, the 8 seen rows, then the one new row.
    expect(find.text('10+ bài'), findsOneWidget);
    final shown = ['top', for (var i = 0; i < 8; i++) 's$i', 'new'];
    await tester.tap(find.text('Levitating'));
    await tester.pumpAndSettle();
    expect(page.play.calls.last.cards.map((c) => c.id), shown);
    expect(page.play.calls.last.tapped, 9);
    await tester.tap(iconButton(KIcons.play));
    await tester.pumpAndSettle();
    expect(page.play.calls.last.cards.map((c) => c.id), shown);
    expect(page.play.calls.last.tapped, isNull);
    page.fakes['videos']!.emit(const SearchEmpty());
    await tester.pumpAndSettle();
    expect(find.text('9 bài'), findsOneWidget);
  });

  testWidgets('1000 songs at 200 % text build', (tester) async {
    await pumpOnline(
      tester,
      location: resultsLocation,
      textScale: 2,
      search: FakeSearch(_noFilterView(rows: 1000), searchKey),
      overrides: resultsOverrides(FakePlay()),
    );
    await _tap(tester, 'Bài hát');
    // At the row cap the list is over: the exact count.
    expect(find.textContaining(RegExp(r'^1.?000 bài$')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a source filter with other kinds of cards shows a grid', (
    tester,
  ) async {
    final page = await _open(tester, _ownView(), chips: {'radio': _gridView()});
    await _tap(tester, 'Radio');
    expect(page.fakes.keys, ['radio']);
    expect(find.byType(OnlineCardTile), findsNWidgets(4));
    expect(find.byType(OnlineCardRow), findsNothing);
    // One-kind view: no section title.
    expect(find.text('Songs'), findsNothing);
    expect(find.text('Kết quả hàng đầu'), findsNothing);
  });

  testWidgets('chips stay while a chip loads, fails or has no result', (
    tester,
  ) async {
    final page = await _open(tester, _ownView());
    await _tap(tester, 'Radio');
    expect(page.fakes['radio']!.state, isA<SearchLoading>());
    expect(find.byType(ResultsChips), findsOneWidget);
    expect(find.textContaining('Kết quả cho'), findsOneWidget);

    page.fakes['radio']!.emit(const SearchEmpty());
    await tester.pumpAndSettle();
    expect(find.byType(ResultsChips), findsOneWidget);
    expect(find.textContaining('không có kết quả'), findsOneWidget);
    // The hint belongs to a search with no results at all, not to one chip.
    expect(
      find.text('Thử từ khoá khác, hoặc tìm trên nguồn khác.'),
      findsNothing,
    );

    page.fakes['radio']!.emit(
      const SearchFailed(OnlineFailure(OnlineFailureKind.server)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ResultsChips), findsOneWidget);
  });

  testWidgets('a late answer of the old chip is never shown', (tester) async {
    final page = await _open(tester, _ownView(), chips: {'radio': _gridView()});
    await _tap(tester, 'Bài hát');
    final old = page.fakes['videos']!;
    // Keeps the old chip's state alive: its answer arrives after the switch.
    final sub = page.harness.container.listen(
      onlineFilteredSearchProvider((search: searchKey, filter: 'videos')),
      (_, _) {},
    );
    addTearDown(sub.close);
    await _tap(tester, 'Radio');
    old.emit(
      firstResults(
        OnlinePage(
          sections: [PageSection(layout: SectionLayout.list, cards: songs(3))],
        ),
        oneKind: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(OnlineCardRow), findsNothing);
    expect(find.byType(OnlineCardTile), findsNWidgets(4));
  });

  testWidgets('Back from a pushed page keeps the chip and its rows', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final page = await _open(tester, _ownView(), chips: {'radio': _gridView()});
    await _tap(tester, 'Radio');
    unawaited(page.harness.router.push('/online/search/$sourceId'));
    await tester.pumpAndSettle();
    page.harness.router.pop();
    await tester.pumpAndSettle();
    _expectChip(tester, 'Radio', on: true);
    expect(find.byType(OnlineCardTile), findsNWidgets(4));
    semantics.dispose();
  });

  // A short chip must not page while the page builds; only a long one shows
  // that the jump to the top happens at all.
  for (final count in [3, 40]) {
    testWidgets('a chip switched to a cached chip of $count cards starts at '
        'the top without loading a page mid-build', (tester) async {
      final page = await _open(
        tester,
        _ownView(),
        chips: {
          'videos': firstResults(
            OnlinePage(
              sections: [
                PageSection(layout: SectionLayout.list, cards: songs(30)),
              ],
            ),
            oneKind: true,
          ),
          'radio': firstResults(
            OnlinePage(
              sections: [
                PageSection(
                  layout: SectionLayout.shelf,
                  cards: [
                    for (var i = 0; i < count; i++)
                      OnlineCard(
                        kind: OnlineCardKind.playlist,
                        id: 'pl$i',
                        title: 'Playlist $i',
                      ),
                  ],
                ),
              ],
              next: 'p2',
            ),
            oneKind: true,
          ),
        },
      );
      // Seen before: its answer is kept when the chip is chosen again.
      final keep = page.harness.container.listen(
        onlineFilteredSearchProvider((search: searchKey, filter: 'radio')),
        (_, _) {},
      );
      addTearDown(keep.close);
      await _tap(tester, 'Bài hát');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -60));
      await tester.pumpAndSettle();
      await _tap(tester, 'Radio');
      expect(tester.takeException(), isNull);
      final scroll = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );
      expect(scroll.controller!.offset, 0);
    });
  }

  testWidgets('loadMore and config retry go to the chosen chip', (
    tester,
  ) async {
    final page = await _open(
      tester,
      _ownView(),
      chips: {
        'videos': firstResults(
          OnlinePage(
            sections: [
              PageSection(layout: SectionLayout.list, cards: songs(30)),
            ],
            next: 'v2',
          ),
          oneKind: true,
        ),
      },
    );
    await _tap(tester, 'Bài hát');
    final before = page.search.loads;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -5000));
    await tester.pumpAndSettle();
    expect(page.fakes['videos']!.loads, 1);
    expect(page.search.loads, before);

    final status = page.harness.container.read(testConfigStatus.notifier);
    status.set(AsyncData(configStatus(missing: ['API key'])));
    await tester.pump();
    status.set(AsyncData(configStatus()));
    await tester.pump();
    expect(page.fakes['videos']!.configChanged, 1);
    expect(page.search.configChanged, 0);
  });

  testWidgets('a cut list plays only the rows on screen', (tester) async {
    final page = await _open(tester, _defaultView());
    await tester.tap(find.text('Starboy 2'));
    await tester.pumpAndSettle();
    final ids = [for (final c in page.play.calls.single.cards) c.id];
    expect(ids, ['top', 's0', 's1', 's2', 's3', 's4']);
  });

  testWidgets('another query starts at Tất cả after the line was scrolled', (
    tester,
  ) async {
    final h = await pumpOnline(
      tester,
      location: resultsLocation,
      overrides: resultsOverrides(FakePlay()),
    );
    (h.container.read(
      onlineSourceSearchProvider(searchKey).notifier,
    ) as FakeSearch).emit(_ownView());
    await tester.pumpAndSettle();
    final start = tester.getTopLeft(_chip('Tất cả')).dx;
    await tester.drag(_chip('Playlist'), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(_chip('Tất cả')).dx, lessThan(start));
    unawaited(h.router.replace(OnlineLocations.results(sourceId, 'dua lipa')));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(_chip('Tất cả')).dx, start);
  });

  testWidgets('another query starts on Tất cả', (tester) async {
    final semantics = tester.ensureSemantics();
    // No shared fake: every query gets its own loading controller.
    final h = await pumpOnline(
      tester,
      location: resultsLocation,
      overrides: [
        ...resultsOverrides(FakePlay()),
        onlineFilteredSearchProvider.overrideWith2(
          (k) => FakeSearch(const SearchLoading(), k.search, k.filter),
        ),
      ],
    );
    (h.container.read(
      onlineSourceSearchProvider(searchKey).notifier,
    ) as FakeSearch).emit(_ownView());
    await tester.pumpAndSettle();
    await _tap(tester, 'Radio');
    _expectChip(tester, 'Radio', on: true);
    unawaited(h.router.replace(OnlineLocations.results(sourceId, 'dua lipa')));
    await tester.pumpAndSettle();
    // Only the waiting line: nothing of the old search's chips.
    expect(_chip('Radio'), findsNothing);
    final waiting = tester.getRect(find.byType(ResultsChips));
    (h.container.read(
      onlineSourceSearchProvider((installId: sourceId, query: 'dua lipa'))
          .notifier,
    ) as FakeSearch).emit(_ownView());
    await tester.pumpAndSettle();
    _expectChip(tester, 'Tất cả', on: true);
    expect(tester.getRect(find.byType(ResultsChips)), waiting);
    semantics.dispose();
  });

  testWidgets('on a phone the chip line overflows, starts at the gutter and '
      'scrolls', (tester) async {
    await _open(tester, _ownView());
    final scroll = tester.widget<SingleChildScrollView>(
      find.descendant(
        of: find.byType(ResultsChips),
        matching: find.byType(SingleChildScrollView),
      ),
    );
    final position = scroll.controller!.position;
    expect(position.maxScrollExtent, greaterThan(0));
    expect(position.pixels, 0);
    final chipLeft = tester.getTopLeft(
      find.ancestor(of: find.text('Tất cả'), matching: find.byType(KChip)),
    );
    expect(
      chipLeft.dx,
      tester.getTopLeft(find.textContaining('Kết quả cho')).dx,
    );
  });

  testWidgets('choosing an off-screen chip reveals it and keeps the page '
      'where it is', (tester) async {
    const many = [
      PageFilter(title: 'Alpha', input: 'a'),
      PageFilter(title: 'Bravo', input: 'b'),
      PageFilter(title: 'Charlie', input: 'c'),
      PageFilter(title: 'Delta', input: 'd'),
      PageFilter(title: 'Playlists', input: 'playlists'),
    ];
    final view = firstResults(
      OnlinePage(
        filters: many,
        sections: [
          const PageSection(
            title: 'Mixes',
            layout: SectionLayout.shelf,
            cards: [playlistCard],
            moreFilter: 'playlists',
          ),
        ],
      ),
    );
    await _open(tester, view);
    final scrollOf = find.descendant(
      of: find.byType(ResultsChips),
      matching: find.byType(SingleChildScrollView),
    );
    final row = tester.widget<SingleChildScrollView>(scrollOf).controller!;
    expect(row.offset, 0);
    final page = tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    await _tap(tester, 'Delta');
    await tester.pumpAndSettle();
    expect(row.offset, greaterThan(0));
    final box = tester.getRect(
      find.ancestor(of: _chip('Delta'), matching: find.byType(KChip)),
    );
    expect(box.left, greaterThanOrEqualTo(0));
    expect(box.right, lessThanOrEqualTo(412));
    expect(page.controller!.offset, 0);
  });
}
