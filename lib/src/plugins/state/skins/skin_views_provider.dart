import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/tables.dart';
import '../../../foundation/text/text_fold.dart';
import '../../data/install/sweep_and_restore.dart' show RestoreAction;
import '../../data/repos/catalog_cache.dart';
import '../../data/skins/skin_rows.dart';
import '../../data/skins/skin_sweeper.dart' show skinRestoreActionOf;
import '../../data/skins/skin_update_candidates.dart';
import '../../domain/package/skin_warning.dart';
import '../../domain/skins/catalog_skin_entry.dart';
import '../../domain/skins/skin_install_id.dart';
import '../../domain/skins/skin_install_rules.dart';
import '../../domain/skins/skin_store_models.dart';
import '../async_join.dart';
import '../plugin_services_provider.dart';
import '../plugin_store_providers.dart';
import '../store_ops.dart';
import '../store_view_models.dart';
import 'skin_services_provider.dart';
import 'skin_store_providers.dart';

/// Every installed skin with its parsed manifest and non-drawable reason
/// (`broken`, `packageMissing`, `reinstallFromFile`). Waits for the startup
/// missing-folder scan when at least one skin is installed so missing folders
/// are never briefly reported as drawable.
final installedSkinsProvider = Provider<AsyncValue<List<InstalledSkinView>>>((
  ref,
) {
  final live = ref.watch(installedSkinRowsProvider);
  if (live.hasError) {
    return asyncFailure(live.error!, live.stackTrace!, 'installed skins');
  }
  if (!live.hasValue) return const AsyncLoading();
  final rows = live.requireValue;
  final activity = ref.watch(skinActivityProvider);
  if (rows.isNotEmpty) {
    if (activity.hasError) {
      return asyncFailure(
        activity.error!,
        activity.stackTrace!,
        'skin startup scan',
      );
    }
    if (!activity.hasValue) return const AsyncLoading();
    if (activity.requireValue.missingScanFailed) {
      return AsyncError(
        StateError('Skin package scan failed'),
        StackTrace.current,
      );
    }
  }
  final missing = activity.value?.missing ?? const <String, RestoreAction>{};
  final skinRows = ref.watch(skinRowsProvider);
  return AsyncData([
    for (final row in rows) _installedViewOf(row, skinRows, missing),
  ]);
});

InstalledSkinView _installedViewOf(
  SkinRow row,
  SkinRows skinRows,
  Map<String, RestoreAction> missing,
) {
  final parsed = skinRows.parsedManifestOf(row);
  final manifest = parsed?.manifest;
  final unreadable = _unreadableReasonOf(
    row,
    manifestPresent: manifest != null,
    missingAction: missing[row.installId],
  );
  return InstalledSkinView(
    installId: row.installId,
    id: row.id,
    version: row.version,
    parts: row.skinParts,
    name: manifest?.name ?? row.id,
    author: manifest?.author ?? '',
    description: manifest?.description ?? '',
    license: manifest?.license ?? '',
    size: row.size,
    origin: row.originKind,
    repoUrl: row.repoUrl,
    packageDir: row.packageDir,
    packageSha256: row.packageSha256,
    installedAt: row.installedAt,
    updatedAt: row.updatedAt,
    manifest: manifest,
    warnings: parsed?.warnings ?? SkinWarnings.empty,
    unreadableReason: unreadable,
  );
}

SkinUnreadableReason? _unreadableReasonOf(
  SkinRow row, {
  required bool manifestPresent,
  required RestoreAction? missingAction,
}) {
  if (!manifestPresent || !row.hasSupportedPart) {
    return SkinUnreadableReason.broken;
  }
  final effectiveMissing =
      missingAction ??
      (row.packageDir == null ? skinRestoreActionOf(row) : null);
  return switch (effectiveMissing) {
    RestoreAction.download => SkinUnreadableReason.packageMissing,
    RestoreAction.pickFile => SkinUnreadableReason.reinstallFromFile,
    null => null,
  };
}

/// Available updates for installed repository skins (filtered through
/// [findSkinUpdates] so incompatible/newer-app entries are excluded).
final skinUpdatesProvider = Provider<AsyncValue<List<SkinUpdate>>>((ref) {
  final catalogs = ref.watch(pluginServicesProvider).catalogs;
  return joinAsync(
    ref.watch(installedSkinRowsProvider),
    ref.watch(pluginReposProvider),
    (live, repos) =>
        findSkinUpdates(live: live, repos: repos, catalogs: catalogs),
  );
});

/// Repositories that list skin entries (for Skin store Lọc › Repository).
final skinStoreFilterReposProvider = Provider<List<RepoView>>((ref) {
  final repos = ref.watch(repoViewsProvider).value ?? const <RepoView>[];
  return [
    for (final repo in repos)
      if (repo.hasSkins) repo,
  ];
});

/// Repositories relevant to Skin store's error band (only repos that have or
/// had skin entries; plugins-only repos never trigger a skin store error band).
final skinStoreBannerReposProvider = Provider<List<RepoView>>((ref) {
  final repos = ref.watch(repoViewsProvider).value ?? const <RepoView>[];
  return [
    for (final repo in repos)
      if (repo.hasSkins) repo,
  ];
});

/// True when no repository has skin entries and no skin is installed (a
/// plugins-only repository does not remove the Skin store's empty state).
final skinStoreIsBareProvider = Provider<AsyncValue<bool>>((ref) {
  final live = ref.watch(installedSkinRowsProvider);
  final repos = ref.watch(repoViewsProvider);
  return joinAsync(
    live,
    repos,
    (installed, repoViews) =>
        installed.isEmpty && !repoViews.any((r) => r.hasSkins),
  );
});

/// All skin store items: installed skins plus deduplicated catalog skins
/// (first-added repository wins; never two items with the same `id`).
final skinStoreItemsProvider = Provider<AsyncValue<List<SkinStoreItem>>>((ref) {
  final catalogs = ref.watch(pluginServicesProvider).catalogs;
  final skinRows = ref.watch(skinRowsProvider);
  final installed = ref.watch(installedSkinsProvider);
  final live = ref.watch(installedSkinRowsProvider);
  final repos = ref.watch(pluginReposProvider);
  return joinAsync(
    joinAsync(repos, live, (r, l) => (r, l)),
    installed,
    (pair, views) => buildSkinStoreItems(
      repos: pair.$1,
      live: pair.$2,
      installedViews: views,
      skinRows: skinRows,
      catalogs: catalogs,
    ),
  );
});

/// Pure core of [skinStoreItemsProvider].
List<SkinStoreItem> buildSkinStoreItems({
  required List<PluginRepoRow> repos,
  required List<SkinRow> live,
  required List<InstalledSkinView> installedViews,
  required SkinRows skinRows,
  required CatalogCache catalogs,
}) {
  // Oldest-added repository wins on duplicate skin `id` (D3).
  final orderedRepos = [...repos]
    ..sort((a, b) {
      final byTime = a.addedAt.compareTo(b.addedAt);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
  final repoByUrl = {for (final r in orderedRepos) r.url: r};
  final viewById = {for (final v in installedViews) v.installId: v};
  final seenSkinIds = <String>{};
  final items = <SkinStoreItem>[];

  // Installed skins beat uninstalled entries; among installed rows sharing the
  // same manifest id, a repo install beats a file install, then earliest
  // installedAt wins. Every installed row stays manageable in
  // `installedSkinsProvider`.
  for (final row in selectWinningSkinRows(live)) {
    seenSkinIds.add(row.id);
    final view = viewById[row.installId];
    final repo = row.originKind == SkinOrigin.repo && row.repoUrl != null
        ? repoByUrl[row.repoUrl!]
        : null;
    final entry = repo == null ? null : catalogs.skinEntryOf(repo, row.id);
    final update = repo == null
        ? null
        : resolveSkinUpdate(row, repo, catalogs).update;
    final state = update != null
        ? SkinStoreItemState.updateAvailable
        : SkinStoreItemState.installed;
    final manifest = view?.manifest ?? skinRows.manifestOf(row);
    items.add(
      SkinStoreItem(
        installId: row.installId,
        id: row.id,
        name: manifest?.name ?? entry?.name ?? row.id,
        author: manifest?.author ?? entry?.author ?? '',
        description: manifest?.description ?? entry?.description ?? '',
        version: update?.entry.version ?? row.version,
        installedVersion: row.version,
        parts: row.skinParts,
        state: state,
        size: update?.entry.size ?? row.size,
        sourceRepoId: repo?.id,
        sourceRepoName: repo?.name,
        sourceRepoUrl: row.repoUrl,
        origin: row.originKind,
        unreadableReason: view?.unreadableReason,
        catalogEntry: entry,
        installed: view,
        preview: entry?.preview['seekbar'],
      ),
    );
  }

  // Uninstalled catalog skins: first-added repository wins; any id already
  // installed from another source is skipped so two items never share an id.
  for (final repo in orderedRepos) {
    final skins = catalogs.catalogOf(repo)?.skins ?? const <CatalogSkinEntry>[];
    for (final entry in skins) {
      if (!seenSkinIds.add(entry.id)) continue;
      final state = (entry.needsNewerApp || !entry.hasSeekbar)
          ? SkinStoreItemState.needsNewerApp
          : SkinStoreItemState.notInstalled;
      items.add(
        SkinStoreItem(
          installId: repoSkinInstallId(repo.url, entry.id),
          id: entry.id,
          name: entry.name,
          author: entry.author,
          description: entry.description,
          version: entry.version,
          parts: entry.parts,
          state: state,
          size: entry.size,
          sourceRepoId: repo.id,
          sourceRepoName: repo.name,
          sourceRepoUrl: repo.url,
          catalogEntry: entry,
          preview: entry.preview['seekbar'],
        ),
      );
    }
  }
  return items;
}

/// Skin store items grouped into Cập nhật / Đã cài / Chưa cài, each sorted by
/// folded name.
final skinStoreSectionsProvider = Provider<AsyncValue<SkinStoreSections>>((
  ref,
) {
  return ref.watch(skinStoreItemsProvider).whenData((items) {
    final sorted = [...items]..sort(_bySkinName);
    final updates = <SkinStoreItem>[];
    final installed = <SkinStoreItem>[];
    final notInstalled = <SkinStoreItem>[];
    var newerAppCount = 0;
    for (final item in sorted) {
      switch (item.state) {
        case SkinStoreItemState.updateAvailable:
          updates.add(item);
        case SkinStoreItemState.installed:
          installed.add(item);
        case SkinStoreItemState.notInstalled:
          notInstalled.add(item);
        case SkinStoreItemState.needsNewerApp:
          newerAppCount++;
      }
    }
    return SkinStoreSections(
      updates: updates,
      installed: installed,
      notInstalled: notInstalled,
      needsNewerAppCount: newerAppCount,
    );
  });
});

int _bySkinName(SkinStoreItem a, SkinStoreItem b) {
  final c = foldDiacritics(a.name).compareTo(foldDiacritics(b.name));
  return c != 0 ? c : a.installId.compareTo(b.installId);
}
