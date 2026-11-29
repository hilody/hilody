import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';

import 'online_ui_support.dart';
import 'results_test_support.dart';

/// Counts how often the page starts this search (the runner's build).
class _Counting extends FakeSearch {
  _Counting() : super(const SearchLoading(), searchKey);

  int created = 0;

  @override
  OnlineSearchView build() {
    created++;
    return super.build();
  }
}

void main() {
  testWidgets('no search starts while the plugin list is loading', (
    tester,
  ) async {
    final counter = _Counting();
    await pumpOnline(
      tester,
      location: resultsLocation,
      plugin: const AsyncLoading(),
      search: counter,
      overrides: resultsOverrides(FakePlay()),
    );
    expect(counter.created, 0);
  });

  testWidgets('no search starts for an install that is missing', (
    tester,
  ) async {
    final counter = _Counting();
    await pumpOnline(
      tester,
      location: resultsLocation,
      plugin: const AsyncData(null),
      search: counter,
      overrides: resultsOverrides(FakePlay()),
    );
    expect(counter.created, 0);
  });

  testWidgets('a page covered by another route does not restart the search', (
    tester,
  ) async {
    final counter = _Counting();
    final h = await pumpOnline(
      tester,
      location: resultsLocation,
      search: counter,
      overrides: resultsOverrides(FakePlay()),
    );
    expect(counter.created, 1);
    h.router.push(OnlineLocations.root);
    await tester.pumpAndSettle();
    h.router.pop();
    await tester.pumpAndSettle();
    expect(counter.created, 1);
  });
}
