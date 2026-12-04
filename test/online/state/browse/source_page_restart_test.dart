import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart'
    show PagingIdle;

import 'browse_test_support.dart';

/// A load that starts over must not leave old waiting work behind: a stale
/// task would swallow the new request of the same section or page.
void main() {
  test('a section asked again during a failing refresh still loads', () async {
    final rig = BrowseRig();
    await rig.openTabs(['A']);
    rig.client.pages[0].answer(pageOk(lazyPage(3)));
    await settle();
    rig.controller.requestLazy(0, 0); // runs
    rig.controller.requestLazy(0, 1); // waits
    await settle();
    final refreshed = rig.controller.refresh();
    rig.controller.requestLazy(0, 1); // asked again by the screen
    await settle();
    rig.client.lazies[0].answer(pageOk(flatPage(['x'])));
    await settle();
    // The refresh runs first and fails; the section runs after it.
    rig.client.pages[1].answer(failed(OnlineFailureKind.server));
    await settle();
    await refreshed;
    expect(rig.client.lazies.map((c) => c.script!.input), ['s0', 's1']);
    rig.client.lazies[1].answer(pageOk(flatPage(['y'])));
    await settle();
    expect(rig.loaded(0).lazy[1], isA<LazyLoaded>());
  });

  test('the next page asked during a failing refresh still loads', () async {
    final rig = BrowseRig();
    await rig.openTabs(['A', 'B']);
    rig.client.pages[0].answer(pageOk(flatPage(['a'], next: 'n1')));
    await settle();
    rig.controller.select(1); // tab B loads and keeps the scheduler busy
    await settle();
    rig.controller.select(0);
    rig.controller.loadMore(); // waits behind tab B
    await settle();
    final refreshed = rig.controller.refresh();
    rig.controller.loadMore(); // asked again during the refresh
    await settle();
    rig.client.pages[1].answer(pageOk(flatPage(['b'])));
    await settle();
    rig.client.pages[2].answer(failed(OnlineFailureKind.server));
    await settle();
    await refreshed;
    expect(rig.client.pages, hasLength(4));
    expect(rig.client.pages[3].next, 'n1');
    rig.client.pages[3].answer(pageOk(flatPage(['c'])));
    await settle();
    expect(rig.loaded(0).paging, isA<PagingIdle>());
  });

  test('a single page refresh drops the old lazy loads of the page', () async {
    final rig = BrowseRig()..open();
    await settle();
    rig.client.homes.single.answer(homePage(lazyPage(2)));
    await settle();
    rig.controller.requestLazy(0, 0); // runs
    rig.controller.requestLazy(0, 1); // waits
    await settle();
    final refreshed = rig.controller.refresh();
    await settle();
    rig.client.lazies[0].answer(pageOk(flatPage(['x'])));
    await settle();
    // The new content has other sections in other places.
    rig.client.homes[1].answer(
      homePage(
        sectionPage([
          PageSection(layout: SectionLayout.list, cards: [track('z')]),
          PageSection(layout: SectionLayout.list, cards: [track('w')]),
        ]),
      ),
    );
    await settle();
    await refreshed;
    expect(rig.client.lazies, hasLength(1));
    expect(rig.loaded(0).lazy, isEmpty);
  });

  test('a pluginChanged retry of a tab the user left is not run', () async {
    final rig = BrowseRig();
    await rig.openTabs(['A', 'B']);
    rig.controller.select(1);
    await settle();
    rig.client.pages[0].answer(failed(OnlineFailureKind.pluginChanged));
    await settle();
    expect(rig.tab(0), isA<TabIdle>());
    // Only tab B runs next: no retry of tab A queued ahead of it.
    expect(rig.client.pages, hasLength(2));
    expect(rig.client.pages[1].script!.script, 'tab2');
  });
}
