# Cloud sources

Read when changing user-source HTTP transport (`lib/src/storage/data/net/`),
Subsonic or WebDAV adapters (`lib/src/storage/data/{subsonic,webdav}/`), cloud
accounts, sync, range-tag scanning, or cloud browse
(`lib/src/library/{domain,data,state}/cloud/`), or cloud account UI
(`lib/src/online/ui/cloud/`, `Settings › Library › Cloud`, first-run cloud
setup).
For OS network-cost channels (`NetworkCost`) see [platform.md](platform.md);
for local scanning and first-run folder gates see
[library-scan.md](library-scan.md); for `cloudFolderRoots` in the Folders tab
see [library.md](library.md); for streaming plugin sources see
[online-sources.md](online-sources.md).

## User-source network

User-added servers (Subsonic, WebDAV) communicate exclusively through
`lib/src/storage/data/net/` (plugins keep their own `PluginHttpClient`).

- **`SourceAddress.parse` (`lib/src/storage/domain/net/source_address.dart`).**
  Accepts `http` or `https` with any host (DNS names, `.local`, LAN, CGNAT,
  loopback, IPv6), optional port, and optional path; rejects credentials,
  query, fragment, and other schemes. Normalizes scheme/host to lower-case and
  drops default ports and trailing `/`, producing one canonical text and
  `hostKey` (`host:port`).
- **`SourceHttpClient` (`lib/src/storage/data/net/source_http_client.dart`).**
  Owns one `dart:io` `HttpClient` (`connectTimeout` 10 s, `idleTimeout` 30 s,
  `defaultDeadline` 30 s, `findProxy: DIRECT`) and accepts any TLS certificate
  (self-signed/expired home servers) on that client only. A test keeps
  `badCertificateCallback` confined to `lib/src/storage/data/net/` and bans
  `HttpOverrides.global` in `lib/`; plugin HTTP clients still enforce standard
  TLS checks. Callers attach auth headers.
- **Redirects, limits, and retries.** Redirects are followed manually (up to 5)
  only to the same origin or `http` -> `https` on the same host (else
  `redirectRefused`); headers never cross origins. `send` caps response bodies
  at 32 MiB (`sourceMaxApiBytes`, overrideable); `openStream` and `openRange`
  stream unbounded (`openRange` requests no compression). Drops before a
  response arrives retry once after 1 s (never `POST`); HTTP error statuses
  never retry. HTTP 429 and 503 map to `rateLimited` with parsed `Retry-After`.
- **`SourceNetError`.** Kinds: `unreachable`, `timeout`, `offline`,
  `redirectRefused`, `rateLimited`, `protocol`, `cancelled` (with optional
  status/wait). Never includes URL, host, path, query, or header in `toString`
  or logs.
- **`HostLimiter` (`lib/src/storage/data/net/host_limiter.dart`).** Shared per
  `host:port` across sync and interactive requests. Separate slot pools:
  `scan` 4 slots (2 when `NetworkCost` is `metered` or `unknown`), `playback`
  2 dedicated slots, `interactive` 2 dedicated slots; playback and interactive
  never wait behind scans. HTTP 429/503 or 3 consecutive timeouts (connect
  timeouts included) back off the host (`Retry-After`, else 2 s doubling up to
  5 min). Scans and interactive requests wait for backoff; playback does not
  (though its failures still feed backoff). A normal response clears backoff.
  Request deadlines include slot wait time.
- **iOS local network.** Requires `NSLocalNetworkUsageDescription` in
  `ios/Runner/Info.plist`; user refusal surfaces as `unreachable`.

## Accounts, library folders, and sync

Code: `lib/src/library/{domain,data,state}/cloud/`.

**Root wiring.** `lib/hilody.dart` installs `cloudServicesOverride` (supplying
the provider factory, `CloudTagDecoder`, `SaveCloudCover`, metering signal, and
shared `HostLimiter`) and watches `cloudSyncProvider` at the app root so
scheduled sync starts even when no account screen is opened.
`cloudAccountsProvider` watches live accounts newest-first and omits
credentials.

**Account lifecycle (`CloudAccountRepository`).**

- Connects before adding; resolves normalized address and username inside the
  same transaction that writes `sources` and the enabled `source_mounts` row.
- Live duplicate returns `AlreadyAdded`. Matching a tombstone revives the
  original identity and its library folders.
- Removal retires tracks, strips credentials, and prunes prefs; saved
  references keep their identity while the source is unavailable.
  `reAddPrefill` omits passwords.
- **Credentials.** Connect existing accounts with `cloudAddressOf` (mount
  reserves a future per-device override). Persist `ConnectionResult.auth`
  unchanged and pass it back as `storedAuth`; new logins pass `password`. Only
  `lib/src/library/data/cloud/cloud_credentials.dart` touches top-level `auth`;
  use `cloudOptions` for non-secret fields. An empty password during an edit
  preserves the existing secret even on a host change. Never log source rows,
  raw config, provider arguments, or prefills.
- **Provider construction.** `cloud_account_states_impl.dart` constructs
  `SubsonicProvider` and `WebDavProvider` directly (`createSubsonicProvider`
  and `createWebDavProvider` in `lib/src/storage/state/` currently have 0
  production callers).
- **Edits and WebDAV root probing.** Display-name edits are local. A changed
  WebDAV address probes up to 5 existing locators at Depth 0 via `probe`
  (falling back to folder keys when no tracks exist): 1 hit or no samples
  allows an address-only change; all not-found either rebases related roots
  atomically (after confirming dropped keys) or returns an in-memory
  `DifferentRoot` prefill for unrelated roots without cancelling the active
  scan. Any other probe error aborts the edit. Successful connection edits keep
  the uid and invalidate device scan state.
- **Subsonic scope.** Subsonic accounts support connection and saved references
  only; the sync scheduler skips them and direct folder/scan actions reject
  them (errors still publish through `CloudSyncController`).
- **Selection prefs (`cloud.accounts`).** Stores selected uid per kind and
  last-use timestamps (`cloudAccountPrefsProvider`). Call `select` on explicit
  user choice and `touch` when opening content; pass newest-first live uids to
  `viewing` and `sorted` so ties preserve creation order.

**Library folders (WebDAV).** Listing reads live roots on each run; an empty
key covers the entire account. Adding a parent absorbs child folders and
returns an undo receipt; `coverOf` checks membership via opaque ids and trail.
DB scope queries use `libraryFolderTracks` indexed locator ranges. Folder
mutations cancel and drain the account queue before mutating membership:
removing a folder hides ordinary tracks while keeping saved songs as `remote`;
adding or undoing requests a full scan for the affected keys while keeping
unrelated checkpoints intact.

**Scheduled sync and enrichment (`CloudSyncController`, `ListingRunner`, `EnrichRunner`).**

- `CloudSyncController.startSchedule` checks WebDAV accounts at startup and
  every **5 minutes** (`every = Duration(minutes: 5)`) while `cloudSyncProvider`
  is alive, and calls `resumeWaiting()` whenever `networkCostProvider` changes
  to `unmetered`.
- Missing or expired checkpoints (against `cloud.fullRescanInterval`, default
  `'1d'`) force a full traversal; a reliable unchanged tree etag skips between
  full scans. Metered sync defaults off (`cloud.useMeteredData`); explicit full
  scans may override for that run.
- Each adapter page commits track deltas, nodes, and checkpoint atomically. A
  partial marker stops a restarted traversal from marking earlier pages missing
  after losing its seen set; unknown cursor versions restart a full scan;
  out-of-scope entries are rejected; only a clean `completeScope` authorizes
  missing marks.
- Move candidates wait for 1-to-1 reconciliation by file ID or `(size, etag)`.
  When a delta cannot prove removal, both folder checkpoints are dropped so the
  next traversal reconciles the move while preserving track identity and
  sidecars.
- Tag enrichment runs bounded range reads at scan priority (4 workers, 2 on
  metered connections). Tag and cover writes verify current visibility,
  locator, and revision inside the transaction; transient errors stay pending
  (next pass starts after the last failed id and wraps), permanent failures
  record the pass version. Call `CloudCoverRedo.evicted` if a cached cover key
  vanishes. Post-pass maintenance runs `duplicateHidingProvider.apply()` and
  `collectOrphanTracks`.
- `reportAuthFailed` cancels the account token, invalidates queued scans, and
  blocks retries until `clearAuthFailed`. HTTP 429/503 honour `Retry-After`
  with a 1-minute fallback. Pausing enrichment keeps pending work so resuming
  skips re-listing.

## Subsonic adapter

Code: `lib/src/storage/data/subsonic/`, `lib/src/library/data/cloud/subsonic/`.

- **Passive adapter.** Implements `StorageProvider` only (no scheduled job,
  scanner, folder tree, or cursor; folder calls return a protocol error).
  Browse code calls `SubsonicClient.api` and `SubsonicSong.fromJson`.
- **Auth and protocol.** Login ping sends protocol `'1.16.1'` with a random
  16-byte hex salt and `MD5(utf8(password) + salt)`. Only Subsonic error code
  41 retries with LDAP reversible `enc:` hex password. Codes 40/50 and HTTP
  401/403 require login (`authFailed`). Non-Subsonic ping answers fail protocol
  detection. Optional `getOpenSubsonicExtensions` enables `formPost` (JSON) and
  `songLyrics`; binary endpoints always use `GET` with a 32 MiB cap. Stored
  auth is `{mode: "token", t, s}` or `{mode: "password", p}`; treat the entire
  auth object as a secret and never log it or request URLs.
- **Song identity and rows.** `buildSubsonicTrackRow` (`subsonic_row_builder.dart`,
  wrapped by `buildSubsonicRow`) maps tags and names. `locator` is the opaque
  server song ID and `rel_path` is empty (Navidrome synthesizes paths from tags
  and gonic can change IDs on move — never match replacements by tags).
  Revision hashes a canonical sorted-key JSON projection (`null` for compact
  browse records).
- **Cover import (`SubsonicCoverImport`).** Stores image ID in
  `track_details.cover_src`, deduplicates in-flight downloads per
  `(source, coverRef)`, rejects XML/JSON/non-image HTTP 200 responses, and
  imports via native temp file under the 32 MiB cap.
- **Implemented, not wired (`SubsonicSongRefresh`).**
  `lib/src/library/data/cloud/subsonic/subsonic_song_refresh.dart` implements
  coalesced on-demand track refresh (10 s background deadline, unchanged
  revision skip, error 70 -> `cloud_gone`, preserves membership/ratings/status),
  but currently has **0 production callers** (playback and detail wiring
  is pending).

## WebDAV adapter and range tags

Code: `lib/src/storage/data/webdav/`,
`lib/src/library/{domain,data}/cloud/{range_tags,webdav}/`.

**Capability probe and listing.** Root Depth 0 requests resource type,
modified time, size, etag, ownCloud file ID, and Nextcloud child counts; later
requests omit unsupported properties. PROPFIND allows gzip. A Depth infinity
trial and 1-byte identity GET probe listing and byte-range support (kept in
memory and persisted in scan cursors). Cold single-resource `probe` sends Depth
0 only: HTTP 404 confirms absence, other errors do not.

| Observed server | Change signal | Move key | Full listing |
|---|---|---|---|
| Nextcloud (root etag + file ID) | Tree etag | File ID | Breadth-first, Depth 1 |
| rclone | None | Size + file etag | Depth infinity when accepted |
| Apache | None | Size + file etag | Depth 1 |
| nginx dav-ext (no etags) | None | None | Depth 1 |

Server caveats: directory etags alone never prove descendants are unchanged;
Nextcloud may miss direct writes until `occ files:scan` or a directory access;
rclone caches listings (`--dir-cache-time`, typically ~5 min).

- **Paths and caps.** Locators are decoded account-relative paths (Unicode
  preserved, encoded once per segment; foreign hrefs ignored).
  `parsePropfind` (`propfind_parser.dart`) rejects `DOCTYPE`, truncated XML,
  XML depth >= 64, and text values > 65 536 chars, and enforces a 32 MiB
  decompressed byte cap when `!infinity` (Depth infinity relies on entry/depth/value
  caps and yields partial upserts in groups of 256). Listing guards repeated
  paths, directory depth > 32, and directories hitting 20 000 children
  (`maxDavChildren`). Directory walks run up to 4 concurrent requests (limited
  by `HostLimiter`) with a 30 s body-idle cancel.
- **Branch skips (`DavBranchState`).** Engines implementing `retainPresentTree`
  can skip equal-etag branches during changed-tree walks; `listedChildren` must
  return saved direct subdirectories for resumed generations.

**Range tag reading, sidecars, and folder covers.** Enrichment skips accounts
without byte-range support; tag reads require HTTP 206 with exact
`Content-Range` and byte count (identity encoding) and immediately close any
ignored 200 response. Budget (`TagBudget`): **max 3 requests or 256 KiB** per
track (`head` = 32 KiB); budget exhaustion keeps filename, records a scan error,
and advances tag version without ever downloading the full file.

| Format | Extra range reads after initial 32 KiB |
|---|---|
| MP3 | Skip APIC bodies, resume at text frames + first audio frame; without ID3v2 read last 128 B + APEv2 footer |
| FLAC | Skip picture/padding blocks; include stream info + Vorbis comments |
| MP4 / M4A / ALAC | Walk 32-bit/extended box headers to `moov` |
| Ogg Vorbis / Opus | Follow lacing through packet 2 + up to 64 KiB at EOF |
| WAV / AIFF / APE / WV / DSF / other | Up to 64 KiB at EOF |

- **`RangeTagReader`** writes temporary sparse mirror files under
  `cloud-scan/<hashed account>/<batch>/<hashed locator>/<basename>`, decodes up
  to 16 paths together via `RustTagReader.read`, and deletes the batch even on
  error or cancellation.
- **`WebDavSidecars`** attaches to listing, matches `.lrc` sidecars by stem,
  and persists locators (`fetchLyrics` accepts UTF-8 + optional BOM <= 1 MiB).
- **`FolderCoverPass`** runs across enrichment batches (32 MiB cap,
  `RustCoverMaker.extract` with sidecars enabled), trying track-matching or
  cover/folder/front images before filling embedded picture gaps.

## Cloud browse (implemented, not wired to UI)

Code: `lib/src/storage/domain/cloud/browse/`,
`lib/src/library/{domain,data,state}/cloud/browse/`.

**Current wiring status:** the cloud browse stack (`…/cloud/browse/`) is
implemented and tested, but currently has **0 production UI callers**
(`lib/src/online/ui/sheet/cloud_rows.dart` still renders dimmed placeholder
rows, and `lib/src/library/state/cloud/browse/cloud_browse_providers.dart` is
an unimported barrel).

- **Capability contracts.** `LibraryCloudBrowse` (`SubsonicLibraryBrowse`:
  50-item `getAlbumList2` pages with base64url offset tokens, single-page
  `getArtists`/`getPlaylists`, `search3` with 5 first-page songs / 50 next /
  20 album & artist shelves) and `FolderCloudBrowse` (`WebDavFolderBrowse` via
  shared `webDavDepth1`, `supportsServerSearch == false`, single page).
  `browseFor(provider, uid)` maps adapters; callers check capabilities with
  `is LibraryCloudBrowse` / `is FolderCloudBrowse`.
- **`AccountBrowseRunner` (`account_browse_runner.dart`).** Runs interactive
  browse calls (`SourcePriority.interactive`, 10 s `defaultTimeout`) for the
  single viewed account of a cloud kind (`viewedCloudAccountUidProvider(kind)`).
  `accountBrowseRunnerProvider(kind)` is the sole caller of `setViewedAccount`;
  a monotonic account generation blocks `A -> B -> A` resurrection;
  `checkBeforeDispatch` rechecks cancel, generation, `needsLogin`, and offline
  before every remote call; 401/`authFailed` calls
  `cloudSyncProvider.reportAuthFailed(uid)`. `OneShotStorageLookup` resolves
  `cloudStorageProvider(uid)` once without Riverpod retry backoffs (10 s
  bounded timer for background callers). `touch(uid)` runs only on content open
  (detail or non-root folder page 1).
- **Provider lifetimes.** Page, detail (`cloudAlbumDetailProvider`,
  `cloudArtistDetailProvider`, `cloudPlaylistDetailProvider`), folder, cover
  (`cloudBrowseCoverProvider`), and search (`CloudSearchController`, 300 ms
  debounce; offline local filter via `filterListedFolderEntries` when
  `!supportsServerSearch`) providers are `autoDispose` and cancel their
  `CancelToken` on dispose. The core lookup/service family providers in
  `cloud_browse_lookup.dart` (`viewedCloudAccountUidProvider`,
  `viewedCloudAccountProvider`, `accountBrowseRunnerProvider`,
  `libraryBrowseServiceProvider`, `folderBrowseServiceProvider`) are currently
  plain keep-alive `Provider.family` (not `autoDispose`).
- **Services and caches.** `LibraryBrowseService` and `FolderBrowseService`
  reserve per-`(uid, target)` page generations on page-1 dispatches so
  superseded pages cannot pollute `BrowseSessionCache` (64-entry/kind LRU) or
  pair fresh page 1 with stale page 2. `FolderBrowseController` tracks the
  breadcrumb trail and updates `FolderSessionEntries` (`replaceLevel` only on
  explicit refresh or complete final page). `BrowseCoverCache` (200-image LRU,
  `browseCoverSize` rounds `2 * cardPx` to 300 or 600 px) checks
  `LocalLibraryCoverReader` (account-scoped `source_id`, offline-capable)
  before fetching through the runner (still fetches on metered networks; caches
  non-image/empty responses as no-cover, never transient errors).
- **`BrowseTrackWriter` (`browseTrackWriterProvider`).** `ensureTrack` inserts
  or promotes `CloudSongItem`s in one transaction (never downgrading `present`
  to `remote` or overwriting existing tags; clears stale `cloud_gone`; Subsonic
  uses `buildSubsonicTrackRow` with `remoteRef`; WebDAV uses `present` inside
  live folders else `remote`). `addToLibrary` (1..1000 `maxBrowseLibraryAdd`)
  adds remote membership in the same transaction and then imports distinct
  Subsonic covers asynchronously with a 10 s `OneShotStorageLookup` (must be
  called outside any outer transaction). Returning `List<TrackId>` feeds
  standard library play actions directly.

## Cloud accounts UI, Settings, and First run

- **Routes (`lib/src/online/ui/cloud/cloud_routes.dart`, `cloudRoutes()`).**
  Mounted under `/online` by `OnlineExtension` (unknown `:kind` redirects to
  `/online`; `CloudKind` = `subsonic`, `webdav`):
  - `/online/cloud/:kind/accounts` -> `CloudAccountListPage` (rows, sync status
    band, rescan actions, delete dialog).
  - `/online/cloud/:kind/accounts/add` -> `CloudAccountFormPage` (optional
    `AccountPrefill` extra; `openCloudAccountReAdd` loads prefill without
    password).
  - `/online/cloud/:kind/accounts/:uid/folder` -> `CloudFolderPickerPage`
    (`FolderCloudPickerSource` over `KFolderPickerBody`, `afterAdd` extra).
  - `/online/cloud/:kind/accounts/:uid` -> `CloudAccountFormPage` (edit;
    `openCloudAccountPage`).
  - Add/edit connect and root probes run through `checkingRepository`
    (`cloud_account_states_impl.dart`), enforcing a shared 10 s budget tied to
    route cancellation so late responses never commit after leaving.
  - `showCloudKindSheet` (`cloud_kind_sheet.dart`) chooses between Subsonic and
    WebDAV.
- **Settings › Library › Cloud (`lib/src/screens/settings/ui/library/cloud_settings_section.dart`).**
  Renders only when at least one live `webdav` account exists. Exposes
  `cloud.useMeteredData` (mobile only) and `cloud.fullRescanInterval` picker
  (`launch`, `15m`, `1h`, `6h`, `1d` default, `7d`).
- **First run (`lib/src/screens/first_run/`).** `CloudSection` lists live cloud
  accounts and opens `showCloudKindSheet` -> `CloudAccountFormPage` (and
  WebDAV `CloudFolderPickerPage`) pushed onto `firstRunPath` (`/welcome`) via
  `state.extra` (`first_run_registration.dart`) so the app shell is never built
  behind setup. Any connected cloud account satisfies the first-run completion
  gate in `FirstRunPage` alongside local folders.

## Settings keys

| Key | Type | Default | Owner / notes |
|---|---|---|---|
| `cloud.accounts` | JSON object | `{}` | `cloudAccountPrefsProvider`: selected uid per kind + last-use timestamps |
| `cloud.fullRescanInterval` | `String` | `'1d'` | `cloudFullRescanIntervalProvider`: `launch`, `15m`, `1h`, `6h`, `1d`, `7d` |
| `cloud.useMeteredData` | `bool` | `false` | `cloudUseMeteredDataProvider`: allow WebDAV background sync on metered networks |
