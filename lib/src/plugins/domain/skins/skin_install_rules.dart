import '../install/install_result.dart';
import '../install/install_rules.dart';
import 'catalog_skin_entry.dart';
import 'skin_parts.dart';
import 'skin_package.dart';

/// Origin of an installed skin (`skins.origin`).
enum SkinOrigin {
  repo('repo'),
  file('file');

  const SkinOrigin(this.wire);

  final String wire;
}

/// Where a prepared skin package came from.
sealed class SkinHeldSource {
  const SkinHeldSource();
}

final class RepoSkinSource extends SkinHeldSource {
  const RepoSkinSource({
    required this.repoUrl,
    required this.skinId,
    this.repoId,
  });

  final int? repoId;
  final String repoUrl;
  final String skinId;
}

final class FileSkinSource extends SkinHeldSource {
  const FileSkinSource(this.fileName);

  final String fileName;
}

/// What an installed skin looks like to [decideSkinInstall].
class InstalledSkinInfo {
  const InstalledSkinInfo({
    required this.version,
    required this.packageSha256,
    required this.source,
    required this.parts,
  });

  final int version;
  final String packageSha256;

  /// Null for a damaged row.
  final SkinHeldSource? source;

  /// Stored parts of the installed skin (for example `['seekbar']`).
  final List<String> parts;
}

/// Generation of a skin row captured before downloading or reading a package.
/// Distinguishes absent rows, tombstoned rows, and live rows so removals,
/// revivals, or concurrent writes during prepare are caught inside the final
/// transaction.
class SkinRowGeneration {
  const SkinRowGeneration.absent()
    : isLive = false,
      version = null,
      packageSha256 = null,
      updatedAt = null,
      removedAt = null;

  const SkinRowGeneration.row({
    required this.isLive,
    required this.version,
    required this.packageSha256,
    required this.updatedAt,
    required this.removedAt,
  });

  final bool isLive;
  final int? version;
  final String? packageSha256;
  final int? updatedAt;
  final int? removedAt;

  SkinInstallSnapshot? get liveSnapshot =>
      isLive && version != null && packageSha256 != null && updatedAt != null
      ? SkinInstallSnapshot(
          version: version!,
          packageSha256: packageSha256!,
          updatedAt: updatedAt!,
        )
      : null;

  bool sameAs(SkinRowGeneration other) =>
      isLive == other.isLive &&
      version == other.version &&
      packageSha256 == other.packageSha256 &&
      updatedAt == other.updatedAt &&
      removedAt == other.removedAt;
}

/// Source generation captured before downloading a repository skin. Re-checked
/// inside the final write transaction so repository removal, same-URL re-add,
/// or catalog entry changes (including supported parts) invalidate pending
/// installs and updates.
class RepoSourceGeneration {
  RepoSourceGeneration({
    required this.repoId,
    required this.repoUrl,
    required this.skinId,
    required this.version,
    required this.schema,
    required List<String> parts,
    required this.path,
    required this.size,
    required this.sha256,
  }) : parts = normalizeSkinParts(parts);

  final int repoId;
  final String repoUrl;
  final String skinId;
  final int version;
  final int schema;
  final List<String> parts;
  final Uri path;
  final int size;
  final String sha256;

  /// Canonical deduplicated, sorted list of declared skin parts for stable
  /// equality checks across catalog refreshes.
  static List<String> normalizeSkinParts(List<String> raw) {
    final normalized = raw.toSet().toList()..sort();
    return List.unmodifiable(normalized);
  }

  bool matches({
    required int repoId,
    required String repoUrl,
    required CatalogSkinEntry entry,
  }) {
    if (this.repoId != repoId ||
        this.repoUrl != repoUrl ||
        entry.id != skinId ||
        entry.version != version ||
        entry.schema != schema ||
        entry.path != path ||
        entry.size != size ||
        entry.sha256 != sha256) {
      return false;
    }
    final currentParts = normalizeSkinParts(entry.parts);
    if (currentParts.length != parts.length) return false;
    for (var i = 0; i < parts.length; i++) {
      if (currentParts[i] != parts[i]) return false;
    }
    return true;
  }
}

/// Snapshot of the live skin row taken when a package was prepared. Checked
/// again inside the write queue before writing so concurrent changes never
/// silently overwrite newer state.
class SkinInstallSnapshot {
  const SkinInstallSnapshot({
    required this.version,
    required this.packageSha256,
    required this.updatedAt,
  });

  final int version;
  final String packageSha256;
  final int updatedAt;

  bool sameAs(SkinInstallSnapshot? other) =>
      other != null &&
      other.version == version &&
      other.packageSha256 == packageSha256 &&
      other.updatedAt == updatedAt;
}

/// Whether a skin package from [incoming] may replace one installed from
/// [installed]: a repository skin only from its own repository entry, a file
/// skin only from a file.
bool sameSkinOrigin(SkinHeldSource? installed, SkinHeldSource incoming) =>
    switch ((installed, incoming)) {
      (RepoSkinSource a, RepoSkinSource b) =>
        a.repoUrl == b.repoUrl && a.skinId == b.skinId,
      (FileSkinSource(), FileSkinSource()) => true,
      _ => false,
    };

/// Decides what installing [package] from [source] means over [installed]
/// (null: no live skin). Newer version = update; same version = repair only
/// when [allowRepair] and the zip SHA-256 match; older version is refused.
InstallDecision decideSkinInstall({
  required SkinHeldSource source,
  required SkinPackage package,
  required InstalledSkinInfo? installed,
  bool allowRepair = false,
}) {
  if (installed == null) return const InstallDecision.go(InstallMode.install);
  if (!sameSkinOrigin(installed.source, source)) {
    return const InstallDecision.refuse(InstallFailure.otherOrigin);
  }
  if (!installed.parts.any(isDrawableSkinPart)) {
    return const InstallDecision.refuse(InstallFailure.kindChange);
  }
  final next = package.manifest.version;
  if (next < installed.version) {
    return const InstallDecision.refuse(InstallFailure.olderVersion);
  }
  if (next == installed.version) {
    if (allowRepair && installed.packageSha256 == package.sha256) {
      return const InstallDecision.go(InstallMode.repair);
    }
    return const InstallDecision.refuse(InstallFailure.sameVersion);
  }
  return const InstallDecision.go(InstallMode.update);
}

/// Differences between a catalog skin [entry] and the downloaded [package].
/// Empty when the zip matches what the catalog advertised (including required
/// `size` and `sha256`).
List<String> skinCatalogMatches(CatalogSkinEntry entry, SkinPackage package) {
  final mismatches = <String>[];
  if (entry.id != package.manifest.id) mismatches.add('id');
  if (entry.version != package.manifest.version) mismatches.add('version');
  if (entry.schema != package.manifest.schema) mismatches.add('schema');
  // Only the parts this build draws: the rest are not read from the package.
  final listed = entry.parts.where(isDrawableSkinPart).toSet();
  final manifest = package.manifest;
  final packed = {
    ...manifest.parts.keys,
    ...manifest.skippedParts,
  }.where(isDrawableSkinPart).toSet();
  if (listed.length != packed.length || !listed.containsAll(packed)) {
    mismatches.add('parts');
  }
  if (entry.size != package.size) mismatches.add('size');
  if (entry.sha256 != package.sha256) mismatches.add('sha256');
  return mismatches;
}

/// A decode failure caught by SKINDEC at install time, naming the failing
/// package asset (`assets/<name>`) and reason (`decode`, `frames`, `timeout`,
/// or a header/Lottie rule name).
class SkinDecodeProblem {
  const SkinDecodeProblem({required this.asset, required this.reason});

  /// Package path of the asset that failed to decode (for example `assets/t.png`).
  final String asset;

  /// Short machine reason (`decode`, `frames`, `timeout`, etc.).
  final String reason;

  @override
  bool operator ==(Object other) =>
      other is SkinDecodeProblem &&
      other.asset == asset &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(asset, reason);

  @override
  String toString() => 'SkinDecodeProblem($asset: $reason)';
}

/// Verifies every referenced image and Lottie in a [SkinPackage] decodes
/// cleanly once (D7: SKINDEC at install). Implemented in `data/skins/`.
abstract interface class SkinAssetDecoder {
  /// Returns the first failing asset, or null when every referenced asset
  /// decoded cleanly.
  Future<SkinDecodeProblem?> checkPackage(SkinPackage package);
}
