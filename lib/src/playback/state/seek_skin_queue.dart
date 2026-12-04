import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Runs at most [limit] jobs at once and drops a waiting job whose owner no
/// longer wants it, so scrolling a long list of cards never piles up decodes.
class SeekSkinQueue {
  SeekSkinQueue({this.limit = 2});

  final int limit;
  int _running = 0;
  final Queue<void Function()> _waiting = Queue();

  int get running => _running;
  int get waiting => _waiting.length;

  /// Runs [job] when a slot is free. Completes with null, without running
  /// [job], when [isCancelled] is true by the time the slot comes. A throwing
  /// job completes with its error.
  Future<T?> run<T>(
    Future<T> Function() job, {
    required bool Function() isCancelled,
  }) {
    final done = Completer<T?>();
    void start() {
      if (isCancelled()) {
        done.complete(null);
        _next();
        return;
      }
      _running++;
      // Future.sync: a job that throws before its first await still frees
      // its slot.
      Future.sync(job)
          .then(done.complete, onError: done.completeError)
          .whenComplete(() {
            _running--;
            _next();
          });
    }

    if (_running < limit) {
      start();
    } else {
      _waiting.add(start);
    }
    return done.future;
  }

  void _next() {
    while (_running < limit && _waiting.isNotEmpty) {
      _waiting.removeFirst()();
    }
  }
}

/// One queue for the whole app.
final seekSkinQueueProvider = Provider<SeekSkinQueue>((ref) => SeekSkinQueue());
