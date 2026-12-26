import '../package/seekbar_spec.dart';
import '../package/skin_warning.dart';
import 'skin_part.dart';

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

/// One part read from `skin.json`: what [part] made of its block, and the
/// preview paths under `preview.<name>`.
class SkinManifestPart {
  const SkinManifestPart(
    this.part,
    this.spec, {
    this.preview = SkinPreviewPaths.empty,
    this.warnings = SkinWarnings.empty,
  });

  final SkinPart part;

  /// The parsed block; its type belongs to [part].
  final Object spec;

  final SkinPreviewPaths preview;

  /// What was wrong in this part's block and preview paths.
  final SkinWarnings warnings;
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
    required this.parts,
    this.skippedParts = const {},
  });

  final int schema;
  final String id;
  final int version;
  final String name;
  final String author;
  final String license;
  final String description;

  /// The parts this app reads, by name.
  final Map<String, SkinManifestPart> parts;

  /// Known parts whose block is in `skin.json` but was left out: of a kind
  /// this build cannot draw, or broken.
  final Set<String> skippedParts;

  /// This manifest with [names] moved from [parts] to [skippedParts].
  SkinManifest without(Set<String> names) => SkinManifest(
    schema: schema,
    id: id,
    version: version,
    name: name,
    author: author,
    license: license,
    description: description,
    parts: Map.unmodifiable({
      for (final MapEntry(:key, :value) in parts.entries)
        if (!names.contains(key)) key: value,
    }),
    skippedParts: {...skippedParts, ...names},
  );

  /// The parsed block of type [T], or null.
  T? specOf<T>() {
    for (final entry in parts.values) {
      if (entry.spec case final T spec) return spec;
    }
    return null;
  }

  SkinPreviewPaths previewPathsOf(String part) =>
      parts[part]?.preview ?? SkinPreviewPaths.empty;

  /// Null for a package without a seek bar.
  SeekbarSpec? get seekbar => specOf<SeekbarSpec>();

  SkinPreviewPaths get seekbarPreview => previewPathsOf('seekbar');
}

/// Result of parsing `skin.json`: the parsed [manifest] plus any non-fatal
/// [warnings] collected under the lenient D2 rules.
class ParsedSkinManifest {
  const ParsedSkinManifest({
    required this.manifest,
    required this.warnings,
    this.outsideParts = SkinWarnings.empty,
  });

  final SkinManifest manifest;

  /// Every warning of this manifest.
  final SkinWarnings warnings;

  /// The ones about no kept part: top-level fields and parts left out.
  final SkinWarnings outsideParts;
}
