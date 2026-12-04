import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';

import 'source_page_support.dart';

/// A lazy section whose state goes back to "not asked" (the controller does
/// that when its tab is left, and when a reload succeeds) is asked for again.
void main() {
  testWidgets('a waiting section put back by leaving the tab runs again', (
    tester,
  ) async {
    final sections = [lazySection('Hot')];
    final page = await pumpTab(
      tester,
      readyPage(loadedSections(sections, lazy: {0: const LazyLoading()})),
    );
    await tester.pump();
    expect(page.lazyAsked, [0]);

    // The tab was left: its waiting lazy section is reverted to not asked.
    page.emit(loadedSections(sections));
    await tester.pump();
    await tester.pump();
    expect(page.lazyAsked, [0, 0]);
  });

  testWidgets('a reload that succeeds asks for the lazy section again', (
    tester,
  ) async {
    final sections = [lazySection('Hot')];
    final page = await pumpTab(
      tester,
      readyPage(
        loadedSections(
          sections,
          lazy: {0: LazyLoaded(songs(2, prefix: 'Hot'))},
        ),
      ),
    );
    await tester.pump();

    // The reload answered: the sections come back with no lazy state.
    page.emit(loadedSections(sections));
    await tester.pump();
    await tester.pump();
    expect(page.lazyAsked, contains(0));
  });

  testWidgets('a section that already has its state is not asked again', (
    tester,
  ) async {
    final sections = [lazySection('Hot')];
    final page = await pumpTab(
      tester,
      readyPage(loadedSections(sections, lazy: {0: const LazyLoading()})),
    );
    await tester.pump();
    page.emit(
      loadedSections(sections, lazy: {0: LazyLoaded(songs(2, prefix: 'Hot'))}),
    );
    await tester.pump();
    await tester.pump();
    expect(page.lazyAsked, [0]);
  });
}
