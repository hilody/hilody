import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/contract/source_scripts.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/browse/flat_merge.dart';
import 'package:hilody/src/online/state/browse/tab_state.dart';
import 'package:hilody/src/online/state/paged/paged_key.dart';
import 'package:hilody/src/online/state/paged/paged_page_state.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_values.dart';

import '../../ui/online_ui_support.dart' show audius, configStatus;
import '../browse/browse_fixtures.dart' show browseKey, browseScripts, failed;
import '../genre/genre_rig.dart';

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
      expect(rig.state, isA<PagedPageLoading>());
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
      expect((rig.state as PagedPageNeedsConfig).fieldTitles, ['API key']);
      rig.setConfig(AsyncData(configStatus()));
      await settle();
      expect(rig.client.pages, hasLength(1));
    });

    test('the run calls the genre script with the key input', () async {
      final rig = PageRig()..open();
      await settle();
      final call = rig.client.pages.single;
      expect(call.script!.script, 'music.genre');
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
      final s = rig.state as PagedPageFailed;
      expect(s.failure.kind, OnlineFailureKind.rateLimited);
      expect(s.retryAt, isNotNull);
    });

    test('pluginChanged is retried once, silently', () async {
      final rig = PageRig()..open();
      await settle();
      rig.client.pages[0].answer(failed(OnlineFailureKind.pluginChanged));
      await settle();
      expect(rig.client.pages, hasLength(2));
      expect(rig.state, isA<PagedPageLoading>());
      rig.client.pages[1].answer(failed(OnlineFailureKind.pluginChanged));
      await settle();
      expect(rig.client.pages, hasLength(2));
      expect(rig.state, isA<PagedPageFailed>());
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

  group('script of the key', () {
    PagedKey declared(String name) =>
        (browse: browseKey, script: DeclaredScript(name), input: '{"a":1}');

    test('a declared script runs with the key input', () async {
      final rig = PageRig(key: declared('tab1'))..open();
      await settle();
      final call = rig.client.pages.single;
      expect(call.script!.script, 'tab1');
      expect(call.script!.input, '{"a":1}');
      expect(call.next, isNull);
    });

    test(
      'a fixed, unknown or malformed script never reaches the client',
      () async {
        for (final name in [
          'music.search',
          'music.home',
          'stream',
          'nope',
          '../x',
          '',
        ]) {
          final rig = PageRig(key: declared(name))..open();
          await settle();
          final s = rig.state as PagedPageFailed;
          expect(s.failure.kind, OnlineFailureKind.noScript, reason: name);
          expect(s.retryable, isFalse, reason: name);
          await rig.controller.retry();
          await rig.controller.refresh();
          rig.controller.loadMore();
          await settle();
          expect(rig.client.calls, isEmpty, reason: name);
        }
      },
    );

    test('keys of two scripts or two inputs are different', () {
      expect(declared('tab1'), declared('tab1'));
      expect(declared('tab1') == declared('tab2'), isFalse);
      const PagedScript genre = GenreScript();
      const PagedScript same = DeclaredScript('music.genre');
      expect(genre == same, isFalse);
    });
  });

  group('refresh', () {
    test('replaces the tab and resets paging', () async {
      final rig = await _open(flatPage(['a', 'b'], next: 'p2'));
      final f = rig.controller.refresh();
      expect(rig.loaded.tab.refreshing, isTrue);
      expect(_ids(rig), ['a', 'b']);
      await settle();
      expect(rig.client.pages[1].next, isNull);
      rig.client.pages[1].answer(pageOk(flatPage(['c'], next: 'q2')));
      await f;
      expect(_ids(rig), ['c']);
      expect(rig.loaded.tab.refreshing, isFalse);
      expect(rig.loaded.tab.next, 'q2');
    });

    test('a failure keeps the rows and sets refreshFailure', () async {
      final rig = await _open(flatPage(['a'], next: 'p2'));
      final f = rig.controller.refresh();
      await settle();
      rig.client.pages[1].answer(failed(OnlineFailureKind.network));
      await f;
      expect(_ids(rig), ['a']);
      expect(rig.loaded.tab.refreshing, isFalse);
      expect(rig.loaded.tab.refreshFailure?.kind, OnlineFailureKind.network);
      // A new refresh clears the band while it runs; retry refreshes.
      final g = rig.controller.retry();
      await settle();
      expect(rig.loaded.tab.refreshFailure, isNull);
      rig.client.pages[2].answer(pageOk(flatPage(['z'])));
      await g;
      expect(_ids(rig), ['z']);
    });

    test('refresh while failed reloads like retry', () async {
      final rig = PageRig()..open();
      await settle();
      rig.client.pages[0].answer(failed(OnlineFailureKind.server));
      await settle();
      final f = rig.controller.refresh();
      await settle();
      expect(rig.client.pages, hasLength(2));
      rig.client.pages[1].answer(pageOk(flatPage(['a'])));
      await f;
      expect(_ids(rig), ['a']);
    });

    test('refresh while the first load runs starts nothing', () async {
      final rig = PageRig()..open();
      await settle();
      await rig.controller.refresh();
      expect(rig.client.pages, hasLength(1));
      expect(rig.state, isA<PagedPageLoading>());
    });

    test('two refreshes make one call and both futures complete', () async {
      final rig = await _open(flatPage(['a']));
      final f = rig.controller.refresh();
      final g = rig.controller.refresh();
      await settle();
      expect(rig.client.pages, hasLength(2));
      rig.client.pages[1].answer(pageOk(flatPage(['b'])));
      await Future.wait([f, g]);
      expect(_ids(rig), ['b']);
    });

    test('a retry during a 429 refresh failure waits for its end', () async {
      final rig = await _open(flatPage(['a']));
      final f = rig.controller.refresh();
      await settle();
      rig.client.pages[1].answer(
        failed(
          OnlineFailureKind.rateLimited,
          retryAfter: const Duration(minutes: 1),
        ),
      );
      await f;
      // Not awaited: a run that did start would never be answered.
      unawaited(rig.controller.retry());
      unawaited(rig.controller.refresh());
      await settle();
      expect(rig.client.pages, hasLength(2));
    });

    test(
      'a loadMore owed during a refresh that fails 429 is dropped',
      () async {
        final rig = await _open(flatPage(['a'], next: 'p2'));
        final f = rig.controller.refresh();
        rig.controller.loadMore();
        await settle();
        rig.client.pages[1].answer(
          failed(
            OnlineFailureKind.rateLimited,
            retryAfter: const Duration(minutes: 1),
          ),
        );
        await f;
        await settle();
        expect(rig.client.pages, hasLength(2));
        expect(rig.loaded.tab.paging, isA<PagingIdle>());
        expect(_ids(rig), ['a']);
        expect(rig.loaded.tab.refreshFailure, isNotNull);
      },
    );

    test('loadMore during a refresh runs after it lands', () async {
      final rig = await _open(flatPage(['a'], next: 'p2'));
      final f = rig.controller.refresh();
      rig.controller.loadMore();
      await settle();
      expect(rig.client.pages, hasLength(2));
      rig.client.pages[1].answer(pageOk(flatPage(['b'], next: 'q2')));
      await f;
      await settle();
      expect(rig.client.pages, hasLength(3));
      expect(rig.client.pages[2].next, 'q2');
      expect(rig.loaded.tab.paging, isA<PagingLoading>());
      rig.client.pages[2].answer(pageOk(flatPage(['c'])));
      await settle();
      expect(_ids(rig), ['b', 'c']);
    });

    test('an owed loadMore with no next left runs nothing', () async {
      final rig = await _open(flatPage(['a'], next: 'p2'));
      final f = rig.controller.refresh();
      rig.controller.loadMore();
      await settle();
      rig.client.pages[1].answer(pageOk(flatPage(['b'])));
      await f;
      await settle();
      expect(rig.client.pages, hasLength(2));
      expect(rig.loaded.tab.paging, isA<PagingIdle>());
    });

    test('a late next page is dropped by a refresh', () async {
      final rig = await _open(flatPage(['a'], next: 'p2'));
      rig.controller.loadMore();
      await settle();
      final late = rig.client.pages[1];
      final f = rig.controller.refresh();
      await settle();
      rig.client.pages[2].answer(pageOk(flatPage(['n'], next: 'q2')));
      await f;
      late.answer(pageOk(flatPage(['old'])));
      await settle();
      expect(_ids(rig), ['n']);
      expect(rig.loaded.tab.paging, isA<PagingIdle>());
    });

    test('a refresh asked while covered runs on resume', () async {
      final rig = await _open(flatPage(['a']));
      rig.hide();
      final f = rig.controller.refresh();
      await f;
      await settle();
      expect(rig.client.pages, hasLength(1));
      expect(rig.loaded.tab.refreshing, isTrue);
      rig.show();
      await settle();
      expect(rig.client.pages, hasLength(2));
      expect(rig.client.pages[1].next, isNull);
      rig.client.pages[1].answer(pageOk(flatPage(['b'])));
      await settle();
      expect(_ids(rig), ['b']);
    });

    test('pluginChanged during a refresh retries it as a refresh', () async {
      final rig = await _open(flatPage(['a'], next: 'p2'));
      final f = rig.controller.refresh();
      await settle();
      rig.client.pages[1].answer(failed(OnlineFailureKind.pluginChanged));
      await settle();
      expect(rig.client.pages, hasLength(3));
      expect(rig.client.pages[2].next, isNull);
      expect(rig.loaded.tab.refreshing, isTrue);
      // A failure shows as a refresh failure on the kept rows (a first load
      // would have replaced the page with a failed one).
      rig.client.pages[2].answer(failed(OnlineFailureKind.network));
      await f;
      expect(_ids(rig), ['a']);
      expect(rig.loaded.tab.refreshFailure?.kind, OnlineFailureKind.network);
    });

    test('dispose completes a pending refresh', () async {
      final rig = await _open(flatPage(['a']));
      final f = rig.controller.refresh();
      await settle();
      rig.close();
      await settle();
      await f;
    });
  });
}
