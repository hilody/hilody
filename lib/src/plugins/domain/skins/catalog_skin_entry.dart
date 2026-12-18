import 'skin_limits.dart';

/// Why the `skins` section of a catalog was dropped as a whole (never
/// invalidating the plugin `data` section).
enum CatalogSkinsDropReason {
  /// Root `skins` was present but not a JSON array.
  invalidType,

  /// Root `skins` had more than 500 entries.
  tooManyEntries,

  /// Encoding `data` + `skins` with resolved URLs exceeded the 1 MiB storage
  /// cap, so `skins` was omitted to keep the stored catalog within 1 MiB.
  encodedTooLarge,
}

/// Resolved light and dark preview image addresses for one part of a catalog
/// skin entry.
class CatalogSkinPreview {
  const CatalogSkinPreview({this.light, this.dark});

  /// Absolute address of the light-theme preview image, or null.
  final Uri? light;

  /// Absolute address of the dark-theme preview image, or null.
  final Uri? dark;

  bool get isEmpty => light == null && dark == null;
}

/// One skin listed in a repository catalog's root `skins` array.
class CatalogSkinEntry {
  const CatalogSkinEntry({
    required this.id,
    required this.name,
    required this.version,
    required this.schema,
    required this.parts,
    required this.path,
    this.author = '',
    this.description = '',
    this.license = '',
    this.size,
    this.sha256,
    this.preview = const {},
  });

  /// `^[a-z0-9][a-z0-9_-]{0,63}$`, unique within the catalog.
  final String id;
  final String name;
  final int version;

  /// May be newer than [supportedSkinSchema].
  final int schema;
  final String author;
  final String description;
  final String license;

  /// Declared parts (`seekbar`, `cover`, `app`, ...), non-empty.
  final List<String> parts;

  /// Absolute address of the skin zip, resolved against the catalog URL.
  final Uri path;

  /// Size of the zip in bytes, when given.
  final int? size;

  /// Lower-case hex SHA-256 of the zip, when given.
  final String? sha256;

  /// Resolved preview image addresses keyed by part name.
  final Map<String, CatalogSkinPreview> preview;

  /// True when this skin includes a seekbar part.
  bool get hasSeekbar => parts.contains('seekbar');

  /// True when the skin needs a newer Hilody (newer schema or no part this
  /// build supports).
  bool get needsNewerApp =>
      schema > supportedSkinSchema || !parts.any(supportedSkinParts.contains);
}
