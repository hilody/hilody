import '../../../playback/data/remote_open_coordinator.dart'
    show OpenClock, SystemOpenClock;
import '../../../playback/domain/remote_playback.dart';
import 'proxy_limits.dart';

class _Entry {
  _Entry(this.failure, this.seq, this.at);

  final RemoteFailure failure;
  final int seq;

  /// Restarted when the holder lets go.
  DateTime at;
}

/// The last failure of each proxy URL, in memory, for `failureOf`.
///
/// Entries expire after [ProxyLimits.failureTtl] and the oldest goes when
/// [ProxyLimits.failureCap] is reached. A URL the engine still counts is
/// *held*: its entry never expires and is never evicted until the holder
/// lets go (then the TTL runs from that moment). Each open episode has a [seq]: a
/// removed or locked source is never replaced by a milder record of the
/// same episode, and a success clears only what is older than its episode.
class FailureMemory {
  FailureMemory({
    this.clock = const SystemOpenClock(),
    this.limits = const ProxyLimits(),
  }) {
    if (limits.failureCap <= 0) {
      throw ArgumentError.value(limits.failureCap, 'failureCap', 'must be > 0');
    }
  }

  final OpenClock clock;
  final ProxyLimits limits;

  // Insertion order = age; a rewrite moves the key to the end.
  final Map<String, _Entry> _entries = {};

  // url -> the owners that count it. Apart from the entries: a hold can
  // exist before any record does.
  final Map<String, Set<Object>> _holders = {};

  /// Held URLs (for tests).
  int get heldCount => _holders.length;

  /// Keeps the record of [url] alive while [owner] counts it. Owners add up:
  /// the hold lasts until the last one lets go.
  void hold(String url, Object owner) =>
      (_holders[url] ??= Set<Object>.identity()).add(owner);

  /// Lets [owner] go of [url]. When it was the last owner the record's TTL
  /// starts now; a release by one that holds nothing is ignored.
  void release(String url, Object owner) {
    final owners = _holders[url];
    if (owners == null || !owners.remove(owner) || owners.isNotEmpty) return;
    _holders.remove(url);
    _entries[url]?.at = clock.now();
  }

  void record(String url, RemoteFailure failure, {required int seq}) {
    final old = _entries[url];
    if (old != null) {
      if (seq < old.seq) return;
      if (seq == old.seq && _final(old.failure) && !_final(failure)) return;
      _entries.remove(url);
    }
    while (_entries.length >= limits.failureCap) {
      // Held records stay: the bound is the number of counted URLs.
      final victim = _entries.keys.where((k) => !_holders.containsKey(k));
      if (victim.isEmpty) break;
      _entries.remove(victim.first);
    }
    _entries[url] = _Entry(failure, seq, clock.now());
  }

  RemoteFailure? of(String url) {
    final entry = _entries[url];
    if (entry == null) return null;
    if (!_holders.containsKey(url) &&
        clock.now().difference(entry.at) >= limits.failureTtl) {
      _entries.remove(url);
      return null;
    }
    return entry.failure;
  }

  /// Drops the record of [url] when it belongs to an episode older than
  /// [seq].
  void clearBefore(String url, int seq) {
    final entry = _entries[url];
    if (entry != null && entry.seq < seq) _entries.remove(url);
  }

  /// Drops the record of [url] when its episode is [seq] or older and a
  /// body has since served the last byte of the file. A removed or locked
  /// source stays.
  void clearCut(String url, int seq) {
    final entry = _entries[url];
    if (entry != null && entry.seq <= seq && !_final(entry.failure)) {
      _entries.remove(url);
    }
  }

  static bool _final(RemoteFailure f) =>
      f.kind == RemoteFailureKind.sourceRemoved ||
      f.kind == RemoteFailureKind.proLocked;
}
