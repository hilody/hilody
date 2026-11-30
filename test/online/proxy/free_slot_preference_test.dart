import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/extension/domain/license.dart';
import 'package:kanaru/src/extension/state/extension_providers.dart';
import 'package:kanaru/src/online/data/playback/remote_playback_impl.dart';
import 'package:kanaru/src/online/data/proxy/lock_gate.dart';
import 'package:kanaru/src/online/data/proxy/proxy_limits.dart';
import 'package:kanaru/src/online/data/run/streaming_run_client.dart';
import 'package:kanaru/src/online/state/online_playback_providers.dart';
import 'package:kanaru/src/playback/domain/playable.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/platform/domain/app_paths.dart';
import 'package:kanaru/src/platform/state/platform_providers.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';
import 'package:kanaru/src/plugins/domain/install/install_id.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/plugins/state/streaming_slot_preference.dart';

import '../../database/support/test_db.dart';
import '../../lyrics/support/fake_plugin_runner.dart';
import '../../playback/support/manual_open_clock.dart';
import '../../plugins/data/services_test_support.dart' show tempDir;
import '../../plugins/data/store_test_support.dart';
import '../../plugins/domain/plugin_test_support.dart';
import '../../support/memory_settings_store.dart';
import 'support/proxy_net.dart';

const _url = 'https://repo.example.com/plugins.json';

class _Paths implements AppPaths {
  _Paths(this.dataDir);
  @override
  final Directory dataDir;
  @override
  Directory get cacheDir => dataDir;
  @override
  Directory get configDir => dataDir;
}

/// A Free license: no Pro feature is granted.
class _Free implements LicenseService {
  @override
  LicenseStatus statusOf(ProFeature feature) => LicenseStatus.locked;

  @override
  Stream<void> get changes => const Stream.empty();
}

/// The proxy asks the real Free gate (through `onlineStreamingLocksProvider`),
/// so the last-used source holds the slot without any proxy code.
void main() {
  late ProviderContainer container;
  late String a;
  late String b;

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
        appPathsProvider.overrideWithValue(_Paths(dir)),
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
    await Future<void>.delayed(const Duration(milliseconds: 5));
    b = await install('newer');
  });

  Future<Set<String>> locked() =>
      container.read(onlineStreamingLocksProvider)();

  test(
    'without a preference the oldest streaming install is allowed',
    () async {
      expect(await locked(), {b});
    },
  );

  test('the last-used install holds the slot: A locked, B allowed', () async {
    await container
        .read(streamingSlotPreferenceNotifierProvider.notifier)
        .set(b);
    expect(container.read(streamingSlotPreferenceProvider), b);
    expect(await locked(), {a});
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
          .set(a);
      expect(await gate.locked(a), GateAnswer.free);
      expect(await gate.locked(b), GateAnswer.locked);

      await container
          .read(streamingSlotPreferenceNotifierProvider.notifier)
          .set(b);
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
    // Without a preference B is the locked install (see the first test).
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
