import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';

import 'browse_test_support.dart';

void main() {
  group('paging another tab than the selected one', () {
    /// Tab 0 selected and loaded without a next page; tab 1 loaded with one.
    Future<BrowseRig> rigWithLoadedSecond() async {
      final rig = BrowseRig();
      await rig.openTabs(['A', 'B']);
      rig.client.pages[0].answer(pageOk(flatPage(['a'])));
      await settle();
      rig.controller.select(1);
      rig.client.pages[1].answer(pageOk(flatPage(['x'], next: 'n1')));
      await settle();
      rig.controller.select(0);
      return rig;
    }

    test(
      'loadMore(tab) pages that tab, the default pages the shown one',
      () async {
        final rig = await rigWithLoadedSecond();
        rig.controller.loadMore();
        await settle();
        expect(rig.client.pages, hasLength(2));
        rig.controller.loadMore(1);
        await settle();
        expect(rig.client.pages, hasLength(3));
        expect(rig.client.pages[2].next, 'n1');
      },
    );

    test('loadMore on a tab that does not exist does nothing', () async {
      final rig = await rigWithLoadedSecond();
      rig.controller.loadMore(5);
      rig.controller.loadMore(-1);
      await settle();
      expect(rig.client.pages, hasLength(2));
    });

    test('retry(tab) retries a failed first load of that tab', () async {
      final rig = BrowseRig();
      await rig.openTabs(['A', 'B']);
      rig.client.pages[0].answer(pageOk(flatPage(['a'])));
      await settle();
      rig.controller.select(1);
      rig.client.pages[1].answer(failed(OnlineFailureKind.server));
      await settle();
      rig.controller.select(0);
      rig.controller.retry();
      await settle();
      expect(rig.client.pages, hasLength(2));
      rig.controller.retry(1);
      await settle();
      expect(rig.client.pages, hasLength(3));
    });

    test('retry(tab) waits for the pause of that tab only', () async {
      final rig = BrowseRig();
      await rig.openTabs(['A', 'B']);
      rig.client.pages[0].answer(pageOk(flatPage(['a'])));
      await settle();
      rig.controller.select(1);
      rig.client.pages[1].answer(
        failed(
          OnlineFailureKind.rateLimited,
          retryAfter: const Duration(hours: 1),
        ),
      );
      await settle();
      rig.controller.select(0);
      rig.controller.retry(1);
      await settle();
      expect(rig.client.pages, hasLength(2));
    });

    test('retry(tab) retries the failed next page of that tab', () async {
      final rig = await rigWithLoadedSecond();
      rig.controller.loadMore(1);
      await settle();
      rig.client.pages[2].answer(failed(OnlineFailureKind.server));
      await settle();
      rig.controller.retry();
      await settle();
      expect(rig.client.pages, hasLength(3));
      rig.controller.retry(1);
      await settle();
      expect(rig.client.pages, hasLength(4));
    });
  });
}
