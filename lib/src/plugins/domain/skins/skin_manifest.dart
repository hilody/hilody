import '../package/seekbar_spec.dart';
import '../package/skin_warning.dart';

/// Manifest-declared preview image paths for one skin part, before zip lookup.
class SkinPreviewPaths {
  const SkinPreviewPaths({this.light, this.dark, this.isSinglePath = false});

  static const empty = SkinPreviewPaths();

  /// Relative path inside the zip for the light theme, or null.
  final String? light;

  /// Relative path inside the zip for the dark theme, or null.
  final String? dark;

  /// True when `skin.json` supplied a single path string for both themes.
  final bool isSinglePath;
}

/// Parsed fields of a `skin.json` manifest.
class SkinManifest {
  const SkinManifest({
    required this.schema,
    required this.id,
    required this.version,
    required this.name,
    required this.author,
    required this.license,
    required this.description,
    required this.seekbarPreview,
    required this.seekbar,
  });

  final int schema;
  final String id;
  final int version;
  final String name;
  final String author;
  final String license;
  final String description;
  final SkinPreviewPaths seekbarPreview;
  final SeekbarSpec seekbar;
}

/// Result of parsing `skin.json`: the parsed [manifest] plus any non-fatal
/// [warnings] collected under the lenient D2 rules.
class ParsedSkinManifest {
  const ParsedSkinManifest({required this.manifest, required this.warnings});

  final SkinManifest manifest;
  final SkinWarnings warnings;
}
