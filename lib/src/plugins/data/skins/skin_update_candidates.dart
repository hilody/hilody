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

/// Every live repository skin whose own repository lists an eligible newer
/// version. Shared by `skinUpdatesProvider`, `skinStoreItemsProvider`, and
/// `SkinUpdateAll` so counts and dispatches always agree (audit 10-03).
List<SkinUpdate> findSkinUpdates({
  required Iterable<SkinRow> live,
  required Iterable<PluginRepoRow> repos,
  required CatalogCache catalogs,
}) {
  final byUrl = {for (final repo in repos) repo.url: repo};
  return [
    for (final row in live)
      if (row.originKind == SkinOrigin.repo)
        ?resolveSkinUpdate(row, byUrl[row.repoUrl], catalogs).update,
  ];
}
