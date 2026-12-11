/// What the current connection costs the user.
enum NetworkCostLevel {
  /// Wi-Fi, ethernet or any link without a data cap.
  unmetered,

  /// Mobile data or a link the user marked as limited.
  metered,

  /// No network.
  offline,

  /// The platform could not say. Callers treat it like [metered].
  unknown,
}

/// Whether the network is metered, now and as it changes.
abstract interface class NetworkCost {
  /// The cost right now.
  NetworkCostLevel get current;

  /// Every later change, not the current value. A broadcast stream: listen
  /// before reading [current] to miss nothing.
  Stream<NetworkCostLevel> get changes;

  /// Stops watching the system. [changes] ends.
  Future<void> dispose();
}
