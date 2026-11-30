import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/extension/domain/license.dart';
import 'package:kanaru/src/extension/state/extension_providers.dart';
import 'package:kanaru/src/online/state/online_playback_providers.dart';
import 'package:kanaru/src/platform/domain/app_paths.dart';
import 'package:kanaru/src/platform/state/platform_providers.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';
import 'package:kanaru/src/plugins/domain/install/install_id.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/plugins/state/streaming_slot_preference.dart';

import '../../database/support/test_db.dart';
import '../../plugins/data/services_test_support.dart' show tempDir;
import '../../plugins/data/store_test_support.dart';
import '../../plugins/domain/plugin_test_support.dart';
import '../../support/memory_settings_store.dart';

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
}
