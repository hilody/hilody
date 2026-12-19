/// Tracks conversations whose user Stop has not yet committed to the store,
/// across the whole app session (surviving driver disposal and replacement).
///
/// A Stop close registers a monotonic token synchronously when it begins and
/// clears only its own token on commit, so disposal during an in-flight close
/// never loses the latch and a stale completion cannot clear newer debt.
///
/// While [hasDebt] is true for a conversation, `_pump`, `allow`, `deny`,
/// `retry`, `applyPermission`, and opening a conversation settle the atomic
/// Stop close first instead of running tools or admitting answers. Cleared once
/// the matching Stop close, a new `send`, or a conversation delete commits.
class StopDebtTracker {
  final Map<int, int> _tokens = {};
  final List<void Function()> _listeners = [];
  int _nextToken = 0;

  /// Calls [listener] whenever any conversation gains or loses Stop debt.
  void addListener(void Function() listener) => _listeners.add(listener);

  /// Stops notifying [listener].
  void removeListener(void Function() listener) => _listeners.remove(listener);

  void _notify() {
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  /// Whether [conversationId] has an uncommitted user Stop.
  bool hasDebt(int conversationId) => _tokens.containsKey(conversationId);

  /// Records an uncommitted user Stop for [conversationId] and returns an
  /// ownership token for that close attempt.
  int mark(int conversationId) {
    final hadDebt = _tokens.containsKey(conversationId);
    final token = ++_nextToken;
    _tokens[conversationId] = token;
    if (!hadDebt) _notify();
    return token;
  }

  /// Clears pending Stop debt for [conversationId]. When [token] is given,
  /// clears only if [token] is still the latest recorded Stop for
  /// [conversationId].
  void clear(int conversationId, {int? token}) {
    if (token == null || _tokens[conversationId] == token) {
      if (_tokens.remove(conversationId) != null) _notify();
    }
  }

  /// Clears every tracked conversation (for example on `deleteAll`).
  void clearAll() {
    if (_tokens.isEmpty) return;
    _tokens.clear();
    _notify();
  }
}
