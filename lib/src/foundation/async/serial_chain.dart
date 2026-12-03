import 'dart:async';

import 'package:logging/logging.dart';

final _log = Logger('SerialChain');

/// Marks the zone of one running task (or drain). [done] flips in a `finally`
/// when it ends, so callbacks that outlive the task are no longer treated as
/// part of it.
class _Running {
  bool done = false;
}

/// Runs tasks one after another, in call order. An error fails only its own
/// task. After the last queued task, [onDrain] runs once (as the next task),
/// so a burst of commands is followed by a single reconcile.
///
/// Re-entry rule: debug builds assert on any [run] on a chain from code running
/// in the zone of one of that chain's tasks while that task is still running,
/// awaited or not. That covers a task awaiting [run] on its own chain (a
/// deadlock) and also non-awaited calls, stream events and timers that fire
/// during the task's own awaits. Callbacks that run after their task ended
/// (a retry timer, a subscription event later) are fine. Code that must call
/// the chain from inside a task hops out first, through a zone captured outside
/// every task.
class SerialChain {
  SerialChain({this.onDrain});

  /// Runs after the queue becomes empty.
  Future<void> Function()? onDrain;

  // reuse-ok: serial-chain: the SerialChain tail itself
  Future<void> _tail = Future.value();
  int _pending = 0;
  bool _closed = false;

  Future<T> run<T>(Future<T> Function() task) {
    assert(
      (Zone.current[this] as _Running?)?.done != false,
      'a task of the chain must not run another task of it',
    );
    if (_closed) {
      return Future.error(StateError('the serial chain is closed'));
    }
    _pending++;
    final result = Completer<T>();
    // reuse-ok: serial-chain: the SerialChain tail itself
    _tail = _tail.then((_) async {
      final marker = _Running();
      try {
        result.complete(await runZoned(task, zoneValues: {this: marker}));
      } on Object catch (e, st) {
        result.completeError(e, st);
      } finally {
        marker.done = true;
      }
      _pending--;
      final drain = onDrain;
      if (_pending == 0 && drain != null && !_closed) {
        final drainMarker = _Running();
        try {
          await runZoned(drain, zoneValues: {this: drainMarker});
        } on Object catch (e, st) {
          _log.warning('drain failed: $e', e, st);
        } finally {
          drainMarker.done = true;
        }
      }
    });
    return result.future;
  }

  /// Completes when every queued task and the drain after it have finished,
  /// including tasks queued meanwhile (loops while the tail moves).
  Future<void> whenIdle() async {
    Future<void> seen;
    do {
      seen = _tail;
      await seen;
    } while (!identical(seen, _tail));
  }

  /// Completes when the tasks queued before this call (and their drain) are
  /// done; tasks queued later are not waited for.
  Future<void> whenSettled() => _tail;

  /// No new tasks; queued ones still run. Completes when they are done.
  Future<void> close() {
    _closed = true;
    return _tail;
  }
}
