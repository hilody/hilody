import 'package:collection/collection.dart';

const _cloudPinPrefix = 'cloud:';

/// The entry of [OnlineSourcePrefs.pins] for a kind of cloud source: every
/// account of it counts as pinned.
String cloudPinId(String kind) => '$_cloudPinPrefix$kind';

/// What the user did with the online sources: when each source was last in
/// use and which ones are pinned. The source picked last is not here: it is
/// the plugins setting `plugins.streamingSlot`, which also orders the Free
/// slots. Pure Dart.
class OnlineSourcePrefs {
  const OnlineSourcePrefs({this.usedAtMs = const {}, this.pins = const []});

  /// Copies the collections so a value can never change after it is built.
  factory OnlineSourcePrefs._frozen(Map<String, int> used, List<String> pins) =>
      OnlineSourcePrefs(
        usedAtMs: Map.unmodifiable(used),
        pins: List.unmodifiable(pins),
      );

  @override
  bool operator ==(Object other) =>
      other is OnlineSourcePrefs &&
      const MapEquality<String, int>().equals(other.usedAtMs, usedAtMs) &&
      const ListEquality<String>().equals(other.pins, pins);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(
      usedAtMs.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAll(pins),
  );

  /// Install id to the epoch milliseconds when it stopped or started being
  /// the current source.
  final Map<String, int> usedAtMs;

  /// Pinned install ids and [cloudPinId]s, in pin order. Honoured only with Pro.
  final List<String> pins;

  /// Throws [FormatException] for a value of the wrong shape (the setting
  /// then falls back to the default). Unknown keys are ignored.
  factory OnlineSourcePrefs.decode(Object? json) {
    if (json is! Map) throw FormatException('not a map: $json');
    final used = json['used'];
    final pins = json['pins'];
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
    return OnlineSourcePrefs._frozen(usedMap, pinList);
  }

  Object? encode() => {'used': usedAtMs, 'pins': pins};

  /// Records a switch to [to]. [from] is the source the user saw as current;
  /// both get [now] as their last use.
  OnlineSourcePrefs pick({
    String? from,
    required String to,
    required DateTime now,
  }) {
    final ms = now.millisecondsSinceEpoch;
    return OnlineSourcePrefs._frozen({...usedAtMs, ?from: ms, to: ms}, pins);
  }

  OnlineSourcePrefs togglePin(String id) => OnlineSourcePrefs._frozen(
    usedAtMs,
    pins.contains(id)
        ? [
            for (final p in pins)
              if (p != id) p,
          ]
        : [...pins, id],
  );

  /// Drops `used` and `pins` of ids outside [installed]; cloud pins stay.
  OnlineSourcePrefs prunedTo(Set<String> installed) {
    final used = {
      for (final e in usedAtMs.entries)
        if (installed.contains(e.key)) e.key: e.value,
    };
    final kept = [
      for (final p in pins)
        if (installed.contains(p) || p.startsWith(_cloudPinPrefix)) p,
    ];
    if (used.length == usedAtMs.length && kept.length == pins.length) {
      return this;
    }
    return OnlineSourcePrefs._frozen(used, kept);
  }
}
