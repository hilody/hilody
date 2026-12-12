// dart format width=80
// ignore_for_file: type=lint
import 'package:drift/drift.dart' as i0;

i0.Trigger get tracksLibInsert => i0.Trigger(
  'CREATE TRIGGER tracks_lib_insert AFTER INSERT ON tracks WHEN new.lib IS NOT(CASE WHEN new.dup_hidden = 0 AND((new.status = \'present\' AND new.excluded_at IS NULL)OR(new.status = \'remote\' AND new.in_library = 1))THEN 1 ELSE 0 END)BEGIN UPDATE tracks SET lib =(CASE WHEN new.dup_hidden = 0 AND((new.status = \'present\' AND new.excluded_at IS NULL)OR(new.status = \'remote\' AND new.in_library = 1))THEN 1 ELSE 0 END)WHERE id = new.id;END',
  'tracks_lib_insert',
);
i0.Trigger get tracksLibUpdate => i0.Trigger(
  'CREATE TRIGGER tracks_lib_update AFTER UPDATE OF status, dup_hidden, excluded_at, in_library, lib ON tracks WHEN new.lib IS NOT(CASE WHEN new.dup_hidden = 0 AND((new.status = \'present\' AND new.excluded_at IS NULL)OR(new.status = \'remote\' AND new.in_library = 1))THEN 1 ELSE 0 END)BEGIN UPDATE tracks SET lib =(CASE WHEN new.dup_hidden = 0 AND((new.status = \'present\' AND new.excluded_at IS NULL)OR(new.status = \'remote\' AND new.in_library = 1))THEN 1 ELSE 0 END)WHERE id = new.id;END',
  'tracks_lib_update',
);
i0.Trigger get playlistEntriesLibraryInsert => i0.Trigger(
  'CREATE TRIGGER playlist_entries_library_insert AFTER INSERT ON playlist_entries WHEN new.deleted_at IS NULL AND EXISTS (SELECT 1 FROM playlists AS p WHERE p.id = new.playlist_id AND p.deleted_at IS NULL AND(p.kind IS NULL OR p.kind = \'favorites\')) AND NOT EXISTS (SELECT 1 FROM tracks AS v WHERE v.id BETWEEN new.track_id AND new.track_id AND v.lib = 1) BEGIN UPDATE tracks SET in_library = 1, added_at = new.added_at WHERE id = new.track_id AND status = \'remote\' AND in_library = 0;END',
  'playlist_entries_library_insert',
);
i0.Trigger get playlistEntriesLibraryRevive => i0.Trigger(
  'CREATE TRIGGER playlist_entries_library_revive AFTER UPDATE OF deleted_at ON playlist_entries WHEN old.deleted_at IS NOT NULL AND new.deleted_at IS NULL AND EXISTS (SELECT 1 FROM playlists AS p WHERE p.id = new.playlist_id AND p.deleted_at IS NULL AND(p.kind IS NULL OR p.kind = \'favorites\')) AND NOT EXISTS (SELECT 1 FROM tracks AS v WHERE v.id BETWEEN new.track_id AND new.track_id AND v.lib = 1) BEGIN UPDATE tracks SET in_library = 1, added_at = new.added_at WHERE id = new.track_id AND status = \'remote\' AND in_library = 0;END',
  'playlist_entries_library_revive',
);
