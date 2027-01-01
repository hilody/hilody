/// Limits every reader of plugin output shares (streaming, lyrics, song info),
/// so a value one of them takes is not refused by another.
library;

/// Longest id of an item, in code points.
const maxPluginIdRunes = 200;

/// Longest web link or picture address, in UTF-16 code units.
const maxPluginUrlChars = 2000;

/// Longest believed duration of an item: 24 hours.
const maxPluginDurationMs = 24 * 60 * 60 * 1000 - 1;
