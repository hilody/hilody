import '../catalog/catalog.dart';
import '../package/plugin_package.dart';

/// How the candidate's version compares with the installed one.
enum VersionOrder { newer, same, older }

/// Whether the candidate's kind may replace the installed one.
enum KindChange {
  /// Same kind.
  none,

  /// The translate family: `translate` and `ai-translate` may replace each
  /// other.
  allowed,

  /// Any other change (or a kind this app does not know): refused.
  refused,
}

/// What an update brings, read from a catalog entry or a package.
class UpdateCandidate {
  const UpdateCandidate({required this.version, required this.kind});

  /// From a catalog entry: a hint shown before anything is downloaded.
  UpdateCandidate.fromEntry(CatalogEntry entry)
    : this(version: entry.version, kind: entry.kind);

  /// From a downloaded package: authoritative.
  UpdateCandidate.fromPackage(PluginPackage package)
    : this(version: package.manifest.version, kind: package.manifest.kind);

  final int version;

  /// Null for a kind this app does not know.
  final PluginKind? kind;
}

/// The result of [diffUpdate].
class UpdateDiff {
  const UpdateDiff({required this.versionOrder, required this.kindChange});

  final VersionOrder versionOrder;
  final KindChange kindChange;
}

/// Compares [candidate] with an installed plugin: [installedVersion] and
/// [installedKind] are what is installed.
UpdateDiff diffUpdate({
  required int installedVersion,
  required PluginKind installedKind,
  required UpdateCandidate candidate,
}) {
  final kind = candidate.kind;
  return UpdateDiff(
    versionOrder: switch (candidate.version.compareTo(installedVersion)) {
      > 0 => VersionOrder.newer,
      0 => VersionOrder.same,
      _ => VersionOrder.older,
    },
    kindChange: switch (kind) {
      null => KindChange.refused,
      _ when kind == installedKind => KindChange.none,
      _ when kind.isTranslation && installedKind.isTranslation =>
        KindChange.allowed,
      _ => KindChange.refused,
    },
  );
}

/// A field in which a downloaded package differs from the catalog entry that
/// offered it.
enum CatalogMismatch { kind, version, sha256, size }

/// How [package] differs from [entry], empty when they agree. The package is
/// authoritative; the install screen shows "Gói không khớp danh sách" when
/// this is not empty. `sha256` and `size` are compared only when the entry
/// gives them.
List<CatalogMismatch> catalogMatches(
  CatalogEntry entry,
  PluginPackage package,
) {
  final manifest = package.manifest;
  return [
    if (entry.kind != manifest.kind) CatalogMismatch.kind,
    if (entry.version != manifest.version) CatalogMismatch.version,
    if (entry.sha256 != null && entry.sha256 != package.sha256)
      CatalogMismatch.sha256,
    if (entry.size != null && entry.size != package.size) CatalogMismatch.size,
  ];
}
