import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../database/state/database_providers.dart';
import '../../foundation/domain/stored_data.dart';
import '../../platform/state/document_picker_provider.dart';
import '../../platform/state/platform_providers.dart';
import '../data/install/held_packages.dart';
import '../data/install/package_sources.dart';
import '../data/install/sweep_and_restore.dart';
import '../data/install/write_queue.dart';
import '../data/logs/plugin_run_log.dart';
import '../data/native/rust_script_checker.dart';
import '../data/net/fetcher.dart';
import '../data/repos/catalog_cache.dart';
import '../data/repos/icon_cache.dart';
import '../data/repos/repo_address_guard.dart';
import '../data/repos/repo_refresher.dart';
import '../data/repos/repo_store.dart';
import '../data/run/run_gate.dart';
import '../data/store/plugin_storage_store.dart';
import '../domain/install/script_checker.dart';
import 'plugin_store_providers.dart';

final _log = Logger('plugin_services');

/// The only way the plugin feature reaches the network. Tests override it.
final pluginFetcherProvider = Provider<HttpFetcher>((ref) => HttpFetcher());

/// The script syntax check (the Rust runtime). Tests override it.
final scriptCheckerProvider = Provider<ScriptChecker>(
  (ref) => const RustScriptChecker(),
);

/// The behaviour services of the plugin store. Every mutation goes through
/// [queue]; reading a service for the first time starts the sweep.
class PluginServices {
  PluginServices({
    required this.queue,
    required this.sweeper,
    required this.repos,
    required this.refresher,
    required this.icons,
    required this.held,
    required this.catalogs,
    required this.guard,
    required this.runGate,
    required this._startupRestore,
  });

  final PluginWriteQueue queue;
  final PluginSweeper sweeper;
  final PluginRepositories repos;
  final RepoRefresher refresher;
  final PluginIconCache icons;
  final HeldPackages held;
  final CatalogCache catalogs;
  final RepoAddressGuard guard;

  /// Keeps plugin runs and package switches apart (install-over, update,
  /// repair, remove). One per process: runs and switches must meet in the
  /// same gate.
  final RunGate runGate;
  final Future<List<RestoreCandidate>> _startupRestore;

  /// The live plugins whose package folder was missing when the first queue
  /// job ran (completes right after the scan, before the sweep; never fails,
  /// an unreadable scan reads as empty). The restore step reinstalls them with
  /// one queue job each, outside this job, so a slow network never holds up
  /// config saves.
  Future<List<RestoreCandidate>> get startupRestore => _startupRestore;

  /// A fresh scan for missing folders, as a queue job (run again when the
  /// store opens, to retry what was offline at startup). Null when the scan
  /// failed: that is not "nothing is missing".
  Future<List<RestoreCandidate>?> findMissingPackages() => queue.run(
    sweeper.findMissing,
    key: 'restore-scan',
    onError: (_, _) => null,
  );
}

/// The run log files of every plugin, `<data>/plugin-logs`. One writer for
/// the process: its queue and delete markers are per instance.
final pluginRunLogProvider = Provider<PluginRunLog>(
  (ref) => PluginRunLog.forDataDir(ref.read(appPathsProvider).dataDir),
);

/// The run logs as a category the storage page measures and clears.
final pluginLogStorageProvider = Provider<StoredData>(
  (ref) => ref.watch(pluginRunLogProvider),
);

// The inputs are read once, not watched: they live as long as the process.
// A rebuild would create a second write queue whose sweep could delete a
// folder the first queue's install has written but not yet recorded.
final pluginServicesProvider = Provider<PluginServices>((ref) {
  final rows = ref.read(pluginRowsProvider);
  final repoRows = ref.read(pluginRepoRowsProvider);
  final files = ref.read(pluginFilesProvider);
  final fetcher = ref.read(pluginFetcherProvider);
  final clock = ref.read(pluginClockProvider);
  final sweeper = PluginSweeper(
    rows,
    files,
    logs: ref.read(pluginRunLogProvider),
  );
  final restore = Completer<List<RestoreCandidate>>();
  final queue = PluginWriteQueue(
    firstJob: () async {
      // The scan only reads and the sweep never deletes a folder a live row
      // points to, so the scan goes first: the screens learn the missing
      // folders without waiting for the deletes.
      try {
        restore.complete(await sweeper.findMissing() ?? const []);
      } finally {
        if (!restore.isCompleted) restore.complete(const []);
      }
      try {
        await sweeper.sweep();
      } on Object catch (error) {
        _log.warning('Plugin sweep failed: ${error.runtimeType}');
      }
    },
  );
  ref.onDispose(queue.close);
  final guard = RepoAddressGuard();
  final catalogs = CatalogCache();
  final icons = PluginIconCache(fetcher: fetcher, guard: guard, files: files);
  final refresher = RepoRefresher(
    rows: repoRows,
    fetcher: fetcher,
    queue: queue,
    guard: guard,
    onRefreshedAll: icons.clearFailures,
    clock: clock,
  );
  return PluginServices(
    queue: queue,
    sweeper: sweeper,
    catalogs: catalogs,
    guard: guard,
    refresher: refresher,
    repos: PluginRepositories(
      rows: repoRows,
      fetcher: fetcher,
      queue: queue,
      catalogs: catalogs,
      clock: clock,
    ),
    icons: icons,
    held: HeldPackages(
      sources: PackageSources(
        fetcher: fetcher,
        guard: guard,
        picker: ref.read(documentPickerProvider),
      ),
      checker: ref.read(scriptCheckerProvider),
      rows: rows,
      repoRows: repoRows,
      catalogs: catalogs,
      refreshRepo: refresher.refresh,
      retryGate: refresher.retryGate,
    ),
    runGate: RunGate(),
    startupRestore: restore.future,
  );
});

/// What plugin scripts keep between runs; its writes go through the services'
/// write queue. It sits here, not with the other stores, because it needs
/// `services.queue`.
final pluginStorageStoreProvider = Provider<PluginStorageStore>(
  (ref) => PluginStorageStore(
    ref.watch(appDatabaseProvider),
    ref.watch(pluginServicesProvider).queue,
  ),
);
