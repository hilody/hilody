# Library

Read this when working on library keys, browse lists, detail pages, menus,
play-request ordering, membership/exclusions, listening history, or Home data
reads. Scope: `lib/src/media/domain/` keys/playability and `lib/src/library/`
(browse, membership, menus, info, selection, history, Home reads, search).
Related: [playlists.md](playlists.md), [library-scan.md](library-scan.md),
[shell-and-navigation.md](shell-and-navigation.md), [playback.md](playback.md),
[design-system.md](design-system.md), [platform.md](platform.md),
`docs/database.md`, and `docs/cloud.md`.

## Module map and boundaries

`lib/src/library/` depends on `playback`, `storage`, `media`, `database`,
`extension`, and `platform`. Higher modules (`lyrics`, `online`, `ai`) plug
into library menus and song info via provider seams wired in `lib/hilody.dart`.
Home UI, First run UI, and `/search` (`lib/src/screens/ui/search_page.dart`)
live in [shell-and-navigation.md](shell-and-navigation.md); playlists/M3U/saved
queues in [playlists.md](playlists.md); scanning in
[library-scan.md](library-scan.md); cloud sync/browse in `docs/cloud.md` (cloud
browse UI is not wired yet).

## Keys and stored-column rule

Canonical key functions live in `lib/src/media/domain/library_keys.dart`
(`libraryKeysVersion` = `3`). Bumping it re-keys tracks on the next scan.

| Function | Rule |
|---|---|
| `groupKey` | Strips invisible chars, control chars -> space, NFC, lowercase, trim, collapse whitespace; **keeps accents**. |
| `searchForm` / `sortForm` | `foldDiacritics(groupKey(text))`; keeps leading `the`/`a` and digits. |
| `songKey` | 16-hex `stableHashHex` of `[groupKey(title), groupKey(firstArtist)]`. |
| `languageKey` | Maps ISO 639-1 and ISO 639-2/B (`languageCodeTable`) to lowercase ISO 639-3; `und`/`zxx`/`mul`/empty/invalid -> `null`. |
| `albumKeyFor` | Returns `AlbumKey(artistKey, titleKey)` or `null` when album is empty; composite segments use `albumKeySeparator` (`\u001F`, joined after `groupKey`). |
| `encodeKey` / `decodeKey` | Unpadded base64url UTF-8 for routes; `AlbumKey.decode` / `ArtistKey.decode` reject non-canonical forms. |

### Album grouping and Various Artists keys

With `byAlbumArtist` true, `albumKeyFor` picks the artist part in order:

1. Explicit `albumArtists`/`albumArtist` (joined by `albumKeySeparator` in tag
   order), unless it is a single VA placeholder. `compilation` never overrides
   an explicit album-artist tag.
2. Single VA placeholder (`isVariousArtistsName`) or no album-artist tag with
   `compilation == true` -> `vaArtistKey(scope)` (`vaAlbumArtistPrefix` =
   `\u001Fva\u001F` + optional `vaAlbumScope(sourceId, dir)` so a literal "VA"
   artist never collides).
3. First non-empty track artist via `groupKey`, else `''`.

`albumTitleKeyWith` appends `\u001Fy<year>` (`byYear`) and `\u001Fm<mbid>`
(MusicBrainz split). Post-scan `albumResolvePass` recomputes final
`album_artist_key`/`album_title_key` from `album_base_artist_key` /
`album_base_title_key` without reading disk ([library-scan.md](library-scan.md)).

### Stored-column rule

Every derived column (`song_key`, `name_key`, `title_sort`, `*_search`,
`album_artist_key`, `album_title_key`, `album_base_*_key`, `language`) comes
**only** from `library_keys.dart` when building rows
(`lib/src/library/data/scan/track_row_builder.dart`). `upsertTrackSnapshot`
(`lib/src/database/track_snapshot.dart`) rejects companions missing a paired
derived column (`title` + `title_search`, `composer` + `composer_search`, album
trio). Readers always use stored columns and never recompute keys. Changing
`groupKey` after release requires migrating `custom_covers` (`item_key`) and
`saved_items`.

## Track identity, playability, and membership

- **`TrackInfo` (`lib/src/media/domain/track_info.dart`):** shared row model
  with `TrackId`, metadata, `TrackAvailability` (`present`, `missing`, `hidden`,
  `remote`), `albumKey`, `remote` (`RemoteTrackInfo`), and cloud fields
  (`cloudSourceUid`, `cloudSourceKind`, `cloudGone`). `coverSeed`
  (`albumKey?.encode() ?? title`) unifies placeholders across surfaces.
  - `loadTrackInfos` (`lib/src/playback/data/track_info_rows.dart`) is the sole
    row mapper. Lists build `TrackInfo` from batch queries (never per-row
    streams); `trackInfoProvider` (`autoDispose`) is for single-item screens
    only.
- **`PlayContext` (`lib/src/media/domain/play_context.dart`):** 13
  `PlayContextKind` values (`songs`, `album`, `artist`, `genre`, `language`,
  `folder`, `favorites`, `selection`, `queue`, `playlist`, `history`,
  `mostPlayed`, `home`). `ref` holds encoded keys or `'<sourceUid>:<folderKey>'`;
  `label` is captured at play time.
- **One playable rule (`lib/src/media/domain/track_playable.dart`):**
  `isPlayableTrack` rejects only `missing` and `hidden` (`remote` rows stay
  queueable; the player skips unavailable ones with a notice and `trackBlockOf`
  in `lib/src/playback/ui/track_block.dart` formats UI state). `PlayableQueue`
  deduplicates tracks at first appearance, dropping unplayable rows.
- **Library membership (`lib/src/library/data/membership/`):**
  - Online rows: `addRemoteWrite` sets `in_library = 1` and `added_at` for new
    members only; `removeRemoteWrite` tombstones entries in writable
    playlists/Favorites, sets `in_library = 0`, bumps `updated_at` (GC grace),
    and returns `RemoteRemoval` (`undoRemoteWrite` restores `added_at` before
    reviving entries; `commitRemoteWrite` finalises tombstones).
  - Local exclusions: `excludeWrite` sets `excluded_at` on non-remote rows,
    returning `Exclusion` (changed ids + timestamp checked by `restoreWrite`).
    `excludeAndSay` (`lib/src/library/ui/membership/exclude_flow.dart`) hides
    immediately (no confirm), removes ids from `librarySelectionProvider`, and
    shows root SnackBar Undo.
  - **Removed songs screen:** `excludedSongsProvider` / `excludedCountProvider`
    (`membership_providers.dart`) list `present` excluded rows via
    `tracks_excluded`. Settings -> Library mounts `RemovedBlock` ->
    `RemovedSongsPage` (`lib/src/screens/settings/ui/library/removed_songs_page.dart`)
    for single or restore-all recovery.
- **Folder exclusions (`folder_exclusion_repository.dart`):** `exclude` calls
  `applyFolderExclusion` (hides matching rows now); `include` calls
  `removeFolderExclusion` and triggers a quiet `rescan` without blocking undo.
  Subtree bounds use `folderLocatorRange` (`[key/, key0)`) so `Live` never
  matches `Live Albums`.

## Browse queries, caching, sections, and search

- **Tabs, sorts, and artist roles:**
  - `LibraryTab` (`songs`, `albums`, `artists`, `genres`, `languages`,
    `folders`) drives mobile sub-tabs (`library.tabs`, `libraryTabsProvider`);
    desktop sidebar always lists all six in default order.
  - Per-list sort/view preferences live in `library.list_views`
    (`libraryListViewsProvider`). Detail pages keep session overrides in
    `detailSortOverridesProvider` / `detailSortProvider`.
  - **Artists tab role switcher:** `artistTabRoleProvider`
    (`library.artist_tab_role`, `ArtistRole`: `artist`, `albumArtist`,
    `composer`) switches between `track_artists`, `track_album_artists`, and
    `track_composers`. Composers open `LibraryLocations.composer(key)`
    (`/library/composers/:composer`).
- **Backpressure (`lib/src/library/data/browse/throttled_query.dart`):**
  browse watchers use `throttledQuery`, never raw Drift `.watch()` (which
  restarts per scan write). Writes only mark dirty; loads never cancel or
  overlap. Cooldown is `clamp(loadDuration, interval, maxRefreshWait)`
  (`browseRefreshInterval` = 1 s, `folderRefreshInterval` = 3 s,
  `maxRefreshWait` = 5 s). Equal results do not re-emit; errors reset equality
  memory.
- **Windowed song rows (`lib/src/library/state/browse/track_window.dart`):**
  `TrackWindow` caches by **`TrackId`** (`pageSize` 100, `maxRows` 1200 LRU,
  `maxReads` 2 concurrent), so `rowAt(i)` is always `ids[i]`'s row or `null`.
  Lists pass the full built range (including cache extent) to `viewport`.
  Metadata-only updates call `invalidate()` on `songRowsRevisionProvider`.
  Unplayable rows are evicted as absent.
- **Atomic ids + sections (`song_sections_query.dart`):** `songListData`
  (`songListDataProvider`) reads ordered ids and fast-scroller sections in
  **one transaction** so scan writes cannot split counts from ids. Headers use
  the exact sort column; disc headers appear only when sorting by track number
  across multiple discs. Fast-scroller tab scope: [design-system.md](design-system.md).
- **Albums & folders:** `albumSummaries` (`album_artist_queries.dart`) supports
  `ownedBy` (`track_album_artists`), `notOwnedBy`, and `featuring`; VA albums
  have no owner rows. Folder trees (`folder_tree.dart`, `folder_rows_query.dart`)
  combine local roots (`LocalFolderRoot`) and live WebDAV `cloudFolderRoots`
  (`remote_library_folders`; `docs/cloud.md`). `compactFoldersProvider`
  (`library.compact_folders`, default `true`) merges single-subfolder chains in
  rows only (Back/header climb real folders).
- **Track search and lookup (`lib/src/library/data/search/`):**
  - `TrackSearchQuery` (`trackSearchProvider`) runs FTS5 `track_search` with
    `ftsPrefixQuery(searchForm(query))` + `visibleTrackWhere`, ranked by
    `bm25(track_search, 10.0, 6.0, 4.0, 3.0, 1.0, 0.5)` (title, artist, album,
    album artist, genre, composer), ties by `title_sort, id`. Caps at 16 words
    / 200 chars; count and page run in one transaction; `limit` clamps `1..50`.
  - `TrackLookupQuery` (`trackLookupProvider`) checks `visibleOf` / `playableOf`
    in 900-id chunks (under SQLite's 999 variable limit).
- **Search history (`search_history.dart`):** `searchHistoryProvider`
  (`library.searchHistory`) keeps `maxSearchHistory` (20) trimmed entries
  (`<= maxRecordedQueryRunes`, 500 runes), deduped by folded diacritics +
  collapsed whitespace. `SearchHistory.decode` never throws. **Privacy:**
  queries are never logged (error types/counts only). Shared with online search
  (pasted links never recorded).

## Navigation, play-request contract, layers, menus, and cover tint

- **Routes (`library_locations.dart`, `library_routes.dart`):** callers use
  `LibraryLocations` (`root` `/library`, `list(tab)`, `album`, `artist`,
  `composer` `/library/composers/:composer`, `genre`, `language` with
  `_unknown`, `playlists`, `playlist`, `savedQueues`, `savedQueue`). `/library`
  redirects to the last visible tab **only when `state.uri.path == '/library'`**
  so `go_router` parent redirects never rewrite child routes.
- **Play-request contract (`lib/src/library/state/play/play_requests.dart`,
  enforced by `tool/check_reuse` rules `play-request` and `play-start`):**
  Every path replacing the queue from library, online search, or AI chat must:
  1. Call `PlayRequests.begin()` (`playRequestsProvider.notifier`) in the
     **synchronous** part of the initiating handler, before its first `await`.
  2. After any `await`, check `isNewest(request)` immediately before `playIds`
     / `playTracks` in the **same synchronous step**; drop silently if stale.
  3. Take **no** number when "nothing to play" is known before any `await`.
  `playIds` is the sole caller of `PlaybackCommands.playTracks` outside
  `playback/`.
- **Page layers (`page_layer_scope.dart`):** `PageLayerScope` owns Back
  (`PopScope`, plus optional `BackButtonListener` for the Playlists tab root)
  and Esc (`Focus` + `KEscClaim`), closing the outermost layer (filter or edit
  mode) before leaving. Root modals, `SelectionBackScope` (collapses expanded
  selection panel without clearing selection), and focused text fields win
  first; covered or hidden tabs never answer.
- **Multi-select (`selection_providers.dart`):** immutable `SelectionState` in
  `librarySelectionProvider`; tiles watch only `isSelectedProvider(id)`. The
  expanded panel uses a `TrackWindow` alive only while expanded.
- **Menus and cross-module seams (`lib/src/library/ui/menus/`):** menus load a
  snapshot once on open (`menu_queries.dart`). `openSongMenu` (`song_menu.dart`)
  is shared by library lists, Now Playing (`openNowPlayingSongMenu`), and queue
  rows (`queue_row_menu.dart`).
  - `AskAiEntry` (`askAiEntryProvider`): wired in `lib/hilody.dart`; `askAiRow`
    is live without a Pro badge.
  - `SongLyricsEntry` (`songLyricsEntryProvider`): provides "Lyrics source"
    subtitle (no file I/O) and opens per-song lyrics.
  - `OnlineSongEntry` (`onlineSongEntryProvider` / `onlineSongLinksProvider`):
    provides watched online links without running plugins or network calls.
  - `ExtensionRegistry.songDetailSections`: `LyricsExtension` registers
    `SongDetailSection(id: 'lyrics')` on song info (`songDetailsProvider`).
  - `removeRows`: wires live `excludeAndSay` (file delete stays `soonRow`).
    "Open in file manager" uses `FileManager` ([platform.md](platform.md)).
- **Cover tint (`shown_cover_provider.dart`, `detail_tint.dart`):**
  `shownCoverProvider` emits `ShownCoverLoading`, `ShownCustomCover`, or
  `ShownAutomaticCover` using `customCoverIndexProvider(kind)` (one set stream
  per kind so lists only watch `customCoverFileProvider` for custom-covered
  items) and derives the key from the file path (`customCoverKeyOfFile`) so
  image and tint cannot disagree. Missing/empty custom files fall back to
  automatic; settled covers hold across re-reads to prevent skeleton flash.
  `watchDetailTint`, `watchCoverTint`, and `watchRemoteCoverTint` drive
  `CoverTintBackground` ([shell-and-navigation.md](shell-and-navigation.md)).

## History and Most played

Data/domain/state live under `lib/src/library/` (`domain/history/`,
`data/history/`, `state/history/`; routes `/playlists/history`,
`/playlists/most-played`).

- **Store (`HistoryRepository`, `history_sql.dart`):** queries `play_log` and
  `play_stats`, always excluding `deleted_at IS NOT NULL` and `skipped = 1`
  via indexed plans (`play_log_played_at`, `play_log_track_played`).
  `watchPlayLog` (`history_watch.dart`) listens only to `play_log` `insert` and
  `delete` (ignoring 10 s `UPDATE` checkpoints) with 250 ms `debouncedFold`;
  `watchTracksChanged` debounces `tracks` by 1 s.
- **Removal & undo (`history_writes.dart`, `history_actions.dart`,
  `history_removal_holder.dart`):** `removePlays` tombstones rows (`deleted_at
  = now`) in 500-uid chunks so stats triggers update immediately.
  `HistoryRemovalHolder` merges `HistoryBatch` removals into one Undo toast and
  commits on close, before `clear`/`deleteDay`, on
  `listenRecorderProvider.cleared`, or on dispose. Undo/commit check
  `deleted_at = batch.stamp`. Uncommitted tombstones purge during track GC
  after `removedPlayGraceMs` (1 h).
- **Most played & range picker:** `HistoryStore.top` reads `play_stats` (all
  time) or `play_log` (window; ties: earlier `last_played_at`, then `track_id`).
  `showHistoryRangeDialog` (`history_range_dialog.dart`) is the sole importer
  of `table_calendar`.

## Home reads

Home UI (`HomePage`, `HomeStatusSlot`, shelves, `homeSeeAllRoutes`) lives in
[shell-and-navigation.md](shell-and-navigation.md). Data reads live in
`HomeStore` (`home_store.dart`, `home_repository.dart`, `home_sql.dart`,
`home_refresh.dart`):

- **Two SQL predicates:**
  - **Library (`visibleTrackWhere`):** visible local tracks and Library online
    tracks (`lib = 1`) for Newly Added, bounds, added-day probes, and
    `hasTracks`. Recent Albums (`status = 'present'`) and Recent Artists
    (`notOnlineLibraryWhere`) count **local library tracks only** inside the
    newest `homeRecencyCap` (5000) played tracks.
  - **Played (`playedWhere`):** library tracks plus all `remote` rows for
    Recently Played and Memories (`homeMemoriesSql` also keeps excluded local
    tracks, still skipping `dup_hidden = 1`).
  - Plugin state is never filtered in SQL; locked/removed tracks stay and show
    their source state.
- **Limits (`home_limits.dart`):** `homeShelfLimit` = 20, `homeSeeAllCap` = 100,
  `homeSeeAllPage` = 50, `homeRecencyCap` = 5000. `homeAddedDaysSql` probes
  days against `tracks_added_at` (`INDEXED BY`), never scanning all tracks.
- **Batch-tracked refresh (`home_refresh.dart`):** `homeRefreshProvider` holds
  one revision integer. `HomeRefresh.track` wraps each whole read (keys + rows).
  Batch end settles on a zero timer before bumping so answers are never
  discarded. Plays and day rollovers (`checkDay()`) bump when idle or once
  after the batch; `tracks` updates wait an adaptive cooldown
  (`clamp(batchDuration, 1 s, 5 s)`). Reads exceeding `readLimit` (30 s) fail
  with `TimeoutException` and release the batch.

## Settings keys and Library settings

Settings -> Library (`lib/src/screens/settings/ui/library/library_settings_page.dart`)
mounts overview, Android permissions, music folders (`KRevealTarget` id
`folders`, `?section=folders`), exclusions, `CloudSettingsSection` (when a
WebDAV account exists; `docs/cloud.md`), `ScanRulesBlock`, `OrganiseBlock`
(artist split, genre split, language source, number style, album grouping,
compact folders), and `RemovedBlock`.

Browse/UI/search keys (playlist sort key: [playlists.md](playlists.md);
scan/read-rule/album-grouping keys: [library-scan.md](library-scan.md)):

| Key | Provider | Default / rules |
|---|---|---|
| `library.tabs` | `libraryTabsProvider` | All 6 `LibraryTab` values enabled; cannot disable last tab |
| `library.list_views` | `libraryListViewsProvider` | Per-`BrowseList` sort/view and `FolderView` |
| `library.compact_folders` | `compactFoldersProvider` | `true` (merge single-subfolder chains in Folders rows) |
| `library.artist_tab_role` | `artistTabRoleProvider` | `ArtistRole.artist` (`artist`, `albumArtist`, `composer`) |
| `library.number_style` | `numberStyleProvider` | `KRowNumberStyle.onCover` (`onCover`, `column`) |
| `library.song_info_show_empty` | `songInfoShowEmptyProvider` | `false` (show empty rows in Song info) |
| `library.searchHistory` | `searchHistoryProvider` | `[]` (max 20 entries, 500 runes; never logged) |
