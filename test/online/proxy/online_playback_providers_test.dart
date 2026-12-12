import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/online/data/playback/remote_playback_impl.dart';
import 'package:kanaru/src/online/data/run/streaming_run_client.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/online_playback_providers.dart';
import 'package:kanaru/src/platform/state/network_cost_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_run_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';

import '../../database/support/test_db.dart';
import '../../lyrics/support/fake_plugin_runner.dart';
import '../../support/async_settle.dart';
import 'support/impl_rig.dart';
import 'support/proxy_net.dart';
import 'support/scripted_network_cost.dart';

void main() {
  late ProviderContainer container;
  late ScriptedCost cost;

  setUp(() {
    // The real source would open the system bus: a fake keeps tests off it.
    cost = ScriptedCost();
    final db = openTestDb();
    addTearDown(db.close);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        streamingRunClientProvider.overrideWithValue(
          StreamingRunClient(FakePluginRunner(), run: <R>(f) async => f()),
        ),
        pluginHttpClientProvider.overrideWithValue(
          proxyTestClient(() => 1).client,
        ),
        onlineStreamingLocksProvider.overrideWithValue(() async => {}),
        onlineProxyLimitsProvider.overrideWithValue(implLimits),
        networkCostProvider.overrideWithValue(cost),
      ],
    );
  });

  test('the instance is never rebuilt', () {
    final first = container.read(onlineRemotePlaybackProvider);
    expect(container.read(onlineRemotePlaybackProvider), same(first));
    container.invalidate(pluginClockProvider);
    container.invalidate(onlineProxyLimitsProvider);
    container.invalidate(onlineStreamingLocksProvider);
    expect(container.read(onlineRemotePlaybackProvider), same(first));
    container.dispose();
  });

  test('disposing the container closes the server', () async {
    final impl =
        container.read(onlineRemotePlaybackProvider) as OnlineRemotePlayback;
    await impl.listener.ready;
    final port = impl.listener.port!;
    container.dispose();
    await until(
      () async {
        try {
          (await Socket.connect(InternetAddress.loopbackIPv4, port)).destroy();
          return false;
        } on SocketException {
          return true;
        }
      },
      timeout: const Duration(seconds: 2),
      what: 'the port to refuse connections',
    );
  });

  test('the network source is read once, listened to and not disposed', () {
    expect(cost.hasListener, isFalse, reason: 'nothing reads it before');
    container.read(onlineRemotePlaybackProvider);
    expect(cost.hasListener, isTrue, reason: 'the proxy listens to it');
    final impl =
        container.read(onlineRemotePlaybackProvider) as OnlineRemotePlayback;
    expect(impl.wake, isNotNull);
    expect(
      impl.playthroughs.wake,
      same(impl.wake),
      reason: 'the registry must get the wake, or no body ever wakes',
    );
    container.dispose();
    expect(cost.hasListener, isFalse, reason: 'the proxy let go of it');
    expect(cost.disposeCalls, 0, reason: 'its own provider owns it');
  });
}
