import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/ui/rows/online_song_row.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../packages/kanaru_ui/test/support/finders.dart'
    show byIconButton;
import 'online_ui_support.dart';
import 'results_test_support.dart';

const _title = 'Kết quả cho “the weeknd”';
const _more = 'Đang tải thêm…';

Future<(OnlineHarness, FakeSearch, FakePlay)> _open(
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

Finder get _headerTitle =>
    find.descendant(of: find.byType(PageHeader), matching: find.text(_title));

double _y(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

void main() {
  testWidgets('sections follow the plugin order', (tester) async {
    await _open(tester, resultsOf());
    final top = _y(tester, 'Top result');
    final list = _y(tester, 'Tracks');
    final shelf = _y(tester, 'Playlists');
    expect(top, lessThan(list));
    expect(list, lessThan(shelf));
    expect(find.text('Blinding Lights'), findsOneWidget);
  });

  testWidgets('the title sits in the content, then moves into the header', (
    tester,
  ) async {
    await _open(tester, resultsOf(rows: 19));
    expect(find.text(_title), findsOneWidget);
    expect(_headerTitle, findsNothing);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(_headerTitle, findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await tester.pumpAndSettle();
    expect(_headerTitle, findsNothing);
  });

  testWidgets('every row of the list shows', (tester) async {
    await _open(tester, resultsOf(rows: 19));
    tester.view.physicalSize = const Size(412, 4000);
    await tester.pumpAndSettle();
    expect(find.byType(OnlineSongRow), findsNWidgets(19));
  });

  testWidgets('shelf cards do nothing on tap', (tester) async {
    final semantics = tester.ensureSemantics();
    final (_, _, play) = await _open(tester, resultsOf());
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
    final (_, search, _) = await _open(tester, resultsOf(next: 'p2'));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.text(_more), findsOneWidget);
    search.emit(resultsOf());
    await tester.pumpAndSettle();
    expect(find.text(_more), findsNothing);
  });

  testWidgets('scrolling to the end asks for the next page once', (
    tester,
  ) async {
    final (_, search, _) = await _open(tester, resultsOf(rows: 30, next: 'p2'));
    expect(search.loads, 0);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(search.loads, 1);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(search.loads, 1);
  });

  testWidgets('a short first page with a next token loads more', (
    tester,
  ) async {
    final (_, search, _) = await _open(tester, resultsOf(next: 'p2'));
    expect(search.loads, 1);
  });

  testWidgets('loading shows the heading and no rows', (tester) async {
    await _open(tester, const SearchLoading());
    expect(find.text(_title), findsOneWidget);
    expect(find.byType(OnlineSongRow), findsNothing);
  });

  testWidgets('heading is headlineSmall w700 (24/32)', (tester) async {
    await _open(tester, resultsOf());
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
    final (_, search, _) = await _open(tester, const SearchLoading());
    PageHeader header() => tester.widget<PageHeader>(find.byType(PageHeader));
    expect(header().titleInContent, isTrue);
    search.emit(resultsOf());
    await tester.pumpAndSettle();
    expect(header().titleInContent, isTrue);
    search.emit(const SearchEmpty());
    await tester.pumpAndSettle();
    expect(header().titleInContent, isFalse);
  });

  testWidgets('desktop content stays within the readable width', (
    tester,
  ) async {
    await _open(tester, resultsOf(), width: 1920);
    expect(
      tester.getSize(find.byType(KDetailTitleHost)).width,
      lessThanOrEqualTo(KLayout.readable),
    );
  });

  testWidgets('a desktop shelf of more than four cards has arrows', (
    tester,
  ) async {
    final shelf = SearchResults(
      sections: [
        PageSection(
          title: 'Playlists',
          layout: SectionLayout.shelf,
          cards: [
            for (var i = 0; i < 6; i++)
              OnlineCard(
                kind: OnlineCardKind.playlist,
                id: 'pl$i',
                title: 'Mix $i',
              ),
          ],
        ),
      ],
      rowsLoaded: 0,
    );
    await _open(tester, shelf, width: 1280);
    expect(byIconButton('Cuộn lùi'), findsOneWidget);
    expect(byIconButton('Cuộn tới'), findsOneWidget);
  });

  testWidgets('a mobile shelf has no arrows', (tester) async {
    await _open(tester, resultsOf());
    expect(byIconButton('Cuộn tới'), findsNothing);
  });

  testWidgets('mobile content uses the whole width', (tester) async {
    await _open(tester, resultsOf());
    expect(tester.getSize(find.byType(KDetailTitleHost)).width, 412);
  });

  for (final width in [412.0, 1280.0]) {
    for (final dark in [false, true]) {
      testWidgets('200 % text, ${dark ? 'dark' : 'light'}, $width wide', (
        tester,
      ) async {
        await _open(
          tester,
          resultsOf(rows: 8, next: 'p2'),
          width: width,
          textScale: 2,
          brightness: dark ? Brightness.dark : Brightness.light,
        );
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
