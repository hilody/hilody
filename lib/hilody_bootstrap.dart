import 'src/database/app_database.dart';
import 'src/extension/hilody_extension.dart';
import 'src/extension/state/extension_registry.dart';
import 'src/extension/state/registry_entries.dart';
import 'src/platform/domain/app_paths.dart';
import 'src/platform/domain/settings_store.dart';

/// File name of the database inside the data folder. Never the old app's `library.db`.
const String databaseFileName = 'hilody.db';

/// Wraps a one-shot [load] initializer so repeated [bootstrap] attempts in the
/// same process (for example after resetting a refused database) reuse the
/// first successful result instead of re-initializing `RustLib`.
///
/// A failed attempt is not cached so a subsequent retry can try again.
Future<String> Function() onceNativeLoader(Future<String> Function() load) {
  Future<String>? pending;
  return () {
    final existing = pending;
    if (existing != null) return existing;
    final future = load();
    pending = future;
    return future.catchError((Object error, StackTrace stackTrace) {
      if (identical(pending, future)) pending = null;
      Error.throwWithStackTrace(error, stackTrace);
    });
  };
}

/// Everything the UI needs, ready after a successful [bootstrap].
class BootstrapResult {
  const BootstrapResult({
    required this.nativeVersions,
    required this.paths,
    required this.settings,
    required this.deviceId,
    required this.database,
    required this.registry,
  });

  final String nativeVersions;
  final AppPaths paths;
  final SettingsStore settings;
  final String deviceId;
  final AppDatabase database;
  final ExtensionRegistry registry;
}

/// Startup work before `runApp`, in this order: native library, paths,
/// settings, device id, database (opened and migrated), extension registry, startup hooks. Steps
/// are injected so the order is testable. Any failure closes the database and
/// rethrows.
///
/// [recoverDatabase] may deal with a database that does not open: when it
/// returns true the database is opened once more. [repairDatabase] runs on the
/// open database before anything else reads it.
Future<BootstrapResult> bootstrap({
  required List<HilodyExtension> extensions,
  required Future<String> Function() loadNative,
  required Future<AppPaths> Function() createPaths,
  required Future<SettingsStore> Function(AppPaths paths) openSettings,
  required Future<String> Function(AppPaths paths) loadDeviceId,
  required AppDatabase Function(AppPaths paths) openDatabase,
  Future<bool> Function(Object error, AppPaths paths, SettingsStore settings)?
  recoverDatabase,
  Future<void> Function(AppDatabase database, SettingsStore settings)?
  repairDatabase,
}) async {
  final nativeVersions = await loadNative();
  final paths = await createPaths();
  final settings = await openSettings(paths);
  final deviceId = await loadDeviceId(paths);
  var database = openDatabase(paths);
  try {
    // Open now so migrations run before any extension or page touches it.
    try {
      await database.doWhenOpened((_) async {});
    } on Object catch (error) {
      if (recoverDatabase == null) rethrow;
      await database.close();
      if (!await recoverDatabase(error, paths, settings)) rethrow;
      database = openDatabase(paths);
      await database.doWhenOpened((_) async {});
    }
    await repairDatabase?.call(database, settings);
    final registry = ExtensionRegistry()..install(extensions);
    // After the public database is open, so extensions can migrate their tables.
    final hooks = registry.startupHooks;
    if (hooks.isNotEmpty) {
      final context = StartupContext(
        connection: await database.openedConnection(),
        dataDir: paths.dataDir,
        cacheDir: paths.cacheDir,
        configDir: paths.configDir,
        deviceId: deviceId,
      );
      for (final hook in hooks) {
        await hook(context);
      }
    }
    return BootstrapResult(
      nativeVersions: nativeVersions,
      paths: paths,
      settings: settings,
      deviceId: deviceId,
      database: database,
      registry: registry,
    );
  } on Object {
    await database.close();
    rethrow;
  }
}
