/// Highest package version accepted for plugins and skins (1..1 000 000).
const maxPackageVersion = 1000000;

/// Size and count caps for a plugin package. Each one applies to the declared
/// size and to what inflating really produces.
const maxPackageBytes = 5 * 1024 * 1024;
const maxZipEntries = 50;
const maxUnpackedBytes = 5 * 1024 * 1024;
const maxScriptBytes = 1024 * 1024;
const maxManifestBytes = 64 * 1024;
const maxIconBytes = 64 * 1024;
const maxIconSide = 256;

/// Byte cap of a skill's SKILL.md file.
const maxSkillFileBytes = 64 * 1024;

/// Byte cap of a skill `.zip`, and of its declared unpacked total.
const maxSkillZipBytes = 1024 * 1024;

/// Caps of a seekbar package (zip and unpacked total), and of one asset.
const maxSeekbarPackageBytes = 1024 * 1024;
const maxSeekbarUnpackedBytes = 1024 * 1024;
const maxSeekbarImageBytes = 512 * 1024;
const maxSeekbarJsonBytes = 256 * 1024;

/// Longest side of a seekbar image, in pixels.
const maxSeekbarImageSide = 2048;

/// Byte cap of one skin preview image (100 KiB).
const maxSkinPreviewBytes = 100 * 1024;

/// Maximum individual warnings kept per skin read; further warnings are
/// collapsed into an overflow count (`and N more`).
const maxSkinWarnings = 20;

/// The file name of an `assets/` entry: flat, restricted characters, and an
/// extension of a kind a seek bar skin may carry.
final assetFileName = RegExp(r'^[A-Za-z0-9_.-]{1,64}\.(png|webp|json)$');

/// Relative preview image path inside a skin zip: `<name>.(png|webp)` at root
/// or under `preview/`.
final skinPreviewPathPattern = RegExp(
  r'^(?:preview/)?[A-Za-z0-9_-][A-Za-z0-9_.-]{0,63}\.(png|webp)$',
);

/// The byte cap of the asset [name] (a name that passed [assetFileName]).
int assetByteCap(String name) =>
    name.endsWith('.json') ? maxSeekbarJsonBytes : maxSeekbarImageBytes;
