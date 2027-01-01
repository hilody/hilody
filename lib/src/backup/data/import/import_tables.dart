import '../../../database/database.dart' show TrackNameTable;

/// Tables an import or a retry writes outside the history.
final importedTables = [
  'sources',
  'source_mounts',
  'tracks',
  'track_details',
  for (final names in TrackNameTable.values) names.table,
  'playlists',
  'playlist_entries',
  'saved_items',
  'saved_item_tracks',
  'restore_pending',
];
