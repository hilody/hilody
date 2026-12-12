import 'dart:async';

import 'package:kanaru/src/platform/domain/network_cost.dart';

/// A network source the test drives by hand. [emit] delivers one change.
/// With [sync] the change reaches the listener inside the call, so a test can
/// place an event in the very turn of another step.
class ScriptedCost implements NetworkCost {
  ScriptedCost({bool sync = false})
    : _changes = StreamController<NetworkCostLevel>.broadcast(sync: sync);

  final StreamController<NetworkCostLevel> _changes;
  var disposeCalls = 0;

  @override
  NetworkCostLevel current = NetworkCostLevel.unmetered;

  @override
  Stream<NetworkCostLevel> get changes => _changes.stream;

  /// Subscriptions on [changes] right now.
  bool get hasListener => _changes.hasListener;

  void emit(NetworkCostLevel level) => _changes.add(level);

  void emitError() => _changes.addError(StateError('scripted'));

  Future<void> end() => _changes.close();

  @override
  Future<void> dispose() async {
    disposeCalls++;
    await _changes.close();
  }
}
