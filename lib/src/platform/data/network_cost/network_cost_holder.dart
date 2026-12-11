import 'dart:async';

import '../../domain/network_cost.dart';

/// The shared part of every [NetworkCost]: holds the value, drops repeats,
/// and ends [changes] on dispose. Implementations call [update].
abstract class NetworkCostHolder implements NetworkCost {
  NetworkCostHolder([NetworkCostLevel initial = NetworkCostLevel.unknown])
    : _current = initial;

  NetworkCostLevel _current;
  final _controller = StreamController<NetworkCostLevel>.broadcast();
  bool _disposed = false;

  @override
  NetworkCostLevel get current => _current;

  @override
  Stream<NetworkCostLevel> get changes => _controller.stream;

  /// Records [level]; listeners hear it only when it differs from the last.
  void update(NetworkCostLevel level) {
    if (_disposed || level == _current) return;
    _current = level;
    _controller.add(level);
  }

  /// Stops what the subclass watches. Called once by [dispose].
  Future<void> stopWatching();

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stopWatching();
    await _controller.close();
  }
}
