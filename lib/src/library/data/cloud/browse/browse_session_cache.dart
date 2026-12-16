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
  final _removalListeners = <String, List<void Function(String, Object)>>{};

  /// Registers a callback invoked after entries are evicted or removed from
  /// [kind]. Returns a function that unregisters the listener.
  void Function() addRemovalListener(
    String kind,
    void Function(String uid, Object call) listener,
  ) {
    final listeners = _removalListeners.putIfAbsent(kind, () => []);
    listeners.add(listener);
    return () {
      listeners.remove(listener);
      if (listeners.isEmpty) {
        _removalListeners.remove(kind);
      }
    };
  }

  /// True when at least one cached entry in [kind] for [uid] satisfies
  /// [predicate].
  bool hasEntryWhere(
    String kind,
    String uid,
    bool Function(Object call) predicate,
  ) {
    final bucket = _buckets[kind];
    if (bucket == null) return false;
    for (final key in bucket.keys) {
      if (key.$1 == uid && predicate(key.$2)) return true;
    }
    return false;
  }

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
      final evicted = bucket.keys.first;
      bucket.remove(evicted);
      _notifyRemoved(kind, evicted.$1, evicted.$2);
    }
  }

  /// Drops one cached key (for pull-to-refresh or retry).
  void invalidate(String kind, String uid, Object call) {
    final bucket = _buckets[kind];
    if (bucket != null && bucket.remove((uid, call)) != null) {
      _notifyRemoved(kind, uid, call);
    }
  }

  /// Drops every cached key belonging to [uid] in [kind] whose call key
  /// satisfies [predicate].
  void invalidateWhere(
    String kind,
    String uid,
    bool Function(Object call) predicate,
  ) {
    final bucket = _buckets[kind];
    if (bucket == null) return;
    final removed = <(String, Object)>[
      for (final key in bucket.keys)
        if (key.$1 == uid && predicate(key.$2)) key,
    ];
    for (final key in removed) {
      bucket.remove(key);
    }
    for (final key in removed) {
      _notifyRemoved(kind, key.$1, key.$2);
    }
  }

  /// Drops every cached entry belonging to [uid] across all kinds.
  void invalidateAccount(String uid) {
    for (final entry in _buckets.entries) {
      final bucket = entry.value;
      final removed = <(String, Object)>[
        for (final key in bucket.keys)
          if (key.$1 == uid) key,
      ];
      for (final key in removed) {
        bucket.remove(key);
      }
      for (final key in removed) {
        _notifyRemoved(entry.key, key.$1, key.$2);
      }
    }
  }

  /// Drops every cached entry whose account uid is not in [liveUids].
  void retainAccounts(Set<String> liveUids) {
    for (final entry in _buckets.entries) {
      final bucket = entry.value;
      final removed = <(String, Object)>[
        for (final key in bucket.keys)
          if (!liveUids.contains(key.$1)) key,
      ];
      for (final key in removed) {
        bucket.remove(key);
      }
      for (final key in removed) {
        _notifyRemoved(entry.key, key.$1, key.$2);
      }
    }
  }

  /// Clears one [kind] or the entire cache when [kind] is omitted.
  void clear([String? kind]) {
    if (kind == null) {
      final snapshot = <(String, List<(String, Object)>)>[
        for (final entry in _buckets.entries)
          (entry.key, entry.value.keys.toList()),
      ];
      _buckets.clear();
      for (final (bucketKind, keys) in snapshot) {
        for (final key in keys) {
          _notifyRemoved(bucketKind, key.$1, key.$2);
        }
      }
    } else {
      final removed = _buckets.remove(kind);
      if (removed != null) {
        for (final key in removed.keys) {
          _notifyRemoved(kind, key.$1, key.$2);
        }
      }
    }
  }

  /// Number of entries currently stored for [kind].
  int lengthOf(String kind) => _buckets[kind]?.length ?? 0;

  void _notifyRemoved(String kind, String uid, Object call) {
    final listeners = _removalListeners[kind];
    if (listeners == null || listeners.isEmpty) return;
    for (final listener in List<void Function(String, Object)>.of(listeners)) {
      listener(uid, call);
    }
  }
}
