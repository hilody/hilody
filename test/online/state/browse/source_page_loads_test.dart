import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';

import 'browse_test_support.dart';

void main() {
  group('paging', () {
    test('loadMore appends the next page, once at a time', () async {
      final rig = BrowseRig();
      await rig.openTabs(['A']);
      rig.client.pages[0].answer(pageOk(flatPage(['a'], next: 'n1')));
      await settle();
      rig.controller.loadMore();
      rig.controller.loadMore();
      await settle();
      expect(rig.client.pages, hasLength(2));
      expect(rig.client.pages[1].next, 'n1');
      rig.client.pages[1].answer(pageOk(flatPage(['b'], next: 'n1')));
      await settle();
      expect(rig.loaded(0).rowsLoaded, 2);
      expect(rig.loaded(0).next, isNull);
      rig.controller.loadMore();
      await settle();
      expect(rig.client.pages, hasLength(2));
    });

    test('a page that fails keeps the rows and retries', () async {
      final rig = BrowseRig();
      await rig.openTabs(['A']);
      rig.client.pages[0].answer(pageOk(flatPage(['a'], next: 'n1')));
      await settle();
      rig.controller.loadMore();
      await settle();
      rig.client.pages[1].answer(failed(OnlineFailureKind.server));
      await settle();
      expect(rig.loaded(0).rowsLoaded, 1);
      rig.controller.retry();
      await settle();
      expect(rig.client.pages, hasLength(3));
    });

    test(
      'scrolling after a failed page makes no new run until retry',
      () async {
        final rig = BrowseRig();
        await rig.openTabs(['A']);
        rig.client.pages[0].answer(pageOk(flatPage(['a'], next: 'n1')));
        await settle();
        rig.controller.loadMore();
        await settle();
        rig.client.pages[1].answer(failed(OnlineFailureKind.server));
        await settle();
        rig.controller.loadMore();
        rig.controller.loadMore();
        await settle();
        expect(rig.client.pages, hasLength(2));
        expect(rig.loaded(0).rowsLoaded, 1);
        rig.controller.retry();
        await settle();
        expect(rig.client.pages, hasLength(3));
      },
    );
  });

  group('lazy sections', () {
    test('one lazy run at a time, in the order asked', () async {
      final rig = BrowseRig();
      await rig.openTabs(['A']);
      rig.client.pages[0].answer(pageOk(lazyPage(4)));
      await settle();
      for (final s in [1, 2, 3]) {
        rig.controller.requestLazy(0, s);
      }
      rig.controller.requestLazy(0, 1);
      await settle();
      expect(rig.client.lazies, hasLength(1));
      expect(rig.client.lazies[0].script!.input, 's1');
      rig.client.lazies[0].answer(pageOk(flatPage(['x'])));
      await settle();
      expect(rig.client.lazies.map((c) => c.script!.input), ['s1', 's2']);
      expect(rig.loaded(0).lazy[1], isA<LazyLoaded>());
    });

    test('a section that left the screen is dropped while it waits', () async {
      final rig = BrowseRig();
      await rig.openTabs(['A']);
      rig.client.pages[0].answer(pageOk(lazyPage(3)));
      await settle();
      rig.controller.requestLazy(0, 0);
      rig.controller.requestLazy(0, 1);
      rig.controller.dropLazy(0, 1);
      rig.controller.dropLazy(0, 0);
      expect(rig.loaded(0).lazy.keys, [0]);
      rig.client.lazies[0].answer(failed(OnlineFailureKind.server));
      await settle();
      expect(rig.client.lazies, hasLength(1));
      expect(rig.loaded(0).lazy[0], isA<LazyFailed>());
    });

    test('a section the plugin made eager is not requested', () async {
      final rig = BrowseRig();
      await rig.openTabs(['A']);
      rig.client.pages[0].answer(
        pageOk(
          sectionPage([
            PageSection(layout: SectionLayout.list, cards: [track('a')]),
          ]),
        ),
      );
      await settle();
      rig.controller.requestLazy(0, 0);
      await settle();
      expect(rig.client.lazies, isEmpty);
    });
  });
}
