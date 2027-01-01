# Library

Read this for library keys, browse lists, detail pages, menus, play-request
ordering, membership/exclusions, history, or Home reads. Scope:
`lib/src/media/domain/` keys/playability and `lib/src/library/` (browse,
membership, menus, info, selection, history, Home reads, search). Related:
[playlists.md](playlists.md), [library-scan.md](library-scan.md),
[shell-and-navigation.md](shell-and-navigation.md), [playback.md](playback.md),
[design-system.md](design-system.md), [platform.md](platform.md),
`docs/database.md`, `docs/cloud.md`.

## Module map and boundaries

`lib/src/library/` depends on `playback`, `storage`, `media`, `database`,
`extension`, `platform`. Higher modules (`lyrics`, `online`, `ai`) plug into
menus/song info via seams in `lib/hilody.dart`. Home/First-run UI and `/search`
(`lib/src/screens/search/`) live in
[shell-and-navigation.md](shell-and-navigation.md); playlists/M3U/saved queues
in [playlists.md](playlists.md); scanning in [library-scan.md](library-scan.md);
cloud sync, browse and the Online cloud page in `docs/cloud.md`.

## Keys and stored-column rule

Canonical keys live in `lib/src/media/domain/library_keys.dart`
(`libraryKeysVersion` = `3`; bumping re-keys on next scan):

| Function | Rule |
|---|---|
| `groupKey` | Strips invisible chars, controls -> space, NFC, lowercase, trim, collapse spaces; **keeps accents**. |
| `searchForm` / `sortForm` | `foldDiacritics(groupKey(text))`; keeps leading `the`/`a` and digits. |
| `songKey` | 16-hex `stableHashHex` of `[groupKey(title), groupKey(firstArtist)]`. |
| `languageKey` | ISO 639-1 and 639-2/B (`languageCodeTable`) -> lowercase ISO 639-3; `und`/`zxx`/`mul`/empty/invalid -> `null`. |
| `albumKeyFor` | `AlbumKey(artistKey, titleKey)` or `null` when album empty; segments joined by `albumKeySeparator` (`\u001F`) after `groupKey`. |
| `encodeKey` / `decodeKey` | Unpadded base64url UTF-8 for routes; `AlbumKey.decode`/`ArtistKey.decode` reject non-canonical forms. |

### Album grouping and Various Artists keys

With `byAlbumArtist` true, `albumKeyFor` picks the artist part in order:

1. Explicit `albumArtists`/`albumArtist` (joined by `albumKeySeparator` in tag
   order), unless a single VA placeholder. `compilation` never overrides an
   explicit album-artist tag.
2. Single VA placeholder (`isVariousArtistsName`) or no album-artist tag with
   `compilation == true` -> `vaArtistKey(scope)` (`vaAlbumArtistPrefix` =
   `\u001Fva\u001F` + optional `vaAlbumScope(sourceId, dir)` so a literal "VA"
   never collides).
3. First non-empty track artist via `groupKey`, else `''`.

`albumTitleKeyWith` appends `\u001Fy<year>` (`byYear`) and `\u001Fm<mbid>` (MB
split). Post-scan `albumResolvePass` recomputes `album_artist_key`/
`album_title_key` from `album_base_artist_key`/`album_base_title_key` without
disk reads ([library-scan.md](library-scan.md)).

### Stored-column rule

Derived columns (`song_key`, `name_key`, `title_sort`, `*_search`,
`album_artist_key`, `album_title_key`, `album_base_*_key`, `language`) come
**only** from `library_keys.dart` in `lib/src/library/data/scan/track_row_builder.dart`.
`upsertTrackSnapshot` (`lib/src/database/track_snapshot.dart`) rejects unpaired
derived columns (`title`+`title_search`, `composer`+`composer_search`, album
trio). Readers always use stored columns and never recompute keys. Changing
`groupKey` post-release requires migrating `custom_covers` (`item_key`) and
`saved_items`.

## Track identity, playability, and membership

- **`TrackInfo` (`lib/src/media/domain/track_info.dart`):** shared row model:
  `TrackId`, metadata, `TrackAvailability` (`present`, `missing`, `hidden`,
  `remote`), `albumKey`, `remote` (`RemoteTrackInfo`), cloud fields
  (`cloudSourceUid`, `cloudSourceKind`, `cloudGone`). `coverSeed`
  (`albumKey?.encode() ?? title`) unifies placeholders. `loadTrackInfos`
  (`lib/src/playback/data/track_info_rows.dart`) is the sole row mapper; lists
  use batch queries (never per-row streams); `trackInfoProvider` (`autoDispose`)
  is for single-item screens only.
- **`PlayContext` (`lib/src/media/domain/play_context.dart`):** 13
  `PlayContextKind` values (see `play_context.dart`). `ref` holds encoded keys
  or `'<sourceUid>:<folderKey>'`; `label` is captured at play time.
- **One playable rule (`lib/src/media/domain/track_playable.dart`):**
  `isPlayableTrack` rejects only `missing` and `hidden` (`remote` rows stay
  queueable; player skips unavailable ones with a notice). `trackBlockOf`
  (`lib/src/playback/ui/track_block.dart`) is the **sole** mapping from
  track/source state to UI block state. `PlayableQueue` deduplicates at first
  appearance, dropping unplayable rows.
- **Library membership (`lib/src/library/data/membership/`):**
  - Online: `addRemoteWrite` sets `in_library = 1` and `added_at` for new
    members only, and pins (`kept = 1` via `pinSavedItemTracksWrite`) every
    non-tombstoned `saved_item_tracks` row of the requested ids so an explicit
    add survives a later un-save even when the song was already in the Library
    through a saved item. `removeRemoteWrite` allocates a per-database
    monotonic removal stamp (`max(now, last + 1)`) inside the serialized write,
    tombstones entries in writable playlists/Favorites and every non-tombstoned
    `saved_item_tracks` row of the removed ids (including rows of tombstoned
    `saved_items`, via `tombstoneSavedItemHoldsWrite`, so a later undo of an
    un-save cannot revive a held row for a song outside the Library) with
    `deleted_at = stamp`, sets `in_library = 0`, bumps `updated_at` (GC grace),
    and records the latest pending stamp per track in a connection-local
    temporary table (`temp.pending_remote_removals`, transaction-safe and
    cleared on restart; nothing is written to `track_details` or
    `saved_items.snapshot_json`), returning `RemoteRemoval` (including
    `heldRows` and `removedAt: stamp`). `undoRemoteWrite` verifies the pending
    registry entry per track (not `tracks.updated_at`) before restoring
    `added_at` and matched playlist entries, notes ids already back in the
    Library before restoring, revives only matched `heldRows` whose
    `deleted_at` still equals `stamp` (`reviveSavedItemHoldsWrite`, indexed on
    `saved_item_tracks_track`), pins (`kept = 1`) revived holds for ids that
    were already back in the Library, and consumes the registry entries;
    `commitRemoteWrite` checks the pending registry before finalising matched
    playlist tombstones and consuming the registry entries while keeping
    `saved_item_tracks` tombstones so refreshes never re-add removed songs (and
    replaying Undo after Commit is a no-op).
    `impactQuery` also reports `savedHeld` (distinct tracks of
    `remoteInLibrary` held by a live saved item) and `savedHeldRows` (per-item
    `(itemId, trackId)` live holds); `removeRemoteConfirmedWrite` and
    `excludeOrRemoveConfirmed` verify `hasUnconfirmedLoss` (comparing
    `remoteInLibrary`, `favoriteRemote`, `playlistsByTrack`, per-entry
    `writableEntryUids`, `savedHeld`, and per-item `savedHeldRows`) inside the
    transaction so nothing unwarned is removed if loss or saved-item holds
    (including a second saved item holding an already-held song) grew while a
    dialog was open.
  - Saved remote albums and playlists (`saved_items.dart`,
    `saved_item_writes.dart`, `saved_item_store.dart`, `savedItemsProvider`,
    `OnlineTrackWriter.saveItem` / `refreshSavedItem` (bodies in
    `online_saved_item_writes.dart`)):
    - **Saved definition:** a live `saved_items` row (`deleted_at IS NULL`)
      with at least one non-tombstoned `saved_item_tracks` row (`deleted_at IS
      NULL`); an item whose every track row is tombstoned reads as not saved so
      explicit saving works again. Lookups and un-saves match by deterministic
      `saved_items.uid` (`savedItemUid`) regardless of `sources` state. Every
      public entry (save, refresh, un-save, undo, commit, and queries) rejects
      kinds other than `SavedItemKind.album` and `SavedItemKind.playlistRemote`
      before any lookup or mutation.
    - **Holders (`remoteTrackHeldSql`):** a remote song is held in the Library
      by any live entry in a writable playlist (`writablePlaylistPredicate`,
      including Favorites; excluding saved queues and mood playlists) or any
      non-tombstoned row of another live saved item.
    - **Save & refresh (`saveItemWrite`):** accepts only `SavedItemKind.album`
      and `SavedItemKind.playlistRemote` (`SavedItemSnapshot` stores display
      fields only, no URLs); `effectiveCapped = capped || snapshot.capped`
      normalizes persisted `snapshot_json`, `SavedItemSave.capped`, and drop
      suppression (`effectiveCapped` forces `complete = false`) to one source of
      truth. A partial, uncapped refresh keeps the saved `trackCount` and
      `capped` of the snapshot; a complete or capped refresh writes the new
      totals. Saving a
      non-saved item uses `insertOrRevive` (`reviveColumns: {'snapshot_json',
      'saved_at'}`), clears old `saved_item_tracks` rows/tombstones, and inserts
      fresh rows. Saving or refreshing an already-saved item preserves
      `saved_at`, updates `snapshot_json`, upserts live rows with
      `ON CONFLICT(saved_item_id, track_id) DO UPDATE SET position =
      excluded.position WHERE deleted_at IS NULL` (tombstones and `kept` stay
      untouched), and when `complete && !effectiveCapped` deletes dropped
      non-tombstoned
      rows while pinning (`kept = 1`) those dropped songs on any remaining
      non-tombstoned rows in other items. Every save and refresh then sets
      `in_library = 1, added_at = now` for all non-tombstoned rows of the item
      still at `status = 'remote' AND in_library = 0`.
    - **`kept` pin and accepted divergence:** computed once from pre-write state
      before inserts: `kept = 1` when the song is already `in_library = 1` with
      no other live saved-item holder, or another live saved item already holds
      it with `kept = 1`. Known fail-safe divergences:
      - A song that was in the Library only via Favorites or a playlist when
        saved receives `kept = 1`, so if the Favorite/playlist is later removed
        and the item is un-saved, the song stays in the Library rather than
        risking loss of a user-added song.
      - Saving a second album or playlist containing a song during that song's
        removal undo window restores `in_library = 1`; if the removal is then
        undone, `undoRemoteWrite` sees `in_library = 1` before restoring and
        pins (`kept = 1`) every live hold of the song (both items) without an
        explicit add, so un-saving both items later keeps the song in the
        Library.
    - **Un-save receipt (`Unsave`), undo, commit, and purge:** `unsaveWrite`
      tombstones `saved_items` with a unique ULID `actionId` stored on the
      tombstone (`_unsave` in `snapshot_json`; `null` if already un-saved),
      captures `oldAddedAt` for unheld `kept = 0` remote library candidates, and
      calls `releaseUnheldWrite`. `undoUnsaveWrite` revives only when `kind`,
      `deleted_at`, and `actionId` match (removing `_unsave` on revive; stale
      undos are no-ops even on equal timestamps) and restores `in_library = 1` /
      `added_at` for non-tombstoned rows. `commitUnsaveWrite` deletes the
      tombstoned `saved_items` row only when `kind`, `deleted_at`, and
      `actionId` match (cascading `saved_item_tracks`). `purgeUnsavedItems` runs
      inside `runTrackGc` (`before: now - removedEntryGraceMs`) before
      `collectOrphanTracks` so uncommitted un-saves do not pin tracks forever;
      row tombstones of live saved items are intentionally never purged so
      refreshes do not re-add songs removed by the user (`maxPlaylistCards`
      bounds each save/refresh input, not total retained rows per item, so
      repeated churn or disjoint partial refreshes can grow retained tombstones
      and their FK-pinned `tracks` rows past 1,000).
  - Local exclusions: `excludeWrite` sets `excluded_at` on non-remote rows,
    returning `Exclusion` (changed ids + timestamp checked by `restoreWrite`, which
    also marks the songs so a backup import never excludes them again,
    [backup.md](backup.md)).
    `excludeAndSay` (`exclude_flow.dart`) hides immediately (no confirm), clears
    ids from `librarySelectionProvider`, shows SnackBar Undo.
  - Online & mixed UI flows (`lib/src/library/ui/membership/`):
    `membership_texts.dart` holds pure text builders
    (`removeFromLibraryDialogText`, `mixedHideDialogText`,
    `removeFromLibraryDoneText`, `onlineSongsSubtitle`, `mixedHideSubtitle`,
    `unfavoriteCheckSubtitle`, `unfavoriteDialogText`, `unfavoritedToastText`,
    `unfavoritedAndRemovedToastText`, `unsaveDialogText`, `saveItemToastText`).
    `addToLibraryAndSay` (`remove_from_library_flow.dart`) adds online rows with
    a plain toast; `removeFromLibraryAndSay` confirms through `confirmAction`
    (passing `impact.savedHeld.length` so the dialog warns when songs also leave
    saved albums/playlists — merged into the loss sentence when Favorites or
    playlists are also affected, standalone otherwise; destructive only when
    Favorites or playlists lose entries), takes the timestamp after confirm,
    drops removed ids from `librarySelectionProvider`, shows SnackBar Undo, and
    commits tombstones via `onClosedWithoutAction`; `excludeOrRemoveAndSay`
    confirms and applies mixed local+online removal (including the saved-item
    warning in `remoteBody` when `savedHeld` is non-empty) with one Undo
    SnackBar and commits remote tombstones on close.
    Saved-collection UI flows (`saved_item_flows.dart`): `saveItemAndSay` runs
    a save writer closure and shows a plain save toast (`saveItemToastText`,
    covering all-new, partial, none-new, paged, and 1,000-song cap variants;
    errors log `runtimeType` only and show `libraryAddToLibraryFailed`);
    `unsaveItemAndSay` reads `SavedItems.unsaveImpact` (`leaving`, `total`)
    (skipping the dialog when `0` songs leave, otherwise confirming via
    non-destructive `confirmAction` with `unsaveDialogText` and showing the
    stay note only when `leaving < total`), calls `SavedItems.unsave` (`null` =
    already un-saved, shows nothing), removes released songs from
    `librarySelectionProvider`, and shows an Undo SnackBar (`undoUnsave` /
    `commitUnsave` on close).
  - Save-as-new-playlist undo (`OnlineTrackWriter.saveAsNewPlaylist` /
    `undoSaveAsNewPlaylist`, `OnlineSavePlaylist.undo`): `saveAsNewPlaylist`
    captures the remote ids at `in_library = 0` before `createPlaylist` as
    `SavedOnlinePlaylist.addedToLibrary` (`PlaylistSaved.addedToLibrary`);
    `undoSaveAsNewPlaylist` deletes the playlist and, only if deletion
    succeeded, calls `releaseUnheldWrite` on `addedToLibrary` inside one
    transaction so newly added songs leave the Library unless held by
    Favorites, another writable playlist, or a saved item (accepted limit: a
    song explicitly added during the SnackBar undo window is released too).
  - Favorite flows (`favorite_flows.dart`): `favoriteAndSay` announces "Added to
    Favorites and library" when any online song was newly added to the library
    (optional `fallbackToast` otherwise); `unfavoriteAndSay` asks via
    `confirmWithCheck` (unchecked by default) whenever targets include favorited
    online songs in the library — passing `savedHeld` into `unfavoriteDialogText`
    so the check subtitle merges the saved-item clause into any playlist loss
    sentence (or shows it standalone, without making the confirm button
    destructive) — off un-favorites with a plain toast, on runs
    `removeRemoteConfirmed` (re-asking on expanded impact, timestamp after
    confirm) before un-favoriting remaining songs (with rollback on error) and
    offers Undo restoring both. `confirmAndRemoveRemoteFavorite` backs
    `removeEntryOnPage` (`playlist_page_actions.dart`) on the Favorites page
    (also passing `savedHeld`; Cancel restores edit-mode focus; off keeps the
    page removal with Undo; on removes directly via `removeRemoteConfirmed`). A
    confirmed removal from the library closes menus, sheets, and Song info above
    the page, then shows Undo on the root messenger; plain and failure toasts
    show on the layer that is open (falling back to root). `MenuActionRunner`
    (`FavoriteAction`), `FavoriteToggle` (`favorite_toggle.dart` ->
    `SongFavoriteButton` / `FavoriteButton`), `OnlineFavoriteButton`
    (`online_favorite_button.dart`), `OnlineMenuActions.setFavorite`
    (`online_menu_actions.dart`; `OnlineMenuActions.removeFromLibrary` calls
    `removeFromLibraryAndSay`), and `clearFavoritesFlow`
    (`playlist_confirm_flows.dart`, checking online rows via `confirmWithCheck`
    with `unfavoriteCheckSubtitle` including `savedHeld`, and undoing remote
    removal before Favorites entries) route through these flows. `runAddToPlaylist` (`add_to_playlist.dart` /
    `add_to_playlist_message.dart`) appends "and library" for a single target
    playlist when an online song newly enters the library.
  - **Removed songs:** `excludedSongsProvider`/`excludedCountProvider`
    (`membership_providers.dart`) list `present` excluded rows via
    `tracks_excluded`. Settings -> Library mounts `RemovedBlock` ->
    `RemovedSongsPage` (`lib/src/screens/settings/ui/library/removed_songs_page.dart`)
    for single or restore-all recovery.
- **Folder exclusions (`folder_exclusion_repository.dart`):** `exclude` calls
  `applyFolderExclusion` (hides now); `include` calls `removeFolderExclusion`
  and triggers a quiet `rescan` without blocking undo. Subtree bounds use
  `folderLocatorRange` (`[key/, key0)`) so `Live` never matches `Live Albums`.

## Browse queries, caching, sections, and search

- **Tabs, sorts, artist roles:** `LibraryTab` (`songs`, `albums`, `artists`,
  `genres`, `languages`, `folders`, `offline`) drives mobile sub-tabs
  (`library.tabs`, `libraryTabsProvider`); desktop sidebar lists them in default
  order. `offline` exists only while `offlineTabShownProvider` is true (an
  extension draws `libraryPage` and reports `available`): what is on screen comes
  from `visibleLibraryTabsProvider` / `existingLibraryTabsProvider`, never from
  `LibraryTabsConfig.visible`. A list whose tab goes away while on screen moves
  to the first visible one.
  Per-list sort/view lives in `library.list_views` (`libraryListViewsProvider`);
  detail pages keep session overrides in `detailSortOverridesProvider` /
  `detailSortProvider`. **Artists tab role switcher:** `artistTabRoleProvider`
  (`library.artist_tab_role`, `ArtistRole`: `artist`, `albumArtist`, `composer`)
  switches `track_artists`, `track_album_artists`, `track_composers`; composers
  open `LibraryLocations.composer(key)` (`/library/composers/:composer`).
- **Backpressure (`lib/src/library/data/browse/throttled_query.dart`):**
  browse watchers use `throttledQuery`, never raw Drift `.watch()` (restarts per
  scan write). Writes only mark dirty; loads never cancel or overlap. Cooldown
  is `clamp(loadDuration, interval, maxRefreshWait)` (`browseRefreshInterval` =
  1 s, `folderRefreshInterval` = 3 s, `maxRefreshWait` = 5 s). Equal results do
  not re-emit; errors reset equality memory.
- **Windowed song rows (`lib/src/library/state/browse/track_window.dart`):**
  `TrackWindow` caches by **`TrackId`** (`pageSize` 100, `maxRows` 1200 LRU,
  `maxReads` 2 concurrent), so `rowAt(i)` is always `ids[i]`'s row or `null`.
  Lists pass the full built range (with cache extent) to `viewport`. Metadata
  updates call `invalidate()` on `songRowsRevisionProvider`. Unplayable rows
  evict as absent.
- **Atomic ids + sections (`song_sections_query.dart`):** `songListData`
  (`songListDataProvider`) reads ordered ids and fast-scroller sections in
  **one transaction** so scan writes cannot split counts from ids. Headers use
  the exact sort column; disc headers appear only when sorting by track number
  across multiple discs. Fast-scroller scope: [design-system.md](design-system.md).
- **Albums & folders:** `albumSummaries` (`album_artist_queries.dart`) supports
  `ownedBy` (`track_album_artists`), `notOwnedBy`, `featuring`; VA albums have
  no owner rows. Folder trees (`folder_tree.dart`, `folder_rows_query.dart`)
  combine `LocalFolderRoot` and live `cloudFolderRoots` of every source that
  scans (`remote_library_folders`; `docs/cloud.md`). Each cloud root shows only its
  display-path subtree; folder identity is `(sourceId, folderKey)`. A root of a
  `songsDirectlyInFolder` source is matched by its folder key, has no
  subfolders and is titled with its display path as one name. In
  `RootsPlace`, each cloud root uses `RootIcon.cloud()`, shows the account on
  mobile or `host › displayPath` on desktop (host only for a whole-account
  root, `cloudRootLocationLabel`), and maps `cloudStatusProvider`
  (`CloudSyncStatus`) via `cloudRootLine` to a `cloudListing` prefix or dimmed
  `cloudOffline` / `cloudLogin` line. At a cloud root the mobile header
  (`folderHeaderModel`) puts the account (or host for a whole account) on the
  small line and sets `KFolderKind.cloud` (shown when it is the top); deeper
  mobile headers and `flatFolders` paths start with the account name (once for
  whole-account roots), desktop `folderSegments` keep `account · folder`, and
  `buildFolderMenu` omits Exclude and Reveal for cloud folders.
  `compactFoldersProvider` (`library.compact_folders`, default `true`) merges
  single-subfolder chains in rows only (Back/header climb real folders).
  - *Folder sort & play:* songs inside a folder level or a folder opened from
    the flat list sort by title in the list bar's primary direction
    (`folderSongSort`); folder Play (row ▶ via `playFolder`, menu via
    `folderMenuSpec`) always plays title ascending.
  - *Folder filter:* filtering a level stays within that level; while the
    filter has text, the count reads `x / N folders · y / M songs` with
    zero-total halves dropped (`folderFilterCounts`, `FolderFilterCount`
    holding the last song count while a new filter loads), or `x / N music
    folders` on "All folders" (`RootsPlace`) — shown in the bar on mobile and
    under the filter field on desktop (`FoldersBarLeading`,
    `folderCountSliver`); `FolderSongsHeader` hides its heading when zero songs
    match. `FolderNoMatch` appears only when nothing matches at that place,
    offering "Search all folders" on levels and `RootsPlace` (not in the flat
    list) to switch to `FolderView.flat` (`switchFolderView`, persisted like
    the view switch). Moving between levels clears the filter text while
    keeping the field open (`LibraryListFrame.filterScope`); the view switch
    and "Search all folders" keep it (`FolderRouteExtra.keepFilter`).
  - *Mobile "Go to folder":* with one music folder, `folderSegments` /
    `showGoToFolder` starts at the music folder itself rather than its storage
    location (the location shows only in the header's small line at the root);
    long-pressing `FolderHeaderRow` opens the sheet from any level including a
    single music folder's root (listing that folder selected), while
    `RootsPlace` ("All folders") has no jump sheet.
- **Track search and lookup (`lib/src/library/data/search/`):**
  - `TrackSearchQuery` (`trackSearchProvider`): FTS5 `track_search` with
    `ftsPrefixQuery(searchForm(query))` + `visibleTrackWhere`, ranked by
    `bm25(track_search, 10.0, 6.0, 4.0, 3.0, 1.0, 0.5)` (title, artist, album,
    album artist, genre, composer), ties by `title_sort, id`. Caps 16 words /
    200 chars; count+page in one transaction; `limit` clamps `1..50`.
  - `LibrarySearch` / `LibrarySearchQuery` (the Search screen, providers in
    `state/library_search_provider.dart`): three reads, run one after another
    and reloaded after library writes. *Songs:* every match, in title, artist,
    album, album artist and genre (not composer), ranked by the same `bm25`
    weights; above `librarySearchRankLimit` (5000) title matches come first,
    both halves in id order. *Albums:* title or album artist (an online album:
    its first artist). *Artists:* the artist's own name. Albums and artists
    keep the first 200 keys plus the total; cards are read per limit (20 on a
    shelf, 200 in the grid). A query with a Han, Kana or Hangul letter is
    matched as substrings, since the index takes a run of them as one word.
  - `TrackLookupQuery` (`trackLookupProvider`): `visibleOf`/`playableOf` in
    900-id chunks (under SQLite's 999 limit).
- **Search screen places (`screens/search/`):** with a source that can play
  (`playingSourcesProvider`) or a cloud account to search
  (`searchCloudAccountsProvider`), the field ends in a button naming the place
  searched; its sheet lists "Tất cả", the library and those sources. With more
  than the Free limit of streaming plugins it also has pin marks to look at and a
  field at its foot that filters both kinds, and, once there is a cloud account,
  the buttons [Nguồn nhạc | Đám mây] (one row per account). Without
  either the screen is the library search alone. The choice is `search.place`
  (`SearchPlace`, `online/`), "Tất cả" until one is chosen; a stored place that
  cannot be used now is the library and stays stored. The library is searched
  as the user types, but not under one account. A source or an account gets a
  text only on Enter, a tap on the "Tìm …"
  row, a pick in the sheet or a recent search; a changed text puts that row
  back. A pasted link opens the link page of the chosen source, or of the only
  one; it is never sent to several. One source's results are the online results
  body (`ResultsBody(onSearchScreen: true)`, same `SearchKey` as the Online
  page): every kind has a chip, dimmed when the source has none.
- **Every place at once (`EverywhereResults`):** draws `everywhereProvider`
  (`docs/online-sources.md`): library rows and cards as the library draws
  them, source rows and cards with the source's picture on the cover (an artist
  names its place in line 2). `EverywherePlaces` holds "Có kết quả"
  (`search.onlyResults`, off) and, while it is off, one card for the sources
  that failed or found nothing. The card shows once the answers are in; a
  source asked again keeps its line with a spinner, and a change of the card
  under a scrolled list moves no row. A filter or a next page that failed is a
  strip under the list, "Có kết quả" or not (a cloud account that must sign in
  again has no retry there). A failed line names a busy, insecure, refusing or
  unreadable place as that; "Không trả lời" is for no answer. Settings, pause
  and unreadable data come with the strip of the source's page and its action. A part with nothing yet keeps grey
  rows while a source is still asked. A source locked meanwhile leaves the
  list. A library kind cut at 200 says how many match. The same frame is the
  search of one cloud account: no library, no source mark, a failed account is
  its line alone, without the chips, and nothing found names it. On "Tất cả" a cloud song or album
  carries the icon of its source (`SourceMark.cloud`), and an artist names the
  account first. With Pro, [Đã ghim | Tất cả] shares the line of "Có kết quả"
  ("Đã ghim" dimmed with nothing pinned); one source, one account
  and the library have neither (`EverywherePlaces.single`). The "Tìm …" row stays
  above the library's chips. Offline with no library result, and nothing
  found anywhere, are one message for the page.
- **Search history (`search_history.dart`):** `searchHistoryProvider`
  (`library.searchHistory`) keeps `maxSearchHistory` (20) trimmed entries
  (`<= maxRecordedQueryRunes`, 500 runes), deduped by folded diacritics +
  collapsed spaces. `SearchHistory.decode` never throws. **Privacy:** queries
  are never logged (error types/counts only). Shared with online search (pasted
  links never recorded).

## Navigation, play-request contract, layers, menus, and cover tint

- **Routes (`library_locations.dart`, `library_routes.dart`):** callers
  navigate via `LibraryLocations` **only** and never build library paths by hand
  (includes `composer` `/library/composers/:composer`, `_unknown` language,
  `savedQueues`, `savedQueue`). `/library` redirects to the last visible tab
  **only when `state.uri.path == '/library'`** so `go_router` parent redirects
  never rewrite child routes.
- **Play-request contract (`lib/src/library/state/play/play_requests.dart`,
  enforced by `tool/check_reuse` rules `play-request` and `play-start`):**
  Every path replacing the queue from library, online search, or AI chat must:
  1. Call `PlayRequests.begin()` (`playRequestsProvider.notifier`) in the
     **synchronous** part of the initiating handler, before its first `await`.
  2. After any `await`, check `isNewest(request)` immediately before `playIds`
     / `playTracks` in the **same synchronous step**; drop silently if stale.
  3. Take **no** number when "nothing to play" is known before any `await`.
  4. A path whose ids are known before any `await` (menu Play, AI tap, `_run`,
     `HistoryActions._play`) calls `begin()` only, to supersede older pending
     reads, then plays in the same step; no `isNewest`.
  5. Exception: the selection panel takes its number after its local duration
     read (`selection_panel.dart`). Every `begin()` site carries
     `// reuse-ok: play-request: <reason>`. A superseded `playAllHistory`
     returns `true` (nothing to report).
  `playIds` is the library's one helper calling `PlaybackCommands.playTracks`;
  online search (`OnlinePlayAction.playFrom`,
  `lib/src/online/state/search/online_play.dart`) calls `playTracks` itself
  right after its `isNewest` check (`reuse-ok: play-start`).
- **Page layers & filter (`page_layer_scope.dart`, `list_filter.dart`):**
  `PageLayerScope` owns Back (`PopScope`, plus optional `BackButtonListener` for
  Playlists tab root) and Esc (`Focus` + `KEscClaim`), closing the outermost
  layer (filter/edit) before leaving. Root modals, `SelectionBackScope`
  (collapses expanded selection panel without clearing selection), and focused
  text fields win first; covered/hidden tabs never answer. List filter text
  (`ListFilter`) is never stored and debounces 250 ms via `FilterDebouncer`.
- **Multi-select (`selection_providers.dart`):** immutable `SelectionState` in
  `librarySelectionProvider`; tiles watch only `isSelectedProvider(id)`.
  `selectionSummaryProvider` runs through `throttledQuery`. The expanded panel
  uses a `TrackWindow` alive only while expanded. On the mobile dock and in the
  Queue sheet a swipe down on the button row closes an open list, or deselects
  everything when the panel is one row (with Undo, dropped on a new pick).
- **Menus and cross-module seams (`lib/src/library/ui/menus/`):** menus load a
  snapshot once on open (`menu_queries.dart`, `menu_loaders.dart`).
  `openSongMenu` (`open_menu.dart`) is shared by library lists, Now Playing
  (`openNowPlayingSongMenu`), and queue rows (`queue_row_menu.dart`).
  - `placeMenu(spec, kind)` in `menu_layout.dart` merges the root, Advanced
    and promoted rows, drops placeholders and orders by `MenuItemId`.
    Its declaration order and group number determine both lists. The footer
    takes matching rows first, then slots from the action bar. Up to five
    remaining rows stay visible. Above five, only `MenuKind.outside` stays
    on the root and the last tile opens Advanced. A new row defaults to
    Advanced on long menus. Kinds without an outside set assert at six rows.
    Go to and Copy pages retain their own order.
  - Collection pages keep Play and Shuffle in the menu and omit the link
    to the current page. Both actions show a reason when there is nothing
    to play.
    Edit album and Albums by artist stay visible even on long menus.
    Empty collections retain three disabled tiles and a disabled heart.
    A folder with direct songs and subfolders keeps Play direct outside.
  - Genre, language and composer menus, a song browsed online, and artist
    or page-less online cards use `MenuKind.short`; see
    [online-sources.md](online-sources.md) for the card and page kinds.
    For placed menus, `renderMenu` moves the heart to the header and uses
    short footer labels with the full row titles in tooltips. At default or
    smaller text, sheets with tiles and at least five rows fit titles and
    subtitles on one line each. Larger text wraps and the list scrolls.
  - The selection menu shares Play and Edit with the panel. Both keep the
    selection in picked order. Adding to a playlist ends selection. Keep
    actions stay outside, with Ask AI and removal in Advanced above five rows.
  - History and day menus share the Play, Shuffle and Playlist tiles. Their
    destructive row uses `historyClear` and still asks for confirmation.
  - Most played puts Play, Shuffle and Playlist in tiles and keeps M3U as a
    row. The heart only adds. Reloading disables all actions.
  - A live heart keeps the menu open when adding a collection and reports
    the count over the menu. Removing multiple favorites closes it first.
    Both local removal and keeping online songs in the library use playlist
    entry removal, so Undo restores the original order. Single-song behavior
    is unchanged.
  - Song menus put Select in the list and Next, Queue and Playlist at the
    foot. Edit appears for library songs, disabled with a reason for a
    missing file. Scanned cloud songs use the same offline placement as
    remote cloud songs. On long lists of song actions, Keep stays outside
    Advanced for cloud songs opened directly from the library.
    Without a network, or with an unreachable server, a song the stream cache
    holds whole is not blocked in its menu head, its row or the offline note
    (`playback.md`, "Rows without a network"); it is not counted as kept.
  - `withSongPageRows` reorders both levels after adding the caller's rows.
    Playlist, Favorites and History removal leads the list, even from Song
    info. Favorites disables the header heart. Most played keeps the link to
    the song's history. A queue entry starts with Remove and offers Play,
    Next and Playlist tiles. Queue operations recheck the entry at tap time.
  - Now Playing offers Playlist, Sleep and Lyrics. The timer tile uses the
    primary color while active and shows time or a known track count. Its
    tooltip keeps the full description. Lyrics follows the playing track at
    tap time. Both dialogs open over the menu. Translate stays in the list.
    Visibility and placement are phone controls. If song data cannot load,
    the short menu keeps its timer row and has no tiles.
  - Menus that do not go through `placeMenu` (a missing file, "Add to…",
    the extension's own menus) have rows only: no tiles. `buildGoToRow`
    consolidates destinations into one direct row (1 target) or a "Go to"
    sub-page (≥ 2 targets), showing a missing-data row only when sole;
    `buildCopyRow` consolidates copyable fields (1 field direct, ≥ 2 opens
    "Copy" sub-page; cloud songs copy only title / artist / album; plugin songs
    use the live `webLink` when online facts load before opening (≤ 3 s), fall
    back to stored `TrackInfo.remote.webUrl` when removed or links are
    unavailable, and omit Link when neither exists).
  - Online song menu (`buildOnlineSongMenuSpec`, `online_song_menu_spec.dart`):
    library Go-to destinations when `inLibrary` (omitting missing album;
    unnamed albums fall back to `libraryMenuUntitledAlbum`) or plugin pages
    outside the Library, lyrics source, `openOnSourceRow`
    (dimmed with `libraryMenuPluginGone` when removed and a link is known;
    omitted for cloud-only), and `Remove from library`
    when `inLibrary`. The latter two move to Advanced on long menus.
    `songMenuSpec` queries `inLibraryOf` only for
    `TrackAvailability.remote` rows; `_first` bounds stream subscriptions
    inside `try`/`finally` (`_foldersWait`, `menuLoadLimit`) and `loadMenuEnv`
    logs folder load errors by type only.
  - `AskAiEntry` (`askAiEntryProvider`): wired in `lib/hilody.dart`; `askAiRow`
    is live without a Pro badge.
  - `SongLyricsEntry` (`songLyricsEntryProvider`): "Lyrics source" subtitle (no
    file I/O) and opens per-song lyrics.
  - `OnlineSongEntry` (`onlineSongEntryProvider` / `onlineSongLinksProvider`,
    `lib/src/library/state/menus/online_song_entry.dart`):
    watched online links without running plugins or network calls.
  - Local copies of cloud songs (`localCopiesUiProvider`, filled from
    `ExtensionRegistry.localCopiesUi`; null draws and reads nothing):
    `loadKeepRows` (`keep_rows.dart`) adds `menuRows` to the save group of
    song, album, playlist, Favorites and selection menus, asking only when a
    track is a cloud one, with a 2 s limit (a slow or failing port adds no
    row). `SongTile` draws `rowMark` before the third line (not on a row that
    cannot play), and playlist and album pages draw `headerLine` under the
    buttons. The account removal dialog carries `removalNote`. While
    `available` is true (`localCopiesAvailableProvider`) the app also draws
    `libraryPage` (Offline tab), `homeShelf` (after Recently played) and
    `settingsBlock` (Settings › Library, under the cloud block, section
    `offline`).
  - Rows an extension draws itself: `SongTile.detailError` (third line in the
    error colour, still plays) and `dimmed` on `SongTile`, `PlaylistTile` and
    `AlbumTile` (still tappable); a `SongTile` that says why it cannot play
    keeps its own look.
  - `ExtensionRegistry.songDetailSections`: `LyricsExtension` registers
    `SongDetailSection(id: 'lyrics')` on song info (`songDetailsProvider`).
  - `removeRows` (`menu_items.dart`): single builder shared by song, album,
    artist, and selection menus — local-only uses `excludeAndSay` (file delete
    stays `soonRow`), mixed uses `excludeOrRemoveAndSay` with
    `mixedHideSubtitle` and `kinds.local` file count, online-only shows one
    `MenuItemId.libraryRemove` row (`removeFromLibraryAndSay`, no file-delete row). `selectionMenuSpec` counts
    `remoteInLibrary` for remote kinds. `library/ui` never touches the platform
    file manager directly; "Open in file manager" uses `FileManager`
    ([platform.md](platform.md)).
- **Cover tint (`shown_cover_provider.dart`, `detail_tint.dart`):**
  `shownCoverProvider` emits `ShownCoverLoading`, `ShownCustomCover`, or
  `ShownAutomaticCover` via `customCoverIndexProvider(kind)` (one set stream per
  kind so lists only watch `customCoverFileProvider` for custom-covered items),
  deriving the key from the file path (`customCoverKeyOfFile`) so image and tint
  cannot disagree. Missing/empty custom files fall back to automatic; settled
  covers hold across re-reads. `watchDetailTint`, `watchCoverTint`, and
  `watchRemoteCoverTint` drive `CoverTintBackground`
  ([shell-and-navigation.md](shell-and-navigation.md)).

### Tag edit screen (`ui/edit/`)

- **Entry:** `openTagEditor` (`tag_editor.dart`) takes track ids, an album title
  for the album form, and the field to start in. Callers: song menu, album menu,
  the selection panel and the pencil of an edited Song info row. It returns true
  when a save ran.
- **Draft:** `TagDraft` (`domain/tags/tag_editor.dart`) holds typed and
  taken-back fields and builds one `TrackEditOp` per song; only touched fields
  are sent. How a save is stored: `library-scan.md`.
- **Album choice:** a save that could join several albums throws
  `TrackEditNeedsAlbum` with nothing written; the screen asks and saves again.
- **Song outside the Library or without its file** cannot be edited: menu item
  and pencil are dimmed, and a group save skips it with a reason.
- **After a save:** `AlbumPage` follows its songs when an edit changes the album
  key (`albumHoldingProvider`). Artist, genre and language pages do not.

### Song lookup (`song_lookup/`)

Finds one song's information through a metadata plugin so it can be filled into
a tag draft. Looking up never writes: only the edit screen's Save does.

- **Sources:** every installed `metadata` plugin with an `info.search` script.
  `songSourcesProvider` lists them in install order; there is no switch or user
  order. Settings › Library › "Nguồn thông tin bài"
  (`screens/settings/ui/library/song_sources_section.dart`) shows them to look
  at, a row opening the plugin page (`screens/settings/ui/plugin_source_section.dart`,
  shared with Settings › Lyrics). Installing a source is the consent, and
  nothing is sent before the user taps "Find info".
- **Screen:** the edit screen of one song shows "Find info" next to the cover
  when there is a source. `ui/edit/song_lookup_sheet.dart` asks every installed
  source, with the drafted title and artist
  (`songLookupQuery`); `song_lookup_model.dart` shows the first rows when all
  have answered, or after 5 s once there is one. Later answers move and change
  no shown row: their new rows go below all of them, under "More results".
  Sources still searched or without an answer are lines of one
  `SourceStatusCard` over the rows (a `SteadySliver`, so a scrolled list does
  not move): Retry asks that source alone, a busy one has it only from its
  time, a removed plugin has none; with every source offline one notice stands
  for the card.
  `song_lookup_sources.dart` lists one source alone; its field shows once there
  is a row.
  A row is the title, the album (two lines at most), then length with its
  difference from the song (`durationDelta`, `ui/duration_delta_label.dart`,
  shared with the lyrics picker), year, track and artists on one line, which
  wraps from 130 % text.
  Closing the sheet cancels every run. The sheet only reads the draft and
  returns the tapped result; the editor fills it (`songFillCells`, `fillSong`)
  and shows a snack bar with Undo, naming the fields it emptied. On desktop the
  edit screen is a dialog, so the bar uses its own host
  (`KSheetToastHost(overBottom: true)`).
- **Client** (`data/song_lookup/song_lookup_client.dart`): `ask` returns a
  `SongLookupRound` that sends only the two texts to each source, three at a
  time (`sourcesAtOnce`, shared with the manual lyrics search), so runtime
  slots stay free for the rest. One source failing does not affect
  another; removing or updating a plugin stops only its own run. Runs of one
  plugin start at least 1 s apart. A run keeps no storage and no script text in
  the logs. Contract and error table:
  [plugin-host-api.md](plugin-host-api.md#metadata-scripts).
- **Domain** (`domain/song_lookup/`): `readSongCandidates` reads the untrusted
  answer, `SongResults` merges and groups the answers of several sources
  (`rankSongMatches` judges each; titles that differ only by a bracketed note
  at the end or by what follows " - " are another version of the same song when
  the artist fits), `songFillCells` turns one release into draft
  text: the album fields as one set, title and artist only when empty (or the
  title is the file name). Saving is the normal tag edit path.
- **Pictures** (`songArtworkUrl`): a recording on one release at most shows its
  own picture, else the album's; on several, each row shows its album's, else
  the recording's. A merged row holds one link per source (`SongRow.artworks`),
  and `SongSourceCover` (`ui/covers/`) asks the next one only when the one
  before has no picture for good or its file does not decode. A picture already
  shown stays when a later source joins the row. It is only shown, never filled
  into the song.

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
  `table_calendar` is imported only under
  `lib/src/library/ui/most_played/range_dialog/` (the range picker behind
  `showHistoryRangeDialog`).

## Home reads

Home UI (`HomePage`, `HomeStatusSlot`, shelves, `homeSeeAllRoutes`):
[shell-and-navigation.md](shell-and-navigation.md). Reads live in `HomeStore`
(`home_store.dart`, `home_repository.dart`, `home_sql.dart`, `home_refresh.dart`):

- **Two SQL predicates:**
  - **Library (`visibleTrackWhere`):** visible local + Library online tracks
    (`lib = 1`) for Newly Added, bounds, added-day probes, `hasTracks`. Recent
    Albums (`status = 'present'`) and Recent Artists (`notOnlineLibraryWhere`)
    count **local library tracks only** within the newest `homeRecencyCap`
    (5000) played tracks.
  - **Played (`playedWhere`):** library tracks plus all `remote` rows for
    Recently Played and Memories (`homeMemoriesSql` keeps excluded local
    tracks, still skipping `dup_hidden = 1`).
  - Plugin state is never filtered in SQL; locked/removed tracks stay and show
    source state.
- **Limits (`home_limits.dart`):** `homeShelfLimit` = 20, `homeSeeAllCap` = 100,
  `homeSeeAllPage` = 50, `homeRecencyCap` = 5000. `homeAddedDaysSql` probes
  `tracks_added_at` (`INDEXED BY`), never scanning all tracks.
- **Batch-tracked refresh (`home_refresh.dart`):** `homeRefreshProvider` holds
  one revision int. `HomeRefresh.track` wraps each whole read (keys + rows);
  batch end settles on a zero timer before bumping so answers are never
  discarded. Plays/day rollovers (`checkDay()`) bump when idle or once after
  the batch; `tracks` updates wait `clamp(batchDuration, 1 s, 5 s)`. Reads past
  `readLimit` (30 s) fail with `TimeoutException` and release the batch.

## Settings keys and Library settings

Settings -> Library (`lib/src/screens/settings/ui/library/library_settings_page.dart`)
mounts overview, Android permissions, music folders (`KRevealTarget` id
`folders`, `?section=folders`), exclusions, `CloudSettingsSection` (when an
account of a source that scans exists; `docs/cloud.md`), `ScanRulesBlock`, `OrganiseBlock`
(artist split, genre split, language source, number style, album grouping,
compact folders), and `RemovedBlock`.

Browse/UI/search keys (playlist sort key: [playlists.md](playlists.md);
artist/genre split rules, split-rules import/export, scan and album-grouping
keys: [library-scan.md](library-scan.md)):

| Key | Provider | Default / rules |
|---|---|---|
| `library.tabs` | `libraryTabsProvider` | All `LibraryTab` values enabled; cannot disable last tab |
| `library.list_views` | `libraryListViewsProvider` | Per-`BrowseList` sort/view and `FolderView` |
| `library.compact_folders` | `compactFoldersProvider` | `true` (merge single-subfolder chains in Folders rows) |
| `library.artist_tab_role` | `artistTabRoleProvider` | `ArtistRole.artist` (`artist`, `albumArtist`, `composer`) |
| `library.number_style` | `numberStyleProvider` | `KRowNumberStyle.onCover` (`onCover`, `column`) |
| `library.song_info_show_empty` | `songInfoShowEmptyProvider` | `false` (show empty rows in Song info) |
| `library.searchHistory` | `searchHistoryProvider` | `[]` (max 20 entries, 500 runes; never logged) |
