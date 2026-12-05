import 'disk_lru_scan.dart';

/// The in-memory side of the cover cache: which pairs exist, how big they
/// are, which items are in use and which groups were purged. No file access.
class LruIndex {
  final _entries = <String, LruEntry>{};
  final _holds = <String, int>{};
  final _dead = <String>{};
  var _total = 0;

  /// Bytes of the indexed pairs.
  int get totalBytes => _total;

  static String _key(String group, String item) => '$group/$item';

  LruEntry? entry(String group, String item) => _entries[_key(group, item)];

  /// Indexes [e] in place of any entry of the same item and group.
  void put(LruEntry e) {
    final old = _entries[_key(e.group, e.item)];
    if (old != null) drop(old);
    _entries[_key(e.group, e.item)] = e;
    _total += e.bytes;
  }

  /// Removes [e] only when it is still the indexed entry (a newer commit of
  /// the same item stays), keeping the total right.
  void drop(LruEntry e) {
    final k = _key(e.group, e.item);
    if (identical(_entries[k], e)) {
      _entries.remove(k);
      _total -= e.bytes;
    }
  }

  void hold(String item) => _holds[item] = (_holds[item] ?? 0) + 1;

  void unhold(String item) {
    final left = (_holds[item] ?? 0) - 1;
    if (left > 0) {
      _holds[item] = left;
    } else {
      _holds.remove(item);
    }
  }

  bool isHeld(String item) => _holds.containsKey(item);

  bool isDead(String group) => _dead.contains(group);

  /// Marks [group] purged for the rest of the run and drops its entries.
  void kill(String group) {
    _dead.add(group);
    for (final e in _entries.values.where((e) => e.group == group).toList()) {
      drop(e);
    }
  }

  Set<String> get groups => {for (final e in _entries.values) e.group};

  /// When the total is over [cap]: drops unheld entries, oldest access first,
  /// down to 90 % of it, and returns them for the caller to delete.
  List<LruEntry> evict(int cap) {
    if (_total <= cap) return const [];
    final target = cap * 0.9;
    final order = _entries.values.where((e) => !isHeld(e.item)).toList()
      ..sort((a, b) => a.lastAccess.compareTo(b.lastAccess));
    final victims = <LruEntry>[];
    for (final e in order) {
      if (_total <= target) break;
      drop(e);
      victims.add(e);
    }
    return victims;
  }
}
