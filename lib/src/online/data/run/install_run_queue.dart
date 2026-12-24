import 'dart:async';

import '../../../plugins/data/run/run_cancel.dart';
import '../../../foundation/async/cancel_token.dart';

/// Runs of a cut body that the user waits for. Skipping songs cuts it once per
/// song opened, so two are not enough; the limit keeps it from going on forever.
const maxPreemptedRuns = 6;

/// A waiter's turn did not come within its `maxWait`.
class QueueWaitExceeded implements Exception {
  const QueueWaitExceeded();
  @override
  String toString() => 'QueueWaitExceeded';
}

sealed class QueueResult<T> {
  const QueueResult();
}

/// The body ran (the last run, when it was cut and run again).
final class QueueRan<T> extends QueueResult<T> {
  const QueueRan(this.value);
  final T value;
}

/// The caller's cancel fired while the call waited for its turn.
final class QueueCancelled<T> extends QueueResult<T> {
  const QueueCancelled();
}

/// Every run the body was allowed was cut: it is not run again.
final class QueuePreempted<T> extends QueueResult<T> {
  const QueuePreempted();
}

/// Runs one body at a time per plugin install, first in first out; a priority
/// waiter goes ahead of non-priority ones, and an urgent one also cuts a
/// preemptible body in flight.
class InstallRunQueue {
  final _lanes = <String, _Lane>{};

  /// True when nothing runs or waits for [installId].
  bool isIdle(String installId) => !_lanes.containsKey(installId);

  /// Runs [body] when the install's turn comes, with this turn's own token
  /// (linked to [cancel]). [QueueCancelled] when [cancel] fires while
  /// waiting; [QueueWaitExceeded] is thrown past [maxWait]; a throwing body
  /// rethrows and frees the slot.
  ///
  /// A non-null [preemptedIf] makes the body preemptible: an [urgent]
  /// priority waiter cancels its token, and if the result then satisfies
  /// [preemptedIf] (a throwing predicate counts as no) the call waits again
  /// (after the priority waiters, before the others) and runs again, up to
  /// [maxPreemptedRuns] runs in all, then it is [QueuePreempted]. With
  /// [yieldsToPriority] (background work) any priority waiter cuts the body,
  /// urgent or not (also one already waiting when the body starts), it runs
  /// twice at most and the second wait is limited by [maxWait] again. A run
  /// that finished before the cut landed is kept, and the caller's own cancel
  /// wins: [QueueRan], no re-run.
  Future<QueueResult<T>> run<T>(
    String installId,
    Future<T> Function(RunCancel turn) body, {
    bool priority = false,
    bool urgent = false,
    bool Function(T result)? preemptedIf,
    bool yieldsToPriority = false,
    CancelToken? cancel,
    Duration? maxWait,
  }) async {
    if (cancel != null && cancel.isCancelled) return QueueCancelled<T>();
    final existing = _lanes[installId];
    if (existing == null) {
      _lanes[installId] = _Lane();
    } else {
      final waiter = _Waiter(priority: priority, urgent: urgent && priority);
      existing.add(waiter);
      final t = await _wait(existing, waiter, cancel, maxWait);
      if (t == _Turn.cancelled) return QueueCancelled<T>();
    }
    final maxRuns = yieldsToPriority ? 2 : maxPreemptedRuns;
    var runs = 0;
    while (true) {
      final lane = _lanes[installId]!;
      final flight = _Flight(
        preemptible: preemptedIf != null,
        yieldsToPriority: yieldsToPriority,
      );
      // The slot passed to this call before it got here: a waiter that joined
      // in between saw no flight to cut.
      lane.begin(flight);
      final unlink = cancel?.listen(flight.turn.cancel);
      final T result;
      try {
        result = await body(flight.turn);
      } catch (_) {
        unlink?.call();
        lane.endFlight(flight);
        _release(installId);
        rethrow;
      }
      unlink?.call();
      lane.endFlight(flight);
      if ((cancel?.isCancelled ?? false) ||
          !flight.cut ||
          !_cutResult(preemptedIf, result)) {
        _release(installId);
        return QueueRan<T>(result);
      }
      final again = _Waiter(priority: false, urgent: false);
      final runAgain = ++runs < maxRuns;
      if (runAgain) lane.addResumed(again);
      _release(installId);
      if (!runAgain) return QueuePreempted<T>();
      final next = await _wait(
        lane,
        again,
        cancel,
        yieldsToPriority ? maxWait : null,
      );
      if (next == _Turn.cancelled) {
        return QueueCancelled<T>();
      }
    }
  }

  /// Waits for [waiter]'s turn (already added to [lane]).
  Future<_Turn> _wait(
    _Lane lane,
    _Waiter waiter,
    CancelToken? cancel,
    Duration? maxWait,
  ) async {
    final stop = cancel?.listen(() {
      if (lane.remove(waiter)) waiter.turn.complete(_Turn.cancelled);
    });
    final timer = maxWait == null
        ? null
        : Timer(maxWait, () {
            if (lane.remove(waiter)) waiter.turn.complete(_Turn.timedOut);
          });
    final turn = await waiter.turn.future;
    timer?.cancel();
    stop?.call();
    return turn == _Turn.timedOut ? throw const QueueWaitExceeded() : turn;
  }

  void _release(String installId) {
    final lane = _lanes[installId]!;
    final next = lane.pop();
    if (next == null) {
      _lanes.remove(installId);
    } else {
      // The slot passes straight to the next waiter.
      next.turn.complete(_Turn.granted);
    }
  }
}

/// A predicate that throws counts as "not cut": the result is kept.
bool _cutResult<T>(bool Function(T)? test, T result) {
  try {
    return test!(result);
  } on Object {
    return false;
  }
}

enum _Turn { granted, cancelled, timedOut }

class _Waiter {
  _Waiter({required this.priority, required this.urgent});

  final bool priority, urgent;
  final turn = Completer<_Turn>();
}

class _Flight {
  _Flight({required this.preemptible, required this.yieldsToPriority});

  final turn = RunCancel();
  final bool preemptible;

  /// Any priority waiter cuts this flight, not only an urgent one.
  final bool yieldsToPriority;
  bool cut = false;
}

class _Lane {
  final _waiters = <_Waiter>[];
  _Flight? flight;

  void add(_Waiter w) {
    if (w.urgent) {
      // Ahead of every non-urgent waiter, behind earlier urgent ones.
      final at = _waiters.indexWhere((o) => !o.urgent);
      _waiters.insert(at < 0 ? _waiters.length : at, w);
      _cutFlight();
    } else if (w.priority) {
      _insertAfterPriority(w);
      _cutFlight(any: true);
    } else {
      _waiters.add(w);
    }
  }

  /// A cut run waits again: after the priority waiters, before the others.
  void addResumed(_Waiter w) => _insertAfterPriority(w);

  void _insertAfterPriority(_Waiter w) {
    final at = _waiters.indexWhere((o) => !o.priority);
    _waiters.insert(at < 0 ? _waiters.length : at, w);
  }

  /// Starts [f]; one that a waiting call would already cut is cut at once.
  void begin(_Flight f) {
    flight = f;
    if (_waiters.any((w) => w.urgent)) {
      _cutFlight();
    } else if (_waiters.any((w) => w.priority)) {
      _cutFlight(any: true);
    }
  }

  /// Cuts the flight in progress when it can be cut by this kind of waiter:
  /// an urgent one cuts every preemptible flight, any priority one only a
  /// flight that yields to priority.
  void _cutFlight({bool any = false}) {
    final f = flight;
    if (f == null || !f.preemptible || f.cut) return;
    if (any && !f.yieldsToPriority) return;
    f.cut = true;
    f.turn.cancel();
  }

  void endFlight(_Flight f) => flight = identical(flight, f) ? null : flight;

  bool remove(_Waiter w) => _waiters.remove(w);
  _Waiter? pop() => _waiters.isEmpty ? null : _waiters.removeAt(0);
}
