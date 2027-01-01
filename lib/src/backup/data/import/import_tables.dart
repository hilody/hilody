import '../../../database/database.dart' show TrackNameTable;

/// Tables an import or a retry writes outside the history.
final importedTables = [
  'sources',
  'source_mounts',
  'tracks',
  'track_details',
  'track_edits',
  for (final names in TrackNameTable.values) names.table,
  'playlists',
  'playlist_entries',
  'saved_items',
  'saved_item_tracks',
  'song_speeds',
  'track_lyrics_choices',
  'lyrics_pins',
  'lyrics_rejects',
  'track_reading_prefs',
  'track_translation_prefs',
  'excluded_folders',
  'remote_library_folders',
  'restore_pending',
];
