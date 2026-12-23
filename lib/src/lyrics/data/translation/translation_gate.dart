import 'dart:async';
import 'dart:collection';

/// A waiter of [TranslationGate] was dropped before it sent anything because
/// nobody wants its job any more. Not a failure: nothing was billed.
class TranslationSuperseded implements Exception {
  const TranslationSuperseded();

  @override
  String toString() => 'TranslationSuperseded';
}

/// Lets [slots] runs at a time go through, app-wide, in the order they
/// asked (no priority). Each waiter says whether it is still wanted; one that
/// is not, at the front of the line, is dropped before it sends. A task that
/// already started is never interrupted by the gate.
class TranslationGate {
  TranslationGate([this.slots = 1]);

  final int slots;
  final _waiters = Queue<Completer<void>>();
  int _running = 0;

  /// Runs waiting for their turn (not the ones running).
  int get waiting => _waiters.length;

  /// Waits for the turn, then runs [task]. Throws [TranslationSuperseded]
  /// without running it when [stillWanted] is false at the front of the line.
  Future<T> run<T>(
    bool Function() stillWanted,
    Future<T> Function() task,
  ) async {
    if (_running >= slots) {
      final turn = Completer<void>();
      _waiters.add(turn);
      await turn.future;
    } else {
      _running++;
    }
    // The turn is held until the finally block hands it on.
    try {
      if (!stillWanted()) throw const TranslationSuperseded();
      return await task();
    } finally {
      if (_waiters.isEmpty) {
        _running--;
      } else {
        _waiters.removeFirst().complete();
      }
    }
  }
}
