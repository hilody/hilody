import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../state/browse/browse_fixtures.dart' show homeTabs;
import 'full_width_support.dart';
import 'genre/genre_support.dart';
import 'online_source_root_support.dart';
import 'results_page_support.dart';
import 'see_all/more_page_support.dart' show openMore;

import 'package:kanaru/src/online/state/search/online_search_state.dart';

void main() {
  group('tab bar line stops at the gutters', () {
    for (final w in desktopWidths) {
      testWidgets('${w.toInt()}: few tabs', (tester) async {
        final env = await pumpRoot(tester, width: w);
        env.client.homes.single.answer(homeTabs(['Hot', 'New']));
        await tester.pumpAndSettle();
        final bar = tester.getRect(find.byType(KSecondaryTabBar));
        expect(bar.left, gutter);
        expect(bar.right, w - gutter);
      });

      testWidgets('${w.toInt()}: overflowing tabs keep ‹ › inside', (
        tester,
      ) async {
        final env = await pumpRoot(tester, width: w);
        env.client.homes.single.answer(
          homeTabs([for (var i = 0; i < 20; i++) 'A long tab title $i']),
        );
        await tester.pumpAndSettle();
        final bar = tester.getRect(find.byType(KSecondaryTabBar));
        expect(bar.left, gutter);
        expect(bar.right, w - gutter);
        final buttons = find.descendant(
          of: find.byType(KSecondaryTabBar),
          matching: find.byType(KIconButton),
        );
        expect(buttons, findsWidgets);
        final span = unionOf(tester, buttons);
        expect(span.left, greaterThanOrEqualTo(gutter));
        expect(span.right, lessThanOrEqualTo(w - gutter));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('mobile: the bar still spans the window', (tester) async {
      final env = await pumpRoot(tester);
      env.client.homes.single.answer(homeTabs(['Hot', 'New']));
      await tester.pumpAndSettle();
      final bar = tester.getRect(find.byType(KSecondaryTabBar));
      expect(bar.left, 0);
      expect(bar.right, 412);
    });
  });

  group('skeleton title bars', () {
    for (final w in desktopWidths) {
      testWidgets('${w.toInt()}: results bar is short', (tester) async {
        await openResults(tester, const SearchLoading(), width: w);
        expect(firstTitleBar(tester), 140);
      });

      testWidgets('${w.toInt()}: more bar is short', (tester) async {
        await openMore(tester, width: w);
        expect(firstTitleBar(tester), 140);
      });

      testWidgets('${w.toInt()}: genre list bar is short', (tester) async {
        await pumpGenre(tester, location: genresLocation, width: w);
        expect(firstTitleBar(tester), 140);
      });
    }

    testWidgets('mobile results: the bar keeps its share', (tester) async {
      await openResults(tester, const SearchLoading());
      expect(firstTitleBar(tester), closeTo(0.3 * (412 - 32), 1));
    });

    testWidgets('mobile more: the bar keeps its share', (tester) async {
      await openMore(tester);
      expect(firstTitleBar(tester), closeTo(0.3 * (412 - 32), 1));
    });

    testWidgets('mobile genre list: the bar keeps its share', (tester) async {
      await pumpGenre(tester, location: genresLocation);
      expect(firstTitleBar(tester), closeTo(0.3 * (412 - 32), 1));
    });
  });
}
