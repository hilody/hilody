import 'package:kanaru/src/online/state/search/online_search_controller.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';

/// A search controller that shows what a test gives it and counts the calls
/// the page makes. `loadMore` behaves like the real one: it moves paging to
/// loading, so a second call in a row does nothing.
class FakeSearch extends OnlineSearchController {
  FakeSearch(this.initial, SearchKey key) : super(key);

  final OnlineSearchView initial;
  int loads = 0;

  @override
  OnlineSearchView build() => initial;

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
