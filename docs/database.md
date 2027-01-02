# Database

Read when changing Drift tables, SQL triggers, FTS5, track lifecycle/GC, query
plans, or `hilody-pro` extension tables. Covers `lib/src/database/` and iOS
recovery in `lib/hilody_ios_start.dart`. Columns live in
`lib/src/database/tables/*.dart`; see [ARCHITECTURE.md](../ARCHITECTURE.md),
[code-standards.md](code-standards.md), [library.md](library.md),
[library-scan.md](library-scan.md), [playlists.md](playlists.md),
[playback.md](playback.md).

## Connection, WAL, and schema guard

- **Single file and bundled SQLite:** `AppDatabase` (`lib/src/database/app_database.dart`)
  owns `hilody.db` and `schemaVersion` (currently `12`; every schema change
  bumps `schemaVersion` and adds an `onUpgrade` migration step). The app relies
  on the bundled `sqlite3` package (>= 3.44 required for aggregate `ORDER BY`
  such as `json_group_array(... ORDER BY ...)` in playlist and saved-queue SQL;
  never use a system SQLite library).
- **Pragmas and order:** `configureConnection` (top-level function passed to
  `setup:` so it runs on the database isolate) sets pragmas in this exact order:
  1. `PRAGMA busy_timeout = 5000` (first, because switching to WAL needs a lock
     another process may hold);
  2. `PRAGMA journal_mode = WAL` (file-persistent; in-memory reports `memory`).
     **Skipped for any older file (`0 < user_version < currentSchemaVersion`):**
     WAL is switched on only after the upgrade to the current version commits,
     so a refused older file keeps its journal mode;
  3. `PRAGMA synchronous = NORMAL` (app crash loses nothing; only power/OS crash
     can drop trailing commits);
  4. `PRAGMA journal_size_limit = 8388608` (shrinks `-wal` to 8 MiB);
  5. `PRAGMA foreign_keys = ON`;
  6. `PRAGMA recursive_triggers = ON`.
  Register custom SQL functions/collations in `configureConnection`. `beforeOpen`
  repeats the five per-connection pragmas and resets any crash-stale `bulk` flag
  in `play_stats_ctl` back to `0`.
- **Single-connection background isolate:** `AppDatabase.file` opens via
  `NativeDatabase.createInBackground` so queries and scans stay off the UI
  isolate. The connection must stay single (no `readPool`): `TEMP` tables and
  triggers (`runPlayStatsBulk`, `collectOrphanTracks`), pragmas, and
  transactions are per connection.
- **Extension handoff:** Extension databases open via
  `await appDb.openedConnection()` (never their own executor, and prefer it over
  `sharedConnection`), because Drift's remote executor runs the migration of the
  last database that touched it.
- **WAL checkpointing and files:** `AppDatabase.checkpointWal()` runs
  `PRAGMA wal_checkpoint(PASSIVE)` on the DB isolate (`null` if not `wal`);
  `checkpointWalOnFlush` (`state/database_providers.dart`) runs it at `flushApp`
  end (logging/swallowing errors). Always delete `hilody.db`, `hilody.db-wal`,
  and `hilody.db-shm` together; future backups must copy via `VACUUM INTO`,
  never the bare file.
- **Isolate error boundary (`DriftRemoteException`):** File-DB errors cross the
  background isolate as `DriftRemoteException` (`remoteCause` is the
  `SqliteException` one level down; `beforeOpen` and schema-guard errors are
  nested, so callers rely on `toString()`). Shared helpers
  `unwrapSqliteException` and `isSqliteUniqueConstraintError` in
  `lib/src/database/sqlite_errors.dart` unwrap `DriftRemoteException` for both
  `AppDatabase` migrations and `writeWithTrackUidFallback` in
  `lib/src/database/track_snapshot.dart`.
- **Migrations and schema guard:** `AppDatabase.migration` runs `onCreate`
  for fresh files, refuses downgrades (`from > to`) immediately with
  `newerSchemaMessage` without modifying the file or triggering old-schema
  recovery, and runs `onUpgrade` in one transaction for older versions
  (`from < currentSchemaVersion`; idempotent so an interrupted upgrade reopens
  cleanly: `< 2` creates `skins` and `skins_repo_entry`, `< 3` creates
  `saved_item_tracks` and `saved_item_tracks_track`, `< 4` deletes `plugins`
  rows with `kind = 'seekbar'` plus their `plugin_data` rows and, after the DB
  commit, deletes their validated package directories best-effort via
  `seekbar_plugin_cleanup.dart`, `< 5` creates `lyrics_readings`,
  `lyrics_readings_lookup`, and `track_reading_prefs`, and drops and recreates
  `lyrics_pins` and `online_lyrics` (discarding pre-v5 rows in those two tables)
  with nullable `romanized_text`, `romanized_language`, and `ruby_json` plus
  the updated `online_lyrics_status_columns` CHECK, `< 6` creates
  `track_edits`, and for a v5 or v6 file
  `< 7` drops and recreates the cache `lyrics_readings` with its index and adds
  `ai_plugin` and `ai_plugin_installed_at` to `track_reading_prefs` with
  `ALTER TABLE`, keeping the song choices, and `< 8` creates `ai_skills`, and `< 9` creates
  `ai_store_skills` and sets `plugin_repos.refreshed_at` to NULL so stored
  catalogs are read again, `< 10` creates `restore_pending` with
  `restore_pending_key` and `restore_pending_track`, and `< 11` drops
  `plugins.consented_hosts_json` with `ALTER TABLE ... DROP COLUMN`; the table
  is not rebuilt, because `plugin_data` refers to its rows with
  `ON DELETE RESTRICT`, and `< 12` creates `play_matches` with
  `play_matches_track`). A read-only
  `preflightBaseline` compares the file with the supported baseline and refuses
  case-insensitive name collisions with the objects it creates; known additive
  gaps (missing indexes) are repaired and the new tables/indexes created inside
  one `BEGIN IMMEDIATE` transaction, then every new object is verified (owner
  table and SQL) before switching to WAL. Any other difference, or a uniqueness
  conflict while repairing, rolls back and fails with the distinct "incompatible
  database" error (no move-aside, version and journal mode unchanged); busy and
  I/O errors are rethrown unchanged. `beforeOpen` runs `verifyDevSchema`
  (`lib/src/database/schema_guard.dart`) only when no migration ran
  (`details.versionBefore == details.versionNow`), comparing `dumpSchema` of a
  fresh in-memory `_ReferenceAppDatabase` against the opened file (skipping
  in-memory DBs and FTS5 shadow tables). Every migration step's test must assert
  `verifySchemaMatchesReference()` right after migrating. Tables/indexes/triggers
  belonging only to extension tables are allowed; extra indexes or triggers on
  public tables, unmigrated drift, or a missing `play_stats_ctl` seed row fail
  with `oldSchemaMessage`.
- **Refused-database startup screen:** When bootstrap fails with
  `isNewerSchemaError`, `isOldSchemaError`, or `isIncompatibleMigrationError`
  (`refusedDatabaseReasonOf` in `old_database_file.dart`), `runHilody` shows
  `HilodyRefusedDbApp` (`lib/hilody_refused_db_app.dart`) instead of
  `HilodyErrorApp`: plain guidance to update Hilody or reset via a destructive
  confirm dialog that calls `deleteRefusedDatabaseFiles` (deleting only
  `hilody.db` and its `-wal`/`-shm`/`-journal` sidecars with
  `followLinks: false`) and restarts startup, plus copyable technical details.
- **iOS recovery:** On iOS, `recoverOldDatabase` (`lib/hilody_ios_start.dart`)
  checks `isOldSchemaError` and calls `setDatabaseAside`
  (`old_database_file.dart`) to move `hilody.db-wal`, `hilody.db-shm`,
  `databaseCompanions` (`custom_covers`, `plugins`, `plugin-logs`, `skins`),
  then `hilody.db` last (so interrupted moves resume) into `old-<timestamp>/`,
  and resets `currentEntrySetting` and `playNextRunSetting`. Any new data folder
  whose files are referenced only by the DB must be added to
  `databaseCompanions`.
- **Device ID:** Not stored in any table. `FileDeviceId` (`deviceIdProvider`)
  reads `dataDir/device_id`; `play_log` (`device_id`) stores it as unchecked text.

## Core invariants

### Types, CHECKs, and `uid` scheme

- All timestamps are epoch milliseconds (`INTEGER`); booleans are
  `INTEGER NOT NULL CHECK (x IN (0, 1))`.
- SQL `CHECK` constraints apply only to closed sets (`tracks.status`,
  `tracks` `rating` / `missing_since`, `song_speeds.speed_pct`,
  `custom_covers.kind`, `track_lyrics_choices.mode`, `lyrics_pins` body,
  `online_lyrics.status`, `lyrics_translations` / `track_translation_prefs` /
  `lyrics_readings` language shape & size cap, `track_reading_prefs.source`
  (`ReadingSourceModeValues`), `plugins.origin`, `skins.origin`,
  `plugin_repos.address_class`, `play_stats_ctl`). Open-ended kinds (`sources.kind`, `playlists.kind`,
  `saved_items.kind`, `plugins.kind`, `ai_conversations.permission`,
  `ai_messages.role`, `ai_messages.state`) are validated by Dart constants so
  adding values needs no table rebuild.
- Not every table is synced (device-local, derived, and cache tables carry no
  `uid`). Every synced table carries `uid TEXT NOT NULL UNIQUE`. Deterministic `uid`s
  (`stableUid(prefix, parts)` = `'<prefix>:' + stableHashHex(parts, 16)`) are
  used only for stable natural keys; every other synced row uses `newUlid`
  (local sources, normal/mood/imported playlists and their entries, plays,
  planned *track_merges*):

| Row | `uid` rule | Helper (`lib/src/database/row_uids.dart`) |
|---|---|---|
| Remote or plugin source | `src:` + hash(`kind`, `account ?? ''`, `root`) | `sourceUidForRemote` / `remoteSourceIdentity` |
| Track | `trk:` + hash(`sourceUid`, `locator`) | `trackUid` |
| Remote library folder | `folder:` + hash(`sourceUid`, `folderKey`) | `libraryFolderUid` |
| Excluded folder | `exc:` + hash(`sourceUid`, `folderKey`) | `excludedFolderUid` |
| Favorites playlist | `'favorites'` | `favoritesPlaylistUid` |
| Favorites entry | `fav:` + hash(`playlistUid`, `trackUid`) | `favoriteEntryUid` |
| Saved item | `saved:` + hash(`sourceUid`, `kind`, `remoteId`) | `savedItemUid` |
| Lyrics pin | `pin:` + hash(`trackUid`) | `PinStore` (`lib/src/lyrics/data/online/pin_store.dart`) |

- A `uid` is computed once on creation and never rewritten on edit or
  relocation. `remoteSourceIdentity` matches `(kind, account, root)` including
  tombstones and appends an increasing integer salt if another row owns the
  hash; `writeWithTrackUidFallback` similarly salts derived `trk:` collisions
  caused by a relocated track.
- `uid`s are not secrets, but can confirm a known path exists, so they must
  never be sent to third-party services.

### Deletes, tombstones, and `insertOrRevive`

- Pre-sync user removals (clear history, delete playlist, unfavorite) are hard
  `DELETE`s. Synced tables keep `updated_at` and `deleted_at`; every live read
  and live partial index filters `deleted_at IS NULL`.
- Source removal tombstones `sources` (`deleted_at`) so re-adding the same root
  revives it. Plugin removal tombstones `plugins` (`removed_at`, per-device).
- `insertOrRevive` (`lib/src/database/tombstone_upsert.dart`) performs
  `INSERT ... ON CONFLICT(uid) DO UPDATE SET deleted_at = NULL, updated_at = now, ...`,
  preserving `id` and touching only that single row. `reviveColumns` are taken
  from the incoming row only when reviving a tombstone (`deleted_at IS NOT NULL`);
  a live row keeps its existing values. Reviving a playlist never revives its
  entries; deleting a playlist cascades its entries.
- Removing playlist entries (`PlaylistStore`) and single play-log rows
  (`HistoryStore`) sets `deleted_at` for an undo window (`removedEntryGraceMs`
  and `removedPlayGraceMs`, both 1 h). Undo revives rows matching that exact
  stamp; commit hard-deletes them; `track_gc_runner.dart` purges expired
  tombstones before orphan track GC so they do not pin tracks.
- **Never use `INSERT OR REPLACE`** on `tracks`, `play_log`, or any table with
  triggers or incoming foreign keys; always use `ON CONFLICT` upserts.
- **Bulk `play_log` writes:** Range deletes, clear history, imports, and large
  tombstone cleanups must run inside `runPlayStatsBulk(db, write)`
  (`play_stats_bulk.dart`): sets `play_stats_ctl.bulk = 1` (incremental triggers
  off), records touched tracks in TEMP `play_stats_touched` via TEMP triggers
  `play_stats_touch_insert`, `play_stats_touch_update`,
  `play_stats_touch_delete`, and recomputes at the end of the outermost call.
  Re-entrant (nested calls only run `write`); never call inside another database
  object's transaction.

### Foreign keys and track garbage collection

- Every foreign key into `tracks` (public and Pro) must be `ON DELETE RESTRICT`
  — never `NO ACTION`, `CASCADE`, or `SET NULL`. `CASCADE` is used only from a
  non-track parent to its pure children (`source_mounts`, `excluded_folders`,
  `remote_library_folders`, `remote_scan_nodes`, `playlist_entries` (`playlist_id`),
  `ai_messages` (`conversation_id`)).
- Every `*track_id` column has a foreign key into `tracks`
  (`schema_shape_test.dart`), and every FK column must be the primary key or the
  first column of an index.
- `trackOwnedChildTables` (`lib/src/database/track_gc.dart`) lists the 11
  one-to-one/one-to-many owned child tables deleted together with a collected
  track: `track_details`, `play_stats`, `track_artists`, `track_composers`,
  `track_album_artists`, `track_genres`, `track_lyrics_choices`, `lyrics_pins`,
  `lyrics_rejects`, `track_translation_prefs`, `track_reading_prefs`.
  - `song_speeds` is intentionally **excluded**: a user-chosen song speed pins
    an online track like a rating.
  - Nothing may reference an owned child table (`collectOrphanTracks` throws).
- `collectOrphanTracks(db, now:)` discovers all FKs into `tracks` from
  `sqlite_master` + `pragma_foreign_key_list(..., 'main')` (including Pro
  tables), failing closed with `StateError` if `PRAGMA foreign_keys = 0`, any FK
  into `tracks` is not `RESTRICT` or is composite, or any FK targets an owned
  child. It computes candidate IDs once into `temp.gc_candidates` using
  `main.<table>` references, deletes rows from `trackOwnedChildTables` first,
  then deletes from `main.tracks`, and notifies
  `[...trackOwnedChildTables, 'tracks', 'track_search']` only when `deleted > 0`.
- A track is eligible for GC only when unreferenced by all non-owned FK tables
  (including tombstones and `song_speeds`), `rating IS NULL AND lyrics_offset_ms = 0`,
  `excluded_at IS NULL OR status IN ('missing', 'remote')` (so a local excluded
  file is retained while `present`/`hidden` and never resurrected by a rescan,
  but ages out once `missing`), and:
  - `status = 'missing'` with `missing_since <= now - missingGraceMs` (7 d;
    a `missing` row with `missing_since IS NULL` is never collected). For a
    live source with a live library folder, a scan must also have finished
    (`last_scan_at`) at least `missingGraceMs` after `missing_since`, so a build
    without that source, or one not scanned yet, keeps the song;
  - `status = 'hidden'` with `updated_at <= now - hiddenGraceMs` (7 d) and not
    belonging to a live source whose mount is disabled (`enabled = 0`);
  - `status = 'remote'` with `in_library = 0` and
    `updated_at <= now - remoteGraceMs` (24 h).
  `present` rows and `remote` rows with `in_library = 1` are never collected.
  Neither is a row that a `play_matches` row with `chosen = 1` points at: it is
  the version the user picked for a song, and every read of it joins `tracks`.

### `tracks` 63-column covering-index invariant

SQLite only tracks column presence in covering/partial index masks for the first
63 columns of a table. In `lib/src/database/tables/library_track_tables.dart`,
`lib` and `status` must remain within the first 63 columns so `tracks_visible`
and `tracks_online_library` stay partial covering indexes. **Append every new
column to `Tracks` at the end** (after `updatedAt`), as done for the release and
album-identity columns (`compilation`, `release_type`, `mb_album_id`,
`album_base_artist_key`, `album_base_title_key`).

### `tracks.status`, lifecycle, and snapshot upserts

- `TrackStatus`: `present` (scanner only), `missing` (absent from a complete
  scan of a reachable root, or M3U import placeholder for a missing local file;
  `missing_since` required by CHECK), `hidden` (source removed, mount disabled,
  or folder excluded), `remote` (plugin, Subsonic, or retired saved cloud
  reference; in library only when `in_library = 1`). Unreachable roots leave
  rows untouched.
- **Lifecycle helpers (`lib/src/database/track_lifecycle.dart`):**
  `removeSource`, `setMountEnabled`, `reviveSource` run in one
  transaction and notify `tracks`, `sources`, `remote_scan_nodes`,
  `source_mounts`. Disabling a mount or removing a local source sets
  `present`/`missing` rows to `hidden` and clears `scan_cursor`, `last_scan_at`,
  and `remote_scan_nodes`. Removing a cloud source (any kind but `local` and
  `plugin`) calls `retireCloudAccount` (`lib/src/database/remote_library_folders.dart`):
  songs in Favorites or a user playlist stay in the Library, their `present`/
  `missing` rows as `remote`; every other song leaves it, `present`/`missing`
  rows as `hidden`; its saved albums and playlists are dropped. Unhiding
  (`reviveSource`, `setMountEnabled(true)`) turns `hidden` rows
  not covered by a live folder exclusion into `missing` (`missing_since = now`,
  never directly `present` — a full scan decides); `reviveSource` with `scansIntoLibrary`
  (what the source's traits say) then calls `rehideOutsideLibraryFolders`. `setMountEnabled(true)`
  throws `StateError` for a removed source.
- **Folder exclusion (`folder_exclusion.dart`, `folder_range.dart`, `exclusion_sql.dart`):**
  `folderLocatorRange(key)` returns `[key/, key0)` (`'/'` = 0x2F, `'0'` = 0x30;
  `null` for root `''`; rejects leading/trailing `/`). `applyFolderExclusion`
  and `removeFolderExclusion` operate transactionally; unhide respects
  overlapping `liveExclusionCovers`, disabled mounts, and removed sources.
- **Relocation & missing (`track_relocate.dart`, `track_missing.dart`):**
  `relocateTrack` moves `locator`, `rel_path`, and `track_details` (`lrc_locator`)
  without replacing `id`/`uid` or child rows (returning `Collision` if the
  target locator exists). `markTracksMissing` updates `present` rows only in
  500-id chunks.
- **Snapshot upsert (`track_snapshot.dart`, `track_snapshot_batch.dart`):**
  `upsertTrackSnapshot` and `upsertTrackSnapshots` conflict on
  `(source_id, locator)` and return `tracks.id`, notifying `tracks` and
  `track_search`. Every `tracks` column belongs to one set (enforced by
  `track_snapshot_test.dart`), except the membership columns `in_library`,
  `excluded_at`, and `lib`, which no upsert writes (listed separately in that
  test):
  `trackIdentityColumns` (`id`, `uid`, `source_id`, `locator` — never rewritten),
  `trackSnapshotColumns` and `trackScanColumns` (rewritten only when present in
  the companion; explicit null writes null), `trackUserColumns` (`rating`,
  `rating_updated_at`, `lyrics_offset_ms`, `lyrics_offset_updated_at` — never
  touched), `trackDuplicateColumns` (`dup_hidden` — written only by
  `applyDuplicateHiding`, never by snapshot upsert), and `trackLifecycleColumns`
  (`status`, `missing_since`, `added_at`, `updated_at`).
  - `snapshotColumnsOf` enforces paired derived fields (`title` + `title_search`,
    `composer` + `composer_search`, `album` + `album_title_key` +
    `album_artist_key`, with empty album stored as NULL keys) and rejects
    non-writable columns.
  - `SnapshotStatusPolicy`: `derived` (default: `plugin` -> `remote`, else
    `hidden` if under a live exclusion or already `hidden`, else `present`),
    `scanInScope` (`present`), `remoteRef` (inserts `remote`, preserves status on
    conflict), `promotePresent` / `promoteRemote` (`promoteHidden(target)`:
    promotes only `hidden`/`missing` on conflict).
  - `upsertTrackSnapshots` handles one source per batch, merges duplicate
    locators before writing, and chunks statements under
    `snapshotBatchMaxVariables` (`999`).
  - Online `remote` rows are upserted inside the same transaction as the
    referencing write (playlist, history, queue); the playback proxy never
    writes `tracks`.

### Library membership (`tracks.lib`) and triggers

- `tracks.lib` is `1` iff
  `dup_hidden = 0 AND ((status = 'present' AND excluded_at IS NULL) OR (status = 'remote' AND in_library = 1))`.
  It is a plain column maintained by `tracks_lib_insert` and `tracks_lib_update`
  (`lib/src/database/tables/library_membership_triggers.drift`), **not** a
  generated column, because SQLite never uses an index on a generated column as
  a covering index.
- Bulk writers (`removeSource`, `setMountEnabled`, folder exclusion,
  `markTracksMissing`, `applyDuplicateHiding`) set `lib` in the same `UPDATE`
  using `libraryMembershipCore` (`lib/src/database/track_visibility.dart`) so
  the trigger's `WHEN` guard skips a second write (and terminates recursion
  under `recursive_triggers = ON`). `lib` defaults to `1` so fresh `present`
  inserts also skip the correcting update.
- `excluded_at` (local user exclusion, written/read by
  `lib/src/library/data/membership/membership_{writes,reads}.dart` and
  `lib/src/library/data/cloud/listing_runner.dart`) is separate from
  `status = 'hidden'` so lifecycle unhides never undo user exclusions.
- `playlist_entries_library_insert` and `playlist_entries_library_revive` set
  `in_library = 1` and `added_at = new.added_at` on a `remote` row when added or
  revived in a live writable playlist (`deleted_at IS NULL AND (kind IS NULL OR kind = 'favorites')`,
  matching `writablePlaylistPredicate`). Saved queues (`kind = 'queue'`), mood
  playlists, and deleted playlists never add to the Library. Both triggers guard
  with a covering `BETWEEN` probe against `tracks_visible`.
- Because Drift derives a blanket `playlist_entries -> tracks` notification rule
  ignoring trigger `WHEN` clauses, `AppDatabase.streamUpdateRules` strips those
  rules and writers call `notifyLibraryEntry`
  (`lib/src/database/playlist_entry_sql.dart`), which probes
  `tracks_online_library` (`INDEXED BY`) only for writable playlists.
- `applyDuplicateHiding` (`lib/src/database/track_duplicates.dart`, not in
  barrel) ranks present rows sharing a non-empty `name_key` (lossless codec/ext,
  higher bitrate, mounted root / `source_id`, lower `id`), updates only flipped
  rows in one transaction, and notifies `tracks` only if `changed > 0`.

### Query-plan invariants and FTS5

- The app **never runs `ANALYZE`**. Without table statistics, planner hints in
  `lib/src/database/track_visibility.dart` are mandatory and pinned by
  `test/library/browse/*_plan_test.dart` and
  `test/database/library_entry_plan_test.dart`:
  - `visibleTrackWhere(alias)` (`lib = 1`) and `isVisibleTrack(tracks)` must
    agree. Pass `useIndex: false` (`+lib = 1`) when another predicate is far
    more selective (album key lists, artist/genre/composer child-table scopes);
    never write `+alias.lib` by hand.
  - `presentFileWhere(alias, useIndex: false)` emits `+status = 'present'` for
    scoped file queries; `localFileWhere(alias)` combines `visibleTrackWhere`
    and `presentFileWhere`; folder reads (folder tree, folder songs, scope
    folders) also require `rel_path <> ''` (id-based remotes store `''`).
  - `onlineLibraryFrom` / `onlineLibraryWhere` force
    `INDEXED BY tracks_online_library`; `notOnlineLibraryWhere` uses `NOT IN`
    over it so `lib = 1` stays a covering read of `tracks_visible`.
  - `tracks_visible` stays on `(id)` only (adding columns regresses the Genres
    probe). `TrackGenres` uses `WITHOUT ROWID` so genre group scans read one
    b-tree.
  - Whole-library lists (Albums, Artists, Composers, date-added via
    `+t.added_at`, language counts via `+t.language`) drive from
    `tracks_visible` and sort rather than random-walking secondary key indexes.
  - `playableTrackWhere(alias)` (`status NOT IN ('missing', 'hidden')`) mirrors
    `isPlayableTrack`.
- **FTS5 (`lib/src/database/tables/library_track_search.drift`):** `track_search`
  is an external-content FTS5 table over `tracks` (`unicode61 remove_diacritics 0`,
  `prefix='1 2 3'`), kept in sync by `tracks_search_insert`,
  `tracks_search_delete`, and `tracks_search_update` (guarded by `WHEN` across
  the 6 search columns so unrelated rescans do not rewrite FTS). Build `MATCH`
  input **only** via `ftsPrefixQuery` (`lib/src/database/fts_query.dart`), which
  replaces control characters (including NUL) with spaces, quotes each token
  with `*`, and returns `null` when empty. Its `columns` argument (code
  constants, never user text) limits the terms to those columns.

### Locators, mount roots, sources, and secrets

- `tracks.locator` is verbatim UTF-8 from the platform listing API (no leading
  or trailing `/`, never Unicode-normalized; non-UTF-8 names are skipped). CUE
  tracks use `<cue path>#NN`. Id-based remotes (`subsonic`) store the opaque
  server ID in `locator` and `''` in `rel_path`.
- Mount roots are canonicalized (real path, no trailing `/`) before saving;
  `source_mounts_root` enforces uniqueness. Plugin sources never get a mount;
  removing a local source keeps its mount row (`enabled = 0`) so re-adding the
  same root revives it.
- `source_mounts` `bookmark` stores the device-local iOS security-scoped bookmark
  for external folders (`NULL` inside app container and on other platforms;
  retained on removal, never synced).
- `sources.root` must never contain URL userinfo (`user:pass@`) or a query
  string (`sourceUidForRemote` rejects them). Cloud accounts (`webdav`,
  `subsonic`) store secrets only under `config_json.auth` with
  `credential_ref = NULL` (sync must strip `auth` or E2EE it; pull sources
  before manual setup on a second device). An account of a source with
  `loginInKeyring` has no `auth` in `config_json`: `credential_ref` names its
  keyring entry, which belongs to this device and is never synced
  ([cloud.md](cloud.md#logins-in-the-device-keyring)). Allowed `config_json`
  keys:

| `sources.kind` | Allowed `config_json` keys |
|---|---|
| `local`, `plugin` | none (`{}`) |
| `webdav` | `path_style`, `auth` |
| `subsonic` | `api_version`, `auth` |
| a `loginInKeyring` source | no `auth` |
| `s3`, `gdrive`, `onedrive`, `dropbox`, `jellyfin` | none defined yet (`{}`) |

### Pro contract and external track references

- Stable API for `hilody-pro`: the key columns of `play_log`, the four
  `tracks.status` values, and these columns, which an extension may read with
  SQL (albums are derived, no table):
  - `tracks`: `id`, `uid`, `source_id`, `locator`, `status`, `size_bytes`,
    `scan_error` (including the value `'cloud_gone'`)
  - `sources`: `id`, `uid`, `kind`, `name`, `deleted_at`
  - `playlists`: `id`, `uid`, `name`, `deleted_at`
  - `playlist_entries`: `playlist_id`, `track_id`, `deleted_at`
- `hilody-pro` tables share `hilody.db` via `AppDatabase.openedConnection()`,
  track their own schema version in `extension_schema`, never add indexes or
  triggers to public tables, use `ON DELETE RESTRICT` into `tracks`, and run the
  same FK check against `trackOwnedChildTables`. Pro writes to
  `playlist_entries` must call `notifyUpdates` on `tracks` if a remote track can
  enter the Library.
- Cross-module / Pro external track references (source kind, source ID,
  external ID) map to `(sources.kind, sources.uid, tracks.locator)` —
  source ID is `sources.uid`, never integer `sources.id`.

## Coded schema index

Every coded table, virtual table, index, and trigger in `AppDatabase` is listed
below (enforced by `test/database/schema_doc_test.dart`). Sync classes:
**synced** (has `uid`), **per device**, **derived**, **cache** (safe to drop).

### Sources (`library_source_tables.dart`, `remote_library_folder_tables.dart`, `remote_scan_node_tables.dart`)

Owner: `library` (cloud tables: [cloud.md](cloud.md)).

| Table | Sync | Purpose | Indexes / triggers / notes |
|---|---|---|---|
| `sources` | synced | Local folders, cloud accounts, and plugin sources | Unique `uid`; tombstoned via `deleted_at`; no CHECK on `kind` (`SourceKind`). |
| `source_mounts` | per device | Per-device mount path, iOS `bookmark`, `enabled`, `scan_cursor` | `source_mounts_root` (unique partial `root IS NOT NULL`); FK `sources.id` CASCADE. |
| `excluded_folders` | synced | Excluded folder ranges per source | `excluded_folders_source` (`source_id`, `folder_key`); FK `sources.id` CASCADE. |
| `remote_library_folders` | synced | Selected cloud library folders | `remote_folder_key` (`source_id`, `folder_key`); FK `sources.id` CASCADE. |
| `remote_scan_nodes` | per device | Cloud directory etag/generation checkpoints | PK `(source_id, node_key)`; FK `sources.id` CASCADE. |

### Tracks and search (`library_track_tables.dart`, `library_track_edits_tables.dart`, `library_track_search.drift`, `library_membership_triggers.drift`)

Owner: `library` (scan passes: [library-scan.md](library-scan.md)).

| Table | Sync | Purpose | Indexes / triggers / notes |
|---|---|---|---|
| `tracks` | synced | Unified track catalog across local, cloud, and plugin sources | Unique `(source_id, locator)`, `uid`; CHECK `tracks_missing_since`, `status`, `rating` 0..100, bool flags; FK `sources.id` RESTRICT. Indexes: `tracks_status`, `tracks_added_at`, `tracks_album_key`, `tracks_album_base_title`, `tracks_language`, `tracks_cover_version`, `tracks_name_key`, `tracks_visible`, `tracks_online_library`, `tracks_excluded`. Triggers: `tracks_lib_insert`, `tracks_lib_update`, `tracks_search_insert`, `tracks_search_delete`, `tracks_search_update`. |
| `track_details` | derived | Split cold per-track metadata (`comment`, `extra_tags`, `lrc_locator`, `lrc_revision`, `cover_src`) | PK `track_id`; owned child of `tracks` (RESTRICT). |
| `track_edits` | per device | User-entered tag overrides (`edits` JSON) and last authoritative raw tag snapshot (`source` JSON, `source_kind`, `version`, `updated_at`) | PK `track_uid`; no FK (outlives transient tombstones and remote/plugin re-adds). |
| `track_artists` | derived | Track artists in tag order (`position` from 0) | PK `(artist_key, track_id)`; `track_artists_track`; owned child of `tracks` (RESTRICT). |
| `track_composers` | derived | Track composers in tag order | PK `(composer_key, track_id)`; `track_composers_track`; owned child of `tracks` (RESTRICT). |
| `track_album_artists` | derived | Album owners in tag order (written only when album key present) | PK `(artist_key, track_id)`; `track_album_artists_track`; owned child of `tracks` (RESTRICT). |
| `track_genres` | derived | Track genres in tag order (`WITHOUT ROWID`) | PK `(genre_key, track_id)`; `track_genres_track`; owned child of `tracks` (RESTRICT). |
| `track_search` | derived | External-content FTS5 index over `tracks` (`*_search` cols) | Maintained by `tracks_search_insert`, `tracks_search_delete`, `tracks_search_update`. |

### Covers (`library_cover_tables.dart`, `custom_cover_triggers.drift`)

Owner: `library` and `online` (`OnlineCoverColors` writes `cover_colors`; see [library-scan.md](library-scan.md)).

| Table | Sync | Purpose | Indexes / triggers / notes |
|---|---|---|---|
| `cover_colors` | cache | Extracted ARGB seed and palette keyed by `cover_key` | PK `cover_key`; no FK (shared content hash across `tracks.cover_key` and `custom_covers.cover_key`); newer `version` wins. |
| `custom_covers` | per device | User-chosen cover for playlist, album, or artist | PK `(kind, item_key)`; no FK; CHECK `kind` (`CustomCoverKinds`); `custom_covers_cover_key`; triggers `custom_covers_playlist_delete`, `custom_covers_playlist_exists_insert`, `custom_covers_playlist_exists_update` (`RAISE(ABORT)` a `playlist` row whose uid has no playlist). |

### Playback and history (`playback_tables.dart`, `playback_stats.drift`, `song_speed_tables.dart`)

Owner: `playback` / `library` (see [playback.md](playback.md), [library.md](library.md)).

| Table | Sync | Purpose | Indexes / triggers / notes |
|---|---|---|---|
| `play_log` | synced | Per-play/skip history (`device_id`, `context_kind`, `context_ref`, `skipped`) | Unique `uid`; FK `tracks.id` RESTRICT; `play_log_track_played`, `play_log_played_at` (partial `deleted_at IS NULL`); triggers `play_log_stats_insert`, `play_log_stats_update`, `play_log_stats_delete` (never `INSERT OR REPLACE`; `listened_ms` excluded from `UPDATE OF`). |
| `play_stats` | derived | Per-track live play/skip aggregates (`play_count` for `skipped = 0`, `skip_count` for `skipped = 1`, first/last non-skipped) | PK `track_id`; owned child of `tracks` (RESTRICT); `play_stats_last` (`last_played_at IS NOT NULL`). Updated by triggers or `runPlayStatsBulk`. |
| `play_stats_ctl` | per device | Private single-row (`id = 1`) bulk switch for `runPlayStatsBulk` | Seeded `(1, 0)` on create; `bulk = 1` disables incremental triggers during `runPlayStatsBulk`; not exported. |
| `queue_entries` | per device | Current play queue (`sort_key`, `shuffle_key`) | `id` `AUTOINCREMENT` (never reused); FK `tracks.id` RESTRICT; `queue_entries_track`, `queue_entries_order`, `queue_entries_shuffle` (`shuffle_key IS NOT NULL`). |
| `song_speeds` | per device | Per-song playback speed percent (`50..200`, CHECK) | PK `track_id`; FK `tracks.id` RESTRICT; **not** in `trackOwnedChildTables` (pins tracks from GC). |

### Collections (`library_collection_tables.dart`, `library_membership_triggers.drift`)

Owner: `library` (see [playlists.md](playlists.md)).

| Table | Sync | Purpose | Indexes / triggers / notes |
|---|---|---|---|
| `playlists` | synced (except `queue`) | Normal, imported, `favorites`, `mood`, and saved `queue` rows (`PlaylistKind`) | Unique `uid`; FK `origin_source_id -> sources.id` RESTRICT; partial uniques `playlists_favorites_unique`, `playlists_mood_name_unique` (mood callers **must** set non-null `name_key`), `playlists_origin_unique`; index `playlists_origin_source`; trigger `custom_covers_playlist_delete`. Saved queues (`kind = 'queue'`, `saved_queue_store.dart`): max 20 (`savedQueueLimit`), min 2 tracks (`savedQueueMinTracks`), never synced, never listed as playlists. |
| `playlist_entries` | synced (except `queue`) | Ordered playlist/queue items (`sort_key` base62 fractional key) | Unique `uid`; FK `playlist_id -> playlists.id` CASCADE, `track_id -> tracks.id` RESTRICT; `playlist_entries_order`, `playlist_entries_track`; triggers `playlist_entries_library_insert`, `playlist_entries_library_revive`. |
| `saved_items` | synced | Saved remote albums, artists, or remote playlists (`SavedItemKind`) | Unique `uid`; FK `source_id -> sources.id` RESTRICT; `saved_items_lookup`. `snapshot_json` key `_unsave` holds the local un-save undo action id: sync must ignore it and must not rewrite a tombstoned row inside the undo window. |
| `saved_item_tracks` | per device (not synced) | Tracks held in the Library by a saved remote album or playlist (`position`, `kept` CHECK 0/1, `added_at`, `deleted_at`) | PK `(saved_item_id, track_id)`; FK `saved_item_id -> saved_items.id` CASCADE, `track_id -> tracks.id` RESTRICT (not in `trackOwnedChildTables`, pins tracks from GC); index `saved_item_tracks_track`; no `uid` or `updated_at`. |

### Lyrics, transliteration, and translation (`lyrics_tables.dart`, `lyrics_reading_tables.dart`, `lyrics_translation_tables.dart`)

Owner: `lyrics` (see [lyrics.md](lyrics.md), [lyrics-online.md](lyrics-online.md), [lyrics-translation.md](lyrics-translation.md)).

| Table | Sync | Purpose | Indexes / triggers / notes |
|---|---|---|---|
| `track_lyrics_choices` | per device | Per-track user mode (`off` or `file`, `LyricsChoiceMode` CHECK) | PK `track_id`; owned child of `tracks` (RESTRICT). |
| `lyrics_pins` | synced (planned) | User-kept online lyrics copy per track (plus nullable `romanized_text`, `romanized_language`, `ruby_json`) | PK `track_id`; unique `uid` (`pin:`); CHECK `lyrics_pins_body`; no FK to `plugins`; owned child of `tracks` (RESTRICT). |
| `lyrics_rejects` | per device | User-rejected online results (`content_hash` blocks duplicates) | PK `(track_id, provider_id, remote_id)`; owned child of `tracks` (RESTRICT). |
| `online_lyrics` | cache | Online lookup cache (`found` or `not_found` CHECK, plus nullable `romanized_text`, `romanized_language`, `ruby_json`) | PK `(cache_key, provider_id)`; CHECK `online_lyrics_status_columns` (`not_found` requires all reading columns NULL); no FK; `cache_key` hashes folded artist, title, album, and rounded seconds (not `tracks.song_key`). A `not_found` row with `provider_id = 'words:<installId>'` is not a lookup miss but the mark "asked for word times, had none": no expiry, deleted with that plugin's saved lyrics. |
| `lyrics_readings` | cache | Cached line-map transliterations (on-device engine or plugin; `engine_version`, `dict_version`; `settings_json` and `complete` for AI plugin rows) | PK `(content_hash, source, language)`; `lyrics_readings_lookup`; CHECK `language` length 2..7 and `lines_json` <= `ReadingLimits.maxLinesJsonLength` (2 097 152 chars); no FK. |
| `track_reading_prefs` | per device | Per-track transliteration overrides (`enabled`, `style`, `source`, `ai_plugin` + `ai_plugin_installed_at`; NULL = global) | PK `track_id`; CHECK `source` (`ReadingSourceModeValues`); owned child of `tracks` (RESTRICT). |
| `lyrics_translations` | cache | Cached line-map translations (`complete = 1` reused) | PK `(content_hash, install_id, target_lang)`; `lyrics_translations_lookup`; CHECK `target_lang` length 2..7 and `lines_json` <= `TranslationLimits.maxLinesJsonLength` (2 097 152 chars); no FK. |
| `track_translation_prefs` | per device | Per-track target language override | PK `track_id`; CHECK `target_lang` length 2..7; owned child of `tracks` (RESTRICT). |

### Plugins, skins, AI, and extensions (`plugin_tables.dart`, `skin_tables.dart`, `ai_tables.dart`, `extension_tables.dart`)

Owner: `plugins` ([plugins.md](plugins.md)), `ai` ([ai.md](ai.md)), `database`.

| Table | Sync | Purpose | Indexes / triggers / notes |
|---|---|---|---|
| `plugin_repos` | per device | Added plugin and skin repositories and normalized catalog cache | Unique `url`; CHECK `address_class` (`PluginAddressClassValues`). |
| `plugins` | per device | Installed and tombstoned (`removed_at`) plugins | PK `install_id`; `plugins_repo_entry` (unique `(repo_url, repo_slug)`); CHECK `origin` (`PluginOriginValues`), `plugins_origin_repo`, `plugins_origin_link`; no CHECK on `kind` (`PluginKindValues` checked by test). |
| `plugin_data` | per device | Plugin config, custom select choices, and script storage (`storage_rev`) | PK `install_id`; FK `plugins` (`install_id`) RESTRICT; `custom_choices_json` <= 64 KiB, never read by a script. |
| `play_matches` | per device | The version a song plays from when its own source cannot play it: PK `(from_install, item_id)`, `track_uid`, `target_install` (null = Library), `target_account`, `target_card` (JSON to write a collected `tracks` row again), `chosen` (the user's pick, never replaced by a lookup) | `play_matches_track` (`track_uid`); no FK. Rows of a removed `from_install` go with `PluginRows.remove`; not in backups. |
| `skins` | per device | Installed and tombstoned (`removed_at`) skins | PK `install_id`; `skins_repo_entry` (unique `(repo_url, id)`); CHECK `origin` (`SkinOriginValues`), `skins_origin_repo`. |
| `ai_conversations` | per device | AI chat threads (`install_id`, `install_generation`, `permission`) | `ai_conversations_last_message`; no FK to `plugins`; hard `DELETE` cascades messages. |
| `ai_messages` | per device | Ordered chat messages, tool calls, events (`parts_json`, `live_text`, `provider_json`) | `ai_messages_conversation_seq` (unique `(conversation_id, seq)`); FK `conversation_id -> ai_conversations.id` CASCADE; no FK to `tracks` (uses snapshots). |
| `ai_skills` | per device | Instructions the user saved for the model (`name`, `description`, `instructions`, `tools_json`: NULL = every enabled tool, else a JSON array, `show_in_slash`) | No FK, no index; `id` is AUTOINCREMENT (never reused); unique names are kept by `SkillStore`, not by SQL. |
| `ai_store_skills` | per device | Skills installed from a repository (catalog id, repository address, `version`, `sha256`, `size`, text fields, `tools_json`: always a JSON array, `show_in_slash`) | PK `install_id`; no FK to `plugin_repos`, so removing a repository keeps its skills. |
| `extension_schema` | per device | Per-extension manual migration version table (`extension_id`, `version`) | PK `extension_id`. |

### Backup (`backup_tables.dart`)

Owner: `backup` ([backup.md](backup.md)).

| Table | Sync | Purpose | Indexes / triggers / notes |
|---|---|---|---|
| `restore_pending` | per device | Lines of an imported backup whose song or source is not here yet (`part`, `row_key`, `track_ref`, `source_ref`, `payload`); also the mark of a song restored from exclusion (`part = 'unexcluded'`), which stays | `restore_pending_key` (unique `(part, row_key)`), `restore_pending_track` (`track_ref`); no FK. |

## Uncoded tables

Three planned groups remain uncoded (all lyrics/translation tables above are coded):

- *track_merges* (synced, `library`): planned merge audit/undo log storing
  source/target track UIDs (no FK).
- `lyrics_search` (derived, `lyrics`): planned contentless FTS5 table paired
  with `tracks` (`lyrics_version`) stale triggers.
- `hilody-pro` tables (per-song translation note/service, smart playlists):
  defined in `hilody-pro`, versioned in `extension_schema`, FKs into `tracks`
  must be `RESTRICT`.

## Helper contract and schema-change checklist

- **Helper contract:** Helpers in `lib/src/database/` accept a
  `DatabaseConnectionUser` (usable inside any transaction on the shared
  connection, including extension DBs) and call `notifyUpdates` by table name
  on mutations, except `playlist_entry_sql.dart`, `saved_queue_store.dart`,
  `track_duplicates.dart`, and `watchCustomCoverKey`
  (`custom_covers_store.dart`), which take `AppDatabase`.
- **Barrel (`lib/src/database/database.dart`):** Exports `app_database.dart`,
  all 38 coded Drift tables (`tables.dart`), and the core stores/helpers
  (including `saved_queue_store.dart`, `writeTrackNames` /
  `writeTrackNamesBatch` in `track_names_write.dart`, `runPlayStatsBulk` only
  from `play_stats_bulk.dart`, and `CustomCoverKinds` — the typed
  `CustomCoverKind` enum lives in `lib/src/library/domain/`). Not in the barrel
  (import directly): `track_snapshot_batch.dart`, `track_duplicates.dart`,
  `track_relocate.dart`, `remote_library_folders.dart`,
  `playlist_entry_sql.dart`, `exclusion_sql.dart`, `schema_guard.dart`,
  `old_database_file.dart`, `state/database_providers.dart`. `play_stats_ctl`
  is private.
- **When changing the schema:**
  1. Edit or add Dart tables in `lib/src/database/tables/<group>_tables.dart`,
     register them in `@DriftDatabase(tables:)` (`app_database.dart`), and
     export them from `tables.dart`; add SQL-only triggers/FTS in sibling
     `.drift` files to `@DriftDatabase(include:)`.
  2. If adding a column to `tracks`, append it at the end to preserve the
     63-column covering-index invariant, and classify it in
     `lib/src/database/track_snapshot.dart` (or, for a membership column, in
     `test/database/track_snapshot_test.dart`).
  3. If adding an owned child of `tracks`, use `onDelete: KeyAction.restrict`
     and add its table name to `trackOwnedChildTables` (`track_gc.dart`).
  4. If adding a data folder whose files are referenced only by the DB, add it
     to `databaseCompanions` in `lib/hilody_ios_start.dart`.
  5. Run `flutter pub run build_runner build --delete-conflicting-outputs`.
  6. Update `docs/database.md` so every new table, index, and trigger is named.
  7. Run `test/database/schema_doc_test.dart`, `test/database/foreign_keys_test.dart`,
     `test/database/schema_shape_test.dart`, the migration test, and affected
     `test/library/browse/*_plan_test.dart` tests.
  8. Bump `schemaVersion` in `AppDatabase` and add an `onUpgrade` step instead
     of editing tables in place, and cover the upgrade with a migration test
     opening a real database file from the previous version.
