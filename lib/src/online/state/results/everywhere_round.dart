import 'dart:async';

import 'package:clock/clock.dart';

import '../../domain/results/result_kind.dart';
import '../../domain/results/search_hit.dart';
import '../../domain/results/search_place.dart';

/// How long a list waits for slow places before its order locks.
const everywhereWait = Duration(seconds: 5);

/// The order and the clock of one chip's list. The clock only runs between
/// [run] and [stop], so time away from the screen does not count.
class EverywhereRound {
  /// Locked keys of each kind.
  final order = <ResultKind, List<HitKey>>{};

  /// Keys of the rows of the last build, the seed of a chip.
  final visible = <ResultKind, List<HitKey>>{};

  bool locked = false;

  /// The places that had results when "Tất cả" first locked.
  Set<SearchPlace>? answered;

  /// A build has written [order] since the lock: nothing to redo while the
  /// chip is not shown.
  bool committed = false;
  Duration _left = everywhereWait;
  Timer? _timer;
  DateTime? _since;

  void run(void Function() onExpired) {
    if (locked || _timer != null) return;
    _since = clock.now();
    _timer = Timer(_left, () {
      lock();
      onExpired();
    });
  }

  void stop() {
    if (_timer == null) return;
    _timer?.cancel();
    _timer = null;
    // A wall clock set back must not lengthen the wait.
    final spent = clock.now().difference(_since!);
    if (spent.isNegative) return;
    _left = spent < _left ? _left - spent : Duration.zero;
  }

  void lock() {
    stop();
    locked = true;
  }

  /// A next page is being asked: a new wait, after what is locked.
  void restart() {
    stop();
    locked = false;
    committed = false;
    _left = everywhereWait;
  }
}
