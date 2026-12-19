import '../package/skin_warning.dart';
import 'catalog_skin_entry.dart';
import 'skin_install_rules.dart';
import 'skin_manifest.dart';

/// Why an installed skin cannot be drawn right now.
enum SkinUnreadableReason {
  /// The stored `skin.json` failed to parse or declares no supported part.
  broken,

  /// A repository skin whose package folder is missing (can be re-downloaded).
  packageMissing,

  /// A file skin whose package folder is missing (user must pick `.zip` again).
  reinstallFromFile,
}

/// State of a skin item in the skin store.
enum SkinStoreItemState {
  /// Installed from a repository that lists a newer supported version.
  updateAvailable,

  /// Installed and up to date (or from a file / removed repository).
  installed,

  /// Listed in a repository and not installed.
  notInstalled,

  /// Listed in a repository, but requires a newer Hilody.
  needsNewerApp,
}

/// View model of one installed skin (no Drift types).
class InstalledSkinView {
  const InstalledSkinView({
    required this.installId,
    required this.id,
    required this.version,
    required this.parts,
    required this.name,
    required this.author,
    required this.description,
    required this.license,
    required this.size,
    required this.origin,
    required this.repoUrl,
    required this.packageDir,
    this.packageSha256 = '',
    required this.installedAt,
    required this.updatedAt,
    required this.manifest,
    this.warnings = SkinWarnings.empty,
    this.unreadableReason,
  });

  final String installId;
  final String id;
  final int version;
  final List<String> parts;
  final String name;
  final String author;
  final String description;
  final String license;
  final int size;
  final SkinOrigin? origin;
  final String? repoUrl;
  final String? packageDir;
  final String packageSha256;
  final int installedAt;
  final int updatedAt;
  final SkinManifest? manifest;
  final SkinWarnings warnings;

  /// Non-null when the skin cannot be drawn.
  final SkinUnreadableReason? unreadableReason;

  /// True when the skin has a valid parsed manifest and its package is on disk.
  bool get isDrawable => unreadableReason == null && manifest != null;
}

/// One item in the skin store (deduplicated by [id]: at most one item per id).
class SkinStoreItem {
  const SkinStoreItem({
    required this.installId,
    required this.id,
    required this.name,
    required this.author,
    required this.description,
    required this.version,
    required this.parts,
    required this.state,
    this.installedVersion,
    this.size,
    this.sourceRepoId,
    this.sourceRepoName,
    this.sourceRepoUrl,
    this.origin,
    this.unreadableReason,
    this.catalogEntry,
    this.installed,
    this.preview,
  });

  final String installId;
  final String id;
  final String name;
  final String author;
  final String description;

  /// Available version (catalog version when updating or not installed;
  /// installed version otherwise).
  final int version;

  /// Installed version, or null when not installed.
  final int? installedVersion;
  final List<String> parts;
  final SkinStoreItemState state;

  /// Zip size in bytes (from installed row or catalog entry), or null.
  final int? size;

  /// Source repository id, name and canonical URL when backed by a repository.
  final int? sourceRepoId;
  final String? sourceRepoName;
  final String? sourceRepoUrl;

  /// Origin when installed (`repo` or `file`), null when not installed.
  final SkinOrigin? origin;

  /// Set when installed and not drawable.
  final SkinUnreadableReason? unreadableReason;

  /// Matching catalog entry when listed in an active repository.
  final CatalogSkinEntry? catalogEntry;

  /// Installed skin view when installed.
  final InstalledSkinView? installed;

  /// Catalog preview URLs for the seekbar part, when available.
  final CatalogSkinPreview? preview;
}

/// Skin store items grouped into Cập nhật / Đã cài / Chưa cài.
class SkinStoreSections {
  const SkinStoreSections({
    required this.updates,
    required this.installed,
    required this.notInstalled,
    required this.needsNewerAppCount,
  });

  final List<SkinStoreItem> updates;
  final List<SkinStoreItem> installed;
  final List<SkinStoreItem> notInstalled;
  final int needsNewerAppCount;

  int get shownCount => updates.length + installed.length + notInstalled.length;
  bool get isEmpty => shownCount == 0;
}
