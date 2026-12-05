import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/domain/contract/source_scripts.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/browse/flat_merge.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';
import 'package:kanaru/src/online/state/genre/genre_page_state.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/plugins/data/store/plugin_config_values.dart';

import '../../ui/online_ui_support.dart' show audius, configStatus;
import '../browse/browse_fixtures.dart' show browseScripts, failed;
import 'genre_rig.dart';

Future<PageRig> _open(OnlinePage page) async {
  final rig = PageRig()..open();
  await settle();
  rig.client.pages.single.answer(pageOk(page));
  await settle();
  return rig;
}

List<String> _ids(PageRig rig) => [
  for (final c in (rig.loaded.tab.content as TabFlat).cards) c.id,
];

void main() {
  group('when it runs', () {
    test('a key made from another install generation runs nothing', () async {
      final rig = PageRig(row: audius().copyWith(installedAt: 5))..open();
      await settle();
      expect(rig.client.calls, isEmpty);
      expect(rig.state, isA<GenrePageLoading>());
    });

    test('scripts that are not ready run nothing, ready ones start', () async {
      final rig = PageRig();
      rig.container.read(testScripts.notifier).set(const SourceLocked());
      rig.open();
      await settle();
      expect(rig.client.calls, isEmpty);
      rig.container.read(testScripts.notifier).set(SourceReady(browseScripts));
      await settle();
      expect(rig.client.pages, hasLength(1));
    });

    test('a missing setting runs nothing; filling it starts one run', () async {
      final rig = PageRig(configMissing: true)..open();
      await settle();
      expect(rig.client.calls, isEmpty);
      expect((rig.state as GenrePageNeedsConfig).fieldTitles, ['API key']);
      rig.setConfig(AsyncData(configStatus()));
      await settle();
      expect(rig.client.pages, hasLength(1));
    });

    test('the run calls the genre script with the key input', () async {
      final rig = PageRig()..open();
      await settle();
      final call = rig.client.pages.single;
      expect(call.script!.script, 'genre');
      expect(call.script!.input, 'lofi');
      expect(call.next, isNull);
    });
  });

  group('first page', () {
    test('one list answer is flat with its next token', () async {
      final rig = await _open(flatPage(['a', 'b'], next: 'p2'));
      expect(_ids(rig), ['a', 'b']);
      expect(rig.loaded.tab.next, 'p2');
    });

    test('a sections answer is not paged, loadMore does nothing', () async {
      final rig = await _open(
        OnlinePage(
          sections: [
            PageSection(layout: SectionLayout.list, cards: [track('a')]),
            PageSection(layout: SectionLayout.shelf, cards: [track('b')]),
          ],
          next: 'p2',
        ),
      );
      expect(rig.loaded.tab.content, isA<TabSections>());
      rig.controller.loadMore();
      await settle();
      expect(rig.client.pages, hasLength(1));
    });

    test('an empty page with a next token stops there', () async {
      final rig = await _open(flatPage([], next: 'p2'));
      expect(rig.loaded.tab.next, isNull);
      rig.controller.loadMore();
      await settle();
      expect(rig.client.pages, hasLength(1));
    });

    test('a failure is shown; a 429 keeps the end of the wait', () async {
      final rig = PageRig()..open();
      await settle();
      rig.client.pages.single.answer(
        failed(
          OnlineFailureKind.rateLimited,
          retryAfter: const Duration(minutes: 1),
        ),
      );
      await settle();
      final s = rig.state as GenrePageFailed;
      expect(s.failure.kind, OnlineFailureKind.rateLimited);
      expect(s.retryAt, isNotNull);
    });

    test('pluginChanged is retried once, silently', () async {
      final rig = PageRig()..open();
      await settle();
      rig.client.pages[0].answer(failed(OnlineFailureKind.pluginChanged));
      await settle();
      expect(rig.client.pages, hasLength(2));
      expect(rig.state, isA<GenrePageLoading>());
      rig.client.pages[1].answer(failed(OnlineFailureKind.pluginChanged));
      await settle();
      expect(rig.client.pages, hasLength(2));
      expect(rig.state, isA<GenrePageFailed>());
    });

    testWidgets('a settings change after a config failure retries it', (
      tester,
    ) async {
      final rig = PageRig()..open();
      await tester.pump();
      rig.client.pages[0].answer(failed(OnlineFailureKind.authFailed));
      await tester.pump();
      rig.setConfig(
        AsyncData(
          configStatus(data: PluginConfigData(values: const {'key': 1})),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(rig.client.pages, hasLength(2));
    });
  });

  group('later pages', () {
    test('loadMore follows next and appends, repeats dropped', () async {
      final rig = await _open(flatPage(['a', 'b'], next: 'p2'));
      rig.controller.loadMore();
      await settle();
      expect(rig.loaded.tab.paging, isA<PagingLoading>());
      expect(rig.client.pages[1].next, 'p2');
      rig.client.pages[1].answer(pageOk(flatPage(['b', 'c'], next: 'p3')));
      await settle();
      expect(_ids(rig), ['a', 'b', 'c']);
      expect(rig.loaded.tab.next, 'p3');
      expect(rig.loaded.tab.paging, isA<PagingIdle>());
    });

    test('loadMore while one runs asks once', () async {
      final rig = await _open(flatPage(['a'], next: 'p2'));
      rig.controller.loadMore();
      rig.controller.loadMore();
      await settle();
      expect(rig.client.pages, hasLength(2));
    });

    test(
      'a next page that comes back as sections adds its first list',
      () async {
        final rig = await _open(flatPage(['a'], next: 'p2'));
        rig.controller.loadMore();
        await settle();
        rig.client.pages[1].answer(
          pageOk(
            OnlinePage(
              sections: [
                PageSection(layout: SectionLayout.list, cards: [track('b')]),
                PageSection(layout: SectionLayout.shelf, cards: [track('z')]),
              ],
            ),
          ),
        );
        await settle();
        expect(_ids(rig), ['a', 'b']);
      },
    );

    test('an empty next page ends paging', () async {
      final rig = await _open(flatPage(['a'], next: 'p2'));
      rig.controller.loadMore();
      await settle();
      rig.client.pages[1].answer(pageOk(flatPage([], next: 'p3')));
      await settle();
      expect(rig.loaded.tab.next, isNull);
    });

    test('a token already followed ends paging', () async {
      final rig = await _open(flatPage(['a'], next: 'p2'));
      rig.controller.loadMore();
      await settle();
      rig.client.pages[1].answer(pageOk(flatPage(['b'], next: 'p2')));
      await settle();
      expect(rig.loaded.tab.next, isNull);
    });

    test('paging stops at 50 pages and at 1000 rows', () async {
      final rig = await _open(flatPage(['r0'], next: 'p1'));
      for (var i = 1; i < maxFlatPages + 5; i++) {
        if (rig.loaded.tab.next == null) break;
        rig.controller.loadMore();
        await settle();
        rig.client.pages.last.answer(
          pageOk(flatPage(['r$i'], next: 'p${i + 1}')),
        );
        await settle();
      }
      expect(rig.loaded.tab.next, isNull);
      expect(rig.loaded.tab.pagesLoaded, maxFlatPages);

      final big = await _open(
        flatPage([for (var i = 0; i < maxFlatRows - 1; i++) 'x$i'], next: 'p2'),
      );
      big.controller.loadMore();
      await settle();
      big.client.pages[1].answer(
        pageOk(flatPage(['y0', 'y1', 'y2'], next: 'p3')),
      );
      await settle();
      expect(big.loaded.tab.next, isNull);
    });

    test('a failed page waits for retry, not for scrolling', () async {
      final rig = await _open(flatPage(['a'], next: 'p2'));
      rig.controller.loadMore();
      await settle();
      rig.client.pages[1].answer(failed(OnlineFailureKind.network));
      await settle();
      expect(rig.loaded.tab.paging, isA<PagingFailed>());
      rig.controller.loadMore();
      await settle();
      expect(rig.client.pages, hasLength(2));
      final f = rig.controller.retry();
      await settle();
      expect(rig.client.pages, hasLength(3));
      expect(rig.client.pages[2].next, 'p2');
      rig.client.pages[2].answer(pageOk(flatPage(['b'])));
      await f;
      expect(_ids(rig), ['a', 'b']);
    });

    test('a covered page owes its page and runs it on resume', () async {
      final rig = await _open(flatPage(['a'], next: 'p2'));
      rig.hide();
      rig.controller.loadMore();
      await settle();
      expect(rig.client.pages, hasLength(1));
      rig.show();
      await settle();
      expect(rig.client.pages, hasLength(2));
      expect(rig.client.pages[1].next, 'p2');
    });
  });

  group('retry and dispose', () {
    test('a retry before the end of a 429 wait starts nothing', () async {
      final rig = PageRig()..open();
      await settle();
      rig.client.pages[0].answer(
        failed(
          OnlineFailureKind.rateLimited,
          retryAfter: const Duration(minutes: 1),
        ),
      );
      await settle();
      await rig.controller.retry();
      expect(rig.client.pages, hasLength(1));
    });

    test('with nothing failed it completes at once', () async {
      final rig = await _open(flatPage(['a']));
      await rig.controller.retry();
      expect(rig.client.pages, hasLength(1));
    });

    test('dispose cancels the run; a pending retry still completes', () async {
      final rig = PageRig()..open();
      await settle();
      final call = rig.client.pages.single;
      call.answer(failed(OnlineFailureKind.server));
      await settle();
      final f = rig.controller.retry();
      await settle();
      final second = rig.client.pages[1];
      rig.close();
      await settle();
      expect(second.cancel.isCancelled, isTrue);
      await f;
      // A run that ignored its cancel answers late: nothing happens.
      second.answer(pageOk(flatPage(['a'])));
      await settle();
      expect(rig.client.pages, hasLength(2));
    });
  });
}
