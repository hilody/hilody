import 'dart:typed_data';

import 'package:kanaru/src/online/data/proxy/upstream_judge.dart';
import 'package:kanaru/src/plugins/data/net/plugin_http.dart';

import 'fixture_upstream.dart';
import 'proxy_net.dart';

import '../../../support/async_settle.dart';

/// Hosts the install declares and the user consented to.
const declaredHosts = {
  'stream.example.test',
  'cdn.example.test',
  'other.example.test',
  'lan.example.test',
  'nocert.example.test',
};

const testSite = UpstreamSite(
  installId: 'install-1',
  sourceName: 'Test Source',
  manifestHosts: declaredHosts,
  consentedHosts: declaredHosts,
);

/// An install that declares only the stream host: the other names of the
/// fixture are undeclared for it.
const streamOnlySite = UpstreamSite(
  installId: 'install-1',
  sourceName: 'Test Source',
  manifestHosts: {'stream.example.test'},
  consentedHosts: {'stream.example.test'},
);

/// A fixture upstream plus a pinned client that reaches it.
class ProxyHarness {
  ProxyHarness._(this.fixture, this.client, this.dialer);

  final FixtureUpstream fixture;
  final PluginHttpClient client;
  final SocketTracker dialer;

  static Future<ProxyHarness> start({int size = 4096}) async {
    final body = Uint8List.fromList([for (var i = 0; i < size; i++) i & 0xFF]);
    final fixture = await FixtureUpstream.start(body);
    final net = proxyTestClient(() => fixture.port);
    return ProxyHarness._(fixture, net.client, net.dialer);
  }

  Future<void> close() => fixture.close();

  /// Polls until the client holds no open socket (or five seconds pass).
  Future<int> settledSockets() async {
    await until(
      () => dialer.openSockets == 0,
      timeout: const Duration(seconds: 5),
      interval: const Duration(milliseconds: 20),
      what: 'the client to close its sockets',
    );
    return dialer.openSockets;
  }
}
