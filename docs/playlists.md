# Playlists, favorites, saved queues, and M3U

Read this when working on user playlists, Favorites, saved queues, or M3U
import/export. Scope: `lib/src/library/{domain,data,state,ui}/{playlists,saved_queues,m3u}/`,
Favorites (`favorites_repository.dart`, `favorite_entries.dart`), and
`lib/src/storage/{domain,data}/m3u/`. Related: [library.md](library.md),
[library-scan.md](library-scan.md), [playback.md](playback.md),
[platform.md](platform.md), and `docs/database.md`.

## Data model and store invariants

User playlists, Favorites, saved queues, and mood playlists share `playlists`
and `playlist_entries` (schema and triggers: `docs/database.md`).

- **Writable boundary (`playlist_sql.dart`):** `writablePlaylistPredicate`
  (`deleted_at IS NULL AND (kind IS NULL OR kind = 'favorites')`) gates every
  UI/AI write and `summarySql`. `queue` and `mood` rows count as gone for
  playlist writes. Callers inserting `kind = 'mood'` must set `name_key`: the
  partial unique index `playlists_mood_name_unique` treats NULLs as distinct,
  so a NULL silently bypasses it.
- **Store atomicity & watching (`playlist_repository.dart`):** every
  `PlaylistStore` write is one transaction; `watchSummaries` and `watchPlaylist`
  use `throttledQuery`.
- **Ordering and timestamps:**
  - `playlist_entries` (`sort_key`) uses fractional keys (`generateKeyBetween`).
    `moveEntryWrite` (`playlist_entry_writes.dart`) places the new key between
    `after` and the next key across **all rows (tombstones included)** so moves
    never collide with pending undo tombstones.
  - `touchPlaylist` sets `updated_at = MAX(now, updated_at + 1)` after real
    changes only, keeping writes strictly ordered within the same ms or across
    clock steps. `PlaylistUpdate` and `PlaylistMove` keep `unchanged` and
    `gone` distinct.
- **Tombstones, undo, and GC:** entry removals set `deleted_at = now` and
  return `PlaylistRemoval`. Uncommitted tombstones older than
  `removedEntryGraceMs` (1 h) purge via `purgeRemovedPlaylistEntries` inside
  `runTrackGc` ([library-scan.md](library-scan.md)) so they never pin orphan
  tracks forever.
- **Bundled SQLite >= 3.44 (`playlist_reads.dart`):** `playlistStatsSql` uses
  `json_group_array(... ORDER BY ...)` (SQLite 3.44+). Never switch from
  bundled `sqlite3` to system SQLite (Android 11-13 ship 3.32).
- **AI integer-id resolution (`playlist_id_lookups.dart`):** AI tools use
  integer ids, not ULIDs. Favorites is always id `0` (`favoritesPlaylistId`,
  resolved before SQL; real row id never exposed). `resolvePlaylistIdsQuery`
  and `listWritableQuery` apply `writablePlaylistPredicate`.
  `resolveEntryIdsQuery` maps live entries of that playlist only and skips
  `dup_hidden = 1` entries in Favorites.
- **Favorites (`favorites_repository.dart`, `favorite_entries.dart`,
  `playlist_reads.dart`):** backed by `PlaylistUids.favorites`
  (`kind = 'favorites'`). `FavoritesRepository` watches all favorite `TrackId`s
  in one query and chunks writes in 500-id batches. Favorites filters
  `t.dup_hidden = 0` in counts, durations, cover candidates, and detail entries
  (regular playlists keep duplicate-hidden copies). Favorites has no custom
  cover; its automatic mosaic takes the 4 most recently added distinct albums
  (`added_at` descending) and page tint uses the first key (`watchCoverTint`).

## Write gate, edit mode, and Add to playlist

- **Page write gate (`playlist_page_controller.dart`):**
  `PlaylistPageController` serialises edits (`move`, `remove`,
  `removeDuplicates`, `removeUnavailable`, `undo`) per playlist uid:
  1. Applies an optimistic overlay synchronously before the first `await`.
  2. Holds `playlistDetailProvider(uid)` stream emissions while busy.
  3. On failure, cancels queued edits behind it and re-reads stored state once.
  4. When settling, ignores stored snapshots older by `updatedAt` so a
     pre-write load never brings back stale order.
  5. Disposing or rebuilding while busy keeps queued writes running to
     completion; only UI state updates stop after dispose.
- **Removal toasts (`playlist_removal_toasts.dart`):** `PlaylistRemovalHolder`
  tracks pending receipts, commits on toast close or dispose, and routes undo
  through the controller. Deleting a playlist navigates away before
  `deletePlaylist` so the page never flashes "not found".
- **Add to playlist (`lib/src/library/ui/add_to_playlist/`):** captures target
  ids once; Favorites always skips existing tracks (never prompts). On write
  timeout, UI warns the write may still commit (Drift cannot cancel).
- **Per-playlist sort (`playlist_prefs_providers.dart`):** setting key
  `library.playlist_track_sorts` (`playlistTrackSortsProvider` /
  `playlistTrackSortProvider`) maps `{uid: SortOrder}` for non-default sorts
  (default = playlist order; corrupt entries drop silently; delete calls
  `forget(uid)`).

## Saved queues

Saved queues (`kind = 'queue'`) are written by `SavedQueueRecorder` when a
non-empty queue is replaced or cleared ([playback.md](playback.md)), mounted at
`/playlists/queues` and `/playlists/queues/:uid` (`savedQueuesNavItem`,
`LibraryLocations.savedQueues`/`savedQueue`, static routes before `:uid`).

- **Store (`saved_queue_repository.dart`):** `watchSavedQueues` and
  `watchSavedQueue` use `throttledQuery`. `savedAt`, `contextKind`,
  `contextRef`, and `contextLabel` apply only to saved queues.
- **Isolation:** `summarySql` and `writablePlaylistPredicate` exclude queues;
  `loadDetail`/`loadPlaylist` read them for M3U export (callers excluding
  queues check `summary.savedQueue`).
- **Actions, play, and delete (`saved_queue_play.dart`,
  `saved_queue_actions.dart`, `saved_queue_writes.dart`):** saved-queue actions
  read the queue when chosen, never from the menu snapshot. Playing calls
  `touch(uid)` (`saved_queue_play.dart`) first so saving the replaced queue
  cannot evict it. `deleteSavedQueueRow` and `removeMissingSavedQueueEntries`
  hard-delete (`kind = 'queue'`, no tombstones; not synced). Deleting navigates
  to `/playlists/queues` first.
- **Live queue row (`live_queue_row.dart`):** above the list and the empty
  message while a track is loaded; a tap calls `LiveQueueScope`, which
  `AppShell` provides (desktop: right panel; mobile: the player's queue stage).
  From 150 % text a title that does not fit takes two lines and the song moves
  to the third (`KMediaCard.titleWraps`).

## M3U import and export

Layer split:

- `lib/src/storage/domain/m3u/`: pure Dart parser/writer/path helpers with
  caps (`m3uMaxBytes` 16 MiB, `m3uMaxLineBytes` 4096, `m3uMaxPathLines` 50000,
  `m3uNameMaxLength` 100 graphemes).
- `lib/src/storage/data/m3u/`: `readM3u` (`parseM3u` in a worker isolate) and
  `resolveM3uLines` (canonicalises paths, stats audio files only, handles iOS
  `relocateIosDocument`).
- `lib/src/library/data/m3u/`: `M3uImportService`, `M3uExportService`,
  `matchM3uLines`, `catalogIndexCheck`, `m3u_scan_rules.dart`.
- `lib/src/library/state/m3u/` & `ui/m3u/`: `M3uImportProgress` and UI flows.

### Import invariants

- **Document access:** uses `DocumentPicker` ([platform.md](platform.md)). On
  Android SAF, `localPath` is set only when the provider resolves to a local
  path; on iOS, external M3U files resolve relative paths against `Documents`
  with `clampToBase`.
- **Scan-rule parity (`m3u_scan_rules.dart`):** lines scanners skip
  (`isSkippedFolderName`, dot-files, `<volume>/Android/**` on Android) are
  ignored so dead placeholders are never created. Creating placeholders
  triggers a quiet `rescan`.
- **Android index check (`m3u_index_check.dart`):** because Android scans
  MediaStore only, `catalogIndexCheck` lists parent directories via
  `LocalAudioCatalog.listAudio` (`skipShorterThanMs: 0`, skipping volume roots,
  20 s `m3uIndexCheckBudget`) without triggering a media scan. Files MediaStore
  hides (`M3uIndexState.unseen`) or flags too short (`short`) get no
  placeholder; timeouts/errors leave paths unknown and fall back safely.

### Export invariants

- `M3uExportService` handles `exportPlaylist` (playlists, Favorites, saved
  queues) and `exportTracks` (History, Most played).
- Only regular playlists offer relative paths (`Documents` on iOS, target
  directory elsewhere); Favorites, saved queues, History, and Most played export
  absolute paths only.
- Rows without a local file (remote, CUE) or unrepresentable paths count as
  `skipped`. Any failure discards a created `SaveTarget` via
  `DocumentPicker.discard`.

## Playlist menus

Cards and pages offer Play and Shuffle. Only cards offer Go to. Page menus
use the same available songs and sort as the page buttons, ignoring the filter.
Cards play in saved order. Edit and Ask AI stay visible when available.
Delete stays last and asks for confirmation. Favorites keeps Save as playlist
visible and disables the header heart. Up to five rows stay on the main page,
including cleanup actions. Unsupported exports are hidden.

Saved queues offer Play, Append and Playlist as tiles. Each reads the saved
queue again on tap. The header heart only adds to Favorites, even when all
songs already belong to Favorites.
