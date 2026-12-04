import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/source_scripts.dart';
import 'package:kanaru/src/online/state/browse/source_page_state.dart';

import '../../ui/online_ui_support.dart' show audius;
import 'browse_test_support.dart';

void main() {
  group('lifetime', () {
    test('answers that arrive after the page is gone are dropped', () async {
      final rig = BrowseRig();
      rig.client.ignoreCancel = true;
      await rig.openTabs(['A']);
      final call = rig.client.pages[0];
      rig.close();
      await settle();
      expect(call.cancel.isCancelled, isTrue);
      // The run finished anyway: nothing of it goes on (a first answer would
      // queue a lazy load or write the state).
      call.answer(pageOk(lazyPage(2)));
      await settle();
      expect(rig.client.calls, hasLength(2));
      expect(rig.client.open, 0);
    });

    test('an install that is not the key\'s row runs nothing', () async {
      final rig = BrowseRig(row: audius().copyWith(packageSha256: 'b' * 64))
        ..open();
      await settle();
      expect(rig.state, isA<SourcePageLoading>());
      expect(rig.client.calls, isEmpty);
    });

    test('scripts that are not ready run nothing', () async {
      final rig = BrowseRig();
      rig.container
          .read(testScripts.notifier)
          .set(const SourceScriptsLoading());
      rig.open();
      await settle();
      expect(rig.client.calls, isEmpty);
    });

    test('new scripts rebuild the page and cancel the old run', () async {
      final rig = BrowseRig()..open();
      await settle();
      final old = rig.client.homes.single;
      rig.container
          .read(testScripts.notifier)
          .set(const SourceScriptsLoading());
      await settle();
      expect(old.cancel.isCancelled, isTrue);
      expect(rig.state, isA<SourcePageLoading>());
      expect(rig.client.homes, hasLength(1));
      rig.container.read(testScripts.notifier).set(SourceReady(browseScripts));
      await settle();
      expect(rig.client.homes, hasLength(2));
    });

    test('a late answer of the old scripts never lands', () async {
      final rig = BrowseRig();
      rig.client.ignoreCancel = true;
      rig.open();
      await settle();
      final old = rig.client.homes.single;
      rig.container
          .read(testScripts.notifier)
          .set(const SourceScriptsLoading());
      await settle();
      rig.container.read(testScripts.notifier).set(SourceReady(browseScripts));
      await settle();
      // The page is ready again with its own `home` call in flight.
      expect(rig.client.homes, hasLength(2));
      old.answer(homePage(flatPage(['old'])));
      await settle();
      expect(rig.state, isA<SourcePageLoading>());
      expect(rig.client.homes, hasLength(2));
      rig.client.homes[1].answer(homePage(flatPage(['new'])));
      await settle();
      expect(rig.state, isA<SourcePageReady>());
    });
  });
}
