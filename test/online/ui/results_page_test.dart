import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'online_ui_support.dart';
import 'results_test_support.dart';

import 'results_page_support.dart';

const _title = 'Kết quả cho “the weeknd”';
const _more = 'Đang tải thêm…';

Finder get _headerTitle =>
    find.descendant(of: find.byType(PageHeader), matching: find.text(_title));

double _y(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

void main() {
  testWidgets('parts follow the app order under the top result', (
    tester,
  ) async {
    await openResults(tester, resultsOf());
    tester.view.physicalSize = const Size(412, 4000);
    await tester.pumpAndSettle();
    final order = [
      for (final t in ['Top result', 'Bài hát', 'Album', 'Nghệ sĩ', 'Playlist'])
        // The chip of the same name comes first in the tree.
        tester.getTopLeft(find.text(t).last).dy,
    ];
    expect(order, [...order]..sort());
    expect(find.text('Blinding Lights'), findsOneWidget);
  });

  testWidgets('the title sits in the content, then moves into the header', (
    tester,
  ) async {
    await openResults(tester, resultsOf(rows: 19));
    expect(find.text(_title), findsOneWidget);
    expect(_headerTitle, findsNothing);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(_headerTitle, findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await tester.pumpAndSettle();
    expect(_headerTitle, findsNothing);
  });

  testWidgets('Tất cả lists five songs, their chip every row', (tester) async {
    await openResults(tester, resultsOf(rows: 19));
    tester.view.physicalSize = const Size(412, 4000);
    await tester.pumpAndSettle();
    expect(find.byType(OnlineCardRow), findsNWidgets(5));
    await tester.tap(find.text('Bài hát').first);
    await tester.pumpAndSettle();
    // The top result's song, then the 19 of the list.
    expect(find.byType(OnlineCardRow), findsNWidgets(20));
  });

  testWidgets('shelf cards do nothing on tap', (tester) async {
    final semantics = tester.ensureSemantics();
    final (_, _, play) = await openResults(tester, resultsOf());
    tester.view.physicalSize = const Size(412, 4000);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.text('After Hours')),
      isNot(isSemantics(hasTapAction: true)),
    );
    await tester.tap(find.text('After Hours'));
    await tester.tap(find.text('Dua Lipa'));
    await tester.pumpAndSettle();
    expect(play.calls, isEmpty);
    semantics.dispose();
  });

  testWidgets('footer shows while a next page exists, not at the end', (
    tester,
  ) async {
    final filtered = await openOwnFilter(tester, filterPage(30, 'p2'));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text(_more), findsOneWidget);
    filtered.emit(resultsOf());
    await tester.pumpAndSettle();
    expect(find.text(_more), findsNothing);
  });

  testWidgets('scrolling to the end asks for the next page once', (
    tester,
  ) async {
    final filtered = await openOwnFilter(tester, filterPage(30, 'p2'));
    expect(filtered.loads, 0);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(filtered.loads, 1);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(filtered.loads, 1);
  });

  testWidgets('Tất cả never pages', (tester) async {
    final (_, search, _) = await openResults(
      tester,
      resultsOf(rows: 30, next: 'p2'),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(search.loads, 0);
    expect(find.text(_more), findsNothing);
  });

  testWidgets('a short first page with a next token loads more', (
    tester,
  ) async {
    final filtered = await openOwnFilter(tester, filterPage(1, 'p2'));
    expect(filtered.loads, 1);
  });

  testWidgets('a short next page reads on, a failed one does not', (
    tester,
  ) async {
    // One list and nothing else: the page stays shorter than the window.
    final filtered = await openOwnFilter(tester, filterPage(1, 'p2'));
    expect(filtered.loads, 1);
    filtered.emit(filterPage(2, 'p3'));
    await tester.pumpAndSettle();
    expect(filtered.loads, 2);

    filtered.emit(
      filterPage(
        2,
        'p3',
        const PagingFailed(OnlineFailure(OnlineFailureKind.internal)),
      ),
    );
    await tester.pumpAndSettle();
    expect(filtered.loads, 2);
  });

  testWidgets('loading shows the heading and no rows', (tester) async {
    await openResults(tester, const SearchLoading());
    expect(find.text(_title), findsOneWidget);
    expect(find.byType(OnlineCardRow), findsNothing);
  });

  testWidgets('heading is headlineSmall w700 (24/32)', (tester) async {
    await openResults(tester, resultsOf());
    final style = tester.widget<Text>(find.text(_title)).style!;
    final expected = Theme.of(tester.element(find.byType(KGridHeading)))
        .textTheme
        .headlineSmall!;
    expect(style.fontSize, expected.fontSize);
    expect(style.height, expected.height);
    expect(style.fontWeight, FontWeight.w700);
  });

  testWidgets('loading and results keep the title out of the header', (
    tester,
  ) async {
    final (_, search, _) = await openResults(tester, const SearchLoading());
    PageHeader header() => tester.widget<PageHeader>(find.byType(PageHeader));
    expect(header().titleInContent, isTrue);
    search.emit(resultsOf());
    await tester.pumpAndSettle();
    expect(header().titleInContent, isTrue);
    search.emit(const SearchEmpty());
    await tester.pumpAndSettle();
    expect(header().titleInContent, isFalse);
  });

  testWidgets('a plugin reported gone leaves to the page below', (
    tester,
  ) async {
    final search = FakeSearch(const SearchLoading(), searchKey);
    final h = await pumpOnline(
      tester,
      search: search,
      overrides: resultsOverrides(FakePlay()),
    );
    unawaited(h.router.push(resultsLocation));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    search.emit(
      const SearchFailed(OnlineFailure(OnlineFailureKind.pluginMissing)),
    );
    await tester.pumpAndSettle();
    expect(h.location, '/online/search/$sourceId');
  });
}
