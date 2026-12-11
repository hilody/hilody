import '../../domain/network_cost.dart';

/// Platforms with no way to ask: the cost is `unknown` and never changes.
class UnsupportedNetworkCost implements NetworkCost {
  const UnsupportedNetworkCost();

  @override
  NetworkCostLevel get current => NetworkCostLevel.unknown;

  @override
  Stream<NetworkCostLevel> get changes => const Stream.empty();

  @override
  Future<void> dispose() async {}
}
