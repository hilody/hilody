import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/search/online_search_controller.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/online/state/search/page_merge.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/online/ui/search/results_chips.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'online_ui_support.dart';
import 'results_test_support.dart';

const _filters = [
  PageFilter(title: 'Songs & Videos', input: 'videos'),
  PageFilter(title: 'Playlists', input: 'playlists'),
];

/// Default answer shaped like YouTube's: top result, a list with its own
/// chip (8 rows), a shelf.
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
          ),
        ],
        next: 'n1',
      ),
    );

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
  final node = tester.getSemantics(find.text(label));
  expect(node, on ? _selected : isNot(_selected));
}

Future<void> _tap(WidgetTester tester, String text) async {
  // The test font is wide: the chip line may scroll sideways.
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('chips come from the default answer, Tất cả chosen first', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _open(tester, _defaultView());
    expect(find.byType(ResultsChips), findsOneWidget);
    expect(find.text('Songs & Videos'), findsOneWidget);
    expect(find.text('Playlists'), findsOneWidget);
    _expectChip(tester, 'Tất cả', on: true);
    _expectChip(tester, 'Playlists', on: false);
    semantics.dispose();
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
    final first = tester.getTopLeft(find.text('Tất cả')).dx;
    // The chip has inner padding: compare the chip's own box.
    final chipBox = tester.getTopLeft(
      find.ancestor(of: find.text('Tất cả'), matching: find.byType(KChip)),
    );
    expect(chipBox.dx, heading);
    expect(first, greaterThan(heading));
  });

  testWidgets('no chips when the answer has no filters', (tester) async {
    await _open(tester, resultsOf());
    expect(find.byType(ResultsChips), findsNothing);
    expect(find.text('Tất cả'), findsNothing);
  });

  testWidgets('a list without a matching chip shows every row', (tester) async {
    await _open(tester, resultsOf(rows: 8));
    tester.view.physicalSize = const Size(412, 4000);
    await tester.pumpAndSettle();
    expect(find.byType(OnlineCardRow), findsNWidgets(8));
    // Only the Mixes shelf has a ›; the list has none.
    expect(iconButton(KIcons.chevronRight), findsOneWidget);
  });

  testWidgets('the list of a chip shows 5 rows and a › that picks the chip', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final page = await _open(
      tester,
      _defaultView(),
      chips: {
        'videos': firstResults(
          OnlinePage(
            sections: [
              PageSection(layout: SectionLayout.list, cards: songs(8)),
            ],
          ),
          oneKind: true,
        ),
      },
    );
    expect(find.byType(OnlineCardRow), findsNWidgets(5));
    // The › that picks a chip says so, not "see all".
    expect(find.bySemanticsLabel('Chỉ songs & videos'), findsOneWidget);
    expect(find.bySemanticsLabel('Chỉ bài hát'), findsNothing);
    expect(find.bySemanticsLabel('Xem tất cả: Songs'), findsNothing);
    // The paging section is cut on screen: it does not page.
    expect(
      (page.harness.container.read(
        onlineSourceSearchProvider(searchKey),
      ) as SearchResults).next,
      isNull,
    );
    await tester.tap(iconButton(KIcons.chevronRight));
    await tester.pumpAndSettle();
    _expectChip(tester, 'Songs & Videos', on: true);
    _expectChip(tester, 'Tất cả', on: false);
    expect(page.fakes.keys, ['videos']);
    expect(find.byType(OnlineCardRow), findsNWidgets(8));
    semantics.dispose();
  });

  testWidgets('a shelf with a chip filter: › picks that chip', (tester) async {
    final semantics = tester.ensureSemantics();
    final view = firstResults(
      OnlinePage(
        filters: _filters,
        sections: [
          PageSection(
            title: 'Playlists',
            layout: SectionLayout.shelf,
            cards: [playlistCard, albumCard],
            moreFilter: 'playlists',
          ),
        ],
      ),
    );
    await _open(tester, view, chips: {'playlists': _gridView()});
    expect(find.bySemanticsLabel('Chỉ playlists'), findsOneWidget);
    expect(find.bySemanticsLabel('Xem tất cả: Playlists'), findsNothing);
    await tester.tap(iconButton(KIcons.chevronRight));
    await tester.pumpAndSettle();
    _expectChip(tester, 'Playlists', on: true);
    _expectChip(tester, 'Tất cả', on: false);
    semantics.dispose();
  });

  testWidgets('a chip with only cards of other kinds shows a grid', (
    tester,
  ) async {
    final page = await _open(
      tester,
      _defaultView(),
      chips: {'playlists': _gridView()},
    );
    await _tap(tester, 'Playlists');
    expect(page.fakes.keys, ['playlists']);
    expect(find.byType(OnlineCardTile), findsNWidgets(4));
    expect(find.byType(OnlineCardRow), findsNothing);
    // One-kind view: no section title.
    expect(find.text('Songs'), findsNothing);
    expect(find.text('Top result'), findsNothing);
  });

  testWidgets('chips stay while a chip loads, fails or has no result', (
    tester,
  ) async {
    final page = await _open(tester, _defaultView());
    await _tap(tester, 'Playlists');
    expect(page.fakes['playlists']!.state, isA<SearchLoading>());
    expect(find.byType(ResultsChips), findsOneWidget);
    expect(find.textContaining('Kết quả cho'), findsOneWidget);

    page.fakes['playlists']!.emit(const SearchEmpty());
    await tester.pumpAndSettle();
    expect(find.byType(ResultsChips), findsOneWidget);
    expect(find.textContaining('không có kết quả'), findsOneWidget);
    // The hint belongs to a search with no results at all, not to one chip.
    expect(
      find.text('Thử từ khoá khác, hoặc tìm trên nguồn khác.'),
      findsNothing,
    );

    page.fakes['playlists']!.emit(
      const SearchFailed(OnlineFailure(OnlineFailureKind.server)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ResultsChips), findsOneWidget);
  });

  testWidgets('a late answer of the old chip is never shown', (tester) async {
    final page = await _open(
      tester,
      _defaultView(),
      chips: {'playlists': _gridView()},
    );
    await _tap(tester, 'Songs & Videos');
    final old = page.fakes['videos']!;
    // Keeps the old chip's state alive: its answer arrives after the switch.
    final sub = page.harness.container.listen(
      onlineFilteredSearchProvider((search: searchKey, filter: 'videos')),
      (_, _) {},
    );
    addTearDown(sub.close);
    await _tap(tester, 'Playlists');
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

  testWidgets('choosing Tất cả again shows the default answer', (tester) async {
    await _open(tester, _defaultView());
    await _tap(tester, 'Playlists');
    await _tap(tester, 'Tất cả');
    expect(find.text('Top result'), findsOneWidget);
    expect(find.byType(OnlineCardRow), findsNWidgets(5));
  });

  testWidgets('Back from a pushed page keeps the chip and its rows', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final page = await _open(
      tester,
      _defaultView(),
      chips: {'playlists': _gridView()},
    );
    await _tap(tester, 'Playlists');
    unawaited(page.harness.router.push('/online/search/$sourceId'));
    await tester.pumpAndSettle();
    page.harness.router.pop();
    await tester.pumpAndSettle();
    _expectChip(tester, 'Playlists', on: true);
    expect(find.byType(OnlineCardTile), findsNWidgets(4));
    semantics.dispose();
  });

  testWidgets('a chip switched to a cached short chip jumps to the top '
      'without loading a page mid-build', (tester) async {
    final page = await _open(
      tester,
      _defaultView(),
      chips: {
        'videos': firstResults(
          OnlinePage(
            sections: [
              PageSection(layout: SectionLayout.list, cards: songs(30)),
            ],
          ),
          oneKind: true,
        ),
        'playlists': firstResults(
          OnlinePage(
            sections: [
              PageSection(
                layout: SectionLayout.shelf,
                cards: [
                  for (var i = 0; i < 3; i++)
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
      onlineFilteredSearchProvider((search: searchKey, filter: 'playlists')),
      (_, _) {},
    );
    addTearDown(keep.close);
    await _tap(tester, 'Songs & Videos');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -60));
    await tester.pumpAndSettle();
    await _tap(tester, 'Playlists');
    expect(tester.takeException(), isNull);
    final scroll = tester.widget<CustomScrollView>(
      find.byType(CustomScrollView),
    );
    expect(scroll.controller!.offset, 0);
  });

  testWidgets('loadMore and config retry go to the chosen chip', (
    tester,
  ) async {
    final page = await _open(
      tester,
      _defaultView(),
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
    await _tap(tester, 'Songs & Videos');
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
    ) as FakeSearch).emit(_defaultView());
    await tester.pumpAndSettle();
    await _tap(tester, 'Playlists');
    _expectChip(tester, 'Playlists', on: true);
    unawaited(h.router.replace(OnlineLocations.results(sourceId, 'dua lipa')));
    await tester.pumpAndSettle();
    expect(find.text('Playlists'), findsNothing);
    (h.container.read(
      onlineSourceSearchProvider((installId: sourceId, query: 'dua lipa'))
          .notifier,
    ) as FakeSearch).emit(_defaultView());
    await tester.pumpAndSettle();
    _expectChip(tester, 'Tất cả', on: true);
    semantics.dispose();
  });

  testWidgets('on a phone the chip line overflows, starts at the gutter and '
      'scrolls', (tester) async {
    await _open(tester, _defaultView());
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
    expect(chipLeft.dx, tester.getTopLeft(find.textContaining('Kết quả')).dx);
  });

  testWidgets('choosing an off-screen chip reveals it and keeps the page '
      'where it is', (tester) async {
    const many = [
      PageFilter(title: 'Alpha', input: 'a'),
      PageFilter(title: 'Bravo', input: 'b'),
      PageFilter(title: 'Charlie', input: 'c'),
      PageFilter(title: 'Delta', input: 'd'),
      PageFilter(title: 'Videos', input: 'videos'),
    ];
    final view = firstResults(
      OnlinePage(
        filters: many,
        sections: [
          PageSection(
            title: 'Songs',
            layout: SectionLayout.list,
            cards: songs(8),
            moreFilter: 'videos',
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
    await tester.tap(iconButton(KIcons.chevronRight));
    await tester.pumpAndSettle();
    expect(row.offset, greaterThan(0));
    final box = tester.getRect(
      find.ancestor(of: find.text('Videos'), matching: find.byType(KChip)),
    );
    expect(box.left, greaterThanOrEqualTo(0));
    expect(box.right, lessThanOrEqualTo(412));
    expect(page.controller!.offset, 0);
  });
}
