/// In-memory per-session LRU cache for cloud browse results, bounded per kind
/// and keyed by `(accountUid, call)`.
final class BrowseSessionCache {
  BrowseSessionCache({this.capacityPerKind = defaultCapacityPerKind}) {
    if (capacityPerKind < 1) {
      throw ArgumentError.value(
        capacityPerKind,
        'capacityPerKind',
        'must be >= 1',
      );
    }
  }

  static const int defaultCapacityPerKind = 64;

  final int capacityPerKind;
  final _buckets = <String, Map<(String, Object), Object>>{};

  /// Returns the cached value for `(uid, call)` in [kind], promoting it to
  /// most-recently-used, or null on a miss.
  T? get<T extends Object>(String kind, String uid, Object call) {
    final bucket = _buckets[kind];
    if (bucket == null) return null;
    final key = (uid, call);
    final value = bucket.remove(key);
    if (value == null) return null;
    bucket[key] = value;
    return value as T;
  }

  /// Stores [value] for `(uid, call)` in [kind], evicting the least-recently-
  /// used entry in that kind when over [capacityPerKind].
  void put<T extends Object>(String kind, String uid, Object call, T value) {
    final bucket = _buckets.putIfAbsent(
      kind,
      () => <(String, Object), Object>{},
    );
    final key = (uid, call);
    bucket.remove(key);
    bucket[key] = value;
    while (bucket.length > capacityPerKind) {
      bucket.remove(bucket.keys.first);
    }
  }

  /// Drops one cached key (for pull-to-refresh or retry).
  void invalidate(String kind, String uid, Object call) {
    _buckets[kind]?.remove((uid, call));
  }

  /// Drops every cached key belonging to [uid] in [kind] whose call key
  /// satisfies [predicate].
  void invalidateWhere(
    String kind,
    String uid,
    bool Function(Object call) predicate,
  ) {
    _buckets[kind]?.removeWhere((key, _) => key.$1 == uid && predicate(key.$2));
  }

  /// Drops every cached entry belonging to [uid] across all kinds.
  void invalidateAccount(String uid) {
    for (final bucket in _buckets.values) {
      bucket.removeWhere((key, _) => key.$1 == uid);
    }
  }

  /// Drops every cached entry whose account uid is not in [liveUids].
  void retainAccounts(Set<String> liveUids) {
    for (final bucket in _buckets.values) {
      bucket.removeWhere((key, _) => !liveUids.contains(key.$1));
    }
  }

  /// Clears one [kind] or the entire cache when [kind] is omitted.
  void clear([String? kind]) {
    if (kind == null) {
      _buckets.clear();
    } else {
      _buckets.remove(kind);
    }
  }

  /// Number of entries currently stored for [kind].
  int lengthOf(String kind) => _buckets[kind]?.length ?? 0;
}
