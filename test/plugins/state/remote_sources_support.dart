import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/platform/state/device_id_provider.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../database/support/test_db.dart';
import '../../online/tracks/tracks_test_support.dart'
    show repoSource, streamingWith;
import '../../support/fake_document_picker.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';
import '../data/services_test_support.dart';
import '../data/store_test_support.dart';

/// A license whose Pro state can change while the container lives.
class SwitchLicense implements LicenseService {
  final _changes = StreamController<void>.broadcast();
  LicenseStatus _status = LicenseStatus.locked;

  void set(LicenseStatus status) {
    _status = status;
    _changes.add(null);
  }

  @override
  LicenseStatus statusOf(ProFeature feature) =>
      feature == multiStreamingFeature ? _status : LicenseStatus.locked;

  @override
  Stream<void> get changes => _changes.stream;
}

const fileSource = PluginSource.file('audius.zip');
const secondRepoSource = PluginSource.repo(
  'https://repo.example.com/plugins.json',
  'second',
);
const linkSource = PluginSource.link('https://example.com/audius.zip');

/// Real plugin rows and package folders on an in-memory database, behind the
/// real providers, with a Free license and a clock that never repeats.
class SourceWorld {
  SourceWorld({AppDatabase? db, this._more = const []}) {
    this.db = db ?? openTestDb();
    dir = tempDir();
    container = _open();
  }

  final List<Override> _more;

  ProviderContainer _open() => ProviderContainer(
    overrides: [
      deviceIdProvider.overrideWithValue('test-device'),
      settingsStoreProvider.overrideWithValue(_settings),
      appDatabaseProvider.overrideWithValue(db),
      appPathsProvider.overrideWithValue(TestAppPaths.single(dir)),
      documentPickerProvider.overrideWithValue(
        FakeDocumentPicker()
          ..onRead = (_, _) async => throw StateError('unused'),
      ),
      scriptCheckerProvider.overrideWithValue(FakeChecker()),
      pluginFetcherProvider.overrideWithValue(fetcher),
      licenseServiceProvider.overrideWithValue(license),
      // `installed_at` and package folder names never repeat.
      pluginClockProvider.overrideWithValue(() => _tick += 10),
      ..._more,
    ],
  );

  final _settings = MemorySettingsStore();

  /// Offline; every call it got, across restarts.
  final fetcher = FakeFetcher((_) async => throw StateError('offline'));

  /// A new app start over the same rows, folders and settings: the services,
  /// the write queue and the startup scan begin again.
  Future<void> restart() async {
    final old = container;
    container = _open();
    old.dispose();
  }

  late final AppDatabase db;
  late final Directory dir;
  late ProviderContainer container;
  final license = SwitchLicense();
  var _tick = 1000;

  Future<PluginRow> install(
    String installId, {
    PluginSource source = repoSource,
    String name = 'Audius',
    Map<String, Object?>? script,
  }) async {
    // The startup sweep deletes folders no row points at: let it end first.
    await container.read(pluginServicesProvider).queue.startup;
    final json = streamingWith(name: name, script: script);
    final scripts = (json['script']! as Map<String, Object?>).values;
    final package = packageOf(json, {
      for (final file in scripts) 'src/$file': 'function execute(i) {}',
    });
    final folder = await container
        .read(pluginFilesProvider)
        .write(installId, package);
    final (_, row) = await container
        .read(pluginRowsProvider)
        .installOrRevive(installId, draftOf(package, folder), source);
    return row;
  }

  /// Removes the plugin and deletes its folder, as the app does.
  Future<void> remove(String installId) async {
    final (_, folder) = await container
        .read(pluginRowsProvider)
        .remove(installId);
    if (folder != null) {
      await container.read(pluginFilesProvider).deleteFolder(installId, folder);
    }
  }

  /// Deletes the package folder of a live plugin, leaving its row.
  Future<void> loseFolder(String installId) async {
    final row = (await container.read(pluginRowsProvider).byId(installId))!;
    await container
        .read(pluginFilesProvider)
        .deleteFolder(installId, row.packageDir!);
  }

  /// A real scan for missing folders; the offline fetcher leaves them
  /// missing. Returns the ids the activity now lists.
  Future<Set<String>> scan() async {
    final actions = container.read(pluginActionsProvider);
    await actions.restorer.restoreMissing();
    return actions.activity.snapshot.missing.keys.toSet();
  }

  /// The song a plugin writes while [row] is the live install.
  RemoteTrackInfo songOf(PluginRow row, {String locator = 'song-1'}) =>
      RemoteTrackInfo(
        sourceId: 1,
        installId: row.installId,
        account: pluginSourceAccount(row),
        locator: locator,
      );

  Future<void> dispose() async {
    container.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  }
}
