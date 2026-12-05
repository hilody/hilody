import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show setEquals;

import '../../../database/app_database.dart';
import '../../../database/row_uids.dart';

/// Read-only: which online tracks of one source are in Favorites.
class OnlineFavoriteLocators {
  OnlineFavoriteLocators(this._db);

  final AppDatabase _db;

  /// The plugin ids (`tracks.locator`) of every live Favorites entry whose
  /// track belongs to the live source [sourceUid], live. One query for the
  /// whole source, so a page of rows watches one stream; equal sets do not
  /// notify again.
  Stream<Set<String>> watch(String sourceUid) => _db
      .customSelect(
        'SELECT t.locator FROM playlist_entries e '
        'JOIN playlists p ON p.id = e.playlist_id '
        'JOIN tracks t ON t.id = e.track_id '
        'JOIN sources s ON s.id = t.source_id '
        'WHERE p.uid = ? AND p.deleted_at IS NULL AND e.deleted_at IS NULL '
        'AND s.uid = ? AND s.deleted_at IS NULL',
        variables: [
          Variable.withString(favoritesPlaylistUid),
          Variable.withString(sourceUid),
        ],
        readsFrom: {
          _db.playlistEntries,
          _db.playlists,
          _db.tracks,
          _db.sources,
        },
      )
      .watch()
      .map((rows) => {for (final r in rows) r.read<String>('locator')})
      .distinct(setEquals);
}
