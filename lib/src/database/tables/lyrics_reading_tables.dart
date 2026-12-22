import 'package:drift/drift.dart';

import 'library_track_tables.dart';

/// Limits of the transliteration cache.
abstract final class ReadingLimits {
  /// Longest `lyrics_readings.lines_json` (characters, 2 MiB).
  static const maxLinesJsonLength = 2097152;
}

/// Allowed values of `track_reading_prefs.source` (closed 3-option set).
abstract final class ReadingSourceModeValues {
  static const auto = 'auto';
  static const onDeviceOnly = 'onDeviceOnly';
  static const aiPlugin = 'aiPlugin';

  static const values = {auto, onDeviceOnly, aiPlugin};
}

/// Cached transliteration of one lyrics text by one source (on-device engine
/// or plugin) for one language. Cache class table: no foreign key (survives
/// removing a plugin and collecting a track), no uid, safe to drop.
/// `content_hash` hashes the source lines, not a track id.
@TableIndex(
  name: 'lyrics_readings_lookup',
  columns: {#contentHash, #language, #updatedAt},
)
@DataClassName('LyricsReadingRow')
class LyricsReadings extends Table {
  TextColumn get contentHash => text()();

  /// Source key: e.g. `'engine'` or a plugin's `install_id` (no foreign key).
  TextColumn get source => text()();

  /// BCP 47 language code (`ja`, `zh`, `ko`, …); shape-checked only.
  TextColumn get language =>
      text()
      // A drift column check refers to its own column.
      // ignore: recursive_getters
      .check(language.length.isBetweenValues(2, 7))();

  /// JSON object mapping exact source line text to its serialized reading.
  TextColumn get linesJson =>
      text()
      // A drift column check refers to its own column.
      // ignore: recursive_getters
      .check(
        linesJson.length.isSmallerOrEqualValue(
          ReadingLimits.maxLinesJsonLength,
        ),
      )();

  /// On-device engine version that produced this row; null for plugin rows.
  TextColumn get engineVersion => text().nullable()();

  /// On-device dictionary version used; null when no dictionary was needed or
  /// for plugin rows.
  TextColumn get dictVersion => text().nullable()();

  /// `{pluginVersion, model}` of an AI plugin run; null for on-device rows.
  TextColumn get settingsJson => text().nullable()();

  /// False while the chunks of an AI run are still arriving.
  BoolColumn get complete => boolean().withDefault(const Constant(true))();

  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {contentHash, source, language};
}

/// Per-track transliteration overrides (switch, style, source). No row or null
/// columns follow the global settings. Owned child of `tracks`: the track GC
/// deletes it together with the track.
@DataClassName('TrackReadingPref')
class TrackReadingPrefs extends Table {
  IntColumn get trackId =>
      integer().references(Tracks, #id, onDelete: KeyAction.restrict)();

  /// Per-track switch override; null = follow global setting.
  BoolColumn get enabled => boolean().nullable()();

  /// Per-track style name override; null = follow global setting. Validated in
  /// Dart so adding styles needs no table rebuild.
  TextColumn get style => text().nullable()();

  /// Per-track source mode override (`auto`, `onDeviceOnly`, `aiPlugin`);
  /// null = follow global setting.
  TextColumn get source =>
      text().nullable()
      // A drift column check refers to its own column.
      // ignore: recursive_getters
      .check(source.isIn(ReadingSourceModeValues.values))();

  IntColumn get updatedAt => integer()();

  /// The AI plugin chosen for this song: its `install_id` (no foreign key)
  /// and that install's `installed_at`, so another package that takes over
  /// the id is not the chosen one. Added by `ALTER TABLE`: keep them last.
  TextColumn get aiPlugin => text().nullable()();
  IntColumn get aiPluginInstalledAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {trackId};
}
