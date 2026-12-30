import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../database/tables.dart';
import '../data/repos/catalog_cache.dart';
import '../domain/install/repo_results.dart';
import 'plugin_actions_provider.dart';
import 'plugin_services_provider.dart';
import 'plugin_store_providers.dart';
import 'store_items_provider.dart';
import 'store_view_models.dart';
import 'suggested_repos_provider.dart';

final _log = Logger('plugin_store_ops');

/// What the store screens do to repositories and what runs when the store
/// opens. Screens read this interface only; tests replace it.
abstract interface class StoreOps {
  /// Runs once per open of the store: refreshes the repositories that are
  /// stale, and retries the plugins whose package was missing. Never throws.
  Future<void> onOpen();

  /// Refreshes every repository, and loads the suggested ones again. Never
  /// throws.
  Future<List<RepoRefreshResult>> refreshAll();

  /// Refreshes one repository; null when it is gone. Never throws.
  Future<RepoRefreshResult?> refresh(int repoId);

  /// Adds the repository at [input]. Never throws.
  Future<RepoAddResult> add(String input);

  /// The repository [repoId] as the list shows it (read from the database, so
  /// it is there right after an add); null when it is gone. Never throws.
  Future<RepoView?> describe(int repoId);

  /// Removes repository [repoId]. Never throws.
  Future<RepoRemoveResult> remove(int repoId);
}

class _ServiceStoreOps implements StoreOps {
  _ServiceStoreOps(this._ref);

  final Ref _ref;

  @override
  Future<void> onOpen() async {
    try {
      final services = _ref.read(pluginServicesProvider);
      await Future.wait([
        services.refresher.refreshStale(),
        _ref.read(pluginActionsProvider).restorer.restoreMissing(),
      ]);
    } on Object catch (error) {
      _log.warning('Store open tasks failed: ${error.runtimeType}');
    }
  }

  @override
  Future<List<RepoRefreshResult>> refreshAll() {
    _ref.invalidate(suggestedReposProvider);
    return _ref.read(pluginServicesProvider).refresher.refreshAll();
  }

  @override
  Future<RepoRefreshResult?> refresh(int repoId) =>
      _ref.read(pluginServicesProvider).refresher.refresh(repoId);

  @override
  Future<RepoAddResult> add(String input) =>
      _ref.read(pluginServicesProvider).repos.add(input);

  @override
  Future<RepoView?> describe(int repoId) async {
    try {
      final row = await _ref.read(pluginRepoRowsProvider).byId(repoId);
      if (row == null) return null;
      return _viewOf(row, _ref.read(pluginServicesProvider).catalogs);
    } on Object catch (error) {
      _log.warning('Reading a repository failed: ${error.runtimeType}');
      return null;
    }
  }

  @override
  Future<RepoRemoveResult> remove(int repoId) =>
      _ref.read(pluginServicesProvider).repos.remove(repoId);
}

final storeOpsProvider = Provider<StoreOps>(_ServiceStoreOps.new);

/// The repositories with the number of plugins, skins and skills each lists.
final repoViewsProvider = Provider<AsyncValue<List<RepoView>>>((ref) {
  final catalogs = ref.watch(pluginServicesProvider).catalogs;
  return ref
      .watch(pluginReposProvider)
      .whenData((rows) => [for (final row in rows) _viewOf(row, catalogs)]);
});

/// Repositories counted for Kho plugin (Lọc › Repository and `repoCount`):
/// excludes only repositories known to hold no plugins
/// ([RepoView.holdsNoPlugins]); unreadable or empty catalogs still count.
final pluginStoreFilterReposProvider = Provider<List<RepoView>>((ref) {
  final repos = ref.watch(repoViewsProvider).value ?? const <RepoView>[];
  return [
    for (final repo in repos)
      if (!repo.holdsNoPlugins) repo,
  ];
});

/// Repositories relevant to Kho plugin's error band: excludes only repositories
/// known to hold no plugins.
final pluginStoreBannerReposProvider = Provider<List<RepoView>>((ref) {
  final repos = ref.watch(repoViewsProvider).value ?? const <RepoView>[];
  return [
    for (final repo in repos)
      if (!repo.holdsNoPlugins) repo,
  ];
});

RepoView _viewOf(PluginRepoRow row, CatalogCache catalogs) {
  final catalog = catalogs.catalogOf(row);
  return RepoView(
    id: row.id,
    name: row.name,
    url: row.url,
    pluginCount: catalog?.entries.length ?? 0,
    skinCount: catalog?.skins.length ?? 0,
    skillCount:
        (catalog?.skills.length ?? 0) + (catalog?.newerSkills.length ?? 0),
    newerSkillCount: catalog?.newerSkills.length ?? 0,
    errorKind: row.lastError,
    refreshedAt: row.refreshedAt,
  );
}

/// The icon bytes of a plugin of the store list (installed icon from its
/// package folder, else the catalog icon); null when it has none.
final pluginIconProvider = FutureProvider.autoDispose
    .family<Uint8List?, String>((ref, installId) async {
      final icons = ref.watch(pluginServicesProvider).icons;
      final live = ref.watch(installedPluginProvider(installId)).value;
      if (live != null) return icons.installedIcon(live);
      // Only this entry: the list is rebuilt far more often than an icon
      // changes.
      final source = ref.watch(
        storeItemsProvider.select((items) {
          final item = items.value
              ?.where((i) => i.installId == installId)
              .firstOrNull;
          return item == null ? null : (item.repo, item.entry);
        }),
      );
      return source == null ? null : icons.catalogIcon(source.$1, source.$2);
    });
