/// What the user did with the online sources: the one picked last, when each
/// source was last in use and which ones are pinned. Pure Dart.
class OnlineSourcePrefs {
  const OnlineSourcePrefs({
    this.current,
    this.usedAtMs = const {},
    this.pins = const [],
  });

  /// Copies the collections so a value can never change after it is built.
  factory OnlineSourcePrefs._frozen(
    String? current,
    Map<String, int> used,
    List<String> pins,
  ) => OnlineSourcePrefs(
    current: current,
    usedAtMs: Map.unmodifiable(used),
    pins: List.unmodifiable(pins),
  );

  @override
  bool operator ==(Object other) =>
      other is OnlineSourcePrefs &&
      other.current == current &&
      _sameMap(other.usedAtMs, usedAtMs) &&
      _sameList(other.pins, pins);

  @override
  int get hashCode => Object.hash(
    current,
    Object.hashAllUnordered(
      usedAtMs.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAll(pins),
  );

  static bool _sameMap(Map<String, int> a, Map<String, int> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// The source the user picked last. Kept even while it is not listed or is
  /// locked: the shown current is derived from it, so a source installed again
  /// or unlocked by a late license becomes current again.
  final String? current;

  /// Install id to the epoch milliseconds when it stopped or started being
  /// the current source.
  final Map<String, int> usedAtMs;

  /// Pinned install ids, in pin order. Honoured only with Pro.
  final List<String> pins;

  /// Throws [FormatException] for a value of the wrong shape (the setting
  /// then falls back to the default). Unknown keys are ignored.
  factory OnlineSourcePrefs.decode(Object? json) {
    if (json is! Map) throw FormatException('not a map: $json');
    final current = json['current'];
    final used = json['used'];
    final pins = json['pins'];
    if (current != null && current is! String) {
      throw FormatException('bad current: $current');
    }
    if (used != null && used is! Map) throw FormatException('bad used');
    if (pins != null && pins is! List) throw FormatException('bad pins');
    final usedMap = <String, int>{};
    for (final e in ((used as Map?) ?? const {}).entries) {
      final v = e.value;
      if (e.key is! String || v is! int) {
        throw FormatException('bad used entry: ${e.key}');
      }
      usedMap[e.key as String] = v;
    }
    final pinList = <String>[];
    for (final p in (pins as List?) ?? const []) {
      if (p is! String) throw FormatException('bad pin: $p');
      if (!pinList.contains(p)) pinList.add(p);
    }
    return OnlineSourcePrefs._frozen(current as String?, usedMap, pinList);
  }

  Object? encode() => {
    if (current != null) 'current': current,
    'used': usedAtMs,
    'pins': pins,
  };

  /// Switches to [to]. [from] is the source the user saw as current (derived,
  /// not necessarily [current]); both get [now] as their last use.
  OnlineSourcePrefs pick({
    String? from,
    required String to,
    required DateTime now,
  }) {
    final ms = now.millisecondsSinceEpoch;
    return OnlineSourcePrefs._frozen(to, {
      ...usedAtMs,
      ?from: ms,
      to: ms,
    }, pins);
  }

  OnlineSourcePrefs togglePin(String id) => OnlineSourcePrefs._frozen(
    current,
    usedAtMs,
    pins.contains(id)
        ? [
            for (final p in pins)
              if (p != id) p,
          ]
        : [...pins, id],
  );

  /// Drops `used` and `pins` of ids outside [installed]. [current] stays: a
  /// source removed and installed again is current again.
  OnlineSourcePrefs prunedTo(Set<String> installed) {
    final used = {
      for (final e in usedAtMs.entries)
        if (installed.contains(e.key)) e.key: e.value,
    };
    final kept = [
      for (final p in pins)
        if (installed.contains(p)) p,
    ];
    if (used.length == usedAtMs.length && kept.length == pins.length) {
      return this;
    }
    return OnlineSourcePrefs._frozen(current, used, kept);
  }
}
