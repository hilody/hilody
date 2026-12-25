/// Tells the newest listing of a list from an older one, for the services that
/// keep pages in a `BrowseSessionCache`. A [K] names one list of one account.
final class BrowsePageGenerations<K extends Object> {
  BrowsePageGenerations({required this._hasCachedPage});

  final bool Function(K list) _hasCachedPage;
  final _generations = <K, int>{};
  final _pendingFirstPage = <K, int>{};
  final _running = <K, int>{};
  int _next = 0;

  /// Lists tracked now.
  int get length => _generations.length;

  /// The generation whose pages are valid; null when the list is not tracked.
  int? operator [](K list) => _generations[list];

  /// While the first page is asked for, a later page would belong to a listing
  /// that is about to be replaced.
  bool isFirstPagePending(K list) => _pendingFirstPage.containsKey(list);

  /// Keeps [list] tracked until the matching [end].
  void begin(K list) {
    _running[list] = (_running[list] ?? 0) + 1;
  }

  /// The generation of the request that starts now. A first page starts a new
  /// listing; a later page joins the current one.
  int start(K list, {required bool firstPage}) {
    if (!firstPage) return _generations.putIfAbsent(list, () => ++_next);
    final generation = ++_next;
    _generations[list] = generation;
    _pendingFirstPage[list] = generation;
    return generation;
  }

  /// [firstPageGeneration] is what [start] gave for a first page.
  void end(K list, {int? firstPageGeneration}) {
    if (firstPageGeneration != null &&
        _pendingFirstPage[list] == firstPageGeneration) {
      _pendingFirstPage.remove(list);
    }
    final remaining = (_running[list] ?? 0) - 1;
    if (remaining <= 0) {
      _running.remove(list);
    } else {
      _running[list] = remaining;
    }
    prune(list);
  }

  /// Forgets [list] when no request runs and no page of it is cached.
  void prune(K list) {
    if ((_running[list] ?? 0) > 0) return;
    if (!_hasCachedPage(list)) _generations.remove(list);
  }

  void clear() {
    _generations.clear();
    _pendingFirstPage.clear();
    _running.clear();
  }
}
