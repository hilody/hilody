import '../../../database/tables.dart';
import '../../domain/install/install_result.dart';
import '../../domain/skins/catalog_skin_entry.dart';
import '../../domain/skins/skin_install_rules.dart';
import '../repos/catalog_cache.dart';
import 'skin_rows.dart';

/// A newer supported version of an installed repository skin, read from the
/// catalog (nothing downloaded).
class SkinUpdate {
  const SkinUpdate({
    required this.row,
    required this.repo,
    required this.entry,
  });

  final SkinRow row;
  final PluginRepoRow repo;
  final CatalogSkinEntry entry;
}

/// Checks whether [row] has an eligible update in [repo].
///
/// Enforces part/schema compatibility in one place (preventing audit 10-03
/// divergence between UI providers and update-all).
({SkinUpdate? update, InstallFailure? failure}) resolveSkinUpdate(
  SkinRow row,
  PluginRepoRow? repo,
  CatalogCache catalogs,
) {
  if (row.originKind != SkinOrigin.repo || row.repoUrl == null) {
    return (update: null, failure: InstallFailure.otherOrigin);
  }
  if (repo == null) return (update: null, failure: InstallFailure.repoRemoved);
  final entry = catalogs.skinEntryOf(repo, row.id);
  if (entry == null) return (update: null, failure: InstallFailure.entryGone);
  if (entry.needsNewerApp || !entry.hasSeekbar) {
    return (update: null, failure: InstallFailure.needsNewerApp);
  }
  if (!row.hasSupportedPart) {
    return (update: null, failure: InstallFailure.kindChange);
  }
  if (entry.version <= row.version) {
    return (update: null, failure: InstallFailure.noNewerVersion);
  }
  return (
    update: SkinUpdate(row: row, repo: repo, entry: entry),
    failure: null,
  );
}

/// Picks the single winning installed row per manifest `id` for store views
/// and update counts.
///
/// Priority among live rows sharing the same `id`:
/// 1. Repository install over file install.
/// 2. Earliest `installedAt`.
/// 3. Lexicographically smallest `installId` as deterministic tie-breaker.
List<SkinRow> selectWinningSkinRows(Iterable<SkinRow> live) {
  final winners = <String, SkinRow>{};
  for (final row in live) {
    final existing = winners[row.id];
    if (existing == null || _compareStoreWinner(row, existing) < 0) {
      winners[row.id] = row;
    }
  }
  return winners.values.toList();
}

int _compareStoreWinner(SkinRow a, SkinRow b) {
  final aRepo = a.originKind == SkinOrigin.repo;
  final bRepo = b.originKind == SkinOrigin.repo;
  if (aRepo != bRepo) return aRepo ? -1 : 1;
  final byInstalledAt = a.installedAt.compareTo(b.installedAt);
  if (byInstalledAt != 0) return byInstalledAt;
  return a.installId.compareTo(b.installId);
}

/// Every winning live repository skin whose own repository lists an eligible
/// newer version. Shared by `skinUpdatesProvider`, `skinStoreItemsProvider`,
/// and `SkinUpdateAll` so counts and dispatches always agree.
List<SkinUpdate> findSkinUpdates({
  required Iterable<SkinRow> live,
  required Iterable<PluginRepoRow> repos,
  required CatalogCache catalogs,
}) {
  final byUrl = {for (final repo in repos) repo.url: repo};
  return [
    for (final row in selectWinningSkinRows(live))
      if (row.originKind == SkinOrigin.repo)
        ?resolveSkinUpdate(row, byUrl[row.repoUrl], catalogs).update,
  ];
}
