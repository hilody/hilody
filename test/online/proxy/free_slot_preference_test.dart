import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/online/data/playback/remote_playback_impl.dart';
import 'package:hilody/src/online/data/proxy/lock_gate.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/online/state/online_playback_providers.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/streaming_slot_preference.dart';

import '../../database/support/test_db.dart';
import '../../lyrics/support/fake_plugin_runner.dart';
import '../../playback/support/manual_open_clock.dart';
import '../../plugins/data/services_test_support.dart' show tempDir;
import '../../plugins/data/store_test_support.dart';
import '../../plugins/domain/plugin_test_support.dart';
import '../../support/memory_settings_store.dart';
import 'support/proxy_net.dart';
import '../../support/test_app_paths.dart';

const _url = 'https://repo.example.com/plugins.json';

/// A Free license: no Pro feature is granted.
class _Free implements LicenseService {
  @override
  LicenseStatus statusOf(ProFeature feature) => LicenseStatus.locked;

  @override
  Stream<void> get changes => const Stream.empty();
}

/// The proxy asks the real Free gate (through `onlineStreamingLocksProvider`),
/// so the last-used sources hold the slots without any proxy code.
void main() {
  late ProviderContainer container;
  late String a;
  late String b;
  late String c;

  setUp(() async {
    final db = openTestDb();
    final dir = tempDir();
    addTearDown(() async {
      container.dispose();
      await db.close();
      dir.deleteSync(recursive: true);
    });
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(TestAppPaths.single(dir)),
        licenseServiceProvider.overrideWithValue(_Free()),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      ],
    );
    final rows = container.read(pluginRowsProvider);
    Future<String> install(String slug) async {
      final package = packageOf(streamingManifest(), {
        'src/stream.js': 'x',
        'src/home.js': 'x',
      });
      final id = repoInstallId(_url, slug);
      // The gate counts a plugin whose folder is missing as absent, so the
      // package goes to disk like a real install.
      final folder = await container
          .read(pluginFilesProvider)
          .write(id, package);
      await rows.installOrRevive(
        id,
        draftOf(package, folder),
        PluginSource.repo(_url, slug),
      );
      return id;
    }

    a = await install('older');
    // `installed_at` is a millisecond clock: B must be strictly newer.
    // reuse-ok: test-real-sleep: setup: installed_at is a millisecond clock of the real database rows: the second install must be strictly newer
    await Future<void>.delayed(const Duration(milliseconds: 5));
    b = await install('newer');
    // reuse-ok: test-real-sleep: setup: installed_at is a millisecond clock of the real database rows: the third install must be strictly newer
    await Future<void>.delayed(const Duration(milliseconds: 5));
    c = await install('newest');
  });

  Future<Set<String>> locked() =>
      container.read(onlineStreamingLocksProvider)();

  test(
    'without a preference the two oldest streaming installs are allowed',
    () async {
      expect(await locked(), {c});
    },
  );

  test('the two last-used installs hold the slots', () async {
    final notifier = container.read(
      streamingSlotPreferenceNotifierProvider.notifier,
    );
    await notifier.set([c, b]);
    expect(container.read(streamingSlotPreferenceProvider), [c, b]);
    expect(await locked(), {a});
    await notifier.set([c]);
    expect(await locked(), {b});
  });

  test(
    'a preference change reaches the gate once its reuse window ends',
    () async {
      final clock = ManualOpenClock();
      const limits = ProxyLimits(gateReuse: Duration(seconds: 1));
      // The same read the production wiring hands the gate.
      final gate = LockGate(
        () => container.read(onlineStreamingLocksProvider)(),
        clock: clock,
        limits: limits,
      );
      await container
          .read(streamingSlotPreferenceNotifierProvider.notifier)
          .set([c, a]);
      expect(await gate.locked(a), GateAnswer.free);
      expect(await gate.locked(b), GateAnswer.locked);

      await container
          .read(streamingSlotPreferenceNotifierProvider.notifier)
          .set([c, b]);
      // Inside the window the old answer may still stand: not a contract.
      clock.advance(limits.gateReuse + const Duration(milliseconds: 1));
      expect(await gate.locked(b), GateAnswer.free);
      expect(await gate.locked(a), GateAnswer.locked);
    },
  );

  test('a track of the locked install is refused with proLocked', () async {
    final net = proxyTestClient(() => 0);
    final port = OnlineRemotePlayback(
      rows: container.read(pluginRowsProvider),
      runs: StreamingRunClient(FakePluginRunner(), run: <R>(f) async => f()),
      http: net.client,
      lockedIds: container.read(onlineStreamingLocksProvider),
    );
    addTearDown(port.close);
    // Without a preference the third install is the locked one; here B is
    // locked because the two last-used installs are A and C.
    await container.read(streamingSlotPreferenceNotifierProvider.notifier).set([
      c,
      a,
    ]);
    final playable = await port.urlFor(
      RemoteTrackRef(
        sourceId: 1,
        installId: b,
        account: null,
        locator: 'song-1',
        durationMs: 180000,
      ),
    );
    final uri = (playable as RemoteStream).uri;
    expect(
      await port.openOptionsFor(uri, abandoned: Completer<void>().future),
      isNull,
    );
    expect((await port.failureOf(uri))?.kind, RemoteFailureKind.proLocked);
  });
}
