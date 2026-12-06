import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';
import 'package:kanaru/src/online/ui/rows/online_song_row.dart';
import 'package:material_ui/material_ui.dart' show CustomScrollView;

import '../../../../packages/kanaru_ui/test/support/finders.dart'
    show byIconButton;
import '../../state/browse/browse_fixtures.dart' show call;
import 'source_page_support.dart';

TabLoaded _sixLazy({Map<int, LazyState> lazy = const {}}) => loadedSections([
  for (var i = 0; i < 6; i++) lazySection('Section $i'),
], lazy: lazy);

void main() {
  testWidgets('only the lazy sections near the screen are requested', (
    tester,
  ) async {
    final page = await pumpTab(tester, readyPage(_sixLazy()), height: 600);
    await tester.pump();
    expect(page.lazyAsked, isNotEmpty);
    expect(page.lazyAsked.length, lessThan(6));
    expect(page.lazyAsked, isNot(contains(5)));
    expect(page.lazyAsked.toSet().length, page.lazyAsked.length);
  });

  testWidgets('scrolling brings the next section into request', (tester) async {
    final page = await pumpTab(tester, readyPage(_sixLazy()), height: 600);
    await tester.pump();
    final first = page.lazyAsked.length;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -2500));
    await tester.pump();
    await tester.pump();
    expect(page.lazyAsked.length, greaterThan(first));
    expect(page.lazyAsked, contains(5));
  });

  testWidgets('scrolling away drops a section that is still waiting', (
    tester,
  ) async {
    final page = await pumpTab(tester, readyPage(_sixLazy()), height: 600);
    await tester.pump();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -5000));
    await tester.pump();
    await tester.pump();
    expect(page.lazyDropped, contains(0));
  });

  testWidgets('a loading section shows its title and placeholders', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(
        loadedSections([lazySection('Hot')], lazy: {0: const LazyLoading()}),
      ),
    );
    expect(find.text('Hot'), findsOneWidget);
    expect(find.byType(OnlineSongRow), findsNothing);
    expect(find.bySemanticsLabel('Đang tải'), findsOneWidget);
  });

  testWidgets('a loaded section shows its rows', (tester) async {
    await pumpTab(
      tester,
      readyPage(
        loadedSections([lazySection('Hot')], lazy: {0: LazyLoaded(songs(3))}),
      ),
    );
    expect(find.text('Hot'), findsOneWidget);
    expect(find.byType(OnlineSongRow), findsNWidgets(3));
  });

  testWidgets('a loading lazy shelf has no ›', (tester) async {
    await pumpTab(
      tester,
      readyPage(
        loadedSections(
          [lazySection('Fresh', layout: SectionLayout.shelf)],
          lazy: {0: const LazyLoading()},
        ),
      ),
    );
    expect(byIconButton('Xem tất cả'), findsNothing);
  });

  testWidgets('a loaded lazy shelf has a ›', (tester) async {
    await pumpTab(
      tester,
      readyPage(
        loadedSections(
          [lazySection('Fresh', layout: SectionLayout.shelf)],
          lazy: {0: LazyLoaded(songs(3))},
        ),
      ),
    );
    expect(byIconButton('Xem tất cả'), findsOneWidget);
  });

  testWidgets('an empty answer draws nothing for the section', (tester) async {
    await pumpTab(
      tester,
      readyPage(
        loadedSections(
          [lazySection('Hot'), listSection('Other', 2)],
          lazy: {0: const LazyLoaded([])},
        ),
      ),
    );
    expect(find.text('Hot'), findsNothing);
    expect(find.text('Other'), findsOneWidget);
  });

  testWidgets('a failed section says so and retries on its own', (
    tester,
  ) async {
    final page = await pumpTab(
      tester,
      readyPage(
        loadedSections(
          [lazySection('Hot')],
          lazy: {0: const LazyFailed(OnlineFailure(OnlineFailureKind.server))},
        ),
      ),
    );
    expect(find.text('Không tải được “Hot”.'), findsOneWidget);
    final asked = page.lazyAsked.length;
    await tester.tap(find.text('Thử lại'));
    await tester.pump();
    expect(page.lazyDropped, contains(0));
    expect(page.lazyAsked.length, asked + 1);
  });

  testWidgets('an empty loaded section scrolled away and back is harmless', (
    tester,
  ) async {
    final page = await pumpTab(
      tester,
      readyPage(
        loadedSections(
          [
            lazySection('Hot'),
            for (var i = 0; i < 4; i++) listSection('Other $i', 5),
          ],
          lazy: {0: const LazyLoaded([])},
        ),
      ),
      height: 600,
    );
    await tester.pump();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pump();
    await tester.pump();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 3000));
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    // It has no geometry, so it may report "gone"; only itself, never again
    // a request.
    expect(page.lazyDropped.toSet().difference({0}), isEmpty);
    expect(page.lazyAsked, isNot(contains(0)));
    expect(find.text('Other 0'), findsOneWidget);
  });

  testWidgets('a lazy section loaded with six rows has the arrow', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(
        loadedSections(
          [lazySection('Hot'), lazySection('Cold')],
          lazy: {0: LazyLoaded(songs(6)), 1: LazyLoaded(songs(5))},
        ),
      ),
      height: 2000,
      withRouter: true,
    );
    expect(byIconButton('Xem tất cả'), findsOneWidget);
    await tester.tap(byIconButton('Xem tất cả'));
    await tester.pumpAndSettle();
    expect(
      find.text('see all /online/source/audius/more?from=tab&tab=0&s=0'),
      findsOneWidget,
    );
  });

  testWidgets('a lazy section still loading has no arrow', (tester) async {
    await pumpTab(
      tester,
      readyPage(
        loadedSections([lazySection('Hot')], lazy: {0: const LazyLoading()}),
      ),
    );
    expect(byIconButton('Xem tất cả'), findsNothing);
  });

  testWidgets('a loaded lazy section with more shows › and opens paged', (
    tester,
  ) async {
    final base = lazySection('Fresh');
    await pumpTab(
      tester,
      readyPage(
        loadedSections(
          [
            PageSection(
              title: base.title,
              layout: base.layout,
              cards: const [],
              lazy: base.lazy,
              moreCall: call('more', 'tok'),
            ),
          ],
          lazy: {0: LazyLoaded(songs(2))},
        ),
      ),
      height: 2000,
      withRouter: true,
    );
    await tester.tap(byIconButton('Xem tất cả'));
    await tester.pumpAndSettle();
    expect(
      find.text('paged /online/source/audius/paged?sc=more&in=tok&t=Fresh'),
      findsOneWidget,
    );
  });
}
