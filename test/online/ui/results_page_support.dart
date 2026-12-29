import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/search/online_search_controller.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:material_ui/material_ui.dart';

import 'online_ui_support.dart';
import 'results_test_support.dart';

Future<(OnlineHarness, FakeSearch, FakePlay)> openResults(
  WidgetTester tester,
  OnlineSearchView view, {
  double width = 412,
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  final search = FakeSearch(view, searchKey);
  final play = FakePlay();
  final h = await pumpOnline(
    tester,
    location: resultsLocation,
    width: width,
    textScale: textScale,
    brightness: brightness,
    search: search,
    overrides: resultsOverrides(play),
  );
  return (h, search, play);
}

/// Opens one of the source's own filters, answering [view]: the list that
/// pages on by itself.
Future<FakeSearch> openOwnFilter(
  WidgetTester tester,
  SearchResults view,
) async {
  late final FakeSearch filtered;
  await pumpOnline(
    tester,
    location: resultsLocation,
    search: FakeSearch(
      const SearchResults(
        sections: [],
        rowsLoaded: 0,
        filters: [PageFilter(title: 'Radio', input: 'radio')],
      ),
      searchKey,
    ),
    overrides: [
      ...resultsOverrides(FakePlay()),
      onlineFilteredSearchProvider.overrideWith2(
        (k) => filtered = FakeSearch(view, k.search, k.filter),
      ),
    ],
  );
  await tester.tap(find.text('Radio'));
  await tester.pumpAndSettle();
  return filtered;
}

/// The one-kind answer of a filter: [rows] songs and a next page.
SearchResults filterPage(
  int rows,
  String next, [
  PagingState paging = const PagingIdle(),
]) => SearchResults(
  sections: [PageSection(layout: SectionLayout.list, cards: songs(rows))],
  pagingSection: 0,
  next: next,
  rowsLoaded: rows,
  paging: paging,
  oneKind: true,
);
