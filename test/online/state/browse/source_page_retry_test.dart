import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';

import 'browse_test_support.dart';

void main() {
  test('retry after a failed reload runs the tab again', () async {
    final rig = BrowseRig();
    await rig.openTabs(['A', 'B']);
    rig.client.pages[0].answer(pageOk(flatPage(['a'])));
    await settle();
    rig.controller.refresh();
    await settle();
    rig.client.pages[1].answer(failed(OnlineFailureKind.server));
    await settle();
    expect(rig.loaded(0).refreshFailure, isNotNull);
    rig.controller.retry();
    await settle();
    expect(rig.client.pages, hasLength(3));
    expect(rig.loaded(0).refreshing, isTrue);
    expect(rig.loaded(0).refreshFailure, isNull);
  });

  test('retry after a failed reload of a single page asks home', () async {
    final rig = BrowseRig()..open();
    await settle();
    rig.client.homes.single.answer(homePage(flatPage(['a'])));
    await settle();
    rig.controller.refresh();
    await settle();
    rig.client.homes[1].answer(failed(OnlineFailureKind.server));
    await settle();
    expect(rig.loaded(0).refreshFailure, isNotNull);
    rig.controller.retry();
    await settle();
    expect(rig.client.homes, hasLength(3));
    expect(rig.client.pages, isEmpty);
  });

  test('a paused reload waits for its end before retry runs', () async {
    final rig = BrowseRig();
    await rig.openTabs(['A', 'B']);
    rig.client.pages[0].answer(pageOk(flatPage(['a'])));
    await settle();
    rig.controller.refresh();
    await settle();
    rig.client.pages[1].answer(
      failed(
        OnlineFailureKind.paused,
        until: DateTime.now().add(const Duration(hours: 1)),
      ),
    );
    await settle();
    rig.controller.retry();
    await settle();
    expect(rig.client.pages, hasLength(2));
    expect(rig.loaded(0).refreshFailure, isNotNull);
  });
}
