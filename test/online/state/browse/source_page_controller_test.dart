import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/browse/source_page_state.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';

import 'browse_test_support.dart';

void main() {
  group('home', () {
    test('a single page is one loaded tab without a title', () async {
      final rig = BrowseRig()..open();
      expect(rig.state, isA<SourcePageLoading>());
      await settle();
      expect(rig.client.homes, hasLength(1));
      rig.client.homes.single.answer(
        homePage(flatPage(['a', 'b'], next: 'ignored')),
      );
      await settle();
      final s = rig.ready;
      expect(s.singlePage, isTrue);
      expect(s.tabs, hasLength(1));
      expect(s.tabs.single.title, isNull);
      expect(rig.loaded(0).next, isNull);
      expect(rig.client.calls, hasLength(1));
    });

    test('with tabs only the selected one loads', () async {
      final rig = BrowseRig();
      await rig.openTabs(['Hot', 'New', 'Mood']);
      expect(rig.ready.singlePage, isFalse);
      expect(rig.client.pages, hasLength(1));
      expect(rig.client.pages.single.script!.input, 'Hot');
      expect(rig.tab(0), isA<TabLoading>());
      expect(rig.tab(1), isA<TabIdle>());
      rig.client.pages.single.answer(pageOk(flatPage(['a'])));
      await settle();
      expect(rig.tab(0), isA<TabLoaded>());
      expect(rig.client.pages, hasLength(1));
    });

    test('twenty tabs still load one', () async {
      final rig = BrowseRig();
      await rig.openTabs([for (var i = 0; i < 20; i++) 'Tab $i']);
      expect(rig.ready.tabs, hasLength(20));
      expect(rig.client.calls, hasLength(2));
    });

    test('the last tab of the source is restored by title', () async {
      final rig = BrowseRig();
      rig.store.write('online.lastTabs', {browseKey.installId: 'New'});
      await rig.openTabs(['Hot', 'New', 'Mood']);
      expect(rig.ready.selected, 1);
      expect(rig.client.pages.single.script!.input, 'New');
    });

    test('an unknown last tab opens the first', () async {
      final rig = BrowseRig();
      rig.store.write('online.lastTabs', {browseKey.installId: 'Gone'});
      await rig.openTabs(['Hot', 'New']);
      expect(rig.ready.selected, 0);
    });

    test('home failures keep their kind (busy, network, 429)', () async {
      final rig = BrowseRig()..open();
      await settle();
      rig.client.homes.single.answer(failed(OnlineFailureKind.busy));
      await settle();
      expect(
        (rig.state as SourcePageFailed).failure.kind,
        OnlineFailureKind.busy,
      );
    });

    test('a 429 waits for retryAt before another call', () async {
      final rig = BrowseRig()..open();
      await settle();
      rig.client.homes.single.answer(
        failed(
          OnlineFailureKind.rateLimited,
          retryAfter: const Duration(hours: 1),
        ),
      );
      await settle();
      final failure = rig.state as SourcePageFailed;
      expect(failure.retryAt, isNotNull);
      expect(failure.span, isNotNull);
      rig.controller.retry();
      await settle();
      expect(rig.client.homes, hasLength(1));
    });

    test('a failure with no end is retried at once', () async {
      final rig = BrowseRig()..open();
      await settle();
      rig.client.homes.single.answer(failed(OnlineFailureKind.server));
      await settle();
      rig.controller.retry();
      await settle();
      expect(rig.client.homes, hasLength(2));
      expect(rig.state, isA<SourcePageLoading>());
    });

    test('pluginChanged is retried once, silently', () async {
      final rig = BrowseRig()..open();
      await settle();
      rig.client.homes[0].answer(failed(OnlineFailureKind.pluginChanged));
      await settle();
      expect(rig.client.homes, hasLength(2));
      expect(rig.state, isA<SourcePageLoading>());
      rig.client.homes[1].answer(failed(OnlineFailureKind.pluginChanged));
      await settle();
      expect(rig.client.homes, hasLength(2));
      expect(
        (rig.state as SourcePageFailed).failure.kind,
        OnlineFailureKind.pluginChanged,
      );
    });
  });
}
