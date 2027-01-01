/// Limits shared by several readers (of plugin output, manifests and catalogs),
/// so a value one of them takes is not refused by another.
library;

/// Longest id of an item, in code points.
const maxPluginIdRunes = 256;

/// Longest web link or picture address, in UTF-16 code units.
const maxPluginUrlChars = 2048;

/// Longest believed duration of an item: 24 hours.
const maxPluginDurationMs = 24 * 60 * 60 * 1000;

/// Most names a `features` list holds, and the longest name.
const maxFeatureNames = 8;
const maxFeatureNameLength = 40;
