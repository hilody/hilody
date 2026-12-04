import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/browse/source_page_state.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';

import 'browse_test_support.dart';

void main() {
  group('tabs', () {
    test('selecting the same tab twice loads once', () async {
      final rig = BrowseRig();
      await rig.openTabs(['Hot', 'New']);
      rig.client.pages.single.answer(pageOk(flatPage(['a'])));
      await settle();
      rig.controller.select(1);
      rig.controller.select(1);
      await settle();
      expect(rig.client.pages, hasLength(2));
      expect(rig.ready.selected, 1);
    });

    test(
      'leaving a tab drops its waiting load, not the run in flight',
      () async {
        final rig = BrowseRig();
        await rig.openTabs(['A', 'B', 'C']);
        // A is in flight: B and C queue behind it.
        rig.controller.select(1);
        rig.controller.select(2);
        await settle();
        expect(rig.tab(1), isA<TabIdle>());
        expect(rig.tab(2), isA<TabLoading>());
        rig.client.pages[0].answer(pageOk(flatPage(['a'])));
        await settle();
        expect(rig.client.pages.map((c) => c.script!.input), ['A', 'C']);
      },
    );

    test('a tab left while loading finishes in the background', () async {
      final rig = BrowseRig();
      await rig.openTabs(['A', 'B']);
      rig.controller.select(1);
      rig.client.pages[0].answer(pageOk(flatPage(['a'])));
      await settle();
      expect(rig.tab(0), isA<TabLoaded>());
    });

    test('selecting writes the last tab by title', () async {
      final rig = BrowseRig();
      await rig.openTabs(['A', 'B']);
      rig.controller.select(1);
      expect(rig.store.read('online.lastTabs'), {browseKey.installId: 'B'});
    });

    test('a failed tab keeps its failure; others stay usable', () async {
      final rig = BrowseRig();
      await rig.openTabs(['A', 'B']);
      rig.client.pages[0].answer(failed(OnlineFailureKind.server));
      await settle();
      expect(rig.tab(0), isA<TabFailed>());
      expect(rig.ready.selected, 0);
      rig.controller.retry();
      await settle();
      expect(rig.client.pages, hasLength(2));
    });

    test('network on the selected tab shows the page offline', () async {
      final rig = BrowseRig();
      await rig.openTabs(['A', 'B']);
      rig.client.pages[0].answer(failed(OnlineFailureKind.network));
      await settle();
      expect(
        (rig.state as SourcePageFailed).failure.kind,
        OnlineFailureKind.network,
      );
      rig.controller.retry();
      await settle();
      expect(rig.client.homes, hasLength(2));
    });

    test('network on another tab sends it back to idle', () async {
      final rig = BrowseRig();
      await rig.openTabs(['A', 'B']);
      rig.client.pages[0].answer(pageOk(flatPage(['a'])));
      await settle();
      rig.controller.select(1);
      await settle();
      rig.controller.select(0);
      rig.client.pages[1].answer(failed(OnlineFailureKind.network));
      await settle();
      expect(rig.state, isA<SourcePageReady>());
      expect(rig.tab(1), isA<TabIdle>());
      rig.controller.select(1);
      await settle();
      expect(rig.client.pages, hasLength(3));
    });
  });
}
