import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/network_cost/network_cost_channel.dart';
import '../data/network_cost/network_cost_linux.dart';
import '../data/network_cost/network_cost_unsupported.dart';
import '../domain/network_cost.dart';

/// The network cost source for an operating system name
/// (`Platform.operatingSystem`).
@visibleForTesting
NetworkCost networkCostFor(String operatingSystem) => switch (operatingSystem) {
  'linux' => LinuxNetworkCost(),
  'android' || 'ios' => ChannelNetworkCost(),
  _ => const UnsupportedNetworkCost(),
};

/// Network cost of the running platform, watched for the app's lifetime.
/// Tests override it with a fake.
final networkCostProvider = Provider<NetworkCost>((ref) {
  final cost = networkCostFor(Platform.operatingSystem);
  ref.onDispose(cost.dispose);
  return cost;
});

/// Whether this kind of device has a mobile data plan to spare: phones and
/// tablets, whatever the window width. A tethered Linux is not one.
final mobileDataDeviceProvider = Provider<bool>(
  (_) => Platform.isAndroid || Platform.isIOS,
);

/// Whether the system reports no network at all (`unknown` is not that).
/// Changes only when the answer flips.
final networkOfflineProvider = Provider<bool>((ref) {
  final cost = ref.watch(networkCostProvider);
  final sub = cost.changes.listen((_) => ref.invalidateSelf());
  ref.onDispose(sub.cancel);
  return cost.current == NetworkCostLevel.offline;
});
