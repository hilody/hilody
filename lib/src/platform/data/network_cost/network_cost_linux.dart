import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:logging/logging.dart';

import '../../domain/network_cost.dart';
import 'network_cost_holder.dart';

final _log = Logger('platform.network_cost');

const _nmName = 'org.freedesktop.NetworkManager';
const _nmPath = '/org/freedesktop/NetworkManager';

/// NetworkManager `NMState`: asleep (10), disconnected (20), disconnecting (30)
/// and connecting (40, with no other connection up). None can carry a request
/// yet. The states above (a local-only link, a full connection) can reach a
/// server on the home network, so they are not offline.
const _nmConnecting = 40;

/// `NMMetered`: 1 yes, 2 no, 3 guess yes, 4 guess no, 0 unknown.
const _nmMeteredYes = 1;
const _nmMeteredGuessYes = 3;

/// The level for NetworkManager's `Metered` and `State` values; null for a
/// value that could not be read. Unknown or unreadable means `unmetered`:
/// a desktop that cannot say is not one that bills by the megabyte.
NetworkCostLevel networkCostFromNetworkManager({int? metered, int? state}) {
  // 0 is "unknown", not offline.
  if (state != null && state > 0 && state <= _nmConnecting) {
    return NetworkCostLevel.offline;
  }
  if (metered == _nmMeteredYes || metered == _nmMeteredGuessYes) {
    return NetworkCostLevel.metered;
  }
  return NetworkCostLevel.unmetered;
}

/// Reads `Metered` and `State` of one NetworkManager object.
abstract interface class NetworkManagerSource {
  /// `(metered, state)`, either null when it cannot be read.
  Future<(int?, int?)> read();

  /// Fires when NetworkManager reports a property change.
  Stream<void> get changed;

  Future<void> close();
}

/// The real source: the system bus.
class DBusNetworkManagerSource implements NetworkManagerSource {
  DBusNetworkManagerSource({DBusClient? client})
    : _client = client ?? DBusClient.system() {
    _object = DBusRemoteObject(
      _client,
      name: _nmName,
      path: DBusObjectPath(_nmPath),
    );
  }

  final DBusClient _client;
  late final DBusRemoteObject _object;

  Future<int?> _uint(String property) async {
    try {
      final value = await _object.getProperty(_nmName, property);
      return value.asUint32();
    } catch (e) {
      // No NetworkManager on the bus, or a property it does not have.
      _log.fine('NetworkManager $property unavailable: ${e.runtimeType}');
      return null;
    }
  }

  @override
  Future<(int?, int?)> read() async =>
      (await _uint('Metered'), await _uint('State'));

  @override
  Stream<void> get changed => _object.propertiesChanged.map((_) {});

  @override
  Future<void> close() => _client.close();
}

/// Linux: NetworkManager over D-Bus. Anything that goes wrong reads as
/// `unmetered`.
class LinuxNetworkCost extends NetworkCostHolder {
  LinuxNetworkCost({NetworkManagerSource? source})
    : _source = source ?? DBusNetworkManagerSource(),
      super(NetworkCostLevel.unmetered) {
    _sub = _source.changed.listen(
      (_) => unawaited(_refresh()),
      onError: (_) {},
    );
    unawaited(_refresh());
  }

  final NetworkManagerSource _source;
  late final StreamSubscription<void> _sub;
  bool _stopped = false;

  Future<void> _refresh() async {
    try {
      final (metered, state) = await _source.read();
      if (_stopped) return;
      update(networkCostFromNetworkManager(metered: metered, state: state));
    } catch (e) {
      if (_stopped) return;
      _log.fine('network cost read failed: ${e.runtimeType}');
      update(NetworkCostLevel.unmetered);
    }
  }

  @override
  Future<void> stopWatching() async {
    _stopped = true;
    await _sub.cancel();
    await _source.close();
  }
}
