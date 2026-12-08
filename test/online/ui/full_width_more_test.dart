import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/browse/browse_key.dart';
import 'package:kanaru/src/online/state/browse/source_page_controller.dart';
import 'package:kanaru/src/online/state/link/link_open_state.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/state/see_all/see_all_ref.dart';
import 'package:kanaru/src/online/ui/rows/online_card_row.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../state/browse/browse_fixtures.dart' show homeTabs, pageOk;
import 'full_width_support.dart';
import 'link_page_support.dart';
import 'online_source_root_support.dart';
import 'online_ui_support.dart';
import 'results_page_support.dart';
import 'results_test_support.dart';
import 'see_all/more_page_support.dart' show openMore, answerMore, songsPage;
import 'source/source_page_support.dart'
    show BrowsePlay, FakePage, listSection, loadedSections, readyPage;

import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';

final BrowseKey _key = (
  installId: sourceId,
  installedAt: audius().installedAt,
  packageSha256: audius().packageSha256,
);

PageSection _shelf(String title, int n) => PageSection(
  title: title,
  layout: SectionLayout.shelf,
  cards: [
    for (var i = 0; i < n; i++)
      OnlineCard(kind: OnlineCardKind.playlist, id: '$title$i', title: 'M$i'),
  ],
);

void main() {
  group('source page', () {
    for (final w in desktopWidths) {
      testWidgets('${w.toInt()}: header, tab bar, rows and shelf', (
        tester,
      ) async {
        final env = await pumpRoot(tester, width: w);
        env.client.homes.single.answer(homeTabs(['Hot', 'New']));
        await tester.pumpAndSettle();
        expect(tester.getRect(find.byType(PageHeader)).left, gutter);
        final bar = tester.getRect(find.byType(KSecondaryTabBar));
        expect(bar.left, gutter);
        expect(bar.right, w - gutter);
        env.client.pages.first.answer(
          pageOk(
            OnlinePage(
              sections: [
                PageSection(
                  title: 'Tracks',
                  layout: SectionLayout.list,
                  cards: songs(3),
                ),
                _shelf('Playlists', 12),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        final rows = unionOf(tester, find.byType(OnlineCardRow));
        expect(rows.left, gutter);
        expect(rows.right, w - gutter);
        final card = find.byType(KGridCard).first;
        expect(tester.getTopLeft(card).dx, gutter);
        expect(tester.getSize(card).width, 150);
        expect(tester.takeException(), isNull);
      });
    }
    testWidgets('chat panel open: content ends at its edge, no overflow', (
      tester,
    ) async {
      final env = await pumpRoot(tester, width: 1440, panel: 380);
      env.client.homes.single.answer(homeTabs(['Hot', 'New']));
      await tester.pumpAndSettle();
      env.client.pages.first.answer(
        pageOk(
          OnlinePage(
            sections: [
              PageSection(
                title: 'Tracks',
                layout: SectionLayout.list,
                cards: songs(3),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final rows = unionOf(tester, find.byType(OnlineCardRow));
      expect(rows.left, gutter);
      expect(rows.right, 1440 - 380 - gutter);
      expect(tester.takeException(), isNull);
    });

    testWidgets('1200 at 200 % text draws without overflow', (tester) async {
      final env = await pumpRoot(tester, width: 1200, textScale: 2);
      env.client.homes.single.answer(homeTabs(['Hot', 'New']));
      await tester.pumpAndSettle();
      env.client.pages.first.answer(
        pageOk(OnlinePage(sections: [_shelf('Playlists', 12)])),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('see all', () {
    for (final w in desktopWidths) {
      testWidgets('${w.toInt()}: rows from gutter to gutter', (tester) async {
        final page = FakePage(
          readyPage(loadedSections([listSection('Hot', 7)])),
        );
        final h = await pumpOnline(
          tester,
          location: '/online',
          width: w,
          extraRoutes: [
            GoRoute(path: '/album', builder: (_, _) => const Text('album')),
          ],
          overrides: [
            sourcePageProvider(_key).overrideWith(() => page),
            onlinePlayActionProvider.overrideWithValue(BrowsePlay()),
            nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
          ],
        );
        unawaited(h.router.push('/album'));
        await tester.pumpAndSettle();
        unawaited(
          h.router.push(
            OnlineLocations.seeAll(sourceId, const TabSeeAll(0, 0)),
          ),
        );
        await tester.pumpAndSettle();
        final rows = unionOf(tester, find.byType(OnlineCardRow));
        expect(rows.left, gutter);
        expect(rows.right, w - gutter);
      });
    }
  });

  group('results states', () {
    for (final w in desktopWidths) {
      testWidgets('${w.toInt()}: no results stays centred', (tester) async {
        await openResults(tester, const SearchEmpty(), width: w);
        expectCentred(
          tester,
          find
              .descendant(of: find.byType(KEmpty), matching: find.byType(Text))
              .first,
          w,
        );
      });

      testWidgets('${w.toInt()}: loading draws from the gutter', (
        tester,
      ) async {
        await openResults(tester, const SearchLoading(), width: w);
        expect(tester.getRect(find.byType(PageHeader)).left, gutter);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('kept at 720, centred', () {
    for (final w in desktopWidths) {
      testWidgets('${w.toInt()}: the input page', (tester) async {
        await pumpOnline(tester, width: w, history: ['Shape of You']);
        final field = find.byType(EditableText);
        expect(tester.getSize(field).width, lessThan(720));
        // Inside the centred 720 column, not stretched to the window.
        final r = tester.getRect(field);
        expect(r.left, greaterThanOrEqualTo((w - 720) / 2));
        expect(r.right, lessThanOrEqualTo((w + 720) / 2));
      });

      testWidgets('${w.toInt()}: an opened link', (tester) async {
        await openLink(tester, const LinkChecking(), width: w);
        expect(tester.getSize(find.byType(KDetailTitleHost)).width, 720);
        expectCentred(tester, find.byType(KDetailTitleHost), w);
      });

      testWidgets('${w.toInt()}: an opened link keeps its title bars', (
        tester,
      ) async {
        await openLink(tester, const LinkChecking(), width: w);
        final line = tester.getSize(find.byType(KSkeletonLine).first).width;
        expect(firstTitleBar(tester), closeTo(0.3 * line, 0.5));
      });
    }
  });

  group('mobile is unchanged', () {
    testWidgets('root page rows run edge to edge at 1199', (tester) async {
      final env = await pumpRoot(tester, width: 1199);
      env.client.homes.single.answer(homeTabs(['Hot', 'New']));
      await tester.pumpAndSettle();
      env.client.pages.first.answer(
        pageOk(
          OnlinePage(
            sections: [
              PageSection(
                title: 'Tracks',
                layout: SectionLayout.list,
                cards: songs(3),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final rows = unionOf(tester, find.byType(OnlineCardRow));
      expect(rows.left, 0);
      expect(rows.right, 1199);
    });

    testWidgets('results span 16 to 396 at 412', (tester) async {
      await openResults(tester, resultsOf());
      expect(tester.getSize(find.byType(KDetailTitleHost)).width, 412);
      expect(tester.getRect(find.byType(PageHeader)).left, 16);
    });

    testWidgets('more page header starts at 16 at 412', (tester) async {
      final env = await openMore(tester);
      await answerMore(tester, env, songsPage(2));
      expect(tester.getRect(find.byType(PageHeader)).left, 16);
    });
  });
}
