import 'dart:async';
import 'dart:collection';

import '../../../foundation/async/cancel_token.dart';
import '../../../platform/domain/network_cost.dart';
import '../../domain/net/source_net_error.dart';
import '../../domain/net/source_priority.dart';

/// Starts a one-shot timer; tests replace it with a manual one.
typedef LimiterTimer = Timer Function(Duration delay, void Function() run);

/// A slot on one host. Release it exactly when the connection is done;
/// releasing twice is harmless. The report methods tell the limiter how the
/// host behaved so it can back off.
class HostPermit {
  HostPermit._(this._release, this._host, this._limiter);

  final void Function() _release;
  final _HostState _host;
  final HostLimiter _limiter;
  bool _released = false;

  void release() {
    if (_released) return;
    _released = true;
    _release();
  }

  /// The host answered 429 or 503. Blocks scans and interactive requests on
  /// this host (not playback) until
  /// [retryAfter] (or a growing delay when the host gave none) has passed.
  void reportRateLimited(Duration? retryAfter, {int? statusCode}) =>
      _limiter._rateLimited(_host, retryAfter, statusCode: statusCode);

  /// A request to the host timed out. Repeated timeouts back the host off.
  void reportTimeout() => _limiter._timedOut(_host);

  /// The host answered normally: the timeout streak and growing backoff level
  /// reset without clearing an active rate-limit pause.
  void reportSuccess() => _limiter._succeeded(_host);
}

class _Waiter {
  _Waiter(this.priority);
  final SourcePriority priority;
  final completer = Completer<HostPermit>();
  void Function()? unlisten;
}

class _HostState {
  _HostState(this.key);
  final String key;
  final waiting = {for (final p in SourcePriority.values) p: Queue<_Waiter>()};
  final active = {for (final p in SourcePriority.values) p: 0};
  DateTime? blockedUntil;
  DateTime? rateLimitedUntil;
  int? rateLimitStatusCode;
  int backoffLevel = 0;
  int consecutiveTimeouts = 0;
  Timer? wake;

  bool get idle =>
      active.values.every((n) => n == 0) &&
      waiting.values.every((q) => q.isEmpty);
}

/// Per-host limits shared by every source that points at the same
/// `host:port`: the scan queue (4 at once, 2 on a metered network), a
/// separate slot pool for audio being played, and a separate pool for
/// requests a person is waiting on. Scans and interactive requests obey the
/// host's backoff. Audio being played does not wait for it: a server that
/// rate-limits a heavy scan would otherwise freeze the song for minutes
/// although it still serves it. A playback request that is itself limited or
/// times out still feeds the backoff the others wait on.
class HostLimiter {
  HostLimiter({
    NetworkCost? cost,
    this.scanSlots = 4,
    this.meteredScanSlots = 2,
    this.interactiveSlots = 2,
    this.playbackSlots = 2,
    this.timeoutsBeforeBackoff = 3,
    this.firstBackoff = const Duration(seconds: 2),
    this.maxBackoff = const Duration(minutes: 5),
    DateTime Function()? now,
    LimiterTimer? timer,
  }) : _cost = cost,
       _now = now ?? DateTime.now,
       _timer = timer ?? Timer.new {
    _costSub = cost?.changes.listen((_) {
      _hosts.values.toList().forEach(_pump);
    });
  }

  final int scanSlots;
  final int meteredScanSlots;
  final int interactiveSlots;
  final int playbackSlots;
  final int timeoutsBeforeBackoff;
  final Duration firstBackoff;

  /// Upper bound for any backoff, a server's `Retry-After` included.
  final Duration maxBackoff;

  final NetworkCost? _cost;
  final DateTime Function() _now;
  final LimiterTimer _timer;
  final _hosts = <String, _HostState>{};
  final _rateLimitListeners = <String, Set<void Function()>>{};
  final _rateLimitNotifyTimers = <Timer>{};
  StreamSubscription<NetworkCostLevel>? _costSub;
  bool _disposed = false;

  int _limit(SourcePriority priority) => switch (priority) {
    SourcePriority.playback => playbackSlots,
    SourcePriority.interactive => interactiveSlots,
    SourcePriority.scan => switch (_cost?.current) {
      NetworkCostLevel.metered || NetworkCostLevel.unknown => meteredScanSlots,
      _ => scanSlots,
    },
  };

  /// Remaining wait and HTTP status when [hostKey] is currently paused after
  /// a 429 or 503 response, or null otherwise.
  ({Duration remaining, int? statusCode})? rateLimitOf(String hostKey) {
    final host = _hosts[hostKey];
    final until = host?.rateLimitedUntil;
    if (until == null) return null;
    final left = until.difference(_now());
    if (left <= Duration.zero) return null;
    return (remaining: left, statusCode: host!.rateLimitStatusCode);
  }

  /// Registers [onRateLimited] to fire when a 429 or 503 pause starts or
  /// extends on [hostKey]. Returns an unsubscribe callback.
  void Function() listenRateLimit(
    String hostKey,
    void Function() onRateLimited,
  ) {
    if (_disposed) return () {};
    final listeners = _rateLimitListeners.putIfAbsent(
      hostKey,
      () => <void Function()>{},
    );
    listeners.add(onRateLimited);
    return () {
      final current = _rateLimitListeners[hostKey];
      if (current == null) return;
      current.remove(onRateLimited);
      if (current.isEmpty) _rateLimitListeners.remove(hostKey);
    };
  }

  /// Waits for a slot on [hostKey] (`host:port`, see `sourceHostKey`). Throws
  /// [SourceNetError] `cancelled` when [cancel] fires first; a waiter that
  /// leaves takes no slot with it.
  Future<HostPermit> acquire(
    String hostKey,
    SourcePriority priority, {
    CancelToken? cancel,
  }) {
    if (_disposed || (cancel?.isCancelled ?? false)) {
      return Future.error(const SourceNetError(SourceNetErrorKind.cancelled));
    }
    final host = _hosts.putIfAbsent(hostKey, () => _HostState(hostKey));
    final waiter = _Waiter(priority);
    host.waiting[priority]!.add(waiter);
    waiter.unlisten = cancel?.listen(() {
      if (host.waiting[priority]!.remove(waiter)) {
        waiter.completer.completeError(
          const SourceNetError(SourceNetErrorKind.cancelled),
        );
        _collect(host);
      }
    });
    _pump(host);
    return waiter.completer.future;
  }

  void _pump(_HostState host) {
    var blocked = false;
    final until = host.blockedUntil;
    if (until != null) {
      final left = until.difference(_now());
      if (left > Duration.zero) {
        blocked = true;
        final waiting = host.waiting.entries.any(
          (e) => e.key != SourcePriority.playback && e.value.isNotEmpty,
        );
        if (waiting && host.wake == null) {
          host.wake = _timer(left, () {
            host.wake = null;
            _pump(host);
          });
        }
      } else {
        host.blockedUntil = null;
        host.rateLimitedUntil = null;
        host.rateLimitStatusCode = null;
      }
    }
    for (final priority in const [
      SourcePriority.playback,
      SourcePriority.interactive,
      SourcePriority.scan,
    ]) {
      if (blocked && priority != SourcePriority.playback) continue;
      final queue = host.waiting[priority]!;
      while (queue.isNotEmpty && host.active[priority]! < _limit(priority)) {
        final waiter = queue.removeFirst();
        waiter.unlisten?.call();
        host.active[priority] = host.active[priority]! + 1;
        waiter.completer.complete(
          HostPermit._(
            () {
              host.active[priority] = host.active[priority]! - 1;
              _pump(host);
              _collect(host);
            },
            host,
            this,
          ),
        );
      }
    }
  }

  /// Drops a host with nothing running, nothing waiting and nothing to
  /// remember (no backoff, no timeouts counted).
  void _collect(_HostState host) {
    final remembers =
        host.blockedUntil != null ||
        host.backoffLevel > 0 ||
        host.consecutiveTimeouts > 0;
    if (host.idle && !remembers) {
      host.wake?.cancel();
      _hosts.remove(host.key);
    }
  }

  Duration _grow(_HostState host) {
    final factor = 1 << host.backoffLevel.clamp(0, 20);
    host.backoffLevel++;
    final grown = firstBackoff * factor;
    return grown > maxBackoff ? maxBackoff : grown;
  }

  void _block(
    _HostState host,
    Duration delay, {
    bool rateLimited = false,
    int? statusCode,
  }) {
    final capped = delay > maxBackoff ? maxBackoff : delay;
    final until = _now().add(capped);
    final current = host.blockedUntil;
    if (current == null || until.isAfter(current)) host.blockedUntil = until;
    var rateLimitUpdated = false;
    if (rateLimited) {
      final rl = host.rateLimitedUntil;
      if (rl == null || until.isAfter(rl)) {
        host.rateLimitedUntil = until;
        host.rateLimitStatusCode = statusCode;
        rateLimitUpdated = true;
      }
    }
    // A later end than the timer in flight: let the next pump re-arm it.
    host.wake?.cancel();
    host.wake = null;
    _pump(host);
    if (rateLimitUpdated &&
        (_rateLimitListeners[host.key]?.isNotEmpty ?? false)) {
      late final Timer notifyTimer;
      notifyTimer = _timer(Duration.zero, () {
        _rateLimitNotifyTimers.remove(notifyTimer);
        if (_disposed) return;
        final listeners = _rateLimitListeners[host.key]?.toList();
        if (listeners != null) {
          for (final listener in listeners) {
            listener();
          }
        }
      });
      _rateLimitNotifyTimers.add(notifyTimer);
    }
  }

  void _rateLimited(_HostState host, Duration? retryAfter, {int? statusCode}) =>
      _block(
        host,
        retryAfter ?? _grow(host),
        rateLimited: true,
        statusCode: statusCode,
      );

  void _timedOut(_HostState host) {
    host.consecutiveTimeouts++;
    if (host.consecutiveTimeouts >= timeoutsBeforeBackoff) {
      _block(host, _grow(host));
    }
  }

  void _succeeded(_HostState host) {
    host.consecutiveTimeouts = 0;
    host.backoffLevel = 0;
  }

  /// Stops timers and fails every waiter. Running permits stay valid.
  Future<void> dispose() async {
    _disposed = true;
    for (final t in _rateLimitNotifyTimers) {
      t.cancel();
    }
    _rateLimitNotifyTimers.clear();
    _rateLimitListeners.clear();
    await _costSub?.cancel();
    for (final host in _hosts.values) {
      host.wake?.cancel();
      for (final queue in host.waiting.values) {
        for (final waiter in queue) {
          waiter.unlisten?.call();
          waiter.completer.completeError(
            const SourceNetError(SourceNetErrorKind.cancelled),
          );
        }
        queue.clear();
      }
    }
    _hosts.clear();
  }
}
