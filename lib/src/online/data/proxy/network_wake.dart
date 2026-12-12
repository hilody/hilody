import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../../platform/domain/network_cost.dart';

/// The one subscription to the network level, shared by every waiting
/// reconnect. A change to `metered` or `unmetered` is an "up": a link came
/// back or the default network changed. `offline`, `unknown`, a stream error
/// and the end of the stream wake nobody, so where the platform says nothing
/// the proxy behaves as it did before this existed.
class NetworkWake {
  NetworkWake(NetworkCost cost) {
    _sub = cost.changes.listen(_onLevel, onError: (Object _) {}, onDone: () {});
  }

  late final StreamSubscription<NetworkCostLevel> _sub;
  final _listeners = <void Function()>{};
  var _closed = false;

  /// How many ups were seen so far. A waiter compares it with the value it
  /// saw last, so an up that came while no listener was registered (a try
  /// was running) is not lost.
  int ups = 0;

  /// Listeners registered now; a test checks that none is left behind.
  @visibleForTesting
  int get listenerCount => _listeners.length;

  /// Calls [listener] on every later up until the returned function runs.
  void Function() listen(void Function() listener) {
    if (_closed) return () {};
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void _onLevel(NetworkCostLevel level) {
    if (level != NetworkCostLevel.metered &&
        level != NetworkCostLevel.unmetered) {
      return;
    }
    ups++;
    // A copy, and a check before each call: a listener may remove itself or
    // another one while the set is being walked.
    for (final l in _listeners.toList()) {
      if (_listeners.contains(l)) l();
    }
  }

  /// Stops listening to the system. Owner only.
  void close() {
    _closed = true;
    _listeners.clear();
    unawaited(_sub.cancel());
  }
}
