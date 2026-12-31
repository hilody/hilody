import 'disk_lru_scan.dart';

/// The in-memory side of the cover cache: which pairs exist, how big they
/// are, which items are in use and the state of each group folder. No file
/// access.
///
/// A folder is open (default), sealed (reads only: no new file goes in) or
/// dead (purged: nothing is read or written). Sealed and dead are cleared by
/// [reopen], when the same source is live again.
///
/// A folder falls under an eviction rule only on proof. Live cap: only a
/// folder a live row of a cover plugin is known to own ([markOwned]). Sealed
/// cap: only a sealed folder whose trim has finished ([markTrimmed]). A folder
/// in any other state (unknown after a failed read, sealed and not trimmed yet)
/// counts on no side and is never evicted.
class LruIndex {
  final _entries = <String, LruEntry>{};
  final _holds = <String, int>{};
  final _dead = <String>{};
  final _sealed = <String>{};
  final _trimmed = <String>{};
  final _owned = <String>{};
  var _total = 0;
  var _overCap = false;

  /// The last [evict] left a side over its cap, because of holds.
  bool get overCap => _overCap;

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

  bool isSealed(String group) => _sealed.contains(group);

  /// Whether new files may go into [group].
  bool isOpen(String group) =>
      !_dead.contains(group) && !_sealed.contains(group);

  /// Reads of [group] stay allowed; commits and new temp folders are refused.
  void seal(String group) {
    _sealed.add(group);
    _owned.remove(group);
  }

  /// A live row of a cover plugin owns [group]: it counts against the live
  /// cap. Ignored for a sealed or dead folder.
  void markOwned(String group) {
    if (isOpen(group)) _owned.add(group);
  }

  bool isOwned(String group) => _owned.contains(group);

  /// The sealed folder [group] was trimmed to what the library needs; only
  /// then do its pairs count against the sealed cap.
  void markTrimmed(String group) => _trimmed.add(group);

  /// Clears sealed, trimmed and dead.
  void reopen(String group) {
    _sealed.remove(group);
    _trimmed.remove(group);
    _dead.remove(group);
    _owned.add(group);
  }

  List<LruEntry> get entries => _entries.values.toList();

  List<LruEntry> entriesOf(String group) => [
    for (final e in _entries.values)
      if (e.group == group) e,
  ];

  /// Marks [group] purged until [reopen] and drops its entries.
  void kill(String group) {
    _dead.add(group);
    _owned.remove(group);
    for (final e in _entries.values.where((e) => e.group == group).toList()) {
      drop(e);
    }
  }

  Set<String> get groups => {for (final e in _entries.values) e.group};

  /// Drops unheld entries, oldest access first, down to 90 % of the cap, on
  /// each side separately, and returns them for the caller to delete. Live
  /// folders share [liveCap]; sealed folders share [sealedCap] (default
  /// [liveCap]) but only once trimmed: before that their pairs count on no
  /// side, so browsing covers cannot push out the ones the library keeps.
  List<LruEntry> evict(int liveCap, {int? sealedCap}) {
    _overCap = false;
    return [
      ..._evictSide(
        (e) => _owned.contains(e.group) && !_sealed.contains(e.group),
        liveCap,
      ),
      ..._evictSide(
        (e) => _sealed.contains(e.group) && _trimmed.contains(e.group),
        sealedCap ?? liveCap,
      ),
    ];
  }

  List<LruEntry> _evictSide(bool Function(LruEntry) inSide, int cap) {
    final side = _entries.values.where(inSide).toList();
    final total = side.fold<int>(0, (sum, e) => sum + e.bytes);
    if (total <= cap) return const [];
    final target = cap * 0.9;
    final order = side.where((e) => !isHeld(e.item)).toList()
      ..sort((a, b) => a.lastAccess.compareTo(b.lastAccess));
    final victims = <LruEntry>[];
    var left = total;
    for (final e in order) {
      if (left <= target) break;
      drop(e);
      left -= e.bytes;
      victims.add(e);
    }
    if (left > cap) _overCap = true;
    return victims;
  }
}
