# Database: schema v1

Table-level spec of the app database (`lib/src/database/`). It lists every table group: the groups coded in the schema v1 foundation, and the groups that their module adds before the first release. The code and the reviews check against this file.

> **Status.** The coded groups exist in `lib/src/database/` and this file matches them (a test checks that every table, index and trigger is named here). Spec-only groups are not coded yet; their column lists are proposals. A module that adds a spec-only group updates its section of this file in the same change.

Overview of the database and its place in the app: [ARCHITECTURE.md](../ARCHITECTURE.md#database).

## Contents

- [Requirement map](#requirement-map)
- [Rules](#rules)
- [Foreign key list](#foreign-key-list)
- [Coded groups](#coded-groups)
- [Spec-only groups](#spec-only-groups)
- [Helpers](#helpers)

## Requirement map

| Requirement | Tables and rules |
|---|---|
| DATA-01 Sources, mounts, excluded folders | `sources`, `source_mounts`, `excluded_folders`, `remote_library_folders`, `remote_scan_nodes`; [Sources and secrets](#sources-and-secrets) |
| DATA-02 Track key and revision | `tracks.locator`, `tracks.revision`; [Locator and mount roots](#locator-and-mount-roots) |
| DATA-03 One tracks table for every source | `tracks`; [Track status](#track-status) |
| DATA-04 uid, tombstones, device id | [uid](#uid), [Deletes, tombstones and revive](#deletes-tombstones-and-revive) |
| DATA-05 Playlist order | `playlist_entries.sort_key` |
| DATA-06 Song key | `tracks.song_key` (the online lyrics cache has its own key, see [online_lyrics](#online_lyrics-coded-with-online-lyrics)) |
| DATA-09 Track details | `track_details` |
| Artists, composers, album owners and genres of a track, play queue, cover colours | `track_artists`, `track_composers`, `track_album_artists`, `track_genres`, `queue_entries`, `cover_colors` |
| Playback speed chosen for one song | `song_speeds`; [song_speeds](#song_speeds-coded-with-song-speed) |
| Lyrics choice of the user per track | `track_lyrics_choices`; [track_lyrics_choices](#track_lyrics_choices-coded-with-offline-lyrics) |
| Kept online lyrics, rejected results, lookup cache | `lyrics_pins`, `lyrics_rejects`, `online_lyrics`; [online lyrics tables](#lyrics_pins-coded-with-online-lyrics) |
| Lyrics translation cache, translation language per track | `lyrics_translations`, `track_translation_prefs`; [lyrics translation tables](#lyrics_translations-coded-with-lyrics-translation) |
| Cover chosen by the user (playlist, album, artist) | `custom_covers`; [custom_covers](#custom_covers-coded-in-wave-1) |
| AI chat conversations and messages | `ai_conversations`, `ai_messages`; [ai](#ai-coded-with-the-ai-chat-foundation) |
| DATA-10 Rating and mood playlists | `tracks.rating`, `playlists.name_key` |
| DATA-11 Plugin install ids | `plugins.install_id`, 128-bit, derived from the install source; [plugins](#plugins-coded-with-the-plugin-store) |

## Rules

### Types and constraints

- Times are epoch milliseconds, `INTEGER`.
- Booleans are `INTEGER NOT NULL CHECK (x IN (0, 1))`.
- `CHECK` is used only on fixed sets: track status, rating range, the song speed range (`song_speeds.speed_pct`; widening it after the first release is a table rebuild), booleans, `custom_covers.kind` (adding a kind after the first release is a table rebuild). Open-ended kinds (`sources.kind`, `playlists.kind`, `saved_items.kind`) are validated by Dart constants, so adding a kind needs no table rebuild.
- Pragmas on every connection, set by `configureConnection` in `setup:`, in this order: `busy_timeout = 5000` (first, because switching to WAL needs a lock another process may hold), `journal_mode = WAL`, `synchronous = NORMAL`, `journal_size_limit = 8388608` (the `-wal` shrinks back to 8 MiB after a big transaction), `foreign_keys = ON`, `recursive_triggers = ON`. `configureConnection` runs inside the database isolate, so it must stay a top-level function; register any future custom SQL function or collation there too. `beforeOpen` repeats the per-connection pragmas.
- `AppDatabase.file` uses `NativeDatabase.createInBackground`: SQLite runs on its own isolate. `await appDb.openedConnection()` opens the database and returns the connection extension databases open on (`ProDatabase.connect(await appDb.openedConnection())`); bootstrap hands startup hooks that result. This is enforced in code because the remote executor runs the migration of the last database that touched it: an extension that queried before `AppDatabase` opened would run its own create step. `sharedConnection` is the raw getter, valid only after open. Extension databases, watch streams and transactions behave as on an in-memory database (`test/database/background_isolate_test.dart`). `beforeOpen` and the schema guard run on the calling isolate; their errors and SQLite's reach callers as `DriftRemoteException` (nested for `beforeOpen`). For a SQLite error, `remoteCause` is the `SqliteException` itself (one level), unwrapped by one helper; for `beforeOpen` and guard errors rely only on `toString()` (the original message, so the startup error screen shows the same text). The connection must stay single (no `readPool`): TEMP tables and transactions are per connection. WAL with `synchronous = NORMAL` (set unconditionally) makes a commit a log append instead of two fsyncs (about 12 ms to 0.05 ms for one row). Trade-off: after a power loss or OS crash the last commits may be lost (the file stays consistent); an app crash or kill loses nothing, so nothing needs to close the database on exit. The log is copied into `hilody.db` by `AppDatabase.checkpointWal()` (`PRAGMA wal_checkpoint(PASSIVE)`, skipped unless `journal_mode` is `wal`, so never on an in-memory database), because SQLite only does it at 1000 pages and the app is killed rather than closed: without it `hilody.db` stayed 4 KB while every change lived in `-wal`. It runs on the database isolate through the existing connection (never the UI isolate), is PASSIVE (SQLite never blocks readers or writers for it; on the single drift connection it runs after any transaction in progress, so `busy` cannot happen today and is only logged), and is the last step of `flushApp` (`router/state/app_flush.dart`: Android `hidden` / `paused`, Linux window close and exit request; only the exit flushes are capped at 2 s), through `checkpointWalOnFlush` in `database/state/database_providers.dart`, which logs a failure and never throws. Test: `test/database/wal_checkpoint_test.dart`. `journal_mode` is persistent in the file and only set in `configureConnection`. `-wal` and `-shm` live next to `hilody.db`, are recovered on the next open after a kill, and must be deleted together with it (deleting only `hilody.db` leaves a stale log). Any future backup copies through SQLite (`VACUUM INTO`), never the bare file. In-memory databases report `journal_mode = memory`.
- The device id is stored in no table. It comes from `dataDir/device_id` (`FileDeviceId`), exposed as `deviceIdProvider`. `play_log.device_id` records it per row; the column is plain text and the database does not check it.

### uid

- Every synced row has `uid TEXT NOT NULL UNIQUE`. Besides the primary key, `uid` is the only unique key of a synced row, except the uniques named in the group tables (the natural key `tracks (source_id, locator)`, the live-row partial uniques of `playlists`, the mount root).
- A deterministic uid is `'<prefix>:' + stableHashHex(parts, 16)`. It is used only for stable natural keys:

| Row | uid |
|---|---|
| Remote or plugin source | `src:` + hash(kind, account ?? '', root) |
| Track | `trk:` + hash(source uid, locator) |
| Remote library folder | `folder:` + hash(source uid, folder key) |
| Excluded folder | `exc:` + hash(source uid, folder key) |
| Favorites playlist | `favorites` |
| Favorites entry | `fav:` + hash(playlist uid, track uid) |
| Saved item | `saved:` + hash(source uid, kind, remote id) |
| Lyrics pin | `pin:` + hash(track uid) |

- Every other row uses a ULID (`newUlid`): local sources, mood, normal and imported playlists and their entries, plays, track merges.
- A uid is computed once, when the row is created. For a remote account, pass the normalized current root to `remoteSourceIdentity` in the insertion transaction. It matches kind, account and current root including tombstones. Editing the root or account preserves the uid. If a different row owns the original hash, add an increasing integer salt to the hash input until the uid is free.
- uids identify rows; they are not secrets. A uid can confirm that a known path exists, so uids never go to third-party services. No data leaves the device before sync.

### Deletes, tombstones and revive

- Until sync exists, user removals are hard `DELETE`s: clear history, delete a playlist, unfavorite.
- Synced tables keep `updated_at` and `deleted_at` for sync. Every read filters `deleted_at IS NULL`. Every partial index for live rows includes `deleted_at IS NULL`.
- Removing a source is a tombstone (`deleted_at` set), so re-adding the same root revives it.
- Removing a plugin is a tombstone too (`plugins.removed_at`, no `deleted_at`: the table is per device), see [plugins](#plugins-coded-with-the-plugin-store).
- Re-adding a row with a deterministic uid is `insertOrRevive`:

  ```sql
  INSERT ... ON CONFLICT(uid) DO UPDATE SET deleted_at = NULL, updated_at = ?, <revive columns>
  ```

  Each group names its revive columns. Reviving a source rewrites `name`, `account`, `config_json`, `credential_ref`.
  Code: `insertOrRevive(db, table, row, now:, reviveColumns:)` in `tombstone_upsert.dart`. It returns the row (same `id` on a conflict) and touches only that row. `deleted_at = NULL` and `updated_at = now` always. `reviveColumns` names columns taken from the new row only when the existing row is a tombstone (`CASE WHEN deleted_at IS NULL THEN old ELSE excluded END`), so a live row keeps its values (a second favorite keeps its place). It throws `ArgumentError` (failed future) for a table without `uid`, `deleted_at` or `updated_at`, an unknown column, `id`/`uid`/`deleted_at`/`updated_at`, or a column absent from the row. Revive columns: Favorites entry `sort_key`, `added_at`; saved item `snapshot_json`, `saved_at`; excluded folder `display_path`.
- Deleting a playlist deletes its entries. Reviving a playlist does not revive its old entries.
- Removing playlist entries (`PlaylistStore.removeEntries`, `removeDuplicates`) is a tombstone for an undo window: `deleted_at` is set, reads hide the row, and the row keeps its `sort_key`, so a new entry never takes a pending removal's key. Undo revives exactly the rows of that removal (same `deleted_at`); commit hard-deletes them; a tombstone nobody settled is hard-deleted by the track GC once older than `removedEntryGraceMs` (1 h), before the orphan check, so it does not pin its track. Un-favoriting stays a hard delete.
- Never use `INSERT OR REPLACE` on `tracks`, `play_log`, or any table with triggers or incoming foreign keys. Use `ON CONFLICT` upserts.

### Foreign keys

- Every foreign key into `tracks` (public and Pro) is `ON DELETE RESTRICT`. No `CASCADE` and no `SET NULL` into `tracks`.
- `CASCADE` only runs from a parent to a pure child outside `tracks`: playlist to entries, source to mount, source to excluded folders, remote library folders and scan nodes, AI conversation to messages.
- Owned one-to-one children of a track (`track_details`, `play_stats`, `track_artists`, `track_composers`, `track_album_artists`, `track_genres`, `track_lyrics_choices`, `lyrics_pins`, `lyrics_rejects` and `track_translation_prefs`) are `RESTRICT` too. The track GC deletes them before the track. Nothing may reference an owned child: the GC throws when a foreign key points at one.
- Every `*track_id` column has a foreign key into `tracks` and an index whose first column is that column. A single `INTEGER PRIMARY KEY` counts as that index.
- Every foreign key column is the first column of an index, or the primary key.

The full list is in [Foreign key list](#foreign-key-list).

### Track status

| Status | Meaning | Set by |
|---|---|---|
| `present` | In the library. | Scanner only. |
| `missing` | File of a scanned source that was not seen in a complete scan of a reachable root. `missing_since` is set. | Scanner, on `present` rows only. |
| `hidden` | The user took it out of the library: source removed, mount disabled, or folder excluded. One meaning only. | Lifecycle helpers. |
| `remote` | Plugin, Subsonic or saved cloud reference. In the library only while `in_library = 1` (see [Library membership](#library-membership)). | `upsertTrackSnapshot`, `upsertTrackSnapshots`. |

- A local rescan upsert keeps `hidden`.
- `missing` rows may also be created by a playlist import (`createImportedPlaylist`): an M3U line for a file under a live local music folder with no `tracks` row gets a placeholder (snapshot of its `#EXTINF` title, artist and duration, `missing_since = now`; `hidden` instead when a live exclusion covers it) so the entry keeps its place. The next scan that finds the file upserts the same `(source_id, locator)` row and it returns to `present`; if the file never shows, the row ages out like any `missing` row (GC after `missingGraceMs`, unless a playlist entry still points at it).
- Removing WebDAV or Subsonic accounts retains live folder records. Removing a cloud folder, undoing its addition or removing an account turns affected present and missing files into remote references when `in_library = 1`, otherwise hidden files. Existing references survive. A tombstoned account prevents playback until revival. WebDAV revival hides files outside live roots again. Account removal, mount switches and revival clear device scan nodes.
- Local hide (`removeSource`, `setMountEnabled(false)`): `present` and `missing` rows become `hidden`, and `scan_cursor` and `last_scan_at` reset, all in one transaction. Excluding a folder hides its rows the same way, through the folder-exclusion helpers (`applyFolderExclusion`, `removeFolderExclusion`), never by hand. Hide-then-unhide paths (`setMountEnabled(true)`, `reviveSource`, `unhideTracks`) leave a row `hidden` while a live exclusion of its source covers it. A new file inserted by `upsertTrackSnapshot` under a live exclusion is inserted `hidden`.
- Folder exclusion has its own helpers (`folder_exclusion.dart`, see Helpers): they hide and unhide by folder range and, unlike `unhideTracks`, never unhide a row that another live exclusion, a disabled mount or a removed source still holds.
- Unhide (`reviveSource`, `setMountEnabled(true)`, `unhideTracks`; rows covered by a live folder exclusion stay hidden): `hidden` rows become `missing` with `missing_since = now`, and the cursor resets. A full scan then decides: files that are still there return to `present`, and deleted files never come back as ghosts.
- Helpers live in `track_lifecycle.dart`: `removeSource(db, sourceId, now)`, `setMountEnabled(db, sourceId, enabled, now)`, `reviveSource(db, sourceId, now, {name, account, configJson, credentialRef})`, `unhideTracks(db, sourceId, now, {locatorFrom, locatorTo})`. Each runs in one transaction and notifies `tracks`, `sources` and `source_mounts` by table name. `locatorFrom` and `locatorTo` (both or neither) mean `locator >= from AND locator < to`; the scanner computes a folder's range bounds. `setMountEnabled(true)` and `unhideTracks` throw `StateError` for a removed source: only `reviveSource` brings one back.
- Reviving a scanned source forces a full scan. Subsonic has no file scanner.
- An unreachable root leaves its rows untouched.

### Track snapshot upsert

- Both snapshot APIs take a separate `statusPolicy`. `scanInScope` writes present, `remoteRef` inserts remote and preserves the status on conflict, and `promoteHidden(target)` inserts the target and changes only hidden or missing conflicts. The following rules describe the default `derived` policy. `plugin` gives `remote`, on insert and on conflict.
- Otherwise a new row is inserted `present`, or `hidden` when a live folder exclusion of its source covers it. On conflict on `(source_id, locator)`, the status is `hidden` if the row is `hidden`, else `present`.
- On conflict, `missing_since` is set to `NULL` unless the row is `hidden`.
- It writes snapshot and scan columns only. `uid`, `added_at` and the user columns are never touched.
- One statement (`INSERT ... ON CONFLICT (source_id, locator) DO UPDATE ... RETURNING id`); it returns `tracks.id` and notifies `tracks` and `track_search`. Search streams declare `readsFrom` both `tracks` and `track_search`. The source kind is read in the same statement.
- The companion carries `source_id`, `locator`, `uid`, `title`, `rel_path`, `added_at`, `updated_at` (the insert needs them) and any snapshot or scan fields (`trackSnapshotColumns`, `trackScanColumns`). `title` and `title_search`, and `album` with `album_title_key` and `album_artist_key` go together in the same row (the writer derives them: `title_search = searchForm(title)`, the album keys with `albumKeyFor`, both NULL for an empty album), else `ArgumentError`. Any column outside identity (except `id`), snapshot, `added_at` and `updated_at` (`status`, `missing_since`, user columns) throws `ArgumentError`. On conflict only the snapshot fields present in the companion are rewritten: an absent field keeps the stored value, an explicit null writes null.
- Column classification (SQL names, in `track_snapshot.dart`, each `tracks` column in exactly one set; a test enforces it): `trackIdentityColumns` (`id`, `uid`, `source_id`, `locator`), `trackSnapshotColumns` and `trackScanColumns` (rewritten on conflict), `trackUserColumns` (never touched), `trackLifecycleColumns` (`status`, `missing_since`, `added_at`, `updated_at`; derived or set once).

### Online rows

- A `remote` row is upserted on every reference (playlist, history, queue). The upsert runs in the same transaction as the referencing insert. The playback proxy never writes `tracks`.
- Helpers accept a `DatabaseConnectionUser`, so any database object can call them inside its own transaction.
- Last write wins on snapshot columns. User columns are untouched.

### Library membership

`tracks.lib` says whether library views show a row. It is `1` when `dup_hidden = 0` and either the row is `present` and `excluded_at IS NULL`, or it is `remote` and `in_library = 1`; else `0`. Every library read tests the one literal term `lib = 1` (`visibleTrackWhere`, `isVisibleTrack`), and the partial index `tracks_visible` is `WHERE lib = 1`.

- **Why a plain column kept by triggers, not a generated one.** SQLite never uses an index on a generated column as covering, so the Genres probe and the counts would read the wide rows again (measured at 125k rows: genre probe 63 to 194 ms, counts 4 to 20 ms). A partial index matches only the exact term, so one literal `lib = 1` is also what every builder writes.
- **Who writes it.** Only the triggers `tracks_lib_insert` and `tracks_lib_update` (`tables/library_membership_triggers.drift`). The bulk writers that change `status` or `dup_hidden` (`removeSource`, `setMountEnabled`, folder exclusion, `markTracksMissing`, `applyDuplicateHiding`) set `lib` in the same `UPDATE` (`libraryMembershipCore` in `track_visibility.dart`, kept equal to the trigger text by a test), so the trigger finds it right and each row is written once; the snapshot upserts reject `lib`. `tracks_lib_update` fires on `UPDATE OF status, dup_hidden, excluded_at, in_library, lib` (a hand-written wrong `lib` heals) and has a `WHEN new.lib IS NOT (expression)` guard, so a write that leaves the value right costs no second write, and the guard ends the correcting update's own firing under `recursive_triggers = ON`. `lib` defaults to `1`, so the scanner insert of a `present` row never runs the correcting update. 
- **`in_library`** (remote rows): `1` = the user put the song in the Library (a favorite or an entry of a playlist of theirs). User column: no snapshot upsert writes it, so a plugin refresh keeps it. Local rows keep `0`.
- **`excluded_at`** (local rows; nothing writes it yet, the exclusion writer comes later): when the user excluded the file (Loại); `NULL` = not excluded. A user column too, kept by rescans. Loại does not use `status = 'hidden'`: the lifecycle restore (`unhideTracks`) would show the row again and the GC would collect it after `hiddenGraceMs`, so a rescan would bring it back. This deviates from the handoff wording "remove from library = missing / hidden" in the column used, not in spirit (no row is deleted).
- **Writable rule.** The triggers `playlist_entries_library_insert` (an entry inserted with `deleted_at IS NULL`) and `playlist_entries_library_revive` (`deleted_at` goes from a value to `NULL`) put a `remote` row in the Library (`in_library = 1`, `added_at = entry.added_at`) only when the playlist is live and writable: `deleted_at IS NULL AND (kind IS NULL OR kind = 'favorites')`. This is `writablePlaylistPredicate` (`library/data/playlists/playlist_sql.dart`), copied into the trigger SQL; a test keeps the two in step. Both triggers also skip a song that is already visible (`AND NOT EXISTS (SELECT 1 FROM tracks v WHERE v.id BETWEEN new.track_id AND new.track_id AND v.lib = 1)`, a covering probe (written as a range: `v.id = x` makes the planner take the rowid and read the wide row) of `tracks_visible`, after the playlist `EXISTS` so saved queues stop there); the `UPDATE`'s own `WHERE` stays the guard. Saved queues (`kind = 'queue'`, written on every queue replace), mood playlists and deleted playlists never add. A local row and a row already in the Library are not touched, so a song keeps the date it entered. Drift would derive a `playlist_entries` to `tracks` write rule from these triggers without reading their `WHEN`, which would reload every `tracks` reader on every heart, reorder and saved-queue write; `AppDatabase.streamUpdateRules` drops those two rules, and the writers that can flip `in_library` call `notifyLibraryEntry` (`playlist_entry_sql.dart`: one probe of `tracks_online_library` (`INDEXED BY`), run after the entries are written, only when the playlist is writable; the saved queue never calls it). `test/database/library_entry_notify_test.dart` pins both.
- **Duplicate hiding** (`dup_hidden`) hides a copy in every view, whatever its other flags; switching it off shows a row again only when the rest of the rule holds (an excluded file stays out).
- Writers of the watched columns and what covers them: the two upserts (`upsertTrackSnapshot`, `upsertTrackSnapshots`), `markTracksMissing`, the lifecycle helpers (`removeSource`, `setMountEnabled`, `reviveSource`, `unhideTracks`), the folder exclusion helpers, `applyDuplicateHiding`, and the two `playlist_entries` triggers. `test/database/track_lib_triggers_test.dart` runs all of them against the old text condition and the truth table; `test/database/library_membership_triggers_test.dart` covers the playlist triggers. A `playlist_entries` write through a Pro database object on the shared connection runs the trigger but not drift's rules: call `tracks` notification (`notifyUpdates`) after such a write.
- Cost: a writer that does not set `lib` itself writes the row twice (the column, then the trigger's correction).

### Garbage collection

`collectOrphanTracks(now)` deletes unreferenced track rows. Rules, in order:

1. Refuse to run when `PRAGMA foreign_keys` is 0.
2. Find every foreign key into `tracks` at run time (`sqlite_master` joined with `pragma_foreign_key_list`). Pro tables are included.
3. Throw if any of them is not `RESTRICT`.
4. Ignore the owned-child tables `trackOwnedChildTables` = `{track_details, play_stats, track_artists, track_composers, track_album_artists, track_genres, track_lyrics_choices, lyrics_pins, lyrics_rejects, track_translation_prefs}` when deciding whether a track is referenced. Delete their rows before the track rows, in the same transaction.
5. Delete a track only if no other foreign key row points at it (tombstoned rows and `song_speeds` rows count), `rating IS NULL AND lyrics_offset_ms = 0`, and one of:

   | Status | Condition |
   |---|---|
   | `missing` | `missing_since <= now - missingGraceMs` (7 days). |
   | `hidden` | `updated_at <= now - hiddenGraceMs` (7 days: undo window for remove and exclude), and not in a live source whose mount is disabled. A disabled NAS mount keeps its rows. |
   | `remote` | `in_library = 0` and `updated_at <= now - remoteGraceMs` (24 h). Keeps the now-playing and queued online track. An online song in the Library is user data and is never collected. |

   A row with `excluded_at` set is kept while it is `present` or `hidden` (a rescan must not bring an excluded file back); once it is `missing` the exclusion goes with the file and the normal `missingGraceMs` applies.

6. `present` rows are never deleted.
7. The helper notifies streams for `tracks`, `track_details`, `play_stats`, `track_artists`, `track_composers`, `track_album_artists`, `track_genres`, `lyrics_pins`, `lyrics_rejects`, `track_translation_prefs` and `track_search` (the FTS delete trigger writes it), only when rows were deleted. It returns the number of deleted tracks.

Details: the checks and the candidate set are computed once per run (a `TEMP` table inside the transaction, dropped at the end), so the owned-children delete and the track delete use the same ids. A foreign key whose parent column is not named in the schema refers to `tracks.id`. Only the main schema is inspected. A composite foreign key into `tracks` throws like a non-`RESTRICT` one. Tables are addressed as `main.<table>`, so a temp table of the same name cannot hide a reference. A foreign key into an owned child table throws too. A `missing` row with `missing_since IS NULL` is never collected, so the scanner must set `missing_since` when it marks a row missing. Any failure leaves the database unchanged.

Scheduling is the caller's: the library module runs the GC in the background, debounced on app startup and after each completed scan. This file defines only the helper.

### Library reads and search

- Library views read `lib = 1` only (see [Library membership](#library-membership)): present local or cloud files that are not excluded or duplicate-hidden, and online songs the user put in the Library. The SQL form is `visibleTrackWhere(alias)`, the typed form is `isVisibleTrack(tracks)`. Both must agree (a test checks it). `localFileWhere(alias)` is `lib = 1 AND status = 'present'` for reads that require a file. The folder tree, folder songs and scope folders also require `rel_path <> ''`. The folder tree uses `tracks_status (status, source_id)`; a folder's songs use the unique `(source_id, locator)` index; `presentFileWhere(alias, useIndex: false)` is the `+status` form.
- `visibleTrackWhere(alias, useIndex: false)` writes the term as `+lib = 1`, so SQLite cannot choose the `tracks_visible` index for it (a hand-written `+alias.lib = 1` elsewhere hides the partial index from that query too). Use it when another condition is far more selective, as in the owner-filtered album queries (an album key list): the app never runs `ANALYZE`, and without statistics SQLite would walk every visible track instead of looking the albums up. The rows returned are the same as the default form (a test checks it). The artist, genre and composer song scopes use it too (`visibleScopeWhere` in `library/data/browse/scope_sql.dart`, so song ids, the song list, counts, totals, folders, and the album and artist lists of those scopes): their condition is `t.id IN (SELECT track_id FROM <child table> WHERE <key> = ?)`, and without statistics SQLite read every visible track by status (24-27 ms at 100k tracks) instead of driving from the child-table primary key (0.8-2 ms). The folders of such a scope add `+t.status = 'present'` (files with a display path) with the same hint; folders of the whole library add `t.status = 'present'` and keep `tracks_status`. `test/library/browse/scope_child_key_plan_test.dart` freezes those plans on the production builders. Default is `true`; leave it unless a plan test shows another index wins wrongly.
- **Whole-library lists start from the songs.** The Albums list, the album count, the Artists and the Composers list read the visible songs in table order and sort (`INDEXED BY tracks_visible`, or a `CROSS JOIN` from `tracks`). Left alone, SQLite walks the key index and looks every song up in between. That is quick when the songs of an album or artist lie next to each other, but in a library that grew over the years they do not, and each song is another page that misses the 2 MB page cache: at 100k songs with scattered albums the Albums list makes 108 000 page reads instead of 10 000 and is 15 % slower than from the songs; the Artists list makes 84 000 instead of 29 000 and was 15 % slower on a phone. Album artists stay in key order, which saves the sort and was measured faster than before on both kinds of library. `album_artist_plan_test.dart` and `library_inventory_plan_test.dart` freeze these plans. Measure a change here on scattered songs too, not only on a freshly scanned library.
- Whole-library reads that must not walk a key index: the song list by date added orders by `+t.added_at` (`songOrderTerm`, shared by ids, sections and type-ahead) and the language counts group by `+t.language`, so SQLite reads the visible rows once through `tracks_visible` and sorts, instead of walking `tracks_added_at` / `tracks_language` and reading every wide row in key order (about 1.4x slower at 100k). `tracks_visible` stays on `(id)`: adding `status` to it made the Genres probe 4-5x slower. `test/library/browse/library_inventory_plan_test.dart` freezes these plans.
- Duplicate hiding: `applyDuplicateHiding(db, enabled:, rules:)` (`track_duplicates.dart`, not exported by `database.dart`; import the file) runs in one transaction. When enabled it sets `dup_hidden = 1` on every present row ranked below the first of its `name_key` (written with the row by the scanner; rows with a NULL key never merge); when disabled it shows every hidden row again. Only rows whose value changes are written, and `tracks` streams are notified only when at least one row changed. Ranking: lossless first (`codec`, or the extension of `rel_path` when the codec is NULL), higher `bitrate` (NULL last), music folder listed first (mounted roots first, then `source_mounts.root`, then source id, as the scan lists folders), lower `id`. Only `present` rows take part. Nothing is deleted or marked missing. The lossless sets come from the library layer because `database` cannot import it. Favorites follows the rule (user decision): its list, count, duration and auto cover (`loadDetail`, `summarySql` in `playlist_reads.dart`) skip rows with `dup_hidden = 1`, so a favourited hidden copy leaves Favorites while the switch is on and returns when it is off; the shown copy is listed only if it is itself favourited. The heart state (`FavoritesRepository.watchIds`), writes and regular playlists are unchanged and still include hidden copies.
- History, playlists and Pro views show any referenced row through its snapshot. Whether it can be played comes from the playback resolver, not from `status`.
- Search: the MATCH input goes only through `ftsPrefixQuery(input)`. It splits on whitespace, wraps each token in double quotes (inner `"` doubled) and appends `*`. Example: `ab "cd` becomes `"ab"* """cd"*`. Empty input means no MATCH clause.

### Locator and mount roots

- `tracks.locator` is UTF-8 text as the platform listing API returns it: the path relative to the mount root, `/` as separator, no leading or trailing `/`.
- Locators are never Unicode-normalized. NFC and NFD names are different locators.
- A name that does not decode as UTF-8 is skipped (no row is written); the scan counts and logs it.
- CUE track: `'<cue path>#NN'` (two-digit track number).
- Id-based remotes (Google Drive, OneDrive, Subsonic): the locator is the provider file id. `rel_path` holds the display path if available. Subsonic uses `''` and has no folder tree.
- Path-based folder filter: `folderLocatorRange` (`database/folder_range.dart`) returns `[key/, key0)` (`locator >= key || '/' AND locator < key || '0'`), and null for the root (every row). The exclusion and unhide helpers use it. Folder keys come from the same listing API.
- `source_mounts.bookmark` stores the device-local iOS security-scoped bookmark for an external folder. It remains on removal and never syncs. Other platforms and roots inside the app container use NULL.
- Mount roots are canonicalized (real path, no trailing `/`) by the caller before they are saved (the database only enforces the unique `source_mounts_root`). One mount per chosen folder. An SD card volume root is just a path.

### Sources and secrets

- `sources.root` never contains URL userinfo (`user:pass@`) or a query string. Such a root is rejected (`sourceUidForRemote`).
- WebDAV and Subsonic store all account secrets together under the single top-level `config_json.auth` key. Their `credential_ref` stays NULL. Non-cloud platform secret-store references use `credential_ref`.
- PRO-05 requires sync to strip `auth` from `sources` or use end-to-end encryption. Pull sources before allowing manual account setup on a second device so edited identities and salts are reused.

| Kind | Allowed `config_json` keys |
|---|---|
| `local` | none (`{}`) |
| `webdav` | `path_style`, `auth` |
| `subsonic` | `api_version`, `auth` |
| `plugin` | none (`{}`) |
| `s3`, `gdrive`, `onedrive`, `dropbox`, `jellyfin` | none defined in v1 (`{}`). The module that adds the kind lists its keys here before first release. |

- Removing a source or disabling a mount resets `scan_cursor` and `last_scan_at`. Revival rewrites `name`, `account`, `config_json` and `credential_ref`. Scanned sources require a full pass.
- Re-adding a local folder whose canonical root already has a mount revives that source instead of creating a new one.

### Play history

- `play_log` is the history. There is no retention limit in v1.
- `play_stats` is maintained by triggers for single changes, and by `runPlayStatsBulk` for bulk changes (see the play group in [Coded groups](#coded-groups)).
- **Removing one play** (`library/data/history/history_writes.dart`): tombstone (`deleted_at = stamp`, the triggers subtract it from `play_stats`) → the undo toast revives every row of that stamp, or its close commits (hard delete of the rows still carrying that stamp; stats untouched, a tombstone already left them) → the track GC calls `purgeRemovedPlays` for what nobody finished. **Invariant:** a `play_log` tombstone lives at most `removedPlayGraceMs` (1 h). A sync design that must ship tombstones has to replace that purge. Several removals while one toast is open are separate batches `(uids, stamp)`; undo and commit take the list, each play checked against its own stamp, so a play removed again later is not revived by an old batch.
- Range deletes (delete a day, clear history) are hard deletes through `runPlayStatsBulk`, coordinated with the open listen by the listen recorder; they are not on `HistoryStore`.
- **History reads** (`library/data/history/`): every read leaves out `deleted_at IS NOT NULL` and `skipped = 1`, and no read scans `play_log` (a query-plan test allow-lists each statement). Time windows (a year, a Top N window, play days, counts, the year EXISTS probes, the plays after a year) use the partial covering index `play_log_played_at`; one song's plays use `play_log_track_played`; the plays-after-year count names its index (`INDEXED BY`) because the planner otherwise picks the track index and reads the whole log. Overview, top all-time, played tracks and the first/last play bounds come from `play_stats` (one row per played track; scan or its `last_played_at` index). A year is one read transaction (plays, plays after the year, `play_count` of its tracks); the "nth play of the song" ordinal is `play_count − afterYear − laterInYear`, walked in Dart (`assignOrdinals`), not a per-row subquery. Days, per-day stats and calendar marks are derived in Dart in local time. No schema or index was added for history.

### Pro contract

- Stable for `hilody-pro`: the key columns of `tracks`, `sources`, `playlists`, `playlist_entries` and `play_log`. They are never renamed or dropped.
- `tracks.status` values are `present`, `missing`, `hidden`, `remote`. A new value is an API change.
- Pro views of online tracks expect `remote`. Library-style views use the visibility helper (`lib = 1`: present files and online songs in the Library).
- Albums are derived, with no table. History is `play_log`.
- Pro tables live in `hilody-pro` (per-track translation config, smart playlists). They are versioned in `extension_schema`, and any foreign key into `tracks` is `RESTRICT`.
- Extensions never add indexes or triggers to public tables.
- `play_stats_ctl` is private to `database/` and is not exported.
- `hilody-pro` runs the same foreign-key check against `trackOwnedChildTables` in its CI.

### TrackRef mapping

`TrackRef {sourceKind, sourceId, externalId}` maps to `sources.kind`, `sources.uid` and `tracks.locator`. `sourceId` is the source uid, not the integer `sources.id`.

### Schema version

- `schemaVersion` stays 1 until the first release. Developer databases from before this schema are deleted. A pre-release guard (`schema_guard.dart`, runs in every build until the first release) compares every table, index and trigger of a fresh in-memory `AppDatabase` with the file, ignoring in-memory databases, FTS5 shadow tables and objects only the file has (extension tables share the file). On a difference it fails with a message to delete `hilody.db`, `hilody.db-wal` and `hilody.db-shm` together that names the differing objects.
- iOS: the user cannot delete that file without deleting their music, so `recoverOldDatabase` (`lib/hilody_ios_start.dart`) moves it into `<data>/old-<time>/` and a new database opens. The folders whose files only the database refers to (`databaseCompanions`: custom covers, plugins, plugin logs) move along, because the clean-ups would delete them as unreferenced. A new folder of that kind belongs in the list. Nothing removes the `old-*` folders.

## Foreign key list

| Child column | Parent | On delete | Group |
|---|---|---|---|
| `source_mounts.source_id` | `sources.id` | CASCADE | sources (coded) |
| `remote_scan_nodes.source_id` | `sources.id` | CASCADE | device scan state |
| `remote_library_folders.source_id` | `sources.id` | CASCADE | synced folder selection |
| `excluded_folders.source_id` | `sources.id` | CASCADE | sources (coded) |
| `tracks.source_id` | `sources.id` | RESTRICT | tracks (coded) |
| `track_details.track_id` | `tracks.id` | RESTRICT | tracks (coded) |
| `play_log.track_id` | `tracks.id` | RESTRICT | play (coded) |
| `play_stats.track_id` | `tracks.id` | RESTRICT | play (coded) |
| `track_lyrics_choices.track_id` | `tracks.id` | RESTRICT | lyrics (coded) |
| `playlists.origin_source_id` | `sources.id` | RESTRICT | collections (coded) |
| `playlist_entries.playlist_id` | `playlists.id` | CASCADE | collections (coded) |
| `playlist_entries.track_id` | `tracks.id` | RESTRICT | collections (coded) |
| `saved_items.source_id` | `sources.id` | RESTRICT | collections (coded) |
| `track_artists.track_id` | `tracks.id` | RESTRICT | library (coded) |
| `track_composers.track_id` | `tracks.id` | RESTRICT | library (coded) |
| `track_album_artists.track_id` | `tracks.id` | RESTRICT | library (coded) |
| `track_genres.track_id` | `tracks.id` | RESTRICT | library (coded) |
| `queue_entries.track_id` | `tracks.id` | RESTRICT | playback (coded) |
| `song_speeds.track_id` | `tracks.id` | RESTRICT | playback (coded) |
| `custom_covers.item_key` | none | none | library (coded): not a foreign key, see [custom_covers](#custom_covers-coded-in-wave-1) |
| `plugin_data.install_id` | `plugins.install_id` | RESTRICT | plugins (coded) |
| `ai_messages.conversation_id` | `ai_conversations.id` | CASCADE | ai (coded): a pure child outside `tracks` |
| `ai_conversations.install_id` | none | none | ai (coded): not a foreign key, see [ai](#ai-coded-with-the-ai-chat-foundation) |
| `lyrics_pins.track_id` | `tracks.id` | RESTRICT | lyrics (coded) |
| `lyrics_rejects.track_id` | `tracks.id` | RESTRICT | lyrics (coded) |
| `track_translation_prefs.track_id` | `tracks.id` | RESTRICT | lyrics (coded) |
| `lyrics_translations.install_id` | none | none | lyrics (coded): not a foreign key, see [lyrics_translations](#lyrics_translations-coded-with-lyrics-translation) |
| Any other track reference (lyrics, Pro) | `tracks.id` | RESTRICT | rule |

## Coded groups

Each group lists its file, owner and sync class. Sync classes: **synced** (travels with sync, has a uid), **per device** (not synced), **derived** (rebuilt from other data), **cache** (may be dropped at any time).

### sources: Coded in schema v1 foundation

Owner: library. File: `tables/library_source_tables.dart`. Sync: `sources`, `excluded_folders` and `remote_library_folders` synced. `source_mounts` and `remote_scan_nodes` per device.

#### sources

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `id` | INTEGER | PK | autoincrement | |
| `uid` | TEXT | NOT NULL | | UNIQUE. Remote and plugin: `src:` + hash. Local: ULID. |
| `kind` | TEXT | NOT NULL | | `SourceKind`: `local`, `webdav`, `s3`, `gdrive`, `onedrive`, `dropbox`, `subsonic`, `jellyfin`, `plugin`. No CHECK. |
| `name` | TEXT | NOT NULL | | |
| `account` | TEXT | NULL | | Account identity, remote sources only. |
| `root` | TEXT | NULL | | Remote base URL, bucket or prefix, drive root, or plugin `install_id`. NULL for local. |
| `config_json` | TEXT | NOT NULL | `'{}'` | Options and cloud auth, see [Sources and secrets](#sources-and-secrets). |
| `credential_ref` | TEXT | NULL | | Key in the platform secret store. |
| `added_at` | INTEGER | NOT NULL | | |
| `updated_at` | INTEGER | NOT NULL | | |
| `deleted_at` | INTEGER | NULL | | Tombstone. |

No UNIQUE besides `uid`.

#### source_mounts

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `source_id` | INTEGER | PK, FK | | `sources.id` CASCADE. |
| `root` | TEXT | NULL | | Canonical local path. NULL for remote sources. |
| `enabled` | INTEGER | NOT NULL | `1` | Boolean. 0 = disabled; its tracks are hidden. |
| `scan_cursor` | TEXT | NULL | | Incremental scan token (for example a Drive changes token). |
| `last_scan_at` | INTEGER | NULL | | |
| `added_at` | INTEGER | NOT NULL | | |

Index `source_mounts_root`: UNIQUE `(root) WHERE root IS NOT NULL`. Plugin sources never get a mount. Removing a local source tombstones the source and sets its mount `enabled = 0`. The mount row stays, so the same root revives the source.

#### remote_scan_nodes

WebDAV listing cache per device. Primary key `(source_id INTEGER, node_key TEXT)` identifies a directory by relative path. Nullable fields are `revision TEXT`, `mtime_ms INTEGER` and `listed_gen INTEGER`. The source FK cascades. Drift creates both remote tables in schema v1 and the development schema guard compares them on open.

#### remote_library_folders

Syncable like `excluded_folders`. Columns are autoincrement `id`, unique `uid TEXT`, cascading `source_id INTEGER`, `folder_key TEXT`, `display_path TEXT`, integer `added_at`, `updated_at` and nullable `deleted_at`. Index `remote_folder_key` covers (source_id, folder_key). An empty key selects the account. WebDAV uses the relative path for both key and display path.

Live folders never nest. Adding a parent absorbs children and returns an undo receipt. Undo revives those children. Add revives hidden tracks as missing until scan. Folder changes clear affected scan nodes and preserve the source cursor. `libraryFolderTracks` centralizes the locator range for path-based providers.

#### excluded_folders

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `id` | INTEGER | PK | autoincrement | |
| `uid` | TEXT | NOT NULL | | UNIQUE. `exc:` + hash(source uid, folder key). |
| `source_id` | INTEGER | NOT NULL | | FK `sources.id` CASCADE. |
| `folder_key` | TEXT | NOT NULL | | Relative path (path-based sources) or folder id (id-based sources). |
| `display_path` | TEXT | NOT NULL | | Path shown in the UI. |
| `added_at` | INTEGER | NOT NULL | | |
| `updated_at` | INTEGER | NOT NULL | | |
| `deleted_at` | INTEGER | NULL | | Tombstone. |

Index `excluded_folders_source` on `(source_id, folder_key)`, not unique.

### tracks: Coded in schema v1 foundation, extended in wave 1

Owner: library. File: `tables/library_track_tables.dart`, with `tables/library_track_search.drift` for the FTS table and triggers. Sync: derived index, rebuilt by the scanner. The user columns (`rating`, `lyrics_offset_ms`) have their own timestamps, so each merges last-write-wins.

#### tracks: identity and keys

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `id` | INTEGER | PK | autoincrement | |
| `uid` | TEXT | NOT NULL | | UNIQUE. `trk:` + hash(source uid, locator). |
| `source_id` | INTEGER | NOT NULL | | FK `sources.id` RESTRICT. |
| `locator` | TEXT | NOT NULL | | See [Locator and mount roots](#locator-and-mount-roots). |

UNIQUE `(source_id, locator)`: the scanner's natural key, and the conflict target of the snapshot upsert.

Track uid uses the original locator. `relocateTrack` updates locator, display path and lyrics sidecar while preserving id and uid. An occupied target returns the other id without writing. `rebaseSourcePaths` rewrites all statuses and sidecars relative to a related root, including `../` paths. It stages locators under a leading slash in one transaction to avoid intermediate unique conflicts. It tombstones old folder identities, activates new ones, requires confirmed drops outside the root and clears all scan nodes.

#### tracks: snapshot (written by the scanner and the snapshot upsert)

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `rel_path` | TEXT | NOT NULL | | Display path. Empty for pathless items including Subsonic. |
| `revision` | TEXT | NULL | | Changes when the file changes. |
| `mtime_ms` | INTEGER | NULL | | |
| `size_bytes` | INTEGER | NULL | | |
| `start_ms` | INTEGER | NULL | | CUE start. NULL = whole file. |
| `end_ms` | INTEGER | NULL | | CUE end. NULL = to end of file. |
| `song_key` | TEXT | NULL | | Hash of normalized metadata (DATA-06). |
| `title` | TEXT | NOT NULL | | |
| `title_sort` | TEXT | NOT NULL | `''` | `sortForm(titleSortTag ?? title)` (a TITLESORT tag may replace the title here). |
| `title_search` | TEXT | NOT NULL | `''` | `searchForm(title)` (never from a TITLESORT tag), indexed by `track_search`. |
| `artist`, `album`, `album_artist`, `genre`, `composer` | TEXT | NULL | | Display text. `artist` and `composer` are the raw tag values joined with `; `; `genre` is the split genre names joined with `; `. |
| `language` | TEXT | NULL | | `languageKey(tag or detected)`: ISO 639-3, lower case. NULL = unknown (shown as "Chưa rõ"). |
| `album_display_artist` | TEXT | NULL | | |
| `artist_sort`, `album_sort` | TEXT | NULL | | |
| `artist_search`, `album_search`, `album_artist_search`, `genre_search`, `composer_search` | TEXT | NULL | | Search forms, indexed by `track_search`: `composer_search = searchForm(split composer names joined ' ')`, `artist_search = searchForm(artists.join(' '))`, `album_search = searchForm(album)`, `album_artist_search = searchForm(albumArtist ?? first non-blank artist)`, `genre_search = searchForm(genre)`. |
| `album_artist_key`, `album_title_key` | TEXT | NULL | | Album grouping keys, computed by the writer with `albumKeyFor` and written together with `album` (the snapshot upsert rejects a row that sets one without the others). An empty album is stored as NULL in both. |
| `language_detected` | INTEGER | NOT NULL | `0` | `CHECK (language_detected IN (0,1))`. 1 = `language` was detected from the text, not read from a tag. |
| `cover_key` | TEXT | NULL | | |
| `cover_url` | TEXT | NULL | | |
| `web_url` | TEXT | NULL | | Song page link of an online track (the plugin card's `webUrl`), written under the same rule as `cover_url`; NULL for local rows and for a link the rule refused. |
| `track_no`, `track_total`, `disc_no`, `disc_total`, `year` | INTEGER | NULL | | |
| `duration_ms`, `bitrate`, `sample_rate`, `bit_depth`, `channels` | INTEGER | NULL | | |
| `codec` | TEXT | NULL | | Format the decoder reported (`FLAC`, `MP3`; for an MP4 file the codec inside it, `AAC` or `ALAC`), written by the scanner. NULL = derive the format from the extension of `rel_path`. |
| `name_key` | TEXT | NULL | | `groupKey(file name without extension)`, '' for an empty name. Written by the scanner row builder on every read (snapshot upsert column), so a full re-read after a key change rewrites it. NULL = never merges. |
| `dup_hidden` | INTEGER | NOT NULL | 0 | CHECK in (0, 1). 1 = another present copy with the same `name_key` is shown instead (setting `library.dedup_by_file_name`). Written by `applyDuplicateHiding` only; library views skip such rows, playlists, queue and playback do not. |

#### tracks: scan state (written by the scanner passes)

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `tags_version` | INTEGER | NOT NULL | `0` | Tag pass that produced the snapshot. |
| `keys_version` | INTEGER | NOT NULL | `0` | Version of the key, sort and search derivation. |
| `cover_scan_version` | INTEGER | NOT NULL | `0` | Cover pass version. |
| `lyrics_version` | INTEGER | NOT NULL | `0` | Reserved for the lyrics module; 0 = no lyrics tokens in `lyrics_search`. |
| `scan_error` | TEXT | NULL | | Error kind of the last failed tag pass (a native error kind name); NULL = ok. The song info notice reads this one. |
| `cover_error` | TEXT | NULL | | Error kind of the last failed cover pass; NULL = ok. Kept apart so a cover timeout never reads as unreadable tags. |

The snapshot upsert rewrites the scan columns its companion carries, like snapshot columns.

#### tracks: user columns (last write wins per field)

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `rating` | INTEGER | NULL | | `CHECK (rating BETWEEN 0 AND 100)`. |
| `rating_updated_at` | INTEGER | NULL | | |
| `lyrics_offset_ms` | INTEGER | NOT NULL | `0` | Lyrics shift for this track. |
| `lyrics_offset_updated_at` | INTEGER | NULL | | |

User columns survive every snapshot upsert.

#### tracks: library membership

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `in_library` | INTEGER | NOT NULL | `0` | CHECK in (0, 1). Remote rows: 1 = the user put the song in the Library. User column; no snapshot upsert writes it. |
| `excluded_at` | INTEGER | NULL | | Local rows: when the user excluded the file (Loại); NULL = not excluded. User column; no snapshot upsert writes it. |
| `lib` | INTEGER | NOT NULL | `1` | CHECK in (0, 1). Whether library views show the row, kept by the triggers `tracks_lib_insert` and `tracks_lib_update`; never written by Dart. See [Library membership](#library-membership). |

Triggers on `tracks`: `tracks_lib_insert`, `tracks_lib_update`. Triggers on `playlist_entries` that touch `tracks`: `playlist_entries_library_insert`, `playlist_entries_library_revive` (writable playlists only). All four live in `tables/library_membership_triggers.drift`.

#### tracks: lifecycle

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `status` | TEXT | NOT NULL | `'present'` | `CHECK (status IN ('present','missing','hidden','remote'))`. See [Track status](#track-status). |
| `missing_since` | INTEGER | NULL | | Set when a row becomes `missing`. Table `CHECK` `tracks_missing_since`: `(status <> 'missing' OR missing_since IS NOT NULL)`, so the GC can always age a `missing` row. |
| `added_at` | INTEGER | NOT NULL | | |
| `updated_at` | INTEGER | NOT NULL | | |

#### tracks: indexes

| Name | Columns | Notes |
|---|---|---|
| `tracks_status` | `(status, source_id)` | Also serves the GC per status. |
| `tracks_added_at` | `(added_at)` | |
| `tracks_album_key` | `(album_artist_key, album_title_key)` | |
| `tracks_album_base_title` | `(album_base_title_key)` | `albumResolvePass` loads every row of the base album titles a scan touched. |
| `tracks_language` | `(language)` | |
| `tracks_cover_version` | `(cover_scan_version) WHERE status = 'present'` | Scanner: rows with an old cover pass. |
| `tracks_name_key` | `(name_key) WHERE status = 'present'` | Finds names held by two or more present rows in `applyDuplicateHiding`. |
| `tracks_visible` | `(id) WHERE lib = 1` | Covering probe of the Genres list and the library counts: visibility of a track without reading its row. The one literal term `lib = 1` is what lets SQLite use it. |
| `tracks_online_library` | `(id) WHERE status = 'remote' AND in_library = 1` | Online songs in the Library. `notOnlineLibraryWhere` leaves them out of local-only reads (Home artists) while `lib = 1` stays a covering read of `tracks_visible`. |
| `tracks_excluded` | `(excluded_at) WHERE excluded_at IS NOT NULL` | Finds the excluded local files (the list of excluded songs) without scanning `tracks`. |

The UNIQUE `(source_id, locator)` also creates an implicit index.

`lyrics_version` gets its index with the lyrics module.

#### track_search (FTS5)

- `CREATE VIRTUAL TABLE track_search USING fts5(...)` (needs `modules: [fts5]` in `build.yaml`): external content on `tracks` (`content='tracks'`, `content_rowid='id'`).
- Indexed columns: `title_search`, `artist_search`, `album_search`, `album_artist_search`, `genre_search`, `composer_search` (last).
- Ranking: `TrackSearch` orders by `bm25(track_search, 10, 6, 4, 3, 1, 0.5)` (title, artist, album, album artist, genre, composer), so a composer-only match ranks below title, artist and album matches.
- `tokenize='unicode61 remove_diacritics 0'` (accents are kept), `prefix='1 2 3'`.
- Triggers:
  - `tracks_search_insert`: AFTER INSERT on `tracks`, adds the row to the index.
  - `tracks_search_delete`: AFTER DELETE on `tracks`, removes the row from the index.
  - `tracks_search_update`: AFTER UPDATE OF the six indexed columns, `WHEN` any of them `IS NOT` its old value. Its `WHEN` lists every indexed column, so no change to an indexed column is missed.

### track_details: Coded in schema v1 foundation, extended in wave 1

Owner: library. File: `tables/library_track_tables.dart`. Sync: derived. Owned child of `tracks`.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `track_id` | INTEGER | PK, FK | | `tracks.id` RESTRICT. |
| `comment` | TEXT | NULL | | |
| `extra_tags` | TEXT | NULL | | JSON v1 (`library/domain/tags/extra_tags.dart`): `{"v":1,"releaseDate":"2018-03-15","description":"…"}`. Null keys are left out; NULL when both are empty. `releaseDate` is the raw tag text (`YYYY`, `YYYY-MM`, `YYYY-MM-DD…`), at most 64 bytes, always of the same year as `tracks.year`; `description` is cut so the blob stays within 4096 bytes. Written by the tag read (Vorbis `DESCRIPTION`, MP4 `desc`, ID3 `COMM` with descriptor `description`); a sidecar-only update leaves it alone. Online rows (`remote`): only `OnlineTrackWriter` writes it, with the key `online` (`{"artists":[{"id","name"}],"album":{"id","name"}}`, ids that pass the plugin id rules; `online/data/tracks/card_refs.dart`); the scanner never runs on them. |
| `lrc_locator` | TEXT | NULL | | Sidecar `.lrc` locator (path or file id). |
| `lrc_revision` | TEXT | NULL | | Revision of that sidecar file. |
| `cover_src` | TEXT | NULL | | External cover image (locator or server image id). |

No other indexes.

### track_artists: Coded in wave 1

Owner: library. File: `tables/library_track_tables.dart`. Sync: derived. Owned child of `tracks` (joins `trackOwnedChildTables`).

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `track_id` | INTEGER | NOT NULL | | FK `tracks.id` RESTRICT. |
| `artist_key` | TEXT | NOT NULL | | `groupKey(artist_name)`. |
| `artist_name` | TEXT | NOT NULL | | Name as tagged. |
| `position` | INTEGER | NOT NULL | | Order in the tag, from 0 (the "2 artists" chips). |

Primary key `(artist_key, track_id)`; index `track_artists_track` on `(track_id)`. The scanner rewrites a track's rows with `writeTrackNames` in the same transaction as its snapshot upsert.

### track_album_artists

Owner: library. File: `tables/library_track_tables.dart`. Sync: derived. Owned child of `tracks` (join `trackOwnedChildTables`), `track_artists` shape (rowid table): `track_id` (FK `tracks.id` RESTRICT), `artist_key` / `artist_name`, `position`; primary key `(artist_key, track_id)`; index `track_album_artists_track` on `(track_id)`. Rows = the owners of the track's album: the album-artist tag values split with the user's artist rules, else the first split track artist; written only for tracks that have an album key. When the album-artist tag splits into nothing, the owner is the first split track artist; a track whose split is also empty gets no owner row. Album queries skip rows whose `album_artist_key` or `album_title_key` is NULL (the `NOT IN` pair filter would otherwise match nothing), so such tracks are never owned albums. **Membership only:** album identity stays `tracks.album_artist_key` + `album_title_key` (raw joined tag text, independent of the split rules), so a rule edit changes owner rows and never an album key. An album belongs to artist X when a visible track of it (same album key) has an owner row X (`ownedAlbumsSql`, a non-correlated `IN` list); the album is then listed once, in X's own albums, never also under "appears on". Written by `writeTrackNames` (`TrackNameTable.albumArtists`) with the other lists.

### track_composers and track_genres

Owner: library. File: `tables/library_track_tables.dart`. Sync: derived. Owned children of `tracks` (join `trackOwnedChildTables`). Same shape as `track_artists`: `track_id` (FK `tracks.id` RESTRICT), `composer_key` / `genre_key` (`groupKey(name)`), `composer_name` / `genre_name`, `position`; primary key `(composer_key, track_id)` / `(genre_key, track_id)` (`track_genres` is `WITHOUT ROWID`, so the key-ordered Genres scan reads the name from the primary key b-tree with no row lookup; `track_artists` / `track_composers` keep a rowid, which is faster for their joins); index `track_composers_track` / `track_genres_track` on `(track_id)`. `track_genres` is the only source of the genre groups (Genres list, `SongScope.genre`, song info link); `tracks.genre` stays as the display text and `genre_search` for search. Composers are split with the user's artist rules; genres only on `;` (`genreSplitRules`). `writeTrackNames` writes the lists of one track in the batch transaction: one multi-row INSERT per list, no DELETE for a row new in the batch, one notify per table per batch.

### track_lyrics_choices: Coded with offline lyrics

Owner: lyrics (the table file `tables/lyrics_tables.dart` is in `database/`, which knows no lyrics types). Sync: device-local for now. Owned child of `tracks` (joins `trackOwnedChildTables`). No row = automatic selection.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `track_id` | INTEGER | PK, FK | | `tracks.id` RESTRICT. |
| `mode` | TEXT | NOT NULL | | `CHECK (mode IN ('off', 'file'))`: `off` = the user turned lyrics off for this track; `file` = the user picked "Lời trong file" while a kept online copy exists, so the file's lyrics win over the copy until the user picks the online one again. Raw strings (`LyricsChoiceMode`); a later kind is a table rebuild. |
| `updated_at` | INTEGER | NOT NULL | | Epoch ms of the write. |

No other indexes (the primary key is the lookup). The lyrics module writes it through `lyrics/data/lyrics_choice_store.dart` (`setLyricsOff` and `setLyricsFile` upsert, `clearLyricsChoice` deletes) and reads it with the facts query that joins `tracks`, `track_details` and this table.

The schema is still v1 and changed in place. The schema guard runs in every build, so an older dev database is refused at startup, until the first release, whatever the build mode: clear dev data after updating, deleting `hilody.db`, `hilody.db-wal` and `hilody.db-shm` together (phone: `pm clear`, Linux: isolated XDG dirs).

### cover_colors: Coded in wave 1

Owner: library. File: `tables/library_cover_tables.dart`. Sync: cache (may be dropped at any time).

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `cover_key` | TEXT | PK | | Same value as `tracks.cover_key` or `custom_covers.cover_key`. No foreign key: a content hash shared by many tracks (and by a custom cover of the same image). Keys are referenced by `tracks.cover_key` and by `custom_covers.cover_key`: a future sweep of unreferenced colours must keep both. |
| `seed` | INTEGER | NOT NULL | | ARGB seed colour. |
| `colors` | TEXT | NOT NULL | | JSON array of ARGB ints, most dominant first. |
| `version` | INTEGER | NOT NULL | | Version of the algorithm that produced the row. |
| `updated_at` | INTEGER | NOT NULL | | |

Writers: the scanner (song covers), `CustomCoverStore` (custom covers) and the online colour source (`OnlineCoverColors`: plugin covers, lazily, only for covers someone asked colours for, e.g. the playing song). Online keys are not referenced by any row until a library track or custom cover adopts the same image; a future sweep of unreferenced colours may drop them, and the next play recomputes them. Once an adopted cover sets `tracks.cover_key`, the sweep keeps its row.

### custom_covers: Coded in wave 1

Owner: library. File: `tables/library_cover_tables.dart`, trigger in `tables/custom_cover_triggers.drift`. Sync: per device for now. A synced version needs `uid`, `updated_at` and `deleted_at` (a hard delete for "back to automatic" cannot propagate) and must carry the image files. Songs and the Favorites playlist are not supported (Favorites shows its automatic cover; `CustomCoverStore` rejects its uid).

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `kind` | TEXT | NOT NULL | | `CHECK (kind IN ('playlist','album','artist'))` (`CustomCoverKind`). A fixed set, so a CHECK is fine here. |
| `item_key` | TEXT | NOT NULL | | Playlist uid, `AlbumKey.encode()` or `ArtistKey.encode()`. |
| `cover_key` | TEXT | NOT NULL | | Key of the processed cover: `<2 hex>/<32 hex>` (blake3 of the image bytes, made by the Rust import; the same form as `tracks.cover_key`). |
| `updated_at` | INTEGER | NOT NULL | | |

Primary key `(kind, item_key)`; index `custom_covers_cover_key` on `(cover_key)` (is another row using this file?).

- **No foreign key.** Albums and artists have no table (they are derived from `tracks`), so `item_key` cannot reference anything, and a derived album or artist disappearing must not cascade into the user's choice. The playlist side is a real table, but one generic table keeps a single path for the three kinds, so the rule is enforced by a trigger instead of a foreign key.
- **Playlist must exist.** Triggers `custom_covers_playlist_exists_insert` and `custom_covers_playlist_exists_update` abort a `playlist` row whose uid has no `playlists` row, so a delete that lands while an import is copying never leaves an orphan row. Failures arrive as `SqliteException`, wrapped in `DriftRemoteException` on the file database.
- **Playlist delete.** Trigger `custom_covers_playlist_delete`: AFTER DELETE on `playlists` deletes `kind = 'playlist' AND item_key = old.uid`. User deletes are hard `DELETE`s (see [Deletes, tombstones and revive](#deletes-tombstones-and-revive)), so it runs on every delete. A future tombstone (`deleted_at` set) keeps the row: a tombstone is undoable by sync, and the row goes when the tombstone is purged by a hard delete. Reads of a tombstoned playlist never show it, so a kept row is invisible.
- **Key stability.** `item_key` for albums and artists is `AlbumKey.encode()` / `ArtistKey.encode()`, a base64url of `groupKey` output. A change to `groupKey` (normalisation) must migrate `custom_covers.item_key` (and `saved_items`), or the covers are orphaned. `CustomCoverStore` accepts only keys that `AlbumKey.decode` / `ArtistKey.decode` return.
- **Albums and artists.** A row for an album or artist that no longer exists in the library is harmless and kept: the album may come back with a rescan, and the user's choice returns with it. Only the explicit "back to automatic" removes it.
- **Files.** The Rust import (`importCoverFile`, see [library-scan](./system-architecture-library-scan.md#custom-cover-import)) makes the cover like a song cover under `outDir = <dataDir>/custom_covers`: `covers/thumb/<key>.jpg` (256 px) and `covers/full/<key>.jpg` (1024 px), `<key>` = `ab/<32 hex>`. JPEG, PNG and WebP only (content sniffed); size and pixel limits are the native ones (no Dart size cap); regular local files only, `content://` URIs must be copied to a temp `File` first. Never in the cache dir (the OS may clear it) and never as a path to the source. Importing the same image again rewrites both files (repair). On Android `data/custom_covers/` is excluded from cloud backup (`backup_rules.xml`, `data_extraction_rules.xml` `cloud-backup`): images could pass the 25 MB Auto Backup quota and make the whole backup, database included, be skipped; device transfer keeps them. A restored database keeps the rows; their files are missing, `customCoverFileProvider` returns null and the automatic cover shows. Several rows may share a key (same image chosen twice). Files go when their last row goes.
- **One serial step.** `CustomCoverStore` runs the Rust import, the `cover_colors` write and the row write as one operation of its serial queue; `removeCover` and `collectUnreferencedFiles()` use the same queue, so inside one process the GC never runs between an import and its row. Nothing locks the data folder to one app instance, so a second process could be between the two: `collectUnreferencedFiles()` therefore keeps files younger than one hour. It walks `covers/{thumb,full}/<shard>/` and deletes `<key>.jpg` files no row references and `.hilody-tmp-*` files of the native writer, both only when older than one hour; other files are left alone. `removeCover` and a replaced key delete their files at once when no row uses them. The Rust import is limited to 60 s (`FileSystemException`): the native thread stays busy until a stalled read returns, and files of a late success are removed after it (or by the GC). The scan controller waits at most 30 s for the GC call, so a stuck custom cover queue never holds the scan loop. The library schedules the GC with the track GC (on startup, debounced; not at every change). `fileFor` returns null for a missing or empty file.
- **Import failures.** A permanent native failure (`corrupt`, `unsupported`, `tooLarge`, `notFound`) is a `FormatException`; a native `panic` is also a `FormatException`; a transient one (`io`, failing to write under the data folder), `permissionDenied` and the 60 s import timeout are a `FileSystemException`. Anything else thrown means the native library is unavailable. The previous cover stays on every failure.
- **Colours.** The import returns the seed and palette (none for a near-gray image); the store writes them into `cover_colors` under the cover key, so an album page tints from a custom cover like from a song cover: `customCoverKeyProvider(item)` gives the key, `coverColorsProvider(key)` the colours. `cover_colors` is a cache: a dropped row is rebuilt for song covers by the scanner but not for a custom key, which then shows no tint until the cover is picked again (follow-up).
- **Display precedence.** Custom cover, else the current source (album: embedded cover of its tracks; artist: what the app uses today; playlist: automatic 2x2 / first cover), else the placeholder. The provider `customCoverFileProvider((kind: CustomCoverKind.album, itemKey: ...))` returns the `full` file or null; `customCoverThumbProvider` the `thumb` for lists and grids. Show it through `KCover` (it decodes at display size), not a plain `FileImage`. `CustomCoverKind` is an enum in `library/domain/`; the database keeps its string set `CustomCoverKinds`, and a test keeps the two equal.

### queue_entries: Coded in wave 1

Owner: playback. File: `tables/playback_tables.dart`. Sync: per device, not synced. The current entry, position, shuffle and repeat live in settings, not here.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `id` | INTEGER | PK | autoincrement | Entry identity; a track may repeat. |
| `track_id` | INTEGER | NOT NULL | | FK `tracks.id` RESTRICT, so a queued track is never collected. |
| `sort_key` | TEXT | NOT NULL | | Fractional key (`generateKeyBetween`): the user's order. |
| `shuffle_key` | TEXT | NULL | | Order while shuffle is on; NULL when it is off. |
| `added_at` | INTEGER | NOT NULL | | |

Indexes: `queue_entries_track` on `(track_id)`, `queue_entries_order` on `(sort_key, id)`, `queue_entries_shuffle` on `(shuffle_key, id) WHERE shuffle_key IS NOT NULL`.

### song_speeds: Coded with song speed

Owner: playback. File: `tables/song_speed_tables.dart`. Sync: device-local for now. A row holds the playback speed the user chose for one song. Songs without a row use the general `playback.speed` setting. The player loads all rows through `DbSongSpeedStore` during session restore. It updates its in-memory map immediately and serializes database writes, keeping only the latest pending change per track. Switching off the song speed deletes its row. `flushPlayback` waits for the writes to finish.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `track_id` | INTEGER | PK, FK | | `tracks.id` RESTRICT. |
| `speed_pct` | INTEGER | NOT NULL | | Whole percent of normal speed (115 = 1.15x). `CHECK (speed_pct BETWEEN 50 AND 200)`. `DbSongSpeedStore` snaps to the 0.05 grid of `PlaybackSpeed` and rounds to a whole percent before writing; 100 is a valid own speed. |
| `updated_at` | INTEGER | NOT NULL | | Epoch ms. |

No uid and no tombstone. Not an owned child of `tracks` and not in `trackOwnedChildTables`: a song with its own speed is kept by the track GC like a rated one, because an owned row would be deleted together with an online song that left the queue and the user's choice would be lost. Consequence: a file deleted from disk keeps its `missing` row for as long as it has a speed, as with a rating. Removing the speed (`clear`) makes the track collectable again.

### play: Coded in schema v1 foundation

Owner: playback. File: `tables/playback_tables.dart`, with `tables/playback_stats.drift` for `play_stats_ctl` and the stats triggers. Sync: `play_log` synced; `play_stats` derived per device; `play_stats_ctl` per device.

#### play_log

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `id` | INTEGER | PK | autoincrement | |
| `uid` | TEXT | NOT NULL | | UNIQUE. ULID. |
| `track_id` | INTEGER | NOT NULL | | FK `tracks.id` RESTRICT. |
| `played_at` | INTEGER | NOT NULL | | |
| `listened_ms` | INTEGER | NULL | | |
| `device_id` | TEXT | NOT NULL | | Device that played. See [Rules](#types-and-constraints). |
| `context_kind` | TEXT | NULL | | Where playback started (open text, no CHECK). |
| `context_ref` | TEXT | NULL | | Context identifier (playlist uid, album key). |
| `skipped` | INTEGER | NOT NULL | `0` | Boolean. 1 = skipped early. |
| `updated_at` | INTEGER | NOT NULL | | |
| `deleted_at` | INTEGER | NULL | | Tombstone column for sync. Clearing history uses hard `DELETE`. |

Indexes:

| Name | Columns | Notes |
|---|---|---|
| `play_log_track_played` | `(track_id, deleted_at, played_at, skipped)` | |
| `play_log_played_at` | `(played_at, track_id, skipped, deleted_at) WHERE deleted_at IS NULL` | Recent history. |

#### play_stats (derived per device)

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `track_id` | INTEGER | PK, FK | | `tracks.id` RESTRICT. |
| `play_count` | INTEGER | NOT NULL | | Live plays with `skipped = 0`. |
| `skip_count` | INTEGER | NOT NULL | `0` | Live plays with `skipped = 1`. |
| `first_played_at` | INTEGER | NULL | | Earliest non-skipped play. |
| `last_played_at` | INTEGER | NULL | | Latest non-skipped play. NULL if the track was only skipped. |

Index `play_stats_last`: `(last_played_at) WHERE last_played_at IS NOT NULL`. A "played" query filters `last_played_at IS NOT NULL`.

#### play_stats_ctl (private, in the `.drift` file)

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `id` | INTEGER | PK | | `CHECK (id = 1)`. One row. |
| `bulk` | INTEGER | NOT NULL | `0` | `CHECK (bulk IN (0, 1))`. 1 while a bulk recompute runs. |

The row is seeded by `@create`. The table type is not exported through the barrels. drift generates an internal `playStatsCtl` getter on `AppDatabase`; nothing writes the table outside `play_stats_bulk.dart` and the open-time reset. `beforeOpen` resets a stale `bulk = 1` to 0.

#### play stats triggers

- `play_log_stats_insert`, AFTER INSERT, `WHEN bulk = 0`: adds the play to `play_stats`.
- `play_log_stats_update`, AFTER UPDATE OF `track_id, played_at, skipped, deleted_at`, `WHEN bulk = 0`: removes the old values and adds the new ones.
- `play_log_stats_delete`, AFTER DELETE, `WHEN bulk = 0`: removes the play.
- `first_played_at` and `last_played_at` are looked up again only when the removed play was the first or the last one.
- `play_count` counts live plays with `skipped = 0`. A track with only skips has a row with `play_count` 0 and NULL first/last.
- Bulk changes go through `runPlayStatsBulk(db, write)`. It is re-entrant. While `bulk = 1`, TEMP triggers record the old and new `track_id` of every touched row in a TEMP table. The outer call recomputes those tracks with `GROUP BY` (`playStatsAggregateSql` is the one definition of correct stats), clears the TEMP table, sets `bulk = 0`, all in one transaction; an exception rolls everything back. A nested call only runs its write. TEMP objects are per connection and created by each outer call (`IF NOT EXISTS`); they are not in `sqlite_master`, so the schema guard does not see them. The guard also requires the `play_stats_ctl` row 1.

### collections: Coded in schema v1 foundation

Owner: library. File: `tables/library_collection_tables.dart`. Sync: synced (`playlists`, `playlist_entries`, `saved_items`).

#### playlists

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `id` | INTEGER | PK | autoincrement | |
| `uid` | TEXT | NOT NULL | | UNIQUE. `favorites` for Favorites, ULID otherwise. |
| `name` | TEXT | NOT NULL | | |
| `name_key` | TEXT | NULL | | Mood playlists: lower case, collapsed spaces, NFC, accents kept. |
| `kind` | TEXT | NULL | | `PlaylistKind`: `favorites`, `mood`, `queue`. NULL = normal or imported. No CHECK. |
| `description` | TEXT | NOT NULL | `''` | |
| `origin_source_id` | INTEGER | NULL | | FK `sources.id` RESTRICT. Set for imported playlists. |
| `origin_locator` | TEXT | NULL | | Imported playlist locator. |
| `origin_revision` | TEXT | NULL | | Revision at the last import. |
| `created_at` | INTEGER | NOT NULL | | |
| `updated_at` | INTEGER | NOT NULL | | |
| `deleted_at` | INTEGER | NULL | | Tombstone. |
| `saved_at` | INTEGER | NULL | | Only `kind = 'queue'` (always set there): epoch ms of the save or of the last time it was played again; orders the saved queues, newest first. |
| `context_kind` | TEXT | NULL | | Only `queue`: `PlayContextKind` name of what the queue played from. |
| `context_ref` | TEXT | NULL | | Only `queue`: reference of that context. |
| `context_label` | TEXT | NULL | | Only `queue`: display label of the context at save time. |

Partial unique indexes (live rows only):

| Name | Columns | Rule |
|---|---|---|
| `playlists_favorites_unique` | `(kind) WHERE kind = 'favorites' AND deleted_at IS NULL` | One Favorites playlist. |
| `playlists_mood_name_unique` | `(name_key) WHERE kind = 'mood' AND deleted_at IS NULL` | One mood per name. |
| `playlists_origin_unique` | `(origin_source_id, origin_locator) WHERE origin_source_id IS NOT NULL AND deleted_at IS NULL` | Importing the same file twice does not duplicate it. |

Plain index `playlists_origin_source` on `(origin_source_id)` serves the foreign key check (a partial index cannot). Mood rows must always set `name_key`: NULLs are distinct, so a NULL bypasses `playlists_mood_name_unique`.

**Saved queues** (`kind = 'queue'`, `saved_queue_store.dart`): a queue the user replaced or cleared, kept automatically as a `playlists` row (`name` is the fixed `Queue`, never shown) with its entries in `playlist_entries` (played order, repeats kept). `recordSavedQueue` runs in one transaction:
1. keeps only ids of tracks that are `present`, `missing` or `remote` (status only, any source); a `remote` row stays even when its plugin was removed (the player answers `sourceRemoved` on restore), like in a playlist (an id the GC already removed drops out silently);
2. skips fewer than 2 tracks;
3. with shuffle on the caller also passes `userOrderIds` (the order before shuffling), filtered the same way; it is used only when it has as many ids as the play order (otherwise ignored);
4. moves a saved queue to the front, keeping its stored entries, when one of the (at most 20) queue rows holds the same playable ids in the play order or in the user order, so replaying a saved queue shuffled never makes a near copy. Only playable tracks (`present`, `remote`) count, on both sides (stored entries and incoming ids): a stored `missing` track, or one that went `hidden` after the save, does not stop the match, and a queue replayed without its missing tracks still finds its row. With fewer than two playable ids left in the incoming queue, the full saveable ids (playable + `missing`) are compared against every stored entry instead, so such a queue still touches its row. Saving still keeps `missing` rows. Several match: the newest, `saved_at DESC, id DESC`; candidates are prefiltered by playable entry count, then the ordered ids are compared as one JSON array;
5. else inserts and prunes to the newest 20 (`savedQueueLimit`).

`saved_at = MAX(now, newest saved_at + 1)`, so a clock that stepped back cannot prune the row just written. The entries are ordinary rows and `track_id` is `RESTRICT`, so a saved queue keeps its `missing` tracks and its online (`remote`) rows out of the orphan GC until it is pruned or deleted (bounded by the limit). Saved queues are per device: **a future sync must skip `kind = 'queue'`**. They are hard-deleted (no tombstone), and every user playlist read filters them out (`kind IS NULL OR 'favorites'`) except `loadDetail` and the M3U export, which read any playlist by uid (see the library doc).

Renaming a mood changes `name` and `name_key` only. Its uid stays. Constants: `PlaylistKind` (`favorites`, `mood`, `queue`), `SavedItemKind` (`album`, `artist`, `playlist_remote`). Uids: `favoritesPlaylistUid`, `favoriteEntryUid(playlistUid, trackUid)`, `savedItemUid(sourceUid, kind, remoteId)` in `row_uids.dart`.

#### playlist_entries

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `id` | INTEGER | PK | autoincrement | |
| `uid` | TEXT | NOT NULL | | UNIQUE. Favorites: `fav:` + hash. Others: ULID, so one track can repeat. |
| `playlist_id` | INTEGER | NOT NULL | | FK `playlists.id` CASCADE. |
| `track_id` | INTEGER | NOT NULL | | FK `tracks.id` RESTRICT. |
| `sort_key` | TEXT | NOT NULL | | Fractional key in base62, compared with SQLite's default binary text order. Read with `ORDER BY sort_key, uid`. |
| `added_at` | INTEGER | NOT NULL | | |
| `updated_at` | INTEGER | NOT NULL | | |
| `deleted_at` | INTEGER | NULL | | Tombstone. |

Indexes: `playlist_entries_order` on `(playlist_id, deleted_at, sort_key, uid, track_id)`; `playlist_entries_track` on `(track_id, deleted_at, playlist_id)`.

#### saved_items

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `id` | INTEGER | PK | autoincrement | |
| `uid` | TEXT | NOT NULL | | UNIQUE. `saved:` + hash(source uid, kind, remote id). |
| `kind` | TEXT | NOT NULL | | `SavedItemKind`: `album`, `artist`, `playlist_remote`. No CHECK. |
| `source_id` | INTEGER | NOT NULL | | FK `sources.id` RESTRICT. |
| `remote_id` | TEXT | NOT NULL | | Identifier on the source. |
| `snapshot_json` | TEXT | NOT NULL | | Last seen remote data. |
| `saved_at` | INTEGER | NOT NULL | | |
| `updated_at` | INTEGER | NOT NULL | | |
| `deleted_at` | INTEGER | NULL | | Tombstone. |

Index `saved_items_lookup` on `(source_id, kind, remote_id)`, not unique.

### extension: Coded before schema v1 foundation

Owner: public database. File: `tables/extension_tables.dart`. Sync: per device (schema bookkeeping).

| Table | Columns | Notes |
|---|---|---|
| `extension_schema` | `extension_id` TEXT PK, `version` INTEGER NOT NULL | Each extension records its own table version here and migrates by hand. |

### plugins: Coded with the plugin store

Owner: plugins (`tables/plugin_tables.dart`; the table file knows no plugin types, so `kind` and `origin` are raw strings). Sync: per device for now, but built for a later sync: ids derive from the install source, remove is a tombstone, consent and config are in the rows. No `uid` column (the sync plan adds what it needs). Typed access: `plugins/data/store/` (`PluginRows`, `PluginRepoRows`, `PluginConfigStore`); package files live under `dataDir/plugins/<install_id>/`.

**plugin_repos**: repositories the user added.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `id` | INTEGER | PK | | Autoincrement. |
| `url` | TEXT | NOT NULL | | UNIQUE. The canonical address (`canonicalRepoUrl`). |
| `name` | TEXT | NOT NULL | | |
| `catalog_json` | TEXT | NULL | | Last good catalog as normalized JSON with every reference absolute (the plugin store writes the parsed catalog back, not the received bytes), at most 1 MiB (checked by `PluginRepoRows`). A failed refresh keeps it. |
| `refreshed_at` | INTEGER | NULL | | Last successful fetch. |
| `last_attempt_at` | INTEGER | NULL | | |
| `last_error` | TEXT | NULL | | Kind of the last failure, not a message; NULL after a success. |
| `added_at` | INTEGER | NOT NULL | | |
| `address_class` | TEXT | NOT NULL | | `CHECK (address_class IN ('public', 'local'))`. Address class of the catalog as the fetcher reported it at add or the last refresh; package and icon fetches from this catalog are judged with it. Only an exact `local` reads as local; any other stored value reads as public, the strict class. |

Removing a repository deletes only its row; plugins keep their own `repo_url` and `repo_slug` and stop getting updates.

**plugins**: installed and removed plugins.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `install_id` | TEXT | PK | | `plugin-` + 32 hex (128 bits): repository install `stableHashHex(['repo', url, slug], 32)`, file and link install `stableHashHex(['file', name, author ?? ''], 32)`. The id is not a trust boundary: an update comes only from the install source of the row. |
| `kind` | TEXT | NOT NULL | | Plugin kind wire name, no CHECK: a kind from a newer app or a sync is stored and reads as no known kind. `PluginKindValues` (raw strings: `database` imports no plugin code) lists the names the app writes; a test compares it with the `PluginKind` wire names. A CHECK would make a later removal a table rebuild (`plugin_data` has a FK into `plugins`). |
| `name` | TEXT | NOT NULL | | |
| `author` | TEXT | NULL | | |
| `version` | INTEGER | NOT NULL | | |
| `api_version` | INTEGER | NOT NULL | | |
| `manifest_json` | TEXT | NOT NULL | | The original `plugin.json` text, at most 64 KiB; parsed on read and memoized per `(install_id, updated_at)`. Unknown fields survive. |
| `package_dir` | TEXT | NULL | | `v<version>-<epochMs>` under `plugins/<install_id>/`. NULL for a tombstone and for a row waiting for its package. |
| `package_sha256` | TEXT | NOT NULL | | Lower-case hex SHA-256 of the zip; a repair of the same version must match it. |
| `origin` | TEXT | NOT NULL | | `CHECK (origin IN ('repo', 'file', 'link'))`. |
| `repo_url`, `repo_slug` | TEXT | NULL | | Set exactly for `origin = 'repo'`. |
| `origin_label` | TEXT | NULL | | File name, or the link (the re-download source). NULL for `repo`. |
| `consented_hosts_json` | TEXT | NOT NULL | | JSON array of the hosts the user agreed to at install / update. A package needing a host outside it needs a new review. |
| `installed_at` | INTEGER | NOT NULL | | Reset by a revive. |
| `updated_at` | INTEGER | NOT NULL | | `MAX(now, updated_at + 1)` on every package switch, remove and revive, so it only grows. |
| `removed_at` | INTEGER | NULL | | Tombstone. Live = `removed_at IS NULL`. |

Constraints `plugins_origin_repo` (`origin = 'repo'` exactly when `repo_url` and `repo_slug` are both set; otherwise both are NULL) and `plugins_origin_link` (a link install has its link). Unique index `plugins_repo_entry` on `(repo_url, repo_slug)`: one row per repository entry (non-repository rows have both NULL, and NULLs never collide). No other indexes besides the primary key.

**plugin_data**: the user's config, plain text (no secret store).

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `install_id` | TEXT | PK, FK | | `plugins.install_id` RESTRICT. |
| `config_json` | TEXT | NOT NULL | `'{}'` | Field key to value, at most 64 KiB (`PluginConfigStore` returns `tooLarge`). |
| `custom_choices_json` | TEXT | NOT NULL | `'{}'` | Field key to `[{value, subtitle?}]`, the choices the user added to a `custom` select, at most 64 KiB. Never read by a script. |
| `storage_json` | TEXT | NOT NULL | `''` | The map the plugin's scripts keep between runs: a JSON object of strings, `''` = nothing stored. Size quota (64 KiB) enforced by the runtime. Never synced; it is part of the Android auto-backup with the database. |
| `storage_rev` | INTEGER | NOT NULL | `0` | Counts the user's clears. A run's write-back is one guarded `UPDATE` that holds only while `storage_rev` is the value read at the run's start and the live `plugins` row still has the `updated_at` read then; a clear (`storage_json = ''`, `storage_rev + 1`) therefore wins over a run that began earlier. |

The storage is kept when the plugin is updated or repaired (the row is not touched by `switchPackage`) and deleted with the row on remove; a revive starts with empty storage.

**Tombstone.** A plugin row is never deleted. Remove, in one transaction, deletes the `plugin_data` row, sets `removed_at` and clears `package_dir`; the package folder is deleted after the commit (a failure is left to the sweep). Installing the same id again revives the row: `removed_at` cleared, new source and package columns, new consented hosts, `installed_at` = now, an empty `plugin_data` row. `PluginRows.installOrRevive` leaves a live row alone. `lyrics_source_prefs` of the first spec is not a table of this group: source order and enabled flags belong to the modules that consume plugins.

The schema is still v1 and changed in place; the schema guard runs in every build, so an older dev database is refused at startup. Until the first release this holds in every build mode: delete `hilody.db`, `hilody.db-wal` and `hilody.db-shm` together (phone: `pm clear`, Linux: isolated XDG dirs).

### ai: Coded with the AI chat foundation

Owner: the AI chat engine (`tables/ai_tables.dart`). Per device, no `uid`, no foreign key into `tracks` (message parts carry `{trackId, title, artist, album?}` snapshots) and none into `plugins` (`install_id` is plain text, so removing a plugin never blocks or deletes a chat). Times are epoch ms. No length CHECKs and no SQL CHECK on the value sets: Dart validates them (`AiPermissionValues`, `AiMessageRoleValues`, `AiMessageStateValues`) and the engine's store enforces the size caps.

**ai_conversations**

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `id` | INTEGER | PK | autoincrement | |
| `title` | TEXT | NOT NULL | | |
| `title_auto` | INTEGER (bool) | NOT NULL | `1` | 1 while the app may replace the title; 0 after the user renamed it. |
| `install_id` | TEXT | NULL | | Plugin the chat is bound to. Not a foreign key. |
| `install_generation` | INTEGER | NULL | | `plugins.installed_at` at bind time; tells a reinstalled plugin from the bound one. |
| `model` | TEXT | NULL | | |
| `permission` | TEXT | NOT NULL | | `readOnly`, `ask` or `auto`. |
| `created_at`, `updated_at`, `last_message_at` | INTEGER | NOT NULL | | |

Index `ai_conversations_last_message (last_message_at)`.

**ai_messages**

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `id` | INTEGER | PK | autoincrement | |
| `conversation_id` | INTEGER | NOT NULL, FK | | `ai_conversations.id` CASCADE. |
| `seq` | INTEGER | NOT NULL | | Order inside the conversation. |
| `role` | TEXT | NOT NULL | | `user`, `assistant`, `tool` or `event`. |
| `parts_json` | TEXT | NOT NULL | | |
| `live_text` | TEXT | NULL | | Text streamed so far, flushed apart from `parts_json`. At most 256 KiB (store). |
| `provider_json` | TEXT | NULL | | Kept for the whole conversation; at most 256 KiB per message and 4 MiB per conversation (store). |
| `install_id`, `plugin_version`, `install_generation`, `model` | TEXT / INTEGER | NULL | | What produced the message. |
| `state` | TEXT | NOT NULL | | `complete`, `streaming`, `stopped`, `error`, `pending`, `allowed`, `running`, `done`, `skipped` or `unknown`. |
| `error_json` | TEXT | NULL | | Only `{code, kind, retryAfterSec?}`, never provider text. |
| `usage_json` | TEXT | NULL | | |
| `created_at` | INTEGER | NOT NULL | | |

Unique index `ai_messages_conversation_seq (conversation_id, seq)`; its first column also serves the foreign key. Deleting a conversation is a hard `DELETE` and cascades its messages.

## Spec-only groups

Each group below is added by its owning module before the first release. The schema version stays 1. Column types and nullability are proposed here; the module's change confirms them. Where a group names only its keys, the module sets the other columns.

### library: Spec only, added by library before first release

**track_merges** (synced). Columns: `uid` TEXT NOT NULL UNIQUE (ULID); `from_track_uid` TEXT NOT NULL; `to_track_uid` TEXT NOT NULL; `at` INTEGER NOT NULL; `moved_row_ids_json` TEXT NOT NULL; `undone_at` INTEGER NULL; `updated_at` INTEGER NOT NULL; `deleted_at` INTEGER NULL. No foreign key (it holds uids). A merge repoints the child rows to the target track and sets the source row to `hidden`.

**Spec-only tracks columns** are listed under `tracks`.

### lyrics_pins: Coded with online lyrics

Owner: lyrics (`tables/lyrics_tables.dart`). Sync: synced by `uid` (not wired yet). The copy of a track's lyrics the user kept ("Bản đã giữ"); one per track. Owned child of `tracks` (joins `trackOwnedChildTables`): it is deleted with the track, so a file the scanner loses and the GC collects loses its copy too (a rescan makes a new track that looks lyrics up again).

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `track_id` | INTEGER | PK, FK | | `tracks.id` RESTRICT. |
| `uid` | TEXT | NOT NULL | | UNIQUE. `pin:` + hash(track uid), computed when the copy is first kept and never changed. |
| `provider_id` | TEXT | NOT NULL | | The lyrics plugin's install id. No foreign key: the copy survives removing the plugin. |
| `provider_name` | TEXT | NOT NULL | | The plugin's name when the copy was kept, shown after the plugin is gone. |
| `remote_id` | TEXT | NOT NULL | | The result id inside the plugin. |
| `synced_text`, `plain_text` | TEXT | NULL | | At most 1 MiB each (checked by the store). |
| `instrumental` | INTEGER | NOT NULL | 0 | |
| `remote_duration_ms` | INTEGER | NULL | | The duration the result declared. |
| `pinned_at`, `updated_at` | INTEGER | NOT NULL | | Epoch ms. Keeping again replaces the copy and keeps `uid` and `pinned_at`. |

`CHECK (synced_text IS NOT NULL OR plain_text IS NOT NULL OR instrumental = 1)`. Written through `lyrics/data/online/pin_store.dart`.

### lyrics_rejects: Coded with online lyrics

Owner: lyrics. Sync: device-local for now. "Không đúng bài": results of a plugin the user refused for one track. Owned child of `tracks`.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `track_id` | INTEGER | PK, FK | | `tracks.id` RESTRICT. |
| `provider_id`, `remote_id` | TEXT | PK | | Primary key `(track_id, provider_id, remote_id)`. |
| `content_hash` | TEXT | NULL | | Hash of the refused words (timestamps ignored), so the same text under another id is refused too. |
| `rejected_at` | INTEGER | NOT NULL | | Epoch ms; a repeat refreshes it. |

Written through `lyrics/data/online/reject_store.dart`.

Both stores write with `INSERT ... SELECT ... FROM tracks WHERE id = ?`: a write for a track that no longer exists (collected while a lookup ran) writes nothing and returns `StoreResult.notStored`; it never throws.

### lyrics: Spec only, added by lyrics before first release

Per-song translation note and per-song translation service stay Pro (spec in `hilody-pro`); the per-track target language is public, see `track_translation_prefs`.

**lyrics_search** (derived). FTS5 table, contentless (`contentless_delete = 1`), with stale triggers. Invariant: `tracks.lyrics_version = 0` means the track has no tokens in `lyrics_search`. The stale triggers set `lyrics_version` back to 0 when the audio `revision`, the sidecar `lrc_revision` or the pin changes. This depends on the scanner's `lyrics_version` column (see `tracks`).

### lyrics_translations: Coded with lyrics translation

Owner: lyrics (`tables/lyrics_translation_tables.dart`). Sync: cache (safe to drop at any time). One row per lyrics text, translate plugin and target language. No foreign key and no uid: the row survives removing the plugin and collecting the track; `install_id` is a plugin install id only by convention.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `content_hash` | TEXT | PK | | Hash of the source lines (`lyricsContentHash`), not a track id. |
| `install_id` | TEXT | PK | | The translate plugin's install id. |
| `target_lang` | TEXT | PK | | `CHECK (length(target_lang) BETWEEN 2 AND 7)`. Only the shape is checked: the code list lives in the plugins module (`translationLanguageCodes`) and `database/` may not import it. |
| `source_lang` | TEXT | NULL | | Dominant source language the plugin saw. |
| `lines_json` | TEXT | NOT NULL | | JSON object, source line to translation. `CHECK (length(lines_json) <= 2097152)`: the cap counts characters, not bytes (CJK or Vietnamese rows can take more on disk). |
| `settings_json` | TEXT | NOT NULL | | `{pluginVersion, model, style, instructionHash}` of the run. |
| `complete` | INTEGER | NOT NULL | 0 | `CHECK (complete IN (0, 1))`. Chunks merge into `lines_json` with `complete = 0`; only a complete row is reused. |
| `created_at` | INTEGER | NOT NULL | | Epoch ms, set when the row is created. |

Index `lyrics_translations_lookup (content_hash, target_lang, created_at)`. Written through `lyrics/data/translation/translation_cache_store.dart`: `mergeChunk` merges in one transaction, `markComplete` finishes the row, `replace` swaps the whole row after a forced re-run. `newestOther` reads the newest `complete = 1` row of another plugin that is still installed (`plugins.removed_at IS NULL`) and of kind `translate` or `ai-translate`, so a removed plugin's copy is never offered.

### track_translation_prefs: Coded with lyrics translation

Owner: lyrics. Sync: device-local for now. The translation language the user picked for one track; no row = the global target applies. Owned child of `tracks` (joins `trackOwnedChildTables`): deleted with the track.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `track_id` | INTEGER | PK, FK | | `tracks.id` RESTRICT. |
| `target_lang` | TEXT | NULL | | Same shape check as `lyrics_translations.target_lang`; `TranslationPrefsStore` refuses codes outside `translationLanguageCodes` and deletes the row for "no choice". |
| `updated_at` | INTEGER | NOT NULL | | Epoch ms. |

### online_lyrics: Coded with online lyrics

Owner: lyrics. Sync: cache (safe to drop at any time). One row per song key and lyrics plugin; no foreign key, so it needs neither a track nor a plugin row.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `cache_key` | TEXT | PK | | sha256 hex of `v1\|folded primary artist\|normalised title\|folded album\|rounded seconds` (`onlineLyricsCacheKey`). |
| `provider_id` | TEXT | PK | | The plugin's install id. |
| `status` | TEXT | NOT NULL | | `CHECK (status IN ('found', 'not_found'))`. |
| `remote_id` | TEXT | NULL | | Null for `not_found`. |
| `synced_text`, `plain_text` | TEXT | NULL | | At most 1 MiB each. |
| `instrumental` | INTEGER | NOT NULL | 0 | |
| `remote_duration_ms` | INTEGER | NULL | | |
| `fetched_at` | INTEGER | NOT NULL | | Epoch ms. |

Decision: the key is not `tracks.song_key`. `song_key` has no album and no duration, so a live take with the same title and artist would reuse the studio lyrics; the cache key has both. A found row never expires; a `not_found` row is trusted for 14 days (`notFoundTtl`), and a song counts as not found only when every enabled plugin has a fresh `not_found` row. A failed lookup is never cached. `OnlineCacheStore` also deletes by plugin ("Xoá lời đã lưu") and counts rows and UTF-8 bytes per plugin for the plugin page.

### Pro: Spec only, added by hilody-pro before first release

Per-song translation note and service, and smart playlists. Their spec lives in `hilody-pro`. They are versioned in `extension_schema`, and any foreign key into `tracks` is `RESTRICT`. See [Pro contract](#pro-contract).

## Helpers

Dart API of the coded groups. `lib/src/database/database.dart` is the barrel; the pure id and order helpers live in `lib/src/foundation/` and are imported from there.

| Area | Names |
|---|---|
| Constants | `TrackStatus`, `SourceKind`, `PlaylistKind` (`favorites`, `mood`), `SavedItemKind`, `favoritesPlaylistUid`, `missingGraceMs`, `hiddenGraceMs`, `remoteGraceMs`, `trackOwnedChildTables`, and the column sets `trackIdentityColumns`, `trackSnapshotColumns`, `trackScanColumns`, `trackUserColumns`, `trackLifecycleColumns` |
| connection | `configureConnection(CommonDatabase)`, `AppDatabase.file(File)`, `AppDatabase.openedConnection()`, `AppDatabase.sharedConnection` |
| uids | `sourceUidForRemote(kind, account, root)` (rejects userinfo and query), `remoteSourceIdentity(db, kind, account, root)`, `libraryFolderUid(sourceUid, folderKey)`, `trackUid(sourceUid, locator)`, `excludedFolderUid(sourceUid, folderKey)`, `favoriteEntryUid(playlistUid, trackUid)`, `savedItemUid(sourceUid, kind, remoteId)` |
| ids and order (pure, `lib/src/foundation/`) | `stableHashHex(parts, length)`, `stableUid(prefix, parts)`, `newUlid({nowMs, random})`, `isUlid`, `generateKeyBetween(a, b)`, `generateNKeysBetween(a, b, n)` |
| writes | `upsertTrackSnapshot(db, tracks, companion)`, `upsertTrackSnapshots(db, tracks, companions)` (batched twin, import `track_snapshot_batch.dart` directly, not in the barrel: one source, multi-row statements under 999 variables, same rules, ids in input order), `insertOrRevive(db, table, row, now:, reviveColumns:)` |
| folders | `folderLocatorRange(folderKey)`, `applyFolderExclusion(db, {sourceId, folderKey, displayPath, now})`, `removeFolderExclusion(db, {sourceId, folderKey, now})`, `excludedFolderKeys(db, sourceId)` |
| scanner writes | `markTracksMissing(db, trackIds, now)`, `replaceTrackArtists(db, trackId, artists)`, `upsertTrackDetails(db, companion)`, `upsertCoverColors(db, {...})`, `coverColorsFor(db, coverKey)` (decoded `({seed, colors, version})?`, null for a missing or malformed row; an upsert with an older `version` is ignored) |
| custom covers | `setCustomCover(db, kind, itemKey, coverKey)` (returns the replaced key), `clearCustomCover(db, kind, itemKey)` (returns the removed key), `customCoverKey(db, kind, itemKey)`, `watchCustomCoverKey(appDb, kind, itemKey)`, `referencedCustomCoverKeys(db)`, `isCustomCoverKeyReferenced(db, coverKey)`; `CustomCoverKind` |
| queue | `readQueue(db, {shuffled})`, `replaceQueue(db, trackIds, now)` |
| source lifecycle | `removeSource(db, sourceId, now)`, `setMountEnabled(db, sourceId, enabled, now)`, `reviveSource(db, sourceId, now, {name, account, configJson, credentialRef})`, `unhideTracks(db, sourceId, now, {locatorFrom, locatorTo})` |
| play stats | `runPlayStatsBulk(db, write)` |
| reads | `visibleTrackWhere(alias, {useIndex})`, `localFileWhere(alias)`, `isVisibleTrack(tracks)`, `applyDuplicateHiding(db, {enabled, rules})` (`track_duplicates.dart`), `ftsPrefixQuery(input)` (null for empty input) |
| maintenance | `collectOrphanTracks(db, now:)`; `verifyDevSchema`, `dumpSchema` (`schema_guard.dart`, not exported) |

Database helpers live in `lib/src/database/`. `database.dart` exports the tables (`Sources`, `SourceMounts`, `ExcludedFolders`, `Tracks`, `TrackDetails`, `TrackArtists`, `TrackLyricsChoices`, `CoverColors`, `CustomCovers`, `PlayLog`, `PlayStats`, `QueueEntries`, `Playlists`, `PlaylistEntries`, `SavedItems`, `ExtensionSchema`) and the helpers above. It does not export the `play_stats_ctl` type (the generated `playStatsCtl` getter on `AppDatabase` is internal) and exports only `runPlayStatsBulk` from the bulk file.

Contract for every database helper:

- It takes a `DatabaseConnectionUser`, plus the table instance of that same database where a typed statement needs one. So it can run inside a transaction of any database that shares the connection.
- It notifies streams by table name.

Folder, scanner and queue helpers:

- **Folder range.** `folderLocatorRange('a')` is `('a/', 'a0')`: `locator >= 'a/' AND locator < 'a0'` holds exactly the files under `a`. `'/'` is 0x2F and `'0'` is 0x30, so `a b/x`, `a.b/x`, `a-b/x` and `a0` are outside. The root `''` has no bound (null). Path-based sources only; a key with a leading or trailing slash throws `ArgumentError`.
- **Exclusion.** `applyFolderExclusion` inserts or revives the `excluded_folders` row (uid `excludedFolderUid`, built from the source uid read in the same transaction) and hides the `present` and `missing` rows in the range, in one transaction; it throws `StateError` for a removed source. `removeFolderExclusion` tombstones it and turns `hidden` rows of the range into `missing` (`missing_since = now`) except rows another live exclusion of the source still covers, and none at all while the source is removed or its mount is disabled; it resets the mount's scan cursor. Both notify `tracks`, `excluded_folders` and `source_mounts`. `excludedFolderKeys` lists the live keys.
- **`markTracksMissing`** changes only `present` rows (`hidden`, `remote` and already `missing` rows keep their state), 500 ids per statement, one transaction; the caller decides reachability.
- **`replaceTrackArtists`** keeps the first of repeated keys and numbers `position` from 0 without gaps. **`upsertTrackDetails`** is `ON CONFLICT (track_id) DO UPDATE` over the scanner columns present in the companion.
- **`replaceQueue`** deletes the queue and inserts the ids with `generateNKeysBetween` keys, 500 rows per insert, in one transaction. **`readQueue(shuffled: true)`** orders by `shuffle_key IS NULL, shuffle_key, sort_key, id` and never drops a row. Rule: while shuffle is on, every entry has a `shuffle_key`; rows without one sort after, in user order. `replaceQueue(..., shuffleOrder:)` takes a permutation of the indexes of `trackIds` and writes the shuffle keys in that order (invalid permutation: `ArgumentError`, nothing written). Richer queue edits are written by playback against the table.
- **Empty album.** The scanner stores an empty album as NULL in `album_title_key` and `album_artist_key`.
