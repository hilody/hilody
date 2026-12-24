import 'dart:async';
import 'dart:collection';

import '../../../foundation/async/cancel_token.dart';

/// Runtime workers: the most jobs the Rust side executes at once.
const runtimeWorkerCount = 12;

/// Runs at once on a device with little or unknown memory: on a 4 GB
/// phone twelve large answers together stalled the UI just over the limit set
/// for it, eight did not.
const lowMemoryRunSlots = 8;

/// Least total RAM for [runtimeWorkerCount] runs at once. A phone sold as 6 GB
/// reports about 5.5 GiB, one sold as 4 GB less than 4.
const fullRunSlotsMemoryMb = 5 * 1024;

/// How many runs a device with [totalMemoryMb] of RAM does at once.
int runSlotsFor(int? totalMemoryMb) =>
    (totalMemoryMb ?? 0) >= fullRunSlotsMemoryMb
    ? runtimeWorkerCount
    : lowMemoryRunSlots;

/// Longest wait of an urgent or playback run for a slot before it fails as
/// busy.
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
/// served; a priority waiter goes ahead of the normal ones, and a playback
/// waiter ahead of both. [reserved] of the slots go to playback runs only. A
/// run takes a slot just before it starts the engine and gives it back when
/// the engine returns, so nothing queues inside the runtime and queue time
/// never counts against a run's own time limits.
class RunAdmission {
  RunAdmission({this.slots = runtimeWorkerCount, this.reserved = 0})
    : assert(reserved >= 0 && reserved < slots);

  final int slots;
  final int reserved;
  var _inUse = 0;
  final _waiting = Queue<_Waiter>();
  final _priority = Queue<_Waiter>();
  final _playback = Queue<_Waiter>();

  /// Slots taken now.
  int get inUse => _inUse;

  /// Runs waiting for a slot.
  int get waiting => _waiting.length + _priority.length + _playback.length;

  /// A slot, or null when [abort] is cancelled first (nothing is held then).
  /// A slot freed while others wait goes to the oldest waiter directly, so
  /// a newcomer cannot overtake it. A [priority] waiter is served before any
  /// normal one (FIFO among priority waiters); no slot is reserved for it.
  /// A [forPlayback] run may also take a reserved slot, whatever else waits.
  Future<RunSlot?> acquire({
    CancelToken? abort,
    bool priority = false,
    bool forPlayback = false,
  }) async {
    if (abort != null && abort.isCancelled) return null;
    final free = forPlayback
        ? _inUse < slots && _playback.isEmpty
        : _inUse < slots - reserved && _waiting.isEmpty && _priority.isEmpty;
    if (free) {
      _inUse++;
      return RunSlot._(this);
    }
    final waiter = _Waiter();
    final queue = forPlayback ? _playback : (priority ? _priority : _waiting);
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
    bool forPlayback = false,
  }) async {
    final giveUp = CancelToken();
    var timedOut = false;
    final timer = Timer(wait, () {
      timedOut = true;
      giveUp.cancel();
    });
    final stopAbort = abort?.listen(giveUp.cancel);
    try {
      final slot = await acquire(
        abort: giveUp,
        priority: priority,
        forPlayback: forPlayback,
      );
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
    _inUse--;
    // One slot came free, so at most one waiter can start.
    final Queue<_Waiter> next;
    if (_playback.isNotEmpty) {
      next = _playback;
    } else if (_inUse < slots - reserved) {
      next = _priority.isNotEmpty ? _priority : _waiting;
    } else {
      return;
    }
    if (next.isEmpty) return;
    _inUse++;
    next.removeFirst().complete(RunSlot._(this));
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
