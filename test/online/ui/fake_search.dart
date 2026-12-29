import 'package:hilody/src/online/state/search/online_search_controller.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';

/// A search controller that shows what a test gives it and counts the calls
/// the page makes. `loadMore` behaves like the real one: it moves paging to
/// loading, so a second call in a row does nothing.
class FakeSearch extends OnlineSearchController {
  FakeSearch(this.initial, SearchKey key, [String? filter])
    : super(key, filter);

  final OnlineSearchView initial;
  int loads = 0;
  int retries = 0;
  int configChanged = 0;

  /// How often the search started over.
  int buildCount = 0;

  @override
  void retry() => retries++;

  @override
  void onConfigChanged() => configChanged++;

  @override
  OnlineSearchView build() {
    buildCount++;
    return initial;
  }

  @override
  void loadMore() {
    final s = state;
    if (s is SearchResults && s.next != null && s.paging is PagingIdle) {
      loads++;
      state = s.withPaging(const PagingLoading());
    }
  }

  void emit(OnlineSearchView view) => state = view;
}
