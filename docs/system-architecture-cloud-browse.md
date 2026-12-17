# Cloud browse

Live server browsing for cloud accounts (Subsonic and WebDAV) without scanning
into the local database first. All browse requests (lists, details, search,
folders, and cover thumbnails) run against the single viewed account of a cloud
kind at `SourcePriority.interactive`.

## Contracts and capability checks

`lib/src/storage/domain/cloud/browse/` defines two capability interfaces:

- `LibraryCloudBrowse`: structured music libraries (`newest`, `albums`,
  `artists`, `playlists`, `album`, `artist`, `playlist`, `search`, `cover`).
  `SubsonicLibraryBrowse` implements it with 50-item pages (`getAlbumList2`),
  opaque base64url offset tokens (`nextPageToken`), complete single-page
  `getArtists` and `getPlaylists` lists (`nextPageToken == null`), and `search3`
  (first page up to 5 songs, subsequent song pages 50, album and artist shelves
  up to 20 each).
- `FolderCloudBrowse`: hierarchical folder trees (`supportsServerSearch`,
  `level(folderId, pageToken, cancel)`, `searchFolders`). `WebDavFolderBrowse`
  implements it via the shared Depth-1 helper `webDavDepth1` (no second
  request/parser), with `supportsServerSearch == false`, `nextPageToken == null`,
  folders sorted before audio files, and child counts populated only when the
  server returns them.

An adapter may implement one or both capabilities. `browseFor(provider, uid)`
(`lib/src/library/data/cloud/browse/browse_for.dart`) maps `SubsonicProvider` to
`SubsonicLibraryBrowse`, `WebDavProvider` to `WebDavFolderBrowse`, and
unsupported providers to `null`. Services and controllers inspect capabilities
with `is LibraryCloudBrowse` / `is FolderCloudBrowse` rather than switching on
an account-type enum.

## Viewed-account runner and lifecycle

`viewedCloudAccountUidProvider(kind)` resolves the active account for a cloud
kind from `cloudAccountPrefsProvider.viewing(kind, kindUids)` over live
`cloudAccountsProvider` entries.

`AccountBrowseRunner` (`lib/src/library/data/cloud/browse/account_browse_runner.dart`)
runs browse calls for that single viewed account:

- **Single owner of selection and generation**: `accountBrowseRunnerProvider(kind)`
  is the sole caller of `runner.setViewedAccount(...)`. Services and thumbnail
  fetches never switch selection on behalf of callers; mismatched uids, `null`
  selection, and disposed runners are rejected before any cache access or
  adapter lookup. A monotonic account generation prevents `A -> B -> A`
  transitions from reviving an older request. Immediately before every remote
  dispatch (lists, details, library search, folder levels, server folder search,
  and covers), services call `runner.checkBeforeDispatch(...)` to recheck
  cancellation, account generation, `needsLogin`, and network availability
  (while keeping local folder filtering available offline) and recheck
  cancellation/generation before cache or touch side effects.
- **One-shot bounded lookup and error mapping**: `OneShotStorageLookup`
  (`lib/src/library/state/cloud/browse/cloud_browse_lookup.dart`), shared by
  `cloudBrowseLookupProvider` and `browseTrackWriterProvider`, resolves
  `cloudStorageProvider(uid)` once without Riverpod retry backoffs. Interactive
  browse calls pass the runner's `CancelToken` (bounded by the runner's 10 s
  timeout), while background callers without a caller token (such as
  `browseTrackWriterProvider`'s cover-import client lookup) get a bounded 10 s
  lookup timer (`AccountBrowseRunner.defaultTimeout`) that shares the same
  cleanup path. In both modes `OneShotStorageLookup` closes its container
  subscription and cancels its timer immediately on value, first error
  (including Riverpod retryable errors), cancellation, timeout, or provider
  disposal, and ignores `AsyncLoading` states that carry stale previous values
  or errors during reloads. `cloudBrowseLookupProvider` maps removed accounts
  (`StateError`) to `SourceErrorKind.notFound` and preserves typed `SourceError`
  restore failures (such as `authFailed`). Controllers guard every public action
  against disposal before reading `state` or `ref` and catch unexpected failures
  without leaving loading stuck.
- **Timeout**: 10 s per call (`AccountBrowseRunner.defaultTimeout`), returning
  `BrowseFailure(SourceError(SourceErrorKind.timeout))` and cleaning up timers
  and `CancelToken` listeners in `finally`.
- **Offline**: checks `networkCostProvider.current == NetworkCostLevel.offline`
  (and `SourceErrorKind.offline`) and returns `BrowseOffline` without a network
  call.
- **Auth (401)**: if `cloudSyncProvider.status(uid).phase == SyncPhase.needsLogin`,
  short-circuits with `BrowseFailure(SourceError(SourceErrorKind.authFailed))`
  even when a session cache entry is warm. A `SourceErrorKind.authFailed`
  response during browsing, search, or cover fetches calls
  `cloudSyncProvider.reportAuthFailed(uid)`.
- **Cancellation**: page, detail, folder, cover, and search providers are
  `autoDispose` and cancel their `CancelToken` via `ref.onDispose`. Switching
  the viewed account cancels in-flight calls immediately via the runner's
  `viewedCloudAccountUidProvider(kind)` listener.
- **Activity**: `cloudAccountRepositoryProvider.events.touch(uid)` is called
  only when opening content (library album/artist/playlist detail or a non-root
  folder's first page), and skipped if cancelled or superseded before touch.

## Services, folder navigation and search

- `LibraryBrowseService`: preserves server order, caches raw `BrowsePage<T>`
  entries tagged with a per-`(uid, listKind)` page generation, and scopes
  cross-page `(accountUid, id)` deduplication to each caller's displayed
  traversal (`CloudPagedListController` owns its seen-set and releases it on
  dispose). First-page dispatches (refresh or cold/post-eviction) reserve a new
  page generation upfront and reject continuations for that `(uid, listKind)`
  before dispatch while the current first page is unresolved; completion
  rechecks that generation so a superseded first page or continuation is
  rejected before cache writes or seen-set mutation, and fresh page-1
  completion discards downstream cached continuation tokens so shifted
  snapshots cannot pair a fresh page 1 with an older cached page 2. Tracked
  generations are pruned whenever their cache entries leave
  (LRU eviction, invalidation, or account removal) and no operations are
  pending. Detail providers (`cloudAlbumDetailProvider`,
  `cloudArtistDetailProvider`, `cloudPlaylistDetailProvider`) are
  `AsyncNotifierProvider.autoDispose.family` controllers exposing
  `.notifier.refresh()`, which invalidates the service cache key and calls
  `ref.invalidateSelf()` so refresh uses one Riverpod-owned `build()` lifecycle
  and a cancelled earlier build can never overwrite a loading or settled
  refresh.
- `FolderBrowseService`: opens the viewed account's root directly
  (`folderId == null`). Caches raw `FolderBrowsePage` entries under typed
  `(folderId, pageToken)` keys (preserving `null` vs empty strings and avoiding
  delimiter collisions) tagged with a per-`(uid, folderId)` page generation.
  First-page dispatches reserve a generation upfront, reject continuations for
  that `(uid, folderId)` before dispatch while the current first page is
  unresolved, and check that generation on completion,
  across decoration, and before cache writes or account touches so a superseded
  first page or continuation cannot overwrite a newer refresh or trigger late
  touches; fresh page-1 completion drops cached downstream continuation pages
  for that folder, and tracked generations are pruned with cache eviction or
  account removal once pending operations settle.
  Each hit re-decorates folders with live `coverOf(liveKeys, folder.id,
  trailIds)` state and files with batched `tracks` lookups (`tags_version > 0`,
  chunks of at most 500 locators; falls back to the filename stem when unread),
  checking cancellation, account generation, and page generation across
  decoration and stopping further DB chunks once aborted.
- `FolderBrowseController`: keeps the walked trail (`FolderTrailEntry` ids and
  names), records discovered folder trails for `openFromSearch`, owns its
  per-level traversal seen-sets, supports `open`, `openFromSearch`, `back`,
  `jumpTo`, `loadMore`, and `refresh`, and updates `FolderSessionEntries` per
  parent folder: appends pages (`appendPage`) while more pages remain (including
  page 1 of a multi-page `refresh`, so visited subtrees from later pages are not
  pruned prematurely) and replaces the level (`replaceLevel`) only when the
  final page (`nextPageToken == null`) completes with the full accumulated set
  of children.
- `CloudSearchController`: debounces input by 300 ms, cancels pending timers
  and in-flight `CancelToken`s immediately on replacement or disposal, and
  returns `CloudSearchIdle` with zero calls for blank queries. Both surfaces
  resolve the adapter once inside the per-kind runner: on the library surface
  via `LibraryBrowseService.search`, and on the folder surface via
  `FolderBrowseService.search`, which runs `searchFolders` when
  `supportsServerSearch` is true (checking offline before network) or filters
  `FolderSessionEntries` locally via `filterListedFolderEntries` with no
  network request (working offline too). When a continuation page (`loadMore`)
  fails or encounters offline state, previously loaded results and
  `nextPageToken` are preserved on `CloudSearchLibraryResults` /
  `CloudSearchFolderResults` with `loadMoreError` / `loadMoreOffline` so the
  UI keeps earlier hits visible and can retry.

## Caches and browse covers

- `BrowseSessionCache`: in-memory LRU holding up to 64 entries per kind
  (`library`, `folder`), keyed by `(accountUid, call)`. Pull-to-refresh or retry
  invalidates the targeted key (or all downstream pages on page-1 refresh);
  switching accounts reuses cached entries for the target account; removing an
  account from `cloudAccountsProvider` prunes its entries automatically.
- `FolderSessionEntries`: tracks listed folders and files per `(accountUid,
  parentFolderId)`, replaces parent listings on refresh, and prunes removed
  accounts automatically.
- `BrowseCoverCache` and `cloudBrowseCoverProvider`: `cloudBrowseCoverProvider`
  (`lib/src/library/state/cloud/browse/cloud_browse_cover_providers.dart`) takes
  a `CloudBrowseCoverRequest` (`kind`, `uid`, `cardPx`, optional `coverRef`,
  `localCoverKey`, `albumTitle`, `albumArtist`, `trackLocators` snapshotted as
  an unmodifiable list at construction). Callers that want local library artwork
  reuse for album or file cards must supply hints (`localCoverKey`,
  `trackLocators`, `coverRef`, or both `albumTitle` and `albumArtist`).
  `cloudBrowseCoverProvider` watches `viewedCloudAccountUidProvider(kind)` and
  rejects any `uid` that is not the currently viewed account.
  `BrowseCoverCache.fetchWithRunner` is the single runner-backed cover path: it
  checks the in-memory LRU image cache first (short-circuiting pre-marked
  no-cover references when no explicit local key is supplied), then consults
  `LocalLibraryCoverReader`
  (`lib/src/library/data/cloud/browse/local_library_cover_lookup.dart`) with
  the tile's `CancelToken` (stopping remaining DB/file steps if the tile
  disposes mid-lookup) using async file checks (`await file.exists()`). Session
  local misses are remembered per `(accountUid, local-lookup inputs)`
  (`coverRef`, `localCoverKey`, `albumTitle`, `albumArtist`, and
  `trackLocators`, cleared with the account) only when `coverRef` is non-blank,
  so repeated builds avoid redundant SQL queries without hiding local artwork
  from later requests with richer hints (even after a remote no-cover marker,
  which still suppresses further network requests) and local-only lookups
  without a `coverRef` remain retryable when artwork arrives later. Every local
  artwork lookup is
  scoped to the requested live account's `source_id` (verifying supplied
  `localCoverKey` hints against `tracks`, matching `trackLocators`,
  `track_details.cover_src`, or matching album title and artist together — never
  album title alone) and works offline with zero remote requests. On a remote
  miss, `fetchWithRunner` runs adapter lookup and `cover(...)` through the
  per-kind `AccountBrowseRunner` (10 s deadline, `needsLogin`, 401 ->
  `reportAuthFailed`, offline, and pre-dispatch rechecks). In-memory LRU holds
  up to 200 thumbnail images keyed by `(accountUid, coverRef, size)`
  (`browseCoverSize(cardPx)` rounds `2 * cardPx` up to `300` or `600`). A blank
  `coverRef` still tries the local library lookup; when that misses it returns
  `null` with no remote request; `null`, empty, or non-image
  (`<` / `{`) responses are remembered as no-cover per `(accountUid, coverRef)`
  only after rechecking cancellation and account generation; transient errors
  never write a no-cover marker and stay retryable. Removing an account prunes
  cached images, no-cover markers, and local-miss markers. Because browse
  thumbnails are interactive and small thanks to `size`, they are still fetched
  on metered networks and skipped only when offline. A disk cache for browse
  covers is a follow-up.

## Turning browsed songs into library rows

`BrowseTrackWriter` (`browseTrackWriterProvider`) converts `CloudSongItem`
lists into `tracks` rows in a single transaction that reads live
`remote_library_folders` inside the transaction:

- `ensureTrack(accountUid, items)`: snapshots the input list and mutable tag
  lists synchronously on entry and returns `List<TrackId>` in input order.
  Existing `present` or `remote` rows are kept untouched (only clearing a stale
  `scan_error = 'cloud_gone'`), never downgrading `present` to `remote` and
  never modifying user columns or existing tags. Existing `hidden` or `missing`
  rows are promoted to `present` (WebDAV inside a live library folder) or
  `remote` (Subsonic or WebDAV outside live folders). New Subsonic rows are
  built through the shared `buildSubsonicTrackRow` helper (shared with
  `SubsonicSongRefresh` using the same `LibraryReadRules`) and inserted with
  `status = 'remote'` (`SnapshotStatusPolicy.remoteRef`), server tags, and the
  fingerprint revision; new WebDAV rows are inserted as `present` (in a live
  folder, `promoteHidden`) or `remote` (outside, `SnapshotStatusPolicy.remoteRef`)
  with `tags_version = 0` and revision encoded via `encodeRemoteRevision`.
- `addToLibrary(accountUid, items)`: accepts 1 to 1000 items
  (`maxBrowseLibraryAdd`), runs `ensureTrack` and `addRemoteWrite`
  (`in_library = 1`) in one transaction, then asynchronously resolves the
  Subsonic client once per batch under a bounded 10 s `OneShotStorageLookup`
  deadline (skipped when there are no cover references or no importer) and
  imports distinct Subsonic `coverRef` values in the background with bounded
  concurrency and isolated resolver/import error handling so a stalled or failed
  restore never pins storage or affects committed membership. Call outside an
  outer transaction so background import starts only after commit.

## Playing a browsed list

No new playback API is needed. `BrowseTrackWriter.ensureTrack(accountUid, items)`
returns `List<TrackId>` in order, which feeds directly into the existing library
play actions (`playFrom`, `playAll`, `shuffleAll` in
`lib/src/library/ui/browse/play_actions.dart`) or `playIds`
(`lib/src/library/state/play/play_requests.dart`) with `playRequestsProvider`
and `playbackCommandsProvider` (`PlaybackCommands.playTracks`).

## Online tab cloud UI

The Online tab (`lib/src/online/ui/online_root/online_source_root.dart`) tracks
the active cloud kind independently of `plugins.streamingSlot` via
`cloudKindSettingProvider` (`lib/src/online/state/source/cloud_kind_setting.dart`,
key `online.cloudKind`). Selecting an implemented cloud kind (`Subsonic /
Navidrome` or `WebDAV`) in the source sheet sets `online.cloudKind` and opens
`CloudPage` (`lib/src/online/ui/cloud/page/cloud_page.dart`) even when zero
streaming plugins are installed; picking a streaming plugin clears
`online.cloudKind` without overwriting `plugins.streamingSlot` when returning to
the already-active plugin.

- **Shared page chrome (`lib/src/online/ui/cloud/page/` & `account_sheet.dart`)**:
  single-line `kind.shortTitle` header with the kind icon button (no shell
  actions or header search), `CloudSearchField` (`KFilterField` + plain
  `KIconButton` with `KIcons.personSettings`), single-choice account picker via
  `showSelectionPicker` (up to 3 most recently used accounts with the viewed
  account first, icon rows tinted without a check mark, error status line, and
  `SelectionPickerAction.link` footer `"Quản lý tài khoản (N)"`), and whole-body
  empty / offline / `needsLogin` / unreachable states plus the plain
  `CloudServerBusyNotice` above content.
- **Structured library body (`lib/src/online/ui/cloud/library/`)**:
  `LibraryCloudBody` switches between `LibraryCloudTabs` (4 `KSecondaryTabBar`
  tabs — Mới thêm, Album, Nghệ sĩ, Playlist — keyed by `account.uid` so account
  switches reset to tab 0, using `KMotion.goToPage` for reduced-motion
  transitions, `NearEndListener` pagination, pull-to-refresh, and F5
  `RefreshKeys`), whole-body failure states when tab 0 fails on initial load
  (and `CloudServerBusyNotice` on `rateLimited`), and `LibrarySearchResults`
  (debounced `cloudLibrarySearchProvider` showing at most 5 Songs rows followed
  by Albums and Artists shelves, with no frame-1 auto-pagination).
- **Folder browser body (`lib/src/online/ui/cloud/folder/`)**:
  `FolderCloudBody` (wired to the `CloudBrowseView.folder` branch of
  `CloudPage`) opens directly at the viewed account's root, renders the
  non-interactive `FolderRootRow` at root on both shells and `KFolderHeader`
  (mobile, tap up / long-press "Đi tới thư mục") or `KBreadcrumb` (desktop,
  starting with the account name, collapsing deep paths behind "…") at deeper
  levels, lists folders before audio files with pull-to-refresh / F5 /
  `NearEndListener` pagination, scrolls and flashes the left folder on step-up,
  and switches to `FolderSearchResults` ("Thư mục và tệp") while searching
  (local session filter with zero extra requests when `supportsServerSearch` is
  false, or paginated server search when true). `FolderCloudRow` renders child
  counts only when supplied by the server, moves the grey live library status
  line up under the name when counts are absent, and opens `openCloudFolderMenu`
  from ⋮ or desktop right-click (Add via `addLibraryFolder` with SnackBar
  `[Hoàn tác]` calling `undoAdd(receipt)`, Remove via `confirmRemoveCloudFolder`
  + `removeLibraryFolder`, or a dimmed row when already covered by an ancestor
  or whole account); files reuse `CloudSongRow`, `playCloudSongs`
  (`ensureTrack`), and `openCloudSongMenu`.
- **Detail routes (`lib/src/online/ui/cloud/cloud_routes.dart` & `library/detail/`)**:
  `/online/cloud/:kind/album/:uid/:id`, `…/artist/:uid/:id`,
  `…/artist/:uid/:id/top-songs`, and `…/playlist/:uid/:id` are wrapped in
  `CloudDetailAccountGate` so every detail route loads, labels, covers, and
  plays strictly from its URL `:uid` (switching the viewed account when active,
  or rendering a non-actionable gone view if the account was removed), and
  `CloudDetailShell` verifies `accountUidOf` on loaded payloads so stale
  previous-account data is never shown while loading a colliding ID on another
  account. Pages render `DetailFrame` (`shellActions: false`) with cover-derived
  `DetailTint` (via `watchCoverTint` for local `cover_colors` hits or
  `CloudCoverColors` over `CoverImporter` + `RemoteCoverColors` / native
  `CoverMaker.colorsFor`, sharing the hero's exact `cardPx` cover request),
  `CloudDetailHero` (including clickable artist link on albums when `artistId`
  is present; artist hero resolves strictly from `artist.coverRef`), artist
  `"Bài nổi bật"` from Subsonic `getTopSongs` (hidden when empty/unsupported,
  with `›` opening `CloudArtistTopSongsPage` when more than 5 songs exist),
  ▶ / ⤮ playing top songs or album tracks with cancellation on re-tap and
  `"Thêm vào…"` collecting all artist songs across albums (capped at 1,000),
  song menu "Đi tới album / Đi tới nghệ sĩ" when `albumId` / `artistId` exist,
  pull-to-refresh and F5 wired to `.notifier.refresh()`, and error/empty states
  (`DetailSkeleton`, `CloudOfflineView`, `CloudNeedsLoginView`,
  `CloudServerBusyNotice`, `GoneView`, `CloudUnreachableView`,
  `DetailEmptyView`).
- **Covers and playback**: `CloudCover` forwards cover hints (`localCoverKey`,
  `albumTitle`, `albumArtist`, `trackLocators`) directly to
  `cloudBrowseCoverProvider` (where `LocalLibraryCoverReader` checks local
  library artwork before remote fetches); detail tint and menu headers resolve
  local cover keys on demand through `localLibraryCoverKeyLookupProvider` /
  `cloudLocalCoverKeyProvider` without watching `tracks`. Playing songs,
  toggling Favorites (`CloudFavoriteButton`), adding to playlists, queueing,
  and saving an album/playlist as a local playlist (deduplicated and capped at
  1,000 tracks) all ensure rows on demand through
  `browseTrackWriterProvider.ensureTrack`.
