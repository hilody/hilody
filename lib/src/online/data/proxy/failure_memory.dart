import '../../../playback/data/remote_open_coordinator.dart'
    show OpenClock, SystemOpenClock;
import '../../../playback/domain/remote_playback.dart';
import 'proxy_limits.dart';

class _Entry {
  _Entry(this.failure, this.seq, this.at);

  final RemoteFailure failure;
  final int seq;
  final DateTime at;
}

/// The last failure of each proxy URL, in memory, for `failureOf`.
///
/// Entries expire after [ProxyLimits.failureTtl] and the oldest goes when
/// [ProxyLimits.failureCap] is reached. Each open episode has a [seq]: a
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

  void record(String url, RemoteFailure failure, {required int seq}) {
    final old = _entries[url];
    if (old != null) {
      if (seq < old.seq) return;
      if (seq == old.seq && _final(old.failure) && !_final(failure)) return;
      _entries.remove(url);
    }
    while (_entries.length >= limits.failureCap) {
      _entries.remove(_entries.keys.first);
    }
    _entries[url] = _Entry(failure, seq, clock.now());
  }

  RemoteFailure? of(String url) {
    final entry = _entries[url];
    if (entry == null) return null;
    if (clock.now().difference(entry.at) >= limits.failureTtl) {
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

  static bool _final(RemoteFailure f) =>
      f.kind == RemoteFailureKind.sourceRemoved ||
      f.kind == RemoteFailureKind.proLocked;
}
