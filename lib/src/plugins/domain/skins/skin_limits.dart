import '../package/package_limits.dart';
import '../package/seekbar_limits.dart';

/// Newest `skin.json` schema version this app understands.
const supportedSkinSchema = 1;

/// Highest skin version accepted (matches [maxPackageVersion]).
const maxSkinVersion = maxPackageVersion;

/// Byte cap of a skin zip package (1 MiB).
const maxSkinPackageBytes = maxSeekbarPackageBytes;

/// Byte cap of `skin.json` (256 KiB).
const maxSkinManifestBytes = maxSeekbarJsonBytes;

/// Byte cap of one preview image (100 KiB).
const maxSkinPreviewBytes = 100 * 1024;

/// Longest side of a preview image, in pixels.
const maxSkinPreviewSide = maxSeekbarImageSide;

/// Expected seekbar preview image dimensions, in pixels (5:2 aspect).
const seekbarPreviewWidth = 800;
const seekbarPreviewHeight = 320;

/// Text field caps in Unicode code points (`runes`).
const skinNameMaxRunes = 40;
const skinAuthorMaxRunes = 40;
const skinLicenseMaxRunes = seekbarLicenseMaxLength;
const skinDescriptionMaxRunes = 200;

/// Maximum individual warnings kept per skin read; further warnings are
/// collapsed into an overflow count (`and N more`).
const maxSkinWarnings = 20;

/// Most part names one catalog skin entry may list.
const maxSkinParts = 8;

/// Skin parts this app can render.
const supportedSkinParts = <String>{'seekbar'};

/// Skin identifier: lowercase ASCII slug starting with a letter or digit,
/// 1..64 characters.
final skinIdPattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');

/// Catalog skin part name (`seekbar`, `cover`, `app`, or future parts).
final skinPartNamePattern = RegExp(r'^[a-z][a-z0-9_-]{0,31}$');

/// Relative preview image path inside a skin zip: `<name>.(png|webp)` at root
/// or under `preview/`.
final skinPreviewPathPattern = RegExp(
  r'^(?:preview/)?[A-Za-z0-9_-][A-Za-z0-9_.-]{0,63}\.(png|webp)$',
);
