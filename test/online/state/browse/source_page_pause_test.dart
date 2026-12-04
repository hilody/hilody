import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';

import 'browse_test_support.dart';

void main() {
  test(
    'a hidden page submits no more lazy sections; seen again it goes on',
    () async {
      final rig = BrowseRig();
      await rig.openTabs(['A']);
      rig.client.pages[0].answer(pageOk(lazyPage(4)));
      await settle();
      for (final s in [0, 1, 2]) {
        rig.controller.requestLazy(0, s);
      }
      await settle();
      expect(rig.client.lazies, hasLength(1));

      rig.hide();
      await settle();
      // The run in flight finishes and lands while hidden.
      rig.client.lazies[0].answer(pageOk(flatPage(['x'])));
      await settle();
      expect(rig.loaded(0).lazy[0], isA<LazyLoaded>());
      expect(rig.client.lazies, hasLength(1));
      expect(rig.loaded(0).lazy[1], isA<LazyLoading>());

      rig.show();
      await settle();
      expect(rig.client.lazies, hasLength(2));
      expect(rig.client.lazies[1].script!.input, 's1');
    },
  );

  test('a request made while hidden waits for the page to be seen', () async {
    final rig = BrowseRig();
    await rig.openTabs(['A']);
    rig.client.pages[0].answer(pageOk(lazyPage(2)));
    await settle();
    rig.hide();
    await settle();
    rig.controller.requestLazy(0, 0);
    await settle();
    expect(rig.client.lazies, isEmpty);
    rig.show();
    await settle();
    expect(rig.client.lazies, hasLength(1));
  });

  test('a section dropped while hidden is not asked for on resume', () async {
    final rig = BrowseRig();
    await rig.openTabs(['A']);
    rig.client.pages[0].answer(pageOk(lazyPage(2)));
    await settle();
    rig.hide();
    await settle();
    rig.controller.requestLazy(0, 0);
    rig.controller.dropLazy(0, 0);
    rig.show();
    await settle();
    expect(rig.client.lazies, isEmpty);
    expect(rig.loaded(0).lazy, isEmpty);
  });
}
