# Cloud browse

Live server browsing for cloud accounts (Subsonic and WebDAV) without scanning
into the local database first. All browse requests run against the single viewed
account of a cloud kind at `SourcePriority.interactive`.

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

- **Timeout**: 10 s per call (`AccountBrowseRunner.defaultTimeout`), returning
  `BrowseFailure(SourceError(SourceErrorKind.timeout))`.
- **Offline**: checks `networkCostProvider.current == NetworkCostLevel.offline`
  (and `SourceErrorKind.offline`) and returns `BrowseOffline` without a network
  call.
- **Auth (401)**: if `cloudSyncProvider.status(uid).phase == SyncPhase.needsLogin`,
  short-circuits with `BrowseFailure(SourceError(SourceErrorKind.authFailed))`.
  A `SourceErrorKind.authFailed` response during browsing calls
  `cloudSyncProvider.reportAuthFailed(uid)`.
- **Cancellation**: page, detail, folder, cover, and search providers are
  `autoDispose` and cancel their `CancelToken` via `ref.onDispose`. Switching
  the viewed account calls `runner.setViewedAccount(next)` to cancel the old
  account's in-flight calls and reloads for the new account.
- **Activity**: `cloudAccountRepositoryProvider.events.touch(uid)` is called
  only when opening content (library album/artist/playlist detail or a non-root
  folder's first page).

## Services, folder navigation and search

- `LibraryBrowseService`: preserves server order, deduplicates cards by
  `(accountUid, id)` across pages, and caches pages and details per session.
- `FolderBrowseService`: opens the viewed account's root directly
  (`folderId == null`). Caches raw `FolderBrowsePage` entries so each hit still
  re-decorates folders with live `coverOf(liveKeys, folder.id, trailIds)` state
  and files with a single batched `tracks` lookup (`tags_version > 0`, chunks of
  at most 500 locators; falls back to the filename stem when unread).
- `FolderBrowseController`: keeps the walked trail (`FolderTrailEntry` ids and
  names), supports `open`, `back`, `jumpTo`, `loadMore`, and `refresh`, and
  records listed entries in `FolderSessionEntries`.
- `CloudSearchController`: debounces input by 300 ms, cancels any previous
  in-flight `CancelToken` immediately on a new query, and returns
  `CloudSearchIdle` with zero calls for blank queries. On the library surface it
  calls `LibraryCloudBrowse.search`. On the folder surface it calls
  `searchFolders` when `supportsServerSearch` is true; otherwise (WebDAV) it
  filters `FolderSessionEntries` locally via `filterListedFolderEntries` with no
  network request, so WebDAV search only covers folders and files already listed
  in the current session.

## Caches and browse covers

- `BrowseSessionCache`: in-memory LRU holding up to 64 entries per kind
  (`library`, `folder`), keyed by `(accountUid, call)`. Pull-to-refresh or retry
  invalidates the single key; switching accounts reuses cached entries for the
  target account.
- `BrowseCoverCache`: in-memory LRU holding up to 200 thumbnail images, keyed by
  `(accountUid, coverRef, size)`. `browseCoverSize(cardPx)` rounds `2 * cardPx`
  up to `300` or `600`. Blank `coverRef` returns `null` with no request; `null`,
  empty, or non-image (`<` / `{`) responses are remembered as no-cover per
  `(accountUid, coverRef)` for the session. Because browse thumbnails are
  interactive and small thanks to `size`, they are still fetched on metered
  networks and skipped only when offline. A disk cache for browse covers is a
  follow-up.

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
  Subsonic client once per batch (skipped when there are no cover references or
  no importer) and imports distinct Subsonic `coverRef` values in the background
  with bounded concurrency and isolated resolver/import error handling. Call
  outside an outer transaction so background import starts only after commit.

## Playing a browsed list

No new playback API is needed. `BrowseTrackWriter.ensureTrack(accountUid, items)`
returns `List<TrackId>` in order, which feeds directly into the existing library
play actions (`playFrom`, `playAll`, `shuffleAll` in
`lib/src/library/ui/browse/play_actions.dart`) or `playIds`
(`lib/src/library/state/play/play_requests.dart`) with `playRequestsProvider`
and `playbackCommandsProvider` (`PlaybackCommands.playTracks`).
