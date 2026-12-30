import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../platform/state/document_picker_provider.dart';
import '../../../platform/state/platform_providers.dart';
import '../../data/install/package_sources.dart';
import '../../data/install/write_queue.dart';
import '../../data/skins/skin_actions.dart';
import '../../data/skins/skin_activity.dart';
import '../../data/skins/skin_held_packages.dart';
import '../../data/skins/skin_preview_cache.dart';
import '../../data/skins/skin_restorer.dart';
import '../../data/skins/skin_sweeper.dart';
import '../plugin_services_provider.dart';
import '../plugin_store_providers.dart';
import '../update_downloads_provider.dart';
import 'skin_store_providers.dart';

final _log = Logger('skin_services');

/// Services backing skin installs, sweeps, and catalog preview caching.
class SkinServices {
  SkinServices({
    required this.queue,
    required this.sweeper,
    required this.held,
    required this.previews,
    required this.startupRestore,
  });

  final PluginWriteQueue queue;
  final SkinSweeper sweeper;
  final SkinHeldPackages held;
  final SkinPreviewCache previews;

  /// Live skins whose package folder was missing at startup scan, or null when
  /// the startup scan failed.
  final Future<List<SkinRestoreCandidate>?> startupRestore;

  /// Fresh missing-folder scan queued on [queue]. Null when the scan failed.
  Future<List<SkinRestoreCandidate>?> findMissingPackages() => queue.run(
    sweeper.findMissing,
    key: 'skin-restore-scan',
    onError: (_, _) => null,
  );
}

// Inputs are read once, matching `pluginServicesProvider`, so container
// rebuilds never spin up a second write queue.
final skinServicesProvider = Provider<SkinServices>((ref) {
  final rows = ref.read(skinRowsProvider);
  final repoRows = ref.read(pluginRepoRowsProvider);
  final files = ref.read(skinFilesProvider);
  final fetcher = ref.read(pluginFetcherProvider);
  final decoder = ref.read(skinAssetDecoderProvider);
  final pluginServices = ref.read(pluginServicesProvider);
  final sweeper = SkinSweeper(rows, files);
  final previews = SkinPreviewCache(
    fetcher: fetcher,
    guard: pluginServices.guard,
    files: files,
    cacheDir: ref.read(appPathsProvider).cacheDir,
  );
  final restore = Completer<List<SkinRestoreCandidate>?>();
  final queue = PluginWriteQueue(
    firstJob: () async {
      List<SkinRestoreCandidate>? missing;
      try {
        missing = await sweeper.findMissing();
      } on Object catch (error) {
        _log.warning('Skin startup restore scan failed: ${error.runtimeType}');
      } finally {
        if (!restore.isCompleted) restore.complete(missing);
      }
      try {
        await sweeper.sweep();
      } on Object catch (error) {
        _log.warning('Skin sweep failed: ${error.runtimeType}');
      }
      try {
        await previews.pruneStaleTempFiles();
      } on Object catch (error) {
        _log.warning('Skin preview temp prune failed: ${error.runtimeType}');
      }
    },
  );
  pluginServices.refresher.addOnRefreshedAll(previews.onRefreshAll);
  ref.onDispose(() {
    pluginServices.refresher.removeOnRefreshedAll(previews.onRefreshAll);
    queue.close();
  });

  return SkinServices(
    queue: queue,
    sweeper: sweeper,
    held: SkinHeldPackages(
      refreshRepo: pluginServices.refresher.refresh,
      retryGate: pluginServices.refresher.retryGate,
      sources: PackageSources(
        fetcher: fetcher,
        guard: pluginServices.guard,
        picker: ref.read(documentPickerProvider),
      ),
      decoder: decoder,
      rows: rows,
      repoRows: repoRows,
      catalogs: pluginServices.catalogs,
    ),
    previews: previews,
    startupRestore: restore.future,
  );
});

/// Mutating skin actions (install, update, update-all, repair, restore, remove).
final skinActionsProvider = Provider<SkinActions>((ref) {
  final services = ref.watch(skinServicesProvider);
  final pluginServices = ref.watch(pluginServicesProvider);
  final actions = SkinActions(
    queue: services.queue,
    rows: ref.watch(skinRowsProvider),
    repoRows: ref.watch(pluginRepoRowsProvider),
    files: ref.watch(skinFilesProvider),
    held: services.held,
    downloads: ref.watch(updateDownloadsProvider),
    catalogs: pluginServices.catalogs,
    startupRestore: services.startupRestore,
    findMissing: services.findMissingPackages,
  );
  ref.onDispose(actions.activity.dispose);
  return actions;
});

/// Observable in-memory skin activity (updating ids, missing folders,
/// update-all state).
final skinActivityProvider = StreamProvider<SkinActivitySnapshot>(
  (ref) => ref.watch(skinActionsProvider).activity.watch(),
);

/// Re-downloads missing repository skin folders (for example after Android
/// cloud backup restore); not yet wired into the app shell in phase 3 (wired
/// in phase 6 alongside skin UI and runtime).
final skinRestoreProvider = FutureProvider<List<SkinRestoreOutcome>>(
  (ref) => ref.watch(skinActionsProvider).restorer.restoreAtStartup(),
);

/// Fetches and caches a catalog preview image under `NetPolicy.skinPreview`
/// and the repository's address rules.
final skinCatalogPreviewProvider = FutureProvider.autoDispose
    .family<Uint8List?, ({int repoId, Uri url, String? sha256, int? size})>((
      ref,
      key,
    ) async {
      final repos = ref.watch(pluginReposProvider).value ?? const [];
      final repo = repos.where((r) => r.id == key.repoId).firstOrNull;
      if (repo == null) return null;
      return ref
          .watch(skinServicesProvider)
          .previews
          .catalogPreview(repo, key.url, sha256: key.sha256, size: key.size);
    });
