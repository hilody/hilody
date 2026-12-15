class CloudAccountPrefs {
  const CloudAccountPrefs({this.used = const {}, this.view = const {}});
  final Map<String, int> used;
  final Map<String, String> view;

  static CloudAccountPrefs decode(Object? json) {
    if (json is Map && json['used'] is Map && json['view'] is Map) {
      try {
        return CloudAccountPrefs(
          used: Map<String, int>.from(json['used'] as Map),
          view: Map<String, String>.from(json['view'] as Map),
        );
      } on TypeError {
        return const CloudAccountPrefs();
      }
    }
    return const CloudAccountPrefs();
  }

  Map<String, Object> toJson() => {'used': used, 'view': view};

  /// Supply accounts newest first. Preserve that order for ties.
  List<String> sorted(Iterable<String> kindUids) {
    final order = kindUids.indexed.toList();
    order.sort((a, b) {
      final cmp = (used[b.$2] ?? -1).compareTo(used[a.$2] ?? -1);
      return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
    });
    return order.map((e) => e.$2).toList();
  }

  String? viewing(String kind, Iterable<String> kindUids) {
    final selected = view[kind];
    return kindUids.contains(selected)
        ? selected
        : sorted(kindUids).firstOrNull;
  }

  CloudAccountPrefs select(String kind, String uid, int now) =>
      CloudAccountPrefs(used: {...used, uid: now}, view: {...view, kind: uid});
  CloudAccountPrefs touch(String uid, int now) =>
      CloudAccountPrefs(used: {...used, uid: now}, view: view);
  CloudAccountPrefs prune(Set<String> live) => CloudAccountPrefs(
    used: Map.of(used)..removeWhere((uid, _) => !live.contains(uid)),
    view: Map.of(view)..removeWhere((_, uid) => !live.contains(uid)),
  );
}
