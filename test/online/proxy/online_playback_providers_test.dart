import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/online/data/playback/remote_playback_impl.dart';
import 'package:kanaru/src/online/data/run/streaming_run_client.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/online_playback_providers.dart';
import 'package:kanaru/src/plugins/state/plugin_run_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';

import '../../database/support/test_db.dart';
import '../../lyrics/support/fake_plugin_runner.dart';
import 'support/impl_rig.dart';
import 'support/proxy_net.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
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
    var refused = false;
    for (var i = 0; i < 100 && !refused; i++) {
      try {
        (await Socket.connect(InternetAddress.loopbackIPv4, port)).destroy();
        await Future<void>.delayed(const Duration(milliseconds: 20));
      } on SocketException {
        refused = true;
      }
    }
    expect(refused, isTrue, reason: 'the port still accepts connections');
  });
}
