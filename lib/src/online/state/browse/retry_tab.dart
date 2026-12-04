import 'dart:async';

import '../search/online_search_state.dart' show PagingFailed;
import 'tab_loads.dart';
import 'tab_state.dart';

/// Tries again what failed in tab [at], whose state is [tab]: its first
/// load, a failed reload (the content stays), or a failed next page.
/// [waiting] says whether a rate limit that ends at the given time still
/// holds; nothing runs while it does.
void retryTab(
  TabLoads loads,
  int at,
  TabState tab,
  bool Function(DateTime?) waiting,
) {
  if (tab is TabFailed) {
    if (!waiting(tab.retryAt)) loads.requestFirst(at);
  } else if (tab is TabLoaded) {
    final reload = tab.refreshFailure;
    final paging = tab.paging;
    if (reload != null) {
      if (!waiting(reload.until)) unawaited(loads.refresh(at));
    } else if (paging is PagingFailed && !waiting(paging.retryAt)) {
      loads.retryNext(at);
    }
  }
}
