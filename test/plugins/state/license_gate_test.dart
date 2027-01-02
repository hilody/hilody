import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/domain/install/free_rule.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';

import '../../database/support/test_db.dart';
import '../../support/fake_document_picker.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';
import '../data/services_test_support.dart';
import '../domain/plugin_test_support.dart';
import '../fixtures/zip_builders.dart';

class _License implements LicenseService {
  final _changes = StreamController<void>.broadcast();
  LicenseStatus _status = LicenseStatus.locked;

  /// Changes the status and reports it, as a real license does.
  void set(LicenseStatus status) {
    _status = status;
    _changes.add(null);
  }

  @override
  LicenseStatus statusOf(ProFeature feature) =>
      feature == multiStreamingFeature ? _status : LicenseStatus.locked;

  @override
  Stream<void> get changes => _changes.stream;

  Future<void> close() => _changes.close();
}

/// The real mapping, license service to Free rule, through the providers; the
/// status changes while the container lives.
void main() {
  test(
    'a license change reported while the app runs reaches the screens',
    () async {
      final license = _License();
      final container = ProviderContainer(
        overrides: [licenseServiceProvider.overrideWithValue(license)],
      );
      addTearDown(() async {
        container.dispose();
        await license.close();
      });
      final seen = <bool>[];
      container.listen(
        pluginStreamingUnlockedProvider,
        (_, next) => seen.add(next),
        fireImmediately: true,
      );
      expect(seen, [false]);

      license.set(LicenseStatus.granted);
      await pumpEventQueue();
      expect(seen, [false, true]);
      expect(container.read(pluginStreamingUnlockedProvider), isTrue);

      license.set(LicenseStatus.locked);
      await pumpEventQueue();
      expect(seen, [false, true, false]);
    },
  );

  test('the install gate follows a license change', () async {
    final license = _License();
    final install = _installer(license);

    expect(await install('One'), isA<Installed>());
    expect(await install('Two'), isA<Installed>());
    final locked = await install('Three');
    expect((locked as InstallRefused).failure, InstallFailure.proRequired);

    license.set(LicenseStatus.granted);
    await pumpEventQueue();
    expect(await install('Three'), isA<Installed>());

    license.set(LicenseStatus.locked);
    await pumpEventQueue();
    final fourth = await install('Four');
    expect((fourth as InstallRefused).failure, InstallFailure.proRequired);
  });

  test(
    'the install gate takes its numbers from freePluginLimitsProvider',
    () async {
      final install = _installer(
        _License(),
        zip: (name) => validZip(manifest: withMeta((m) => m['name'] = name)),
        more: [
          freePluginLimitsProvider.overrideWithValue(const {
            FreeSlot.lyrics: 1,
          }),
        ],
      );

      expect(await install('One'), isA<Installed>());
      final second = await install('Two');
      expect((second as InstallRefused).failure, InstallFailure.proRequired);
    },
  );
}

/// The real providers over fakes; installs a picked file by its name.
Future<InstallResult> Function(String name) _installer(
  _License license, {
  Uint8List Function(String name) zip = validZipBytes,
  List<Override> more = const [],
}) {
  final db = openTestDb();
  final dir = tempDir();
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      appPathsProvider.overrideWithValue(TestAppPaths.single(dir)),
      licenseServiceProvider.overrideWithValue(license),
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      scriptCheckerProvider.overrideWithValue(FakeChecker()),
      pluginFetcherProvider.overrideWithValue(
        FakeFetcher((_) async => throw StateError('offline')),
      ),
      documentPickerProvider.overrideWithValue(
        FakeDocumentPicker()
          ..onRead = (doc, _) async => Ok(zip(doc.name.replaceAll('.zip', ''))),
      ),
      ...more,
    ],
  );
  addTearDown(() async {
    container.dispose();
    await license.close();
    await db.close();
    dir.deleteSync(recursive: true);
  });
  final held = container.read(pluginServicesProvider).held;
  final actions = container.read(pluginActionsProvider);

  return (name) async {
    final prepared = await held.prepareFromFile(pickedZip('$name.zip')).result;
    final token = switch (prepared) {
      Ok(:final value) => value.token,
      Err(:final error) => fail('prepare refused: $error'),
    };
    return actions.installer.install(token);
  };
}

/// A streaming zip whose plugin name is the file name.
Uint8List validZipBytes(String name) => validZip(
  manifest: {
    'metadata': {
      ...(streamingManifest()['metadata']! as Map<String, Object?>),
      'name': name,
    },
    'script': streamingManifest()['script'],
  },
  extra: {'src/stream.js': 'x'},
);
