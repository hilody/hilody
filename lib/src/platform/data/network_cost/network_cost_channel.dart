import 'dart:async';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

import '../../domain/network_cost.dart';
import 'network_cost_holder.dart';

final _log = Logger('platform.network_cost');

/// The level named by the native side; anything unexpected is `unknown`.
NetworkCostLevel networkCostLevelOfName(Object? name) => switch (name) {
  'unmetered' => NetworkCostLevel.unmetered,
  'metered' => NetworkCostLevel.metered,
  'offline' => NetworkCostLevel.offline,
  _ => NetworkCostLevel.unknown,
};

/// Android and iOS: the event channel `kanaru/network_cost`. The native side
/// (`NetworkCostChannel.kt`: `ConnectivityManager`; `NetworkCostChannel.swift`:
/// `NWPathMonitor`) sends the level as soon as it is listened to and again on
/// every change. Until the first message, and after any error, the level is
/// `unknown`.
class ChannelNetworkCost extends NetworkCostHolder {
  ChannelNetworkCost({EventChannel? channel}) : super() {
    _sub = (channel ?? const EventChannel('kanaru/network_cost'))
        .receiveBroadcastStream()
        .listen(
          (name) => update(networkCostLevelOfName(name)),
          onError: (Object e) {
            // A missing native side or a failed callback registration.
            _log.fine('network cost unavailable: ${e.runtimeType}');
            update(NetworkCostLevel.unknown);
          },
        );
  }

  late final StreamSubscription<Object?> _sub;

  @override
  Future<void> stopWatching() => _sub.cancel();
}
