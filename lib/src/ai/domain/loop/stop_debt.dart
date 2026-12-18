/// Tracks conversations whose user Stop has not yet committed to the store,
/// across the whole app session (surviving driver disposal and replacement).
///
/// While [hasDebt] is true for a conversation, `allow`, `deny`, `retry`, and
/// `applyPermission` retry the atomic Stop close first instead of running
/// tools or admitting answers. Cleared once the Stop close commits or a new
/// `send` commits.
class StopDebtTracker {
  final Set<int> _pending = {};

  /// Whether [conversationId] has an uncommitted user Stop.
  bool hasDebt(int conversationId) => _pending.contains(conversationId);

  /// Records an uncommitted user Stop for [conversationId].
  void mark(int conversationId) => _pending.add(conversationId);

  /// Clears any pending Stop debt for [conversationId].
  void clear(int conversationId) => _pending.remove(conversationId);

  /// Clears every tracked conversation (for example on `deleteAll`).
  void clearAll() => _pending.clear();
}
