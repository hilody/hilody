import '../../domain/failure/online_failure.dart';
import '../browse/tab_results.dart' show isConfigFailure;
import '../search/online_search_state.dart' show PagingFailed;
import 'paged_page_state.dart';

/// What a paged page does when its source's settings say something (the
/// callbacks of `PageConfig`): show the missing fields, start the first load
/// once all are filled, retry a failure that settings may have fixed. It owns
/// the "started" and "unreadable" flags; the controller owns the state and
/// the runs and gives them in as callbacks.
class PagedConfigGate {
  PagedConfigGate({
    required this.read,
    required this.write,
    required this.load,
    required this.loadNext,
  });

  /// The page state as it is now (also while the controller builds).
  final PagedPageState Function() read;
  final void Function(PagedPageState) write;

  /// Starts the first load (writes the loading state itself).
  final void Function() load;
  final void Function(PagedPageLoaded) loadNext;

  bool _started = false;

  /// The settings could not be read: a retry reads them again.
  bool unreadable = false;

  /// A new build starts from nothing.
  void reset() {
    _started = false;
    unreadable = false;
  }

  void onMissing(List<String> titles) {
    if (_started && read() is! PagedPageNeedsConfig) return;
    write(PagedPageNeedsConfig(titles));
  }

  void onUnreadable() {
    if (read() is! PagedPageLoading) return;
    unreadable = true;
    write(const PagedPageFailed(OnlineFailure(OnlineFailureKind.internal)));
  }

  void onReady() {
    final s = read();
    if (unreadable) {
      unreadable = false;
      _started = true;
      load();
    } else if (!_started &&
        (s is PagedPageLoading || s is PagedPageNeedsConfig)) {
      _started = true;
      load();
    } else if (s is PagedPageNeedsConfig) {
      load();
    } else {
      retryConfigFailure();
    }
  }

  /// A failure the settings may have fixed tries again.
  void retryConfigFailure() {
    final s = read();
    if (s is PagedPageFailed && isConfigFailure(s.failure)) {
      load();
    } else if (s is PagedPageLoaded) {
      final p = s.tab.paging;
      if (p is PagingFailed && isConfigFailure(p.failure)) loadNext(s);
    }
  }
}
