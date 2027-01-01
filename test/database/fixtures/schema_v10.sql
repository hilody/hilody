-- Frozen schema v10 fixture (exact DDL prior to schema v11).
PRAGMA foreign_keys = OFF;
CREATE TABLE "play_stats_ctl" ("id" INTEGER NOT NULL PRIMARY KEY CHECK (id = 1), "bulk" INTEGER NOT NULL DEFAULT 0 CHECK (bulk IN (0, 1)));

CREATE TABLE "sources" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "uid" TEXT NOT NULL UNIQUE, "kind" TEXT NOT NULL, "name" TEXT NOT NULL, "account" TEXT NULL, "root" TEXT NULL, "config_json" TEXT NOT NULL DEFAULT '{}', "credential_ref" TEXT NULL, "added_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL);

CREATE TABLE "tracks" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "uid" TEXT NOT NULL UNIQUE, "source_id" INTEGER NOT NULL REFERENCES sources (id) ON DELETE RESTRICT, "locator" TEXT NOT NULL, "rel_path" TEXT NOT NULL, "revision" TEXT NULL, "mtime_ms" INTEGER NULL, "size_bytes" INTEGER NULL, "start_ms" INTEGER NULL, "end_ms" INTEGER NULL, "song_key" TEXT NULL, "title" TEXT NOT NULL, "title_sort" TEXT NOT NULL DEFAULT '', "title_search" TEXT NOT NULL DEFAULT '', "artist" TEXT NULL, "album" TEXT NULL, "album_artist" TEXT NULL, "genre" TEXT NULL, "composer" TEXT NULL, "language" TEXT NULL, "album_display_artist" TEXT NULL, "artist_sort" TEXT NULL, "album_sort" TEXT NULL, "artist_search" TEXT NULL, "album_search" TEXT NULL, "album_artist_search" TEXT NULL, "genre_search" TEXT NULL, "composer_search" TEXT NULL, "language_detected" INTEGER NOT NULL DEFAULT 0 CHECK("language_detected" IN (0, 1)), "album_artist_key" TEXT NULL, "album_title_key" TEXT NULL, "cover_key" TEXT NULL, "cover_url" TEXT NULL, "web_url" TEXT NULL, "track_no" INTEGER NULL, "track_total" INTEGER NULL, "disc_no" INTEGER NULL, "disc_total" INTEGER NULL, "year" INTEGER NULL, "duration_ms" INTEGER NULL, "bitrate" INTEGER NULL, "sample_rate" INTEGER NULL, "bit_depth" INTEGER NULL, "channels" INTEGER NULL, "codec" TEXT NULL, "tags_version" INTEGER NOT NULL DEFAULT 0, "keys_version" INTEGER NOT NULL DEFAULT 0, "cover_scan_version" INTEGER NOT NULL DEFAULT 0, "lyrics_version" INTEGER NOT NULL DEFAULT 0, "scan_error" TEXT NULL, "cover_error" TEXT NULL, "name_key" TEXT NULL, "dup_hidden" INTEGER NOT NULL DEFAULT 0 CHECK("dup_hidden" IN (0, 1)), "rating" INTEGER NULL CHECK("rating" BETWEEN 0 AND 100), "rating_updated_at" INTEGER NULL, "lyrics_offset_ms" INTEGER NOT NULL DEFAULT 0, "lyrics_offset_updated_at" INTEGER NULL, "in_library" INTEGER NOT NULL DEFAULT 0 CHECK("in_library" IN (0, 1)), "excluded_at" INTEGER NULL, "lib" INTEGER NOT NULL DEFAULT 1 CHECK("lib" IN (0, 1)), "status" TEXT NOT NULL DEFAULT 'present' CHECK("status" IN ('present', 'missing', 'hidden', 'remote')), "missing_since" INTEGER NULL, "added_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "compilation" INTEGER NULL CHECK ("compilation" IN (0, 1)), "release_type" TEXT NULL, "mb_album_id" TEXT NULL, "album_base_artist_key" TEXT NULL, "album_base_title_key" TEXT NULL, UNIQUE ("source_id", "locator"), CONSTRAINT tracks_missing_since CHECK (status <> 'missing' OR missing_since IS NOT NULL));

CREATE TABLE "play_log" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "uid" TEXT NOT NULL UNIQUE, "track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "played_at" INTEGER NOT NULL, "listened_ms" INTEGER NULL, "device_id" TEXT NOT NULL, "context_kind" TEXT NULL, "context_ref" TEXT NULL, "skipped" INTEGER NOT NULL DEFAULT 0 CHECK ("skipped" IN (0, 1)), "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL);

CREATE TABLE "play_stats" ("track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "play_count" INTEGER NOT NULL, "skip_count" INTEGER NOT NULL DEFAULT 0, "first_played_at" INTEGER NULL, "last_played_at" INTEGER NULL, PRIMARY KEY ("track_id"));

CREATE TRIGGER play_log_stats_insert AFTER INSERT ON play_log WHEN (SELECT bulk FROM play_stats_ctl WHERE id = 1) = 0 BEGIN INSERT INTO play_stats (track_id, play_count, skip_count, first_played_at, last_played_at) SELECT new.track_id, new.skipped = 0, new.skipped = 1, CASE WHEN new.skipped = 0 THEN new.played_at END, CASE WHEN new.skipped = 0 THEN new.played_at END WHERE new.deleted_at IS NULL ON CONFLICT (track_id) DO UPDATE SET play_count = play_count + excluded.play_count, skip_count = skip_count + excluded.skip_count, first_played_at = min(coalesce(first_played_at, excluded.first_played_at), coalesce(excluded.first_played_at, first_played_at)), last_played_at = max(coalesce(last_played_at, excluded.last_played_at), coalesce(excluded.last_played_at, last_played_at));END;

CREATE TRIGGER play_log_stats_update AFTER UPDATE OF track_id, played_at, skipped, deleted_at ON play_log WHEN (SELECT bulk FROM play_stats_ctl WHERE id = 1) = 0 AND(old.track_id IS NOT new.track_id OR old.played_at IS NOT new.played_at OR old.skipped IS NOT new.skipped OR old.deleted_at IS NOT new.deleted_at)BEGIN UPDATE play_stats SET play_count = play_count -(old.skipped = 0), skip_count = skip_count -(old.skipped = 1), first_played_at = CASE WHEN old.skipped = 0 AND old.played_at <= first_played_at THEN (SELECT played_at FROM play_log WHERE track_id = old.track_id AND deleted_at IS NULL AND skipped = 0 ORDER BY played_at LIMIT 1) ELSE first_played_at END, last_played_at = CASE WHEN old.skipped = 0 AND old.played_at >= last_played_at THEN (SELECT played_at FROM play_log WHERE track_id = old.track_id AND deleted_at IS NULL AND skipped = 0 ORDER BY played_at DESC LIMIT 1) ELSE last_played_at END WHERE track_id = old.track_id AND old.deleted_at IS NULL;DELETE FROM play_stats WHERE track_id = old.track_id AND play_count <= 0 AND skip_count <= 0;INSERT INTO play_stats (track_id, play_count, skip_count, first_played_at, last_played_at) SELECT new.track_id, new.skipped = 0, new.skipped = 1, CASE WHEN new.skipped = 0 THEN new.played_at END, CASE WHEN new.skipped = 0 THEN new.played_at END WHERE new.deleted_at IS NULL ON CONFLICT (track_id) DO UPDATE SET play_count = play_count + excluded.play_count, skip_count = skip_count + excluded.skip_count, first_played_at = min(coalesce(first_played_at, excluded.first_played_at), coalesce(excluded.first_played_at, first_played_at)), last_played_at = max(coalesce(last_played_at, excluded.last_played_at), coalesce(excluded.last_played_at, last_played_at));END;

CREATE TRIGGER play_log_stats_delete AFTER DELETE ON play_log WHEN (SELECT bulk FROM play_stats_ctl WHERE id = 1) = 0 BEGIN UPDATE play_stats SET play_count = play_count -(old.skipped = 0), skip_count = skip_count -(old.skipped = 1), first_played_at = CASE WHEN old.skipped = 0 AND old.played_at <= first_played_at THEN (SELECT played_at FROM play_log WHERE track_id = old.track_id AND deleted_at IS NULL AND skipped = 0 ORDER BY played_at LIMIT 1) ELSE first_played_at END, last_played_at = CASE WHEN old.skipped = 0 AND old.played_at >= last_played_at THEN (SELECT played_at FROM play_log WHERE track_id = old.track_id AND deleted_at IS NULL AND skipped = 0 ORDER BY played_at DESC LIMIT 1) ELSE last_played_at END WHERE track_id = old.track_id AND old.deleted_at IS NULL;DELETE FROM play_stats WHERE track_id = old.track_id AND play_count <= 0 AND skip_count <= 0;END;

CREATE TABLE "queue_entries" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "sort_key" TEXT NOT NULL, "shuffle_key" TEXT NULL, "added_at" INTEGER NOT NULL);

CREATE INDEX play_log_track_played ON play_log (track_id, deleted_at, played_at, skipped);

CREATE INDEX play_log_played_at ON play_log (played_at, track_id, skipped, deleted_at) WHERE deleted_at IS NULL;

CREATE INDEX play_stats_last ON play_stats (last_played_at) WHERE last_played_at IS NOT NULL;

CREATE INDEX queue_entries_track ON queue_entries (track_id);

CREATE INDEX queue_entries_order ON queue_entries (sort_key, id);

CREATE INDEX queue_entries_shuffle ON queue_entries (shuffle_key, id) WHERE shuffle_key IS NOT NULL;

CREATE TABLE "track_details" ("track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "comment" TEXT NULL, "extra_tags" TEXT NULL, "lrc_locator" TEXT NULL, "lrc_revision" TEXT NULL, "cover_src" TEXT NULL, PRIMARY KEY ("track_id"));

CREATE TABLE "track_artists" ("track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "artist_key" TEXT NOT NULL, "artist_name" TEXT NOT NULL, "position" INTEGER NOT NULL, PRIMARY KEY ("artist_key", "track_id"));

CREATE TABLE "track_composers" ("track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "composer_key" TEXT NOT NULL, "composer_name" TEXT NOT NULL, "position" INTEGER NOT NULL, PRIMARY KEY ("composer_key", "track_id"));

CREATE TABLE "track_album_artists" ("track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "artist_key" TEXT NOT NULL, "artist_name" TEXT NOT NULL, "position" INTEGER NOT NULL, PRIMARY KEY ("artist_key", "track_id"));

CREATE TABLE "track_genres" ("track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "genre_key" TEXT NOT NULL, "genre_name" TEXT NOT NULL, "position" INTEGER NOT NULL, PRIMARY KEY ("genre_key", "track_id")) WITHOUT ROWID;

CREATE INDEX tracks_status ON tracks (status, source_id);

CREATE INDEX tracks_added_at ON tracks (added_at);

CREATE INDEX tracks_album_key ON tracks (album_artist_key, album_title_key);

CREATE INDEX tracks_album_base_title ON tracks (album_base_title_key);

CREATE INDEX tracks_language ON tracks (language);

CREATE INDEX tracks_cover_version ON tracks (cover_scan_version) WHERE status = 'present';

CREATE INDEX tracks_name_key ON tracks (name_key) WHERE status = 'present';

CREATE INDEX tracks_visible ON tracks (id) WHERE lib = 1;

CREATE INDEX tracks_online_library ON tracks (id) WHERE status = 'remote' AND in_library = 1;

CREATE INDEX tracks_excluded ON tracks (excluded_at) WHERE excluded_at IS NOT NULL;

CREATE INDEX track_artists_track ON track_artists (track_id);

CREATE INDEX track_composers_track ON track_composers (track_id);

CREATE INDEX track_album_artists_track ON track_album_artists (track_id);

CREATE INDEX track_genres_track ON track_genres (track_id);

CREATE TABLE "source_mounts" ("source_id" INTEGER NOT NULL REFERENCES sources (id) ON DELETE CASCADE, "root" TEXT NULL, "bookmark" BLOB NULL, "enabled" INTEGER NOT NULL DEFAULT 1 CHECK ("enabled" IN (0, 1)), "scan_cursor" TEXT NULL, "last_scan_at" INTEGER NULL, "added_at" INTEGER NOT NULL, PRIMARY KEY ("source_id"));

CREATE TABLE "excluded_folders" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "uid" TEXT NOT NULL UNIQUE, "source_id" INTEGER NOT NULL REFERENCES sources (id) ON DELETE CASCADE, "folder_key" TEXT NOT NULL, "display_path" TEXT NOT NULL, "added_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL);

CREATE UNIQUE INDEX source_mounts_root ON source_mounts (root) WHERE root IS NOT NULL;

CREATE INDEX excluded_folders_source ON excluded_folders (source_id, folder_key);

CREATE VIRTUAL TABLE "track_search" USING fts5(title_search, artist_search, album_search, album_artist_search, genre_search, composer_search, content='tracks', content_rowid='id', tokenize='unicode61 remove_diacritics 0', prefix='1 2 3');

CREATE TRIGGER tracks_search_insert AFTER INSERT ON tracks BEGIN INSERT INTO track_search ("rowid", title_search, artist_search, album_search, album_artist_search, genre_search, composer_search) VALUES (new.id, new.title_search, new.artist_search, new.album_search, new.album_artist_search, new.genre_search, new.composer_search);END;

CREATE TRIGGER tracks_search_delete AFTER DELETE ON tracks BEGIN INSERT INTO track_search (track_search, "rowid", title_search, artist_search, album_search, album_artist_search, genre_search, composer_search) VALUES ('delete', old.id, old.title_search, old.artist_search, old.album_search, old.album_artist_search, old.genre_search, old.composer_search);END;

CREATE TRIGGER tracks_search_update AFTER UPDATE OF title_search, artist_search, album_search, album_artist_search, genre_search, composer_search ON tracks WHEN old.title_search IS NOT new.title_search OR old.artist_search IS NOT new.artist_search OR old.album_search IS NOT new.album_search OR old.album_artist_search IS NOT new.album_artist_search OR old.genre_search IS NOT new.genre_search OR old.composer_search IS NOT new.composer_search BEGIN INSERT INTO track_search (track_search, "rowid", title_search, artist_search, album_search, album_artist_search, genre_search, composer_search) VALUES ('delete', old.id, old.title_search, old.artist_search, old.album_search, old.album_artist_search, old.genre_search, old.composer_search);INSERT INTO track_search ("rowid", title_search, artist_search, album_search, album_artist_search, genre_search, composer_search) VALUES (new.id, new.title_search, new.artist_search, new.album_search, new.album_artist_search, new.genre_search, new.composer_search);END;

CREATE TRIGGER tracks_lib_insert AFTER INSERT ON tracks WHEN new.lib IS NOT(CASE WHEN new.dup_hidden = 0 AND((new.status = 'present' AND new.excluded_at IS NULL)OR(new.status = 'remote' AND new.in_library = 1))THEN 1 ELSE 0 END)BEGIN UPDATE tracks SET lib =(CASE WHEN new.dup_hidden = 0 AND((new.status = 'present' AND new.excluded_at IS NULL)OR(new.status = 'remote' AND new.in_library = 1))THEN 1 ELSE 0 END)WHERE id = new.id;END;

CREATE TRIGGER tracks_lib_update AFTER UPDATE OF status, dup_hidden, excluded_at, in_library, lib ON tracks WHEN new.lib IS NOT(CASE WHEN new.dup_hidden = 0 AND((new.status = 'present' AND new.excluded_at IS NULL)OR(new.status = 'remote' AND new.in_library = 1))THEN 1 ELSE 0 END)BEGIN UPDATE tracks SET lib =(CASE WHEN new.dup_hidden = 0 AND((new.status = 'present' AND new.excluded_at IS NULL)OR(new.status = 'remote' AND new.in_library = 1))THEN 1 ELSE 0 END)WHERE id = new.id;END;

CREATE TABLE "playlists" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "uid" TEXT NOT NULL UNIQUE, "name" TEXT NOT NULL, "name_key" TEXT NULL, "kind" TEXT NULL, "description" TEXT NOT NULL DEFAULT '', "origin_source_id" INTEGER NULL REFERENCES sources (id) ON DELETE RESTRICT, "origin_locator" TEXT NULL, "origin_revision" TEXT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, "saved_at" INTEGER NULL, "context_kind" TEXT NULL, "context_ref" TEXT NULL, "context_label" TEXT NULL);

CREATE TABLE "playlist_entries" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "uid" TEXT NOT NULL UNIQUE, "playlist_id" INTEGER NOT NULL REFERENCES playlists (id) ON DELETE CASCADE, "track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "sort_key" TEXT NOT NULL, "added_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL);

CREATE TRIGGER playlist_entries_library_insert AFTER INSERT ON playlist_entries WHEN new.deleted_at IS NULL AND EXISTS (SELECT 1 FROM playlists AS p WHERE p.id = new.playlist_id AND p.deleted_at IS NULL AND(p.kind IS NULL OR p.kind = 'favorites')) AND NOT EXISTS (SELECT 1 FROM tracks AS v WHERE v.id BETWEEN new.track_id AND new.track_id AND v.lib = 1) BEGIN UPDATE tracks SET in_library = 1, added_at = new.added_at WHERE id = new.track_id AND status = 'remote' AND in_library = 0;END;

CREATE TRIGGER playlist_entries_library_revive AFTER UPDATE OF deleted_at ON playlist_entries WHEN old.deleted_at IS NOT NULL AND new.deleted_at IS NULL AND EXISTS (SELECT 1 FROM playlists AS p WHERE p.id = new.playlist_id AND p.deleted_at IS NULL AND(p.kind IS NULL OR p.kind = 'favorites')) AND NOT EXISTS (SELECT 1 FROM tracks AS v WHERE v.id BETWEEN new.track_id AND new.track_id AND v.lib = 1) BEGIN UPDATE tracks SET in_library = 1, added_at = new.added_at WHERE id = new.track_id AND status = 'remote' AND in_library = 0;END;

CREATE TABLE "saved_items" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "uid" TEXT NOT NULL UNIQUE, "kind" TEXT NOT NULL, "source_id" INTEGER NOT NULL REFERENCES sources (id) ON DELETE RESTRICT, "remote_id" TEXT NOT NULL, "snapshot_json" TEXT NOT NULL, "saved_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL);

CREATE TABLE "saved_item_tracks" ("saved_item_id" INTEGER NOT NULL REFERENCES saved_items (id) ON DELETE CASCADE, "track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "position" INTEGER NOT NULL, "kept" INTEGER NOT NULL DEFAULT 0 CHECK("kept" IN (0, 1)), "added_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("saved_item_id", "track_id"));

CREATE UNIQUE INDEX playlists_favorites_unique ON playlists (kind) WHERE kind = 'favorites' AND deleted_at IS NULL;

CREATE UNIQUE INDEX playlists_mood_name_unique ON playlists (name_key) WHERE kind = 'mood' AND deleted_at IS NULL;

CREATE UNIQUE INDEX playlists_origin_unique ON playlists (origin_source_id, origin_locator) WHERE origin_source_id IS NOT NULL AND deleted_at IS NULL;

CREATE INDEX playlists_origin_source ON playlists (origin_source_id);

CREATE INDEX playlist_entries_order ON playlist_entries (playlist_id, deleted_at, sort_key, uid, track_id);

CREATE INDEX playlist_entries_track ON playlist_entries (track_id, deleted_at, playlist_id);

CREATE INDEX saved_items_lookup ON saved_items (source_id, kind, remote_id);

CREATE INDEX saved_item_tracks_track ON saved_item_tracks (track_id, deleted_at, saved_item_id);

CREATE TABLE "custom_covers" ("kind" TEXT NOT NULL CHECK("kind" IN ('playlist', 'album', 'artist')), "item_key" TEXT NOT NULL, "cover_key" TEXT NOT NULL, "updated_at" INTEGER NOT NULL, PRIMARY KEY ("kind", "item_key"));

CREATE TRIGGER custom_covers_playlist_delete AFTER DELETE ON playlists BEGIN DELETE FROM custom_covers WHERE kind = 'playlist' AND item_key = old.uid;END;

CREATE TRIGGER custom_covers_playlist_exists_insert BEFORE INSERT ON custom_covers WHEN new.kind = 'playlist' AND NOT EXISTS (SELECT 1 FROM playlists WHERE uid = new.item_key) BEGIN SELECT RAISE (ABORT, 'custom_covers: no such playlist');END;

CREATE TRIGGER custom_covers_playlist_exists_update BEFORE UPDATE OF kind, item_key ON custom_covers WHEN new.kind = 'playlist' AND NOT EXISTS (SELECT 1 FROM playlists WHERE uid = new.item_key) BEGIN SELECT RAISE (ABORT, 'custom_covers: no such playlist');END;

CREATE TABLE "cover_colors" ("cover_key" TEXT NOT NULL, "seed" INTEGER NOT NULL, "colors" TEXT NOT NULL, "version" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, PRIMARY KEY ("cover_key"));

CREATE INDEX custom_covers_cover_key ON custom_covers (cover_key);

CREATE TABLE "extension_schema" ("extension_id" TEXT NOT NULL, "version" INTEGER NOT NULL, PRIMARY KEY ("extension_id"));

CREATE TABLE "remote_scan_nodes" ("source_id" INTEGER NOT NULL REFERENCES sources (id) ON DELETE CASCADE, "node_key" TEXT NOT NULL, "revision" TEXT NULL, "mtime_ms" INTEGER NULL, "listed_gen" INTEGER NULL, PRIMARY KEY ("source_id", "node_key"));

CREATE TABLE "remote_library_folders" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "uid" TEXT NOT NULL UNIQUE, "source_id" INTEGER NOT NULL REFERENCES sources (id) ON DELETE CASCADE, "folder_key" TEXT NOT NULL, "display_path" TEXT NOT NULL, "added_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL);

CREATE TABLE "track_edits" ("track_uid" TEXT NOT NULL, "edits" TEXT NOT NULL, "source" TEXT NULL, "source_kind" TEXT NOT NULL, "version" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, PRIMARY KEY ("track_uid"));

CREATE TABLE "track_lyrics_choices" ("track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "mode" TEXT NOT NULL CHECK("mode" IN ('off', 'file')), "updated_at" INTEGER NOT NULL, PRIMARY KEY ("track_id"));

CREATE TABLE "lyrics_pins" ("track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "uid" TEXT NOT NULL UNIQUE, "provider_id" TEXT NOT NULL, "provider_name" TEXT NOT NULL, "remote_id" TEXT NOT NULL, "synced_text" TEXT NULL, "plain_text" TEXT NULL, "instrumental" INTEGER NOT NULL DEFAULT 0 CHECK ("instrumental" IN (0, 1)), "remote_duration_ms" INTEGER NULL, "romanized_text" TEXT NULL, "romanized_language" TEXT NULL, "ruby_json" TEXT NULL, "pinned_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, PRIMARY KEY ("track_id"), CONSTRAINT lyrics_pins_body CHECK (synced_text IS NOT NULL OR plain_text IS NOT NULL OR instrumental = 1));

CREATE TABLE "lyrics_rejects" ("track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "provider_id" TEXT NOT NULL, "remote_id" TEXT NOT NULL, "content_hash" TEXT NULL, "rejected_at" INTEGER NOT NULL, PRIMARY KEY ("track_id", "provider_id", "remote_id"));

CREATE TABLE "online_lyrics" ("cache_key" TEXT NOT NULL, "provider_id" TEXT NOT NULL, "status" TEXT NOT NULL CHECK("status" IN ('found', 'not_found')), "remote_id" TEXT NULL, "synced_text" TEXT NULL, "plain_text" TEXT NULL, "instrumental" INTEGER NOT NULL DEFAULT 0 CHECK ("instrumental" IN (0, 1)), "remote_duration_ms" INTEGER NULL, "romanized_text" TEXT NULL, "romanized_language" TEXT NULL, "ruby_json" TEXT NULL, "fetched_at" INTEGER NOT NULL, PRIMARY KEY ("cache_key", "provider_id"), CONSTRAINT online_lyrics_status_columns CHECK ((status = 'found' AND remote_id IS NOT NULL AND (synced_text IS NOT NULL OR plain_text IS NOT NULL OR instrumental = 1)) OR (status = 'not_found' AND remote_id IS NULL AND synced_text IS NULL AND plain_text IS NULL AND instrumental = 0 AND romanized_text IS NULL AND romanized_language IS NULL AND ruby_json IS NULL)));

CREATE TABLE "lyrics_readings" ("content_hash" TEXT NOT NULL, "source" TEXT NOT NULL, "language" TEXT NOT NULL CHECK(LENGTH("language") BETWEEN 2 AND 7), "lines_json" TEXT NOT NULL CHECK(LENGTH("lines_json") <= 2097152), "engine_version" TEXT NULL, "dict_version" TEXT NULL, "settings_json" TEXT NULL, "complete" INTEGER NOT NULL DEFAULT 1 CHECK ("complete" IN (0, 1)), "updated_at" INTEGER NOT NULL, PRIMARY KEY ("content_hash", "source", "language"));

CREATE TABLE "track_reading_prefs" ("track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "enabled" INTEGER NULL CHECK ("enabled" IN (0, 1)), "style" TEXT NULL, "source" TEXT NULL CHECK("source" IN ('auto', 'onDeviceOnly', 'aiPlugin')), "updated_at" INTEGER NOT NULL, "ai_plugin" TEXT NULL, "ai_plugin_installed_at" INTEGER NULL, PRIMARY KEY ("track_id"));

CREATE TABLE "lyrics_translations" ("content_hash" TEXT NOT NULL, "install_id" TEXT NOT NULL, "target_lang" TEXT NOT NULL CHECK(LENGTH("target_lang") BETWEEN 2 AND 7), "source_lang" TEXT NULL, "lines_json" TEXT NOT NULL CHECK(LENGTH("lines_json") <= 2097152), "settings_json" TEXT NOT NULL, "complete" INTEGER NOT NULL DEFAULT 0 CHECK ("complete" IN (0, 1)), "created_at" INTEGER NOT NULL, PRIMARY KEY ("content_hash", "install_id", "target_lang"));

CREATE TABLE "track_translation_prefs" ("track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "target_lang" TEXT NULL CHECK(LENGTH("target_lang") BETWEEN 2 AND 7), "updated_at" INTEGER NOT NULL, PRIMARY KEY ("track_id"));

CREATE TABLE "song_speeds" ("track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, "speed_pct" INTEGER NOT NULL CHECK("speed_pct" BETWEEN 50 AND 200), "updated_at" INTEGER NOT NULL, PRIMARY KEY ("track_id"));

CREATE TABLE "plugin_repos" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "url" TEXT NOT NULL UNIQUE, "name" TEXT NOT NULL, "catalog_json" TEXT NULL, "refreshed_at" INTEGER NULL, "last_attempt_at" INTEGER NULL, "last_error" TEXT NULL, "added_at" INTEGER NOT NULL, "address_class" TEXT NOT NULL CHECK("address_class" IN ('public', 'local')));

CREATE TABLE "plugins" ("install_id" TEXT NOT NULL, "kind" TEXT NOT NULL, "name" TEXT NOT NULL, "author" TEXT NULL, "version" INTEGER NOT NULL, "api_version" INTEGER NOT NULL, "manifest_json" TEXT NOT NULL, "package_dir" TEXT NULL, "package_sha256" TEXT NOT NULL, "origin" TEXT NOT NULL CHECK("origin" IN ('repo', 'file', 'link')), "repo_url" TEXT NULL, "repo_slug" TEXT NULL, "origin_label" TEXT NULL, "consented_hosts_json" TEXT NOT NULL, "installed_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "removed_at" INTEGER NULL, PRIMARY KEY ("install_id"), CONSTRAINT plugins_origin_repo CHECK ((origin = 'repo' AND repo_url IS NOT NULL AND repo_slug IS NOT NULL) OR (origin <> 'repo' AND repo_url IS NULL AND repo_slug IS NULL)), CONSTRAINT plugins_origin_link CHECK (origin <> 'link' OR origin_label IS NOT NULL));

CREATE TABLE "plugin_data" ("install_id" TEXT NOT NULL REFERENCES plugins (install_id) ON DELETE RESTRICT, "config_json" TEXT NOT NULL DEFAULT '{}', "custom_choices_json" TEXT NOT NULL DEFAULT '{}', "storage_json" TEXT NOT NULL DEFAULT '', "storage_rev" INTEGER NOT NULL DEFAULT 0, PRIMARY KEY ("install_id"));

CREATE TABLE "skins" ("install_id" TEXT NOT NULL, "id" TEXT NOT NULL, "version" INTEGER NOT NULL, "parts" TEXT NOT NULL, "manifest_json" TEXT NOT NULL, "package_dir" TEXT NULL, "package_sha256" TEXT NOT NULL, "size" INTEGER NOT NULL, "origin" TEXT NOT NULL CHECK("origin" IN ('repo', 'file')), "repo_url" TEXT NULL, "installed_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "removed_at" INTEGER NULL, PRIMARY KEY ("install_id"), CONSTRAINT skins_origin_repo CHECK ((origin = 'repo' AND repo_url IS NOT NULL) OR (origin <> 'repo' AND repo_url IS NULL)));

CREATE TABLE "ai_conversations" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "title" TEXT NOT NULL, "title_auto" INTEGER NOT NULL DEFAULT 1 CHECK ("title_auto" IN (0, 1)), "install_id" TEXT NULL, "install_generation" INTEGER NULL, "model" TEXT NULL, "permission" TEXT NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "last_message_at" INTEGER NOT NULL);

CREATE TABLE "ai_messages" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "conversation_id" INTEGER NOT NULL REFERENCES ai_conversations (id) ON DELETE CASCADE, "seq" INTEGER NOT NULL, "role" TEXT NOT NULL, "parts_json" TEXT NOT NULL, "live_text" TEXT NULL, "provider_json" TEXT NULL, "install_id" TEXT NULL, "plugin_version" INTEGER NULL, "install_generation" INTEGER NULL, "model" TEXT NULL, "state" TEXT NOT NULL, "error_json" TEXT NULL, "usage_json" TEXT NULL, "created_at" INTEGER NOT NULL);

CREATE TABLE "ai_skills" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "name" TEXT NOT NULL, "description" TEXT NOT NULL, "instructions" TEXT NOT NULL, "tools_json" TEXT NULL, "show_in_slash" INTEGER NOT NULL DEFAULT 1 CHECK ("show_in_slash" IN (0, 1)), "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL);

CREATE INDEX remote_folder_key ON remote_library_folders (source_id, folder_key);

CREATE INDEX lyrics_readings_lookup ON lyrics_readings (content_hash, language, updated_at);

CREATE INDEX lyrics_translations_lookup ON lyrics_translations (content_hash, target_lang, created_at);

CREATE UNIQUE INDEX plugins_repo_entry ON plugins (repo_url, repo_slug);

CREATE UNIQUE INDEX skins_repo_entry ON skins (repo_url, id);

CREATE INDEX ai_conversations_last_message ON ai_conversations (last_message_at);

CREATE UNIQUE INDEX ai_messages_conversation_seq ON ai_messages (conversation_id, seq);

CREATE TABLE "ai_store_skills" ("install_id" TEXT NOT NULL, "skill_id" TEXT NOT NULL, "repo_url" TEXT NOT NULL, "version" INTEGER NOT NULL, "sha256" TEXT NOT NULL, "size" INTEGER NOT NULL, "name" TEXT NOT NULL, "author" TEXT NOT NULL, "description" TEXT NOT NULL, "instructions" TEXT NOT NULL, "tools_json" TEXT NOT NULL, "show_in_slash" INTEGER NOT NULL DEFAULT 1 CHECK ("show_in_slash" IN (0, 1)), "installed_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, PRIMARY KEY ("install_id"));

CREATE TABLE "restore_pending" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "part" TEXT NOT NULL, "row_key" TEXT NOT NULL, "track_ref" TEXT NULL, "source_ref" TEXT NULL, "payload" TEXT NOT NULL);

CREATE UNIQUE INDEX restore_pending_key ON restore_pending (part, row_key);

CREATE INDEX restore_pending_track ON restore_pending (track_ref);

INSERT INTO play_stats_ctl (id, bulk) VALUES (1, 0);
PRAGMA user_version = 10;
PRAGMA foreign_keys = ON;
