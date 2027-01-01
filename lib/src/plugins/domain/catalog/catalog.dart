import '../package/manifest_parser.dart' show supportedApiVersion;
import '../package/package_limits.dart';
import '../package/plugin_kind.dart';
import '../skills/catalog_skill_entry.dart';
import '../skins/catalog_skin_entry.dart';

export '../package/plugin_kind.dart';
export '../skills/catalog_skill_entry.dart';
export '../skins/catalog_skin_entry.dart';

/// Format features of a package this app can handle, as a catalog entry's
/// `features` names them. An entry naming another one is listed as needing a
/// newer app.
const supportedPluginFeatures = <String>{browseOnlyFeature};

/// A music source without a `music.stream` script: older apps refuse its manifest.
const browseOnlyFeature = 'browse-only';

/// Most entries a catalog may list.
const maxCatalogEntries = 500;

/// Most bytes a catalog file may have.
const maxCatalogBytes = 1024 * 1024;

/// JSON key stored alongside `data` when `skins` was dropped so the drop
/// reason survives encode/decode.
const catalogSkinsDroppedKey = 'skinsDropped';

/// 64-character hex SHA-256 digest used by catalog plugin and skin entries.
final catalogSha256Pattern = RegExp(r'^[0-9a-fA-F]{64}$');

/// Why a catalog is refused as a whole.
enum CatalogProblem {
  /// The body is over [maxCatalogBytes].
  tooLarge,

  /// Not UTF-8 JSON of the right shape, no usable name, more than
  /// [maxCatalogEntries] entries, or a non-empty `data` of which no entry is
  /// usable.
  invalidCatalog,
}

/// One plugin a catalog offers. The fields come from the catalog and are only
/// shown before install; what gets installed is read from the zip's own
/// manifest, which must agree (`catalogMatches`).
class CatalogEntry {
  const CatalogEntry({
    required this.slug,
    required this.kind,
    required this.name,
    required this.version,
    required this.apiVersion,
    required this.path,
    this.icon,
    this.description = '',
    this.author = '',
    this.languages = const [],
    this.sha256,
    this.size,
    this.features = const [],
    this.scripts,
    this.usesAi = false,
  });

  /// `^[a-z0-9_-]{1,64}$`, unique within the catalog.
  final String slug;

  /// What the plugin does, from [scripts] (or the `type` of an older entry),
  /// or null when this app cannot run it (a newer app may): such an entry is
  /// listed but cannot be installed.
  final PluginKind? kind;
  final String name;
  final int version;

  /// May be newer than this app understands.
  final int apiVersion;

  /// Absolute address of the plugin zip, resolved against the catalog.
  final Uri path;

  /// Absolute address of the icon, or null when absent or refused.
  final Uri? icon;
  final String description;
  final String author;

  /// Normalized language keys; empty means global (any language).
  final List<String> languages;

  /// Lower-case hex SHA-256 of the zip, when the catalog gives one.
  final String? sha256;

  /// Size of the zip in bytes (1 to [maxPackageBytes]), when given.
  final int? size;

  /// Format features the package needs; see [supportedPluginFeatures].
  final List<String> features;

  /// The script keys of the manifest, all kept so that a later app reads the
  /// roles this one does not know; null for an older entry that names a
  /// `type`.
  final List<String>? scripts;

  /// The author says the package sends what it is given to an AI.
  final bool usesAi;

  /// A music source that can play (an older entry marks the others
  /// [browseOnlyFeature]).
  bool get playsMusic =>
      kind == PluginKind.streaming &&
      (scripts?.contains('music.stream') ??
          !features.contains(browseOnlyFeature));

  /// The store lists the entry under "Cần Hilody mới hơn" and offers no
  /// install: the app cannot run its roles or does not know its API version.
  bool get needsNewerApp =>
      kind == null ||
      apiVersion > supportedApiVersion ||
      // A manifest with role names may name no feature at all.
      features.any(
        (f) => scripts != null || !supportedPluginFeatures.contains(f),
      );
}

/// A parsed catalog: its display [name] and [author], the usable plugin
/// [entries], skin [skins] and [skills], and how many of each were dropped.
class Catalog {
  const Catalog({
    required this.name,
    required this.author,
    required this.entries,
    required this.dropped,
    this.skins = const [],
    this.droppedSkins = 0,
    this.skinsDropReason,
    this.skills = const [],
    this.newerSkills = const [],
    this.droppedSkills = 0,
  });

  final String name;
  final String author;
  final List<CatalogEntry> entries;
  final int dropped;

  /// Usable skins from the root `skins` array (empty when absent or dropped).
  final List<CatalogSkinEntry> skins;

  /// Count of invalid, duplicate, or dropped skin entries.
  final int droppedSkins;

  /// Non-null when the entire `skins` section was dropped (for example wrong
  /// type or more than [maxCatalogEntries] entries).
  final CatalogSkinsDropReason? skinsDropReason;

  /// Usable skills from the root `skills` array.
  final List<CatalogSkillEntry> skills;

  /// Skills listed with a schema newer than [supportedSkillSchema].
  final List<NewerCatalogSkill> newerSkills;

  /// Count of invalid, duplicate, or dropped skill entries.
  final int droppedSkills;
}
