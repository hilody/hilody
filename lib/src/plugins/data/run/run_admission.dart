import 'dart:async';
import 'dart:collection';

import '../../../foundation/async/cancel_token.dart';

/// Runtime workers: the most jobs the Rust side executes at once.
const runtimeWorkerCount = 4;

/// Longest wait of an urgent (current track) run for a slot before it fails
/// as busy.
const urgentAdmissionWait = Duration(seconds: 5);

/// One taken slot; [release] gives it back (more than once is harmless).
class RunSlot {
  RunSlot._(this._admission);

  final RunAdmission _admission;
  bool _released = false;

  /// Whether the slot was given back already.
  bool get isReleased => _released;

  void release() {
    if (_released) return;
    _released = true;
    _admission._release();
  }
}

/// The admission queue of plugin runs: [slots] at once, first come first
/// served; a priority waiter goes ahead of the normal ones. A run takes a slot just before it starts the engine and gives it
/// back when the engine returns, so nothing queues inside the runtime and
/// queue time never counts against a run's own time limits.
class RunAdmission {
  RunAdmission({this.slots = runtimeWorkerCount});

  final int slots;
  var _inUse = 0;
  final _waiting = Queue<_Waiter>();
  final _priority = Queue<_Waiter>();

  /// Slots taken now.
  int get inUse => _inUse;

  /// Runs waiting for a slot.
  int get waiting => _waiting.length + _priority.length;

  /// A slot, or null when [abort] is cancelled first (nothing is held then).
  /// A slot freed while others wait goes to the oldest waiter directly, so
  /// a newcomer cannot overtake it. A [priority] waiter is served before any
  /// normal one (FIFO among priority waiters); no slot is reserved for it.
  Future<RunSlot?> acquire({CancelToken? abort, bool priority = false}) async {
    if (abort != null && abort.isCancelled) return null;
    if (_inUse < slots && _waiting.isEmpty && _priority.isEmpty) {
      _inUse++;
      return RunSlot._(this);
    }
    final waiter = _Waiter();
    final queue = priority ? _priority : _waiting;
    queue.add(waiter);
    final unlisten = abort?.listen(() {
      if (queue.remove(waiter)) waiter.complete(null);
    });
    try {
      return await waiter.future;
    } finally {
      unlisten?.call();
    }
  }

  /// Like [acquire], but gives up after [wait]. A slot granted in the same
  /// tick as the timer is released at once and the answer is [AdmissionTimedOut].
  Future<AdmissionResult> acquireWithin(
    Duration wait, {
    CancelToken? abort,
    bool priority = false,
  }) async {
    final giveUp = CancelToken();
    var timedOut = false;
    final timer = Timer(wait, () {
      timedOut = true;
      giveUp.cancel();
    });
    final stopAbort = abort?.listen(giveUp.cancel);
    try {
      final slot = await acquire(abort: giveUp, priority: priority);
      if (slot == null) {
        return timedOut ? const AdmissionTimedOut() : const AdmissionAborted();
      }
      if (timedOut) {
        slot.release();
        return const AdmissionTimedOut();
      }
      if (abort != null && abort.isCancelled) {
        slot.release();
        return const AdmissionAborted();
      }
      return AdmissionGranted(slot);
    } finally {
      timer.cancel();
      stopAbort?.call();
    }
  }

  void _release() {
    final next = _priority.isNotEmpty
        ? _priority
        : (_waiting.isNotEmpty ? _waiting : null);
    if (next != null) {
      // The slot stays counted: it moves to the next waiter.
      next.removeFirst().complete(RunSlot._(this));
      return;
    }
    _inUse--;
  }
}

/// How a bounded wait for a slot ended.
sealed class AdmissionResult {
  const AdmissionResult();
}

/// The caller holds [slot] and must release it.
final class AdmissionGranted extends AdmissionResult {
  const AdmissionGranted(this.slot);

  final RunSlot slot;
}

/// The abort token fired first; nothing is held.
final class AdmissionAborted extends AdmissionResult {
  const AdmissionAborted();
}

/// The wait ran out; nothing is held.
final class AdmissionTimedOut extends AdmissionResult {
  const AdmissionTimedOut();
}

/// One run waiting for a slot.
typedef _Waiter = Completer<RunSlot?>;
