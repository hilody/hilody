import 'dart:io';

import 'package:hilody/src/plugins/data/net/plugin_http.dart';

import 'package:hilody_source_api/testing.dart';

import '../../../plugins/net/net_test_support.dart';

/// The names the proxy fixtures answer for. `lan.example.test` resolves to a
/// private address.
const proxyHosts = {
  'stream.example.test': [fakePublicIp],
  'cdn.example.test': [fakePublicIp],
  'other.example.test': [fakePublicIp],
  'lan.example.test': ['10.0.0.1'],
  // Resolves, but the test certificate does not cover this name.
  'nocert.example.test': [fakePublicIp],
};

/// A pinned plugin client whose every dial goes to the loopback fixture on
/// [port]: the production connection rules run, only the address differs.
({PluginHttpClient client, SocketTracker dialer, FakeResolver resolver})
proxyTestClient(int Function() port) {
  final dialer = SocketTracker((_, _) => port());
  final resolver = FakeResolver(proxyHosts);
  return (
    client: PluginHttpClient(
      resolver: resolver.call,
      dialer: dialer.call,
      context: proxyTrustContext(),
    ),
    dialer: dialer,
    resolver: resolver,
  );
}

/// A [RecordingDialer] that also counts the sockets the client has not yet
/// closed, so a test can prove a cancel or deadline destroyed them.
class SocketTracker extends RecordingDialer {
  SocketTracker(super.portFor);

  int openSockets = 0;

  /// While true every dial fails like an unreachable network.
  bool refuseConnect = false;

  /// While set, every dial fails with this error (a socket error with an
  /// errno, say 101 = no route); wins over [refuseConnect].
  Object? dialError;

  /// Dials refused so far.
  int refused = 0;

  @override
  Future<ConnectionTask<Socket>> call(InternetAddress address, int port) async {
    final error = dialError;
    if (error != null) {
      refused++;
      throw error;
    }
    if (refuseConnect) {
      refused++;
      throw const SocketException('network unreachable');
    }
    final task = await super.call(address, port);
    final socket = task.socket.then((s) {
      openSockets++;
      s.done.then((_) {}, onError: (_) {}).whenComplete(() => openSockets--);
      return s;
    });
    return ConnectionTask.fromSocket(socket, task.cancel);
  }
}
