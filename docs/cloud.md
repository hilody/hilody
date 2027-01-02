# Cloud sources

Read when changing user-source HTTP (`hilody-cloud/packages/hilody_source_api/lib/src/net/`), Subsonic/WebDAV
adapters (`hilody-cloud/packages/hilody_{subsonic,webdav}/`), cloud accounts, sync, range
tags, cloud playback/lyrics, cloud browse (`lib/src/library/{domain,data,state}/cloud/`),
or cloud UI (`lib/src/online/ui/cloud/`, `Settings › Library › Cloud`, first run).
Related: [platform.md](platform.md), [library-scan.md](library-scan.md),
[library.md](library.md), [stream-proxy.md](stream-proxy.md), [lyrics.md](lyrics.md),
[online-sources.md](online-sources.md).

## The source packages (`hilody-cloud`)

`hilody_source_api`, `hilody_subsonic`, `hilody_webdav` and `hilody_server_ui` (the
sign-in form of Subsonic and WebDAV) live in
[hilody/hilody-cloud](https://github.com/hilody/hilody-cloud); a path here that starts with
`hilody-cloud/` is in that repository. The app takes them through git, all four from one
commit: the `&cloud-ref` of `pubspec.yaml`, which must be on `main` there (CI job
`Source pin`). `CloudAccountFormPage` wires the form to the accounts and routes of the app
through `ServerAccountApp`; the words and rules of the form are in the package.

`hilody_server_ui` builds on `hilody_ui`, and in the app it gets the one of this checkout.
So an API of `hilody_ui` that it uses changes in two steps: add the new API here, move the
package to it in `hilody-cloud`, pin that commit, and only then remove the old API.

Their own CI does not build the app, so a change that breaks the app must show up before it
reaches `main`:

1. Work on both at once: clone `hilody-cloud` beside this repository and point at it from
   `pubspec_overrides.yaml` here (git ignores the file):

   ```yaml
   dependency_overrides:
     hilody_source_api:
       path: ../hilody-cloud/packages/hilody_source_api
     hilody_webdav:
       path: ../hilody-cloud/packages/hilody_webdav
   ```

   Overriding `hilody_subsonic`, `hilody_webdav` or `hilody_server_ui` needs
   `hilody_source_api` overridden too, or pub refuses; `hilody_source_api` alone is fine.
2. Open a pull request in `hilody-cloud`; its CI must pass.
3. If it changes the `lib/` of a package the app uses, open a draft pull request here that
   pins the last commit of that branch: set `ref`, remove `pubspec_overrides.yaml`, run
   `flutter pub get` and commit the lock. Every job must pass except `Source pin` and `Gate`. Link the draft in the
   `hilody-cloud` pull request. Any other change skips this step.
4. Merge the `hilody-cloud` pull request.
5. Pin the commit that is now on `main` the same way. Merge when every job passes,
   `Source pin` included.

## Track edits across sync and moves

Cloud writers resolve the UID and merge `track_edits` inside the snapshot
transaction. A returning cloud or plugin UID reclaims saved edits on insert.
New local files and M3U placeholders skip UIDs reserved by orphan edits.

Only real tag or server metadata reads refresh `source`. When the new source
exceeds 16 KiB the writer logs a warning and stores SQL NULL alongside the
new snapshot. Listings and errors leave the raw source alone. WebDAV renames
use the same read rules as enrichment. If enriched tags have no saved source,
listing keeps those columns and schedules another read for healthy tracks.

Subsonic relinking matches edited candidates against the original title,
artists and album in `source` and the stored duration. Missing or corrupt
sources are insufficient evidence. A successful move keeps its UID and
reuses the edits loaded in that transaction. A changed source can trigger a
full detail refresh even when the server fingerprint stays the same.

## User-source network

User-added servers use `hilody-cloud/packages/hilody_source_api/lib/src/net/` exclusively (plugins keep
`PluginHttpClient`).

- **`SourceAddress.parse` (`hilody-cloud/packages/hilody_source_api/lib/src/net/source_address.dart`):**
  `http`/`https`, any host (DNS, `.local`, LAN, CGNAT, loopback, IPv6), optional
  port/path; rejects credentials, query, fragment, other schemes; lowercases
  scheme/host, drops default ports and trailing `/` -> canonical text + `hostKey`
  (`host:port`).
- **`SourceHttpClient` (`hilody-cloud/packages/hilody_source_api/lib/src/net/source_http_client.dart`):**
  one `dart:io` `HttpClient` (`connectTimeout` 10 s, `idleTimeout` 30 s,
  `defaultDeadline` 30 s, `findProxy: DIRECT`), accepting any TLS cert on that
  client only (tests confine `badCertificateCallback` to the package's `src/net/`,
  forbid it in the app's `lib/`, and ban `HttpOverrides.global` in both).
- **Redirects, limits, retries:** manual redirects (<= 5) only to the same origin
  (scheme, host, effective port) or an `http`->`https` upgrade on the same host
  with the same port or 80->443; anything else is `redirectRefused` before
  credentials or bodies are resent.
  `send` caps at 32 MiB (`sourceMaxApiBytes`) with `deadlineIncludesQueue`
  (default `false`: ordinary `scan` starts after slot; `true` or non-scan
  includes queue/backoff wait); `openStream`/`openRange` unbounded (`openRange`
  requests identity). Pre-response drops retry once after 1 s (never `POST`);
  HTTP errors never retry; 429/503 -> `rateLimited` + `Retry-After`.
  Interactive and `deadlineIncludesQueue` calls fail fast with `rateLimited`
  when an active host 429/503 pause exceeds their deadline, or return
  `rateLimited` if their deadline expires while queued behind a pause.
  Closing the client cancels its queued requests, including scans waiting for
  backoff, and releases permits granted during shutdown.
- **`SourceNetError`:** `unreachable`, `timeout`, `offline`, `redirectRefused`,
  `rateLimited`, `protocol`, `cancelled`. Never logs URL/host/path/query/headers.
- **`HostLimiter` (`hilody-cloud/packages/hilody_source_api/lib/src/net/host_limiter.dart`):** shared per
  `host:port` across sync, playback, lyrics, browse, refreshes. Pools: `scan` 4
  (2 `metered`/`unknown` `NetworkCost`), `playback` 2, `interactive` 2;
  playback/interactive never wait behind scans. 429/503 or 3 consecutive timeouts
  (incl. connect) back off host (`Retry-After`, else 2 s doubling to 5 min);
  scans wait, interactive requests fail fast when an active 429/503 pause
  exceeds their deadline, and playback skips wait (still feeds backoff). A
  normal response resets the timeout streak and growing backoff level without
  clearing an active 429/503 pause's reason until that pause expires; shorter
  overlapping 429/503 responses do not overwrite a longer pause's status/expiry.
- **iOS local network:** needs `NSLocalNetworkUsageDescription` in
  `ios/Runner/Info.plist`; refusal -> `unreachable`.

## Accounts, library folders, and sync

Code: `lib/src/library/{domain,data,state}/cloud/`.

- **Root wiring (`lib/hilody.dart`):** `buildHilodyRoot` installs
  `cloudServicesOverride` (`CloudConnections`, `CloudTagDecoder`,
  `SaveCloudCover`, metering;
  creates/disposes a `HostLimiter` wired to `networkCostProvider` when `limiter`
  is omitted) and `cloudAppOverrides` (`cloudRemotePlaybackOverride`,
  `cloudLyricsOverride`, `cloudSongRefreshOverride`,
  `cloudAccountStatesAppOverride`, `openCloudAccountOverride`,
  `openCloudAccountNoticeOverride`, `openCloudAccountReAddOverride`), and watches
  `cloudSyncProvider`, `cloudPlayTouchBootstrapProvider` and
  `cloudLoginCleanupProvider`. `cloudAccountsProvider`
  watches live accounts newest-first without credentials.
  Every kind but `local` and `plugin` is an account: one of a source this build
  does not have is kept. The sources sheet lists such accounts under
  "Unsupported accounts" (`accounts/unsupported_accounts.dart`), where they can
  be removed; nothing opens or writes to them before that. Every other screen
  shows none of them (`cloudKindOf`).
  A source is registered in `online_extension.dart` for the built-in ones and
  through `ExtensionRegistry.addCloudSource` for others. Adding a source is one
  registered entry, with no change in `lib/src/`: the pages, menus and scans
  follow its traits and take its name from the entry.
  `test/online/cloud/cloud_source_names_test.dart` fails when a file of the app
  names a source, and `fake_cloud_journey_test.dart` runs two fake ones.
  `sharesWithAi: false` keeps every song of a source from the AI
  ([ai.md](ai.md#sources-kept-from-the-ai)).
  A source changes the pages only through optional fields of its
  `CloudSourceEntry`; without one the page is as before:

  | Field | Where |
  |---|---|
  | `lockedText`, `lapsedText` | the text of the locked page without Pro, and after a lapsed check |
  | `rescanTexts` | the line under "rescan everything", and what is said before it, which then asks first |
  | `folderRow` | icon, name and line 2 of a folder in `CloudLibrarySection`, on the root page, at the head of its ⋮ menu (the parent path moves to line 3) and in search results (instead of the parent path). On those rows line 3 counts the files as songs, and says "in the Library" only when not `rootIsLibrary` |
  | `folderRemoveTexts` | `CloudFolderRemoveTexts`: the line under "remove from library" (`hint`), the question's line about the server (`detail`) and, optionally, its first line (`body`) and button (`confirm`) |
  | `libraryEmptyText` | the line under Library on the account page while it has no folder; the common one names ⋮ "Add to library", which a `rootIsLibrary` source cannot offer |
  | `needsLoginText` | the sentence of an account that has to sign in again, on the whole-page view and the account page's notice |
  | `libraryAddRows` | replaces "add folder" in `CloudLibrarySection` |
  | `rootTop`, `rootEmpty` | above the folders of an account's root page, and the whole page while it has none; rows under the folders are `folderInserts` |
  | `rootIsLibrary` | the root page lists the Library folders: a removed one leaves it at once, whatever the source still lists, and an added one has it read again. A Library folder that a scan has listed whole is shown from the Library, not asked of the source (below) |
  | `about` | a section of Settings › About, one per distinct section |
  | `folderEmptyText` | title and sentence of an empty folder below the root; `folderInserts` rows still follow |
  | `folderErrorText` | title and sentence of the error page of a folder below the root (retry stays); null = the common ones |
  | `busyTexts` | a source of folders only: the strip while its list or search is limited (below) |
  | `unreachableText` | what to check when the source cannot be reached (notice and error page), for a source that is not the user's server; null = the common lines |
  | `accountDetail` | the line under an account's name in the account list and the account sheet, in place of the address; null or empty = no line |

  **A folder shown from the Library** (only `rootIsLibrary`). "Listed whole" is a
  checkpoint of the folder in `source_mounts.scan_cursor` outside `partial`. Its
  songs come from `tracks` (every status but `missing`), newest first, 200 a page;
  the source is not asked, so no rate limit applies. Pull-to-refresh scans that
  folder and reads it again; so does the end of a scan while the page is open, and
  the song in view stays. While the page lives it keeps reading the Library, also
  during a scan and after a failed one: a notice stands over the rows. A folder no
  scan has listed whole is browsed at the source as before, and one list never
  mixes the two.

  **Rows of a folder page.** A file with a row in `tracks` shows that row's title
  (file name when blank), artist, duration and cover, also before its tags are
  read. While the page is open, writes to `tracks` are gathered for a second and
  the rows shown are read again from the database: the source is not asked, and
  the list and its place stay.

  A file without a row shows `listedTitle`, `listedArtist` and `listedDuration`
  of its listing; playing or queueing it writes them into an unread row
  (`tags_version` 0), as a scan does, so the tags are still read. With
  `listedCover` a row on screen with no local artwork and no `cover_key` of its
  own asks `fetchCover(locator)` through `cloudBrowseCoverProvider`:
  `BrowseCoverCache.maxFileFetches` at a time. A request already sent runs to
  its end when its row leaves and keeps its place until then. No cover is
  remembered for the session, and after a limit the account is not asked until
  its pause is over.

  A list read again (at the source) that stops before it has a row, on a limit,
  an error that may pass (`keepsRowsOn`), no network or the page limit, keeps the
  rows it showed and says why; only the end of the folder empties it. A refused
  or unreadable sign-in and `notFound` at the first page still replace it.

  A failed account status of such an error does not replace a folder page that
  searches, is below the root or shows rows: the account's strip stands over it.

  With `busyTexts` the strip also shows when a next page is limited (the footer
  then says nothing), its retry is locked while `SourceError.retryAfter` counts
  down, and the page reads on once by itself, however long the pause is. A
  second limited answer is not retried by itself, nor is a complete list that
  the user has scrolled (its first page would replace it). A search or a change
  of the scan does not start the count again. The strip takes half of the page
  at most, then scrolls. A limited scan keeps the common strip; when both are
  limited only the list's shows.

  A source's own account page may take `CloudLibrarySection` and
  `RescanActions`, and `FolderLocation(sourceUid: accountUid, key: folderKey)`
  is the Library › Folders page of one of its folders.
  The state of an account on a song row (`cloudAccountStatesAppOverride`,
  `cloudAvailabilityOf`) is decided in this order: removed, `unusable` (no
  source for the kind, or its Pro feature is locked), gone, then the sync
  status. The licence changes it while the app runs, without a database write.
- **Connections (`CloudConnections`, `data/cloud/cloud_connections.dart`):**
  the only place that opens a provider of a registered `CloudSource`; whoever
  opens one gives it back, which closes a `ClosableProvider`. `openAccount`
  opens a stored account, `openCheck` only checks a login (no account uid),
  `usable` also refuses a locked kind. A provider whose `RemoteScanProvider`
  does not match `traits.scansIntoLibrary`, or whose `SongRefreshProvider` does
  not match `traits.refreshesSongs`, throws `CloudSourceMisconfigured`.
  What is still open starts to close with the services, which does not wait for
  it, and is closed by a before-exit hook, which does.
- **Borrowing:** `CloudConnections` alone counts who is using a provider.
  Whoever uses one that another may give back borrows it (`borrow`, or `use`
  around one body). `giveBack` closes only after the last borrower, and its
  future completes then; a later borrow fails with a `cancelled` `SourceError`;
  `closeAll` waits 500 ms for borrowers and then closes anyway. A Riverpod listener
  is not enough, because `invalidate` disposes a provider that is listened to.
  Who opens and gives back, and who borrows:

  | Opens and gives back | Borrows |
  |---|---|
  | `cloudStorageProvider` | browse and file cover lookups (until the call ends), `BrowseTrackWriter` cover imports (`OneShotStorageLookup.use`), folder picker (one level) |
  | `CloudAccountSessions` (one per account) | a playback stream until it ends, `CloudTrackBytes` until the body is closed (a body nobody listens to: `ProxyLimits.openDeadline`), lyrics, song refresh, sidecar cover on play |
  | add, edit, `addSignedIn`, `signInAgain` (`openCheck`) | the login check and probes, which may outlive their 10 s limit |
  | `remove` (`openAccount`, to sign out) | nothing: a sign out that hangs loses its connection |
  | `withCloudAccount` (the session's provider) | its `body` |
  | `retryCloudAccount` | its `connect` |
  | sync, cover-miss recovery | nothing: their own provider, given back after the work |
- **Lifecycle (`CloudAccountRepository`):** connects before adding, writing
  the address the source normalizes (`CloudSource.normalizeRoot`; a `root` or
  `account` the sign-in answers replaces the typed one), `sources`, and enabled
  `source_mounts` in one
  transaction. Live duplicate -> `AlreadyAdded`; matching tombstone revives
  identity and library folders. Removal (`retireCloudAccount`) drops all
  `saved_items` of the account, retires every track from the Library (both
  WebDAV folder/`in_library` tracks and Subsonic `remote` additions, including
  songs held only by dropped saved albums/playlists) unless held by Favorites or
  a live user playlist (`cloudAccountRetainedTrackSql`, which stays dimmed as a
  `remote` reference; history keeps song titles), strips credentials, and prunes
  prefs (`reAddPrefill` omits passwords). The delete dialog reads visible and
  leaving counts in one snapshot (`cloudAccountDeleteCounts`) sharing the same
  retention predicate.
- **Credentials:** persist `ConnectionResult.auth`
  unchanged (`storedAuth` on restore, `password` on login). Only
  `lib/src/library/data/cloud/cloud_credentials.dart` touches top-level `auth`
  (`cloudOptions` for non-secrets). Empty password on edit keeps the saved secret
  only for the same server (`CloudSource.sameServer`; for HTTP sources scheme,
  host, effective port, path may change); a
  server change returns `NeedsPassword` before connecting. The "add as new
  account" prefill is bound to its original origin: leaving it clears the field
  and submit never sends the saved secret elsewhere. Never log source rows, raw config, provider args, or
  prefills. `SubsonicSource` and `WebDavSource`
  (`hilody-cloud/packages/hilody_subsonic/`, `hilody-cloud/packages/hilody_webdav/`) build the providers
  and their browse adapters.
- **Edits & WebDAV probing:** display-name edits are local. Changed WebDAV
  address probes <= 5 locators at Depth 0 via `probe` (fallback: folder keys):
  >= 1 hit or no samples -> address-only change; all not-found -> atomic rebase
  (after confirming drops) or in-memory `DifferentRoot` prefill without cancelling
  active scan; other errors abort. Connection edits keep uid and invalidate device
  scan state. Subsonic retry applies only the latest attempt for an unchanged
  account. Changing server or username cancels active browse requests,
  invalidates cached pages, details, covers and local search entries for that
  UID, and reissues an active search query once on the rebuilt runner.
- **Subsonic scope:** connection + saved refs only; its source does not scan
  (`scansIntoLibrary` false), so sync skips it and folder/scan reject it (errors
  publish via `CloudSyncController`).
- **Selection prefs (`cloud.accounts`):** selected uid/kind + last-use
  (`cloudAccountPrefsProvider`). `select` on choice, `touch` on content/playback
  open; pass newest-first live uids to `viewing`/`sorted` (ties keep creation).
- **Library folders (WebDAV):** the account edit page lists them
  (`online/ui/cloud/accounts/library_section.dart`: rows like Settings › Music
  folders, × with the shared remove dialog, "Thêm thư mục" through the shared
  picker; the whole-account row is titled with the account name); live library
  folders appear as roots in Library › Folders (`docs/library.md`); Subsonic
  has none. Listing reads live roots/run; empty key covers
  whole account. Adding parent absorbs children and returns undo receipt;
  `coverOf` checks opaque ids + trail; DB scope uses `libraryFolderTracks` indexed
  ranges. Mutations cancel + drain account queue first: removal hides ordinary
  tracks (saved songs stay `remote`); add/undo triggers full scan for affected
  keys keeping unrelated checkpoints.
- **Songs directly in the folder (`CloudSourceTraits.songsDirectlyInFolder`):**
  for a scanning source whose locator is `<folder>/<ids…>/<file name>`. The
  folder key is the first part; the ids are never shown. `tracks.rel_path`
  stays the locator (such a source leaves `CloudSongItem.relPath` empty), and
  `songFolderOf` / `songPathText` (`library/domain/cloud/song_folder.dart`)
  derive the folder, the tree path and the shown path from it: the Folders
  tree and song scopes (no `direct` condition under such a folder), "Go to
  folder", folder counts, album grouping by folder
  (`AlbumGrouping.songsDirectlyKinds`), Song info and the tag editor.
  `addLibraryFolder(uid, key, displayPath:)` stores the folder's name, which
  may hold `/`; other sources ignore the argument. Adding a folder that is
  there renames it (no track or scan node changes), and the folder browser does
  the same when the server lists a new name. A blank name never replaces the
  stored one; adding without a name keeps it, also for a removed folder, and a
  folder that never had one is refused. A song whose folder was never added
  shows its file name only. The folder picker does not open a "music" folder by
  itself and cannot take the whole account.
- **Sync & enrichment (`CloudSyncController`, `ListingRunner`, `EnrichRunner`):**
  the traits of the registered source decide who is scanned. A kind without a
  source, or one that does not scan, is left alone. A locked source is skipped in
  the background and a manual scan throws `CloudSourceBlocked`; neither changes
  the status, and a pass that already runs is not stopped.
  `startSchedule` checks accounts that scan at startup and every 5 min (`every`) while
  `cloudSyncProvider` lives, calling `resumeWaiting()` on `unmetered`. Missing/expired
  checkpoints (`cloud.fullRescanInterval`, default `'1d'`) force full traversal;
  reliable unchanged tree etag skips between full scans. A rescan the user asks
  for (`fullRescan`) first drops the scan nodes and folder checkpoints
  (`restartListing`), once per press, so the source walks from the start even if
  the pass fails, waits for Wi-Fi or the app closes. A folder added to the
  Library stays owed a full scan until a pass has walked it, also when an edit
  of the account cuts that pass short: a new one starts right after it.
  Metered sync defaults off (`cloud.useMeteredData`; explicit full scan
  overrides). Each page commits
  deltas/nodes/checkpoint atomically; partial marker stops restarted traversals
  marking earlier pages missing; unknown cursor restarts full scan; out-of-scope
  rejected; only clean `completeScope` marks missing. Moves reconcile 1-to-1 by
  file ID or `(size, etag)` (drop both checkpoints if unproven); renames at
  constant revision rebuild `name_key` and filename-derived title fields while
  keeping tagged titles, and audio revision changes clear stale `cover_key`.
  A listing may name a song (`RemoteEntry.title`, `artist`, `duration`; a source
  that leaves them null keeps file names). The names stand in while no read has
  reached the row (`tags_version` 0, no codec or album): they are written with a
  new or replaced file and again only when they or the file name change. A tag
  read replaces them; a blank tag or an unreadable file keeps them
  (`standIn` of `PendingTrackSnapshot`). A listing never rewrites a read row or
  one with `track_edits`, and a read does not fill a field the user edited; the
  names it kept are stored as the original of that edit.
  Tag enrichment runs scan-priority range reads (4 workers, 2 metered) with
  user `LibraryReadRules` and records `cloudTagsVersion` (`6` in
  `cloud_versions.dart`, separate from local `tagsPassVersion` so local tag
  bumps do not re-read cloud rows), persists `cover_colors`, and resolves
  affected albums via `runLibraryPasses` (`albumResolvePass`). A range page
  fetches up to 4 missing embedded pictures (8 MiB or less each) at once before
  the covers are made in order, and logs its count and seconds at INFO (not
  printed in release) and the songs a source error skipped at WARNING. A read
  that times out or gets no answer (`unreachable` without a status) costs only
  its song until the next pass. The pass ends as a lost connection, and nothing
  more is sent, after at least 3 in a row over at least 20 s, or 48 in a row
  (one stall fails many reads together); any answer, a refusal too, starts the
  count again. After such an end the next pass starts at the following page and
  wraps. For a `ThumbnailProvider` a picture not read with the
  tags is not downloaded: `fetchCover` of the song stands for it (the file is
  read when the source has none) and the row is left at `cloudCoverDeferred`,
  never over a picture it already shows. Writes verify
  visibility/locator/revision in tx; transient errors stay pending (wrap cursor),
  permanent record pass version; `coverMissesProvider` triggers
  `recoverEvictedCloudCovers` (asks the traits of each account's source: resets
  `cover_scan_version = 0` for evicted cloud rows; a source that scans gets
  background enrichment via `CloudSyncController.requestEnrich` respecting user
  pause, per-account queue, backoff, login, and Wi-Fi wait — regular syncs also
  count and recover both `present` and saved `remote` covers; one that does not
  has its stored `cover_src` imported again, with a fresh child cancel token per
  job, unless it is locked; a kind without a source is untouched); post-pass runs
  `duplicateHidingProvider.apply()`, `repairLegacyMissingPolicyExcluded`, and
  `collectOrphanTracks`.
  `reportAuthFailed` cancels token, invalidates queued scans, blocks retries until
  `clearAuthFailed`. 429/503 honour `Retry-After` (1 min fallback). Pausing
  enrichment cancels only the active task (keeping queued full rescans) and
  preserves pending work so resume skips listing. Late progress, cancellation,
  and folder-removal reconciliation leave Resume available while paused pending
  work remains (with Wi-Fi waiting and login precedence). A full request during
  backoff runs on the next permitted listing. Edits retain a pending Wi-Fi wait.
  Scheduler passes run serially, launching each idle scanning account without
  awaiting it (a per-account busy check stops duplicate queueing), and skip
  missing accounts. A network the system reports again after none starts a pass
  at once, under the same metered rule, and drops an offline failure (the only
  way out for a source with no scan). Unexpected scheduler, background scan, reconcile, paged list
  and search errors log operation and type only.
  Account totals follow live visible library membership (including saved remote
  songs), while tag progress uses completed plus remaining work.
- **Connection recovery:** bytes the source just sent for a stream (first open,
  seek, reconnect, next chunk), an online browse or a retry clears the account's
  unreachable status immediately (playing bytes already held does not). A
  background pass keeps that status, with no progress of its own, until the
  server answers it. Wi-Fi coming back starts such a pass at once. An account
  with no Library folder has no pass that asks the server: it stays marked until
  a browse, a stream or a retry. A pass the user asks for shows its progress.
  Dimmed unreachable
  songs still attempt playback on tap, swipe, grid card, and queue row. Login,
  removed and gone rows keep their existing actions; an offline row says there is
  no network, and a tap (not a swipe) offers Try again. An `unusable` row
  (`cloudTrackBlock`) says why (not in this build, or needs Hilody Pro) in the
  secondary colour and has no button; a removed account of such a source is not
  offered "Add again". A gone row is checked again on a tap only when its source
  `refreshesSongs`.

## Pro lapse and local copies

A source locked because the licence **lapsed** (the device did not reach the
licence server in time) still plays the songs already kept on the device.
Signing out of Pro or a revocation locks them too.

A `LicenseService` says so by also implementing `LicenseLapse`
(`extension/domain/license.dart`); without it nothing ever lapses.
`cloudSourceLapsedProvider(kind)` follows `changes`, and the player
(`LocalCopyResolver`), rows and song menus (`shownWithCopy`) and the offline
note all ask it, so a lit row always plays.

What a Pro build's `lapsed(feature)` returns:

| Account state | `statusOf` | `lapsed` |
|---|---|---|
| Pro active, or grace ending | `granted` | false |
| Signed in, grace expired, the old token had the feature | `locked` | **true** |
| Signed in, grace expired, no readable token, or one without the feature | `locked` | false |
| Pro revoked, no Pro | `locked` | false |
| Signed out, session ended | `locked` | false |

- "Grace expired" alone is not enough: the app also shows it when no token can
  be read, so the old token must be checked. After a restart with an expired
  token, that is the payload the verifier returns with its "expired" rejection.
- Every change of the answer is emitted on `changes`, also from lapsed to
  revoked, where `statusOf` stays `locked`.
- The keeper must still list the copies in `LocalCopies.ready` while lapsed.

## Logins in the device keyring

For a source with `CloudSourceTraits.loginInKeyring`; Subsonic and WebDAV keep
`config_json.auth`. Code: `cloud_login_vault.dart`, `platform/domain/secret_store.dart`.

- `credential_ref` names the entry `hilody.cloud.<account uid>.<random>`, new at
  every sign-in, and is also `CloudOpenRequest.loginGeneration`. The source gets
  `CloudOpenRequest.login` instead of `storedAuth` and reads it at its first
  network call; nothing stored means `authFailed`. `write` does nothing once the
  row names another entry or the account is removed.
- `add`, and `edit` that changes the login, throw `StateError` for such a source.
  Renaming still goes through `edit`.
- Before an entry is stored or deleted its name goes on a waiting list in
  `SettingsStore` (`library.cloud_login_waiting`, flushed). After the first
  frame `cloudLoginCleanupProvider` deletes the waiting entries, and those of
  removed rows, that no live account names. The keyring is never listed: other
  installs of one user share it.
- Every change holds a lock per account; take it before `AccountSync.exclusive`.
  Removing works also when the build has no source of the kind.
- A keyring call is given up after 3 seconds, one at a time. It may still happen,
  so a given-up write keeps its name on the list until the next start. The error
  is `unreachable` with `loginStoreUnavailable`: never `reportAuthFailed`,
  nothing is deleted, the pages offer Retry (the account page also a new
  sign-in).
- Android: `flutter_secure_storage` with `resetOnError: false` in its own
  namespace `hilody_sessions`, left out of backup and device transfer.
- **A finished sign-in:** the source's own page hands its new session to
  `CloudAccountRepository.addSignedIn` or `signInAgain`. The session is checked
  with `openCheck` (`storedAuth`), which must answer `ConnectionResult.account`;
  the check is closed before the account is written. From that call on the
  repository owns the session: it is kept, or signed out at the server, also
  when the licence refuses the source (not for a `signInAgain` of a uid that
  was never added: the kind is unknown). A sign out that follows a slow or
  failed check waits until that check has closed. A session is known by its
  content, so a page hands each one in once: one that was kept is answered
  without being opened again, one that was not is refused with `authFailed`
  (memory only, this run). The check has no time limit of its own; the caller
  gives it one (`cancel` or `checkingRepository`).
  `addSignedIn` answers `AlreadyAdded` only for a live account that has not been
  told to sign in again and whose stored login can be read (no network);
  otherwise the new session takes its place. `signInAgain` answers false for a
  sign-in of someone else.
  When a session that is not kept may still be alive (its sign out failed or
  did not finish in time), `sessionMayRemain[auth]` (`hilody_ui`) is true by the
  time the call answers; the page that handed `auth` in says so.
- **Sign out (`SignOutProvider`, optional):** `remove` calls it first, only for
  a kind this build has and only with a network, and waits 5 seconds at most.
  It removes the account whatever the answer, and answers false when a session
  may still be alive. The call is outside the account's lock, so the source may
  `write` its login meanwhile; nothing is changed before it, so an app killed
  there leaves a live account that needs a new sign-in. A sign-in stored while
  `remove` runs wins: the account stays and `remove` throws a `StateError`. A
  login it has asked the server to end no longer counts as signed in (memory
  only).
- **Telling the user (`CloudSourceEntry.signOut`, optional):** with it the
  delete question stays open and busy while `remove` runs, and the message
  afterwards says how to end the session (`failed`) when `remove` answered
  false, or `done` when it ended. The question closes after 10 seconds even
  when `remove` still runs; the message comes when it ends. `lead` and `kept`
  are the source's own first and last lines of the question. Without `signOut`
  the question closes at once.
- **Before anything is typed**, a sign-in page asks
  `cloudKeyringCheckProvider`: it writes an empty entry under a new name and
  deletes it (`CloudLoginVault.works`). False means the sign-in could not be
  kept. An entry it cannot delete stays on the waiting list for the next start.
- **A page of the source** borrows the account's connection with
  `withCloudAccount`, and shows `AccountStatusBand` with `cloudStatusProvider`.
  A flow that outlives its page (a notifier) uses `withCloudAccountFrom` with its
  `Ref`.
- **A source that puts root folders of an account back** (after a new sign-in)
  calls `refreshCloudRoot(ref, kind, uid)` once they are listed: the cached root
  is dropped, and a browser showing that root reads it again. A browser below
  the root stays where it is, and nothing is asked when none is alive. Not while
  a provider builds.
- **A source that now shows fewer folders of an account** calls
  `forgetCloudListings(ref, kind, uid)`: the folder pages read, the session
  entries, the listed folders and the kept searches of that account are dropped,
  and a browser or folder search showing it starts over at the root. Songs in the
  Library stay. Not while a provider builds.
- **A page that shows a secret** holds `secureScreenProvider` while the secret is
  on screen (`SecureScreen.hold`, release in `dispose`): Android blocks
  screenshots and recording until the last hold is released, other systems do
  nothing. Links open through `linkOpenerProvider`.

## Playback, play touch, and lyrics

- **`CloudAccountSessions` (`lib/src/library/data/cloud/playback/cloud_account_sessions.dart`):**
  watches live `sources` + `source_mounts`, caches one `StorageProvider`/uid
  (`providerFor` answers it or a `CloudProviderFailure`),
  ignoring viewed-account prefs so any live account plays, serves lyrics, and
  refreshes metadata. Credential/address edits or removals drop the session and
  notify listeners (stopping playthroughs + in-flight lyrics), then give the
  provider back. `providerFor` never asks for the licence.
- **Loopback playback (`CloudRemotePlayback`, `CloudRouteHandler`, `CloudUpstreamOpener`):**
  `cloudPlaybackProvider` -> `cloudRemotePlaybackProvider`; serves
  `source-cloud/<uid>/<trackId>` on its own loopback listener over `stream_proxy/`
  (`SourcePriority.playback`, `cloudSniffFormats`, sequential fallback;
  [stream-proxy.md](stream-proxy.md#cloud-route-source-cloud)).
- <a id="stored-cloud-songs"></a>**Stored cloud songs** (the
  [stream cache](stream-proxy.md#the-stream-cache), not used while the cache is off):
  a song is stored under `(sources.uid, locator)` as it plays, and a whole copy
  plays without any request to the server, so also while the server is off.
  Account, sign-in, `cloud_gone` and track status are checked first, as for the
  network, and so is `providerFor`; a session that already plays a whole copy
  goes on without a provider. The database says when the file changed, compared
  with what it said when the copy was made:

  | Column | Effect |
  |---|---|
  | `size_bytes`: both set, unlike | the copy is dropped (every source) |
  | `size_bytes`: empty before, set now | kept when it is the length of the stored file, else dropped once (every source) |
  | `revision`: both set, unlike | dropped, unless the source `refreshesSongs` |
  | `revision`: set before, empty now | kept with its old stamp |
  | `revision`: empty before, set now | dropped once, unless `refreshesSongs` |

  A source that `refreshesSongs` hashes tags into `revision`, so it is ignored
  there: a file replaced by one of the same size is heard from the old copy
  until its size changes. The `ETag` of an answer tells files apart during
  downloads; without one its `Last-Modified` does, only when the answer's
  `Date` is at least a minute later, since some servers date the answer
  instead of the file. A `KeepPolicyProvider` is asked before a
  song is stored, and again in the background when a whole copy plays while
  online; only its own "no" drops a copy. Requests nobody waits for (the last
  bytes of a song) use `SourcePriority.scan` and report nothing about the
  account, the song or the server status; the host limiter still sees them, so
  a 429 to one pauses scans and browsing there. The songs of an account are deleted when it
  is removed or its address or user name changes, also at the next start when
  the app was closed first, and never while the account list is unread. A new
  password keeps them. Each opened song logs its `tracks.uid`, sizes and
  whether it came from the store or the network.
- **`CloudPlayTouch` (`lib/src/library/state/cloud/cloud_play_touch.dart`):**
  `cloudPlayTouchBootstrapProvider` attaches to `openedPlayingProvider` only after
  `playerCreatedProvider` flips true (never creates player during build). Fires
  only once loaded with play intent active, deduped by `(entryId, loadId)`,
  updating `cloud.accounts` via `touch(uid)` (`touchThrottle` 1 min/account), and
  for live signed-in accounts whose source `refreshesSongs` schedules unawaited
  `CloudSongRefresh.refresh(trackId)` deduplicated in-flight and throttled
  per track (`refreshThrottle` 30 s, bounded 512-entry LRU; metadata auth and
  network errors stay on the metadata path without invalidating active playback,
  logged by kind/type only); `songDetailsProvider` (`cloudSongRefreshProvider`)
  and tapping a dimmed gone row (`cloudGoneRetryProvider`) share this
  throttle. A blocked source (`cloudSourceBlockProvider`) is asked for no song
  and no cover. For rows of a source that `hasFileNames`, missing `cover_key` with a
  stored `cover_src`,
  playback start imports the sidecar cover on demand via the shared
  `cloudSidecarCoverImportProvider`. WebDAV never refreshes tags on demand.
- **The source's small picture:** a browsed song with `listedCover`, when it is
  browsed for the Library or the queue (at most `maxBrowseEnsureCoverImports` at
  once) or played (`ThumbnailProvider`), has `fetchCover` of its own locator
  stored as `cover_key` (`CloudSidecarCoverImport.loadListed`). `tracks.cover_scan_version`
  remembers the answer, "none" too: `cloudThumbnailBeforePass` while the file's
  cover pass is due (a picture in the file then replaces it),
  `cloudThumbnailAsked` after, `cloudCoverDeferred` while the picture in the
  file waits for the song to be played: `CloudPlayTouch` then fetches it once at
  scan priority (`fetchDeferredCover`), cancels it when another song starts and
  tries again at the next play after a failure. A source without the mark is never asked about a
  song there: a WebDAV `fetchCover` of a song reads the whole file.
  After each sync pass, Library songs that were read and have no picture are
  asked too, one at a time and at most `maxListedCoversPerPass` a pass
  (`loadMissingListed`), so songs read earlier get one without a new tag read,
  also in an account with no Library folder; a refused request (rate limit,
  network) ends the pass, or the covers of a browse, and the next one goes on.
  It runs only when the sync may use the network.
- **`CloudLyrics` (`lib/src/library/domain/cloud/cloud_lyrics.dart`, `cloud_lyrics_impl.dart`):**
  `CloudLyricsImpl` (`cloudLyricsServiceProvider` -> `cloudLyricsProvider`) calls
  `StorageProvider.fetchLyrics` (Subsonic or WebDAV `.lrc`), keeps 512-entry
  session LRU miss cache (`maxMissed`, skipped while the provider's
  `LyricsCertainty.lyricsUncertain`, Subsonic `extensionsPending`;
  no transient caching), cancels in-flight + clears misses on drop
  (`clearAccount`), and reports auth errors via `reportAuthFailed` ([lyrics.md](lyrics.md)).

- **Track bytes (`CloudTrackBytes`, `playback/cloud_track_bytes.dart`):** the
  `TrackBytes` of cloud accounts, for work that is not playback. It serves the
  kinds `cloudSourceBlockProvider` allows; removed sources are left out.
  It waits for the account list, then calls `openRange` at
  `SourcePriority.scan`, so it never takes a playback slot and it waits out a
  host's backoff (the caller's cancel token ends the wait). 401 answers
  `needsLogin`; 403, Subsonic code 50 and any other 4xx without its own meaning
  answer `denied`; 404 and 410 answer `gone`; none of them changes the account.
  The head read is bounded by `ProxyLimits.openDeadline`, so a silent server
  answers `unreachable`. A 200 to
  a request from the middle restarts at offset 0; a compressed body, or a body
  from offset 0 that `sniffMedia` with `cloudSniffFormats` refuses, is
  `notAudio`. `validator` is the ETag only (Navidrome 0.65 sends none).
- **Keep policy (`KeepPolicyProvider`, optional):** a provider whose source
  forbids keeping some songs. `CloudTrackBytes.open`, the one way a kept copy
  is read (single song, folder or automatic), asks `mayKeep(locator)` before
  every read. "No" answers `denied` with `keepForbidden` set. A downloader
  (the Pro offline queue) must mark such a song failed and must not count it
  as the server or account refusing: no requeue, no account hold. A server's
  own refusal is `denied` without the flag. A failed or unanswered question
  (`ProxyLimits.openDeadline`) keeps nothing this time: `needsLogin`, `busy`
  and `offline` pass through, anything else is `unreachable`. A question given
  up (timeout, cancel) keeps the connection lent until it really ends. A
  provider without it is asked nothing.

## Subsonic adapter

Code: `hilody-cloud/packages/hilody_subsonic/`, `lib/src/library/data/cloud/subsonic/`.

- **Passive adapter:** `StorageProvider` and `SongRefreshProvider` (no scheduled
  job, scanner, folder tree, or cursor; folder calls return protocol error).
  Browse uses `SubsonicClient.api`; browse and `fetchSong` share
  `subsonicSongItem`.
- **Auth, protocol, lazy extensions:** ping sends `'1.16.1'` with 16-byte hex
  salt + `MD5(utf8(password) + salt)`; only code 41 retries LDAP `enc:` hex.
  Codes 40/50 and HTTP 401/403 -> `authFailed`. `getOpenSubsonicExtensions`
  enables `formPost` (JSON) and `songLyrics`; binary endpoints use `GET` (32 MiB
  cap; structured stream error bodies <= 64 KiB, `errorBodyTimeout` 10 s).
  `SubsonicClient.restore` lazily negotiates extensions (`ensureExtensions`) on
  first eligible API/lyrics call at `SourcePriority.interactive` (`probeDeadline`
  10 s, `probeRetryCooldown` 1 min, per-waiter cancel, safe GET/legacy fallback
  while `extensionsPending`), checking the caller's deadline against active and
  incoming host rate-limit pauses before and during the wait while keeping the
  shared probe independently cancellable for other waiters. Stored auth (`{mode:"token",t,s}` /
  `{mode:"password",p}`) is secret — never log auth or URLs.
- **Song identity, covers, refresh:** `buildServerTagsRow`
  (`cloud_row_builder.dart`, wrapped by `buildCloudItemRow`, which reads the
  item's `serverTags`) sets opaque song ID
  as `locator`, empty `rel_path` (never match by tags), and `cloudTagsVersion`
  (`6`); revision hashes canonical sorted-key JSON (`null` for compact browse)
  after normalizing non-finite numbers in `replayGain`. `SubsonicSong.fromJson`
  maps OpenSubsonic `replayGain` (ignoring invalid/non-finite fields and old
  Navidrome all-zero placeholders). `CloudCoverRefImport`
  stores image ID in `track_details.cover_src`, dedupes `(source, coverRef)`,
  rejects XML/JSON/non-image 200s, imports temp file <= 32 MiB, and writes
  `cover_colors` with `cover_key`.
  `CloudSongRefresh` (`cloud_song_refresh.dart`, wired via `CloudPlayTouch`,
  `songDetailsProvider`, and `cloudGoneRetryProvider`) asks the account's
  `SongRefreshProvider.fetchSong`, fetches covers with `fetchCover`, and runs
  coalesced refresh
  (10 s scan deadline with `deadlineIncludesQueue`, unchanged-revision skip
  while still importing a missing cover and reconciling the six ReplayGain keys
  in `track_details.extra_tags` in place via `updateExtraTagsReplayGain`,
  metadata-version CAS that merges concurrent artwork writes and preserves
  non-ReplayGain `extra_tags` keys inside the transaction, `SourceError.trackGone`
  (Subsonic code 70) -> `cloud_gone`,
  keeps membership/ratings/status, notifies `TrackNameTable` updates and
  resolves affected album grouping on write). A `trackGone` stream error of a
  source that `refreshesSongs`, in `CloudRemotePlayback`, also marks the track `cloud_gone` before failing open
  or mid-stream so the row dims immediately while staying in the Library.

## WebDAV adapter and range tags

Code: `hilody-cloud/packages/hilody_webdav/`,
`lib/src/library/{domain,data}/cloud/{range_tags,webdav}/`.

Root Depth 0 probes resource type, mtime, size, etag, ownCloud file ID, Nextcloud
child counts (unsupported props omitted later; PROPFIND allows gzip). Depth
infinity trial + 1-byte identity GET probe listing/byte-range support (persisted
in cursors). Cold `probe` sends Depth 0 only (404 confirms absence).

| Server | Change signal | Move key | Full listing |
|---|---|---|---|
| Nextcloud (root etag + file ID) | Tree etag | File ID | Breadth-first, Depth 1 |
| rclone | None | Size + file etag | Depth infinity when accepted |
| Apache | None | Size + file etag | Depth 1 |
| nginx dav-ext (no etags) | None | None | Depth 1 |

Caveats: directory etags never prove descendants unchanged; Nextcloud may miss
direct writes until `occ files:scan`/access; rclone caches ~5 min
(`--dir-cache-time`).

- **Paths, caps, branch skips:** decoded account-relative locators (Unicode kept,
  encoded once/segment; foreign hrefs ignored). `parsePropfind` rejects `DOCTYPE`,
  truncated XML, depth >= 64, values > 65 536 chars, and > 32 MiB decompressed
  when `!infinity` (infinity yields 256-entry partial upserts). Guards repeats,
  depth > 32, `maxDavChildren` (20 000). Walks run <= 4 concurrent (`HostLimiter`,
  30 s body-idle cancel). `ScanBranchState` (`retainPresentTree`) skips equal-etag
  branches; `listedChildren` returns saved subdirs for resumed generations.
- **Range tags, sidecars, folder covers:** enrichment skips servers without range
  support; requires HTTP 206 with exact `Content-Range`/length (identity), closing
  ignored 200s. `TagBudget`: **max 3 requests or 256 KiB**/track (`head` 32 KiB;
  the MP3 end read below may be a 4th, or 5th for a long APEv2 tag);
  exhaustion keeps filename, records scan error, advances tag version, never
  downloads full file. Extra reads: MP3 skip APIC -> text + first frame (no ID3v2
  -> last 160 B + APEv2). An MP3 whose first frame has no Xing/Info/VBRI frame
  count also fetches the last 4 KiB of audio: the decoder measures the length up
  to the last frame it finds, and the unfetched gap of the sparse temp is zeros.
  Version 5 rows showing that bug (`.mp3`, bitrate over 640 kbps) are read again
  (`cloudTagsStale`); outside the Library no pass reads them, so a folder page
  shows the listing's `listedDuration` and playing or queueing the song stores
  it and drops the bitrate; FLAC skip picture/padding -> stream info + Vorbis;
  MP4/M4A/ALAC walk boxes to `moov`; Ogg lacing through packet 2 + <= 64 KiB EOF;
  WAV/AIFF/APE/WV/DSF/other <= 64 KiB EOF. `RangeTagReader` writes sparse temps
  under `cloud-scan/<hashed account>/<batch>/<hashed locator>/<basename>`, decodes
  <= 16 via `RustTagReader.read`, always deletes batch, and isolates picture-gap
  HTTP 200 (`noRange`) to that file. WebDAV listing and `CloudSidecars` reuse
  `posix_path.dart` and `local_audio_rules.dart` of `hilody_source_api` (`isAudioPath`,
  `isSkippedFolderName`) so accepted audio extensions (accepting `.dff`,
  excluding `.mp4`) and skipped folders (including `@Recycle`) match local
  scans. On a complete listing, previously scanned rows newly excluded by these
  rules are separated before move matching and missing reconciliation: saved
  rows (in library, favorites, or regular playlists) transition to `remote`
  references keeping their IDs and links, while unsaved excluded rows go
  `missing` and are collected after the normal grace period, once a
  later finished scan confirms it; legacy `missing`
  saved excluded rows under live non-absent roots are repaired before GC and
  when unchanged roots skip listing. An excluded file deleted on the server
  stays a `remote` row that fails to play until the user removes it.
  `CloudSidecars` matches `.lrc` by stem (`fetchLyrics` UTF-8 +
  optional BOM <= 1 MiB). `FolderCoverPass` (32 MiB, `RustCoverMaker.extract`,
  persisting `cover_colors`) matches local cover order: embedded art is fetched
  and tried before sidecars even when a folder sidecar exists, unfetched or
  over-limit picture gaps are never extracted (falling back to sidecar only or
  no cover), compilation folders extract per-track covers when embedded art
  differs while normal albums keep one pass per folder, re-extraction replaces
  stale `cover_key` values (`cloudCoverVersion` 2), and failed sidecar fetches
  are memoized per pass so repeated 5xx for one sidecar does not trip the
  16-failure batch breaker.

## Cloud browse

Code: `hilody-cloud/packages/hilody_source_api/lib/src/cloud/browse/`,
`lib/src/library/{domain,data,state}/cloud/browse/`. Wired to Online tab via
`CloudPage`.

- **Capabilities:** `LibraryCloudBrowse` (`SubsonicLibraryBrowse`: 50-item
  `getAlbumList2` pages with base64url offset tokens, single-page
  `getArtists`/`getPlaylists`, `getTopSongs` -> `CloudArtistDetail.topSongs`,
  `albumId`/`artistId` on cards/tags, `search3` 5 first-page songs / 50 next / 20
  album & artist shelves) and `FolderCloudBrowse` (`WebDavFolderBrowse` via
  `webDavDepth1`, `supportsServerSearch == false`). Both interactive browse
  adapters pass `cloudBrowseRequestDeadline` (9 s, under
  `AccountBrowseRunner.defaultTimeout` 10 s) so long host pauses surface as
  `rateLimited`. `CloudConnections.browse`
  asks the source for the adapter, also after the provider was given back.
  `cloudBrowseLookupProvider` takes the work to do with the adapter and borrows
  the storage until it completes (`lendBrowseAdapter` for a runner call);
  callers check `is LibraryCloudBrowse` / `is FolderCloudBrowse`.
- **`AccountBrowseRunner` (`account_browse_runner.dart`):** interactive browse
  (`SourcePriority.interactive`, 10 s `defaultTimeout`) for
  `viewedCloudAccountUidProvider(kind)`; `cloudAccountRunnerProvider(uid)` is
  fixed to one account. Nothing else calls `setViewedAccount`.
  Monotonic account generation blocks `A -> B -> A` resurrection;
  `checkBeforeDispatch` rechecks cancel, gen, `needsLogin`, offline; 401 ->
  `reportAuthFailed`. `OneShotStorageLookup` resolves `cloudStorageProvider(uid)`
  without Riverpod retries (10 s cap for background callers). `touch(uid)` runs on
  content open (detail or non-root folder page 1).
- **Search of another account:** `cloudAccountSearchProvider((kind, uid,
  query))` (`lib/src/online/state/cloud/cloud_account_search.dart`) is
  `CloudSearchController` on `cloudAccountRunnerProvider(uid)` and services of
  its own, so the viewed account does not move. No debounce, kept 5 minutes. A
  source of folders without `supportsServerSearch` is searched on the device
  only and asked nothing; results standing in for a server that did not answer
  are not kept; `folderListedProvider` shares the folders listed with
  the Cloud page. Locked source or removed account: idle.
  `cloudAccountCoverProvider` draws such a row (`CloudCover.anyAccount`), in the
  same `browseCoverCacheProvider`. Off screen the run under way is cancelled and
  asked again on return, as is a refused sign-in (the whole search or a next
  page) renewed meanwhile. An edited
  account gets a new `cloudAccountRunnerProvider`, so its results and pictures
  are read again. Before a song is played from the search,
  `keepViewedCloudAccount` saves the viewed account when none was chosen, or the
  Cloud page would move to the account used last.
- **Controllers, lifetimes, caches:** page, detail (`cloudAlbumDetailProvider`,
  `cloudArtistDetailProvider`, `cloudPlaylistDetailProvider`), folder, cover
  (`cloudBrowseCoverProvider`, `cloudLocalCoverKeyProvider` via
  `localLibraryCoverKeyLookupProvider`, never watching `tracks`), and search
  (`CloudSearchController`, 300 ms debounce; when `!supportsServerSearch` it
  searches on the device, also offline: `filterListedFolderEntries` over the
  entries listed in the session, then the account's Library songs (at most
  500) and the songs `tracks` knows in folders the source has listed since
  the app started (not gone, missing or excluded; a folder answering not found
  or auth failed drops out), by the filter every song list uses
  (`addSongTextFilter`: title, artist, album), one row per locator; `loadMore` errors
  keep hits + `nextPageToken` with `loadMoreError`/`loadMoreOffline`) are
  `autoDispose` and cancel `CancelToken` on dispose. So are the families in
  `viewed_cloud_account.dart`; the three in `cloud_browse_services.dart` stay
  keep-alive, because they hold which cached pages are valid.
  `LibraryBrowseService`/`FolderBrowseService` guard per-`(uid, target)` page
  generations (`BrowseSessionCache`: 64/kind LRU). `FolderBrowseController` tracks
  `FolderTrailEntry` (`open`/`openFromSearch`/`back`/`jumpTo`/`loadMore`/`refresh`),
  stores trails in `FolderSessionEntries`, uses `appendPage` while pages remain
  (incl. refresh page 1), and prunes via `replaceLevel` only when
  `nextPageToken == null`. `BrowseCoverCache` (200 LRU, `browseCoverSize` rounds
  `2 * cardPx` to 300/600 px) checks `LocalLibraryCoverReader` first (fetches
  metered; caches non-image/empty as no-cover, never transient errors).
- **Server folder search:** the first page also holds what the device knows
  (folders matching by name first, then the server's files, then the known songs
  the server did not answer with, one row per locator). On offline,
  `unreachable` or `timeout` that part alone is shown with `serverError` and a
  retry; with nothing known the failure stays. Other failures never fall back.
  With `CloudSourceTraits.searchesOpenFolder` the Cloud page searches the open
  folder (`setQuery(q, folderId:)` -> `FolderScopedSearch.searchInFolder`; the
  known part is cut to locators under `<folderId>/`, without folders). It reads
  the folder list only when it exists, so a search never lists a folder.
  Refresh, retry and next pages keep the folder, and next pages drop rows
  already shown.
- **Pages with nothing:** a source that walks message ids can answer a page
  with no entry and a new token. The paged lists, the folder levels and both
  searches read on (`readPastEmptyPages`; `FolderBrowseController._loadLevel`)
  until something shows, the last page, or a failure, whose retry goes on from
  the page that failed. A token handed back again ends the list. One load reads
  at most `maxEmptyPages` (20) pages with nothing, then keeps the token and
  shows [Tải tiếp] (`stalled`); the button, or a new scroll to the end, reads 20
  more. A page that only repeats what is listed counts as empty: songs added on
  the server between two pages push the list down, and a server that ignores the
  offset stops at the limit.
- **`BrowseTrackWriter` (`browseTrackWriterProvider`):** `ensureTrack` inserts/promotes
  `CloudSongItem`s in one tx (never downgrades `present`->`remote` or overwrites
  tags; clears `cloud_gone`; refreshes changed WebDAV sidecar refs and invalidates
  obsolete art on remote rows while preserving scanned `present` ownership;
  the registered source's `CloudSourceTraits` pick the path, read when a song is
  written: `scansIntoLibrary` -> `present` in live folders else `remote`;
  `hasFileNames` -> a new row is named from the file name (`tagsVersion` 0), else
  built from `serverTags` (`buildCloudItemRow`); `refreshesSongs` allows
  relinking. Cover id, ReplayGain and sidecars follow what the item carries;
  missing ReplayGain is backfilled only when the item revision matches the stored
  row revision, preserving non-ReplayGain keys in `track_details.extra_tags`),
  caches known-absent WebDAV `.lrc`
  sidecars in `CloudLyricsImpl` for the session, and imports up to
  `maxBrowseEnsureCoverImports` (16) missing Subsonic or WebDAV sidecar covers
  asynchronously off the playback path, prioritizing `priorityIndex` (the
  selected track) via shared cover importers.
  Saved refreshes and library-save paths (`refreshSavedItem`, `saveItem`,
  `addToLibrary`, `saveAsNewPlaylist`) also safely relink uniquely matched
  same-account `cloud_gone` Subsonic rows by exact title/artist/album/duration
  via `relocateTrack`, refreshing browse tags, updating or clearing the six
  ReplayGain keys in `extra_tags`, invalidating changed/removed artwork, and
  leaving `revision` unset so the next detail `getSong` still runs.
  `addToLibrary` (1..1000 `maxBrowseLibraryAdd`,
  outside tx) batches `track_details.cover_src` conflict updates, adds
  membership, resolves affected album grouping via `albumGroupingRunnerProvider`
  wired onto `browseTrackWriterProvider` (logging operational pass failures
  without failing the committed add), and imports Subsonic covers async (10 s
  `OneShotStorageLookup`). `saveItem` and `refreshSavedItem` share the same
  transaction, deduplication, grouping, and cover-import path via
  `saveItemWrite` (`refreshSavedItem` pre-checks and re-checks `isSavedQuery`
  before ensuring tracks so unsaved or tombstoned items write nothing).
  `saveAsNewPlaylist` ensures tracks, records newly library-added remote track
  IDs (`SavedBrowsePlaylist.addedToLibrary`), and creates the playlist in one
  transaction; `undoSaveAsNewPlaylist` deletes the playlist and calls
  `releaseUnheldWrite` in one transaction, returning `false` without releasing
  tracks if the playlist is already gone. Methods remain on the non-final class
  so test fakes can override them.

## Online cloud UI, routes, Settings, and First run

- **Online tab (`OnlineSourceRoot`, `CloudPage`):** `online.cloudKind`
  (`activeCloudSourceProvider`, separate from `plugins.streamingSlot`) opens
  `CloudPage` (`lib/src/online/ui/cloud/page/cloud_page.dart`) even with 0
  plugins; `CloudRows` enables every registered source (Drive/Dropbox/OneDrive
  stay dimmed Pro placeholders).
- **Shared chrome (`page/`, `account_sheet.dart`):** `CloudPageHeader`
  (`kind.shortTitle(context)` + kind icon button, no shell actions/header search),
  `CloudSearchField` (`KFilterField` + `KIcons.personSettings`),
  `showCloudAccountSheet` (`showSelectionPicker`, <= 3 recent via
  `recentCloudSheetAccounts`, viewed first, error line, `SelectionPickerAction.link`),
  whole-body states (`CloudEmptyAccountsView`, `CloudOfflineView`,
  `CloudNeedsLoginView`, `CloudUnreachableView` (with "sign in again" when the
  keyring cannot give the saved sign-in), buttonless (except with `busyTexts`)
  `CloudServerBusyNotice`, pull-to-refreshable `CloudServerBusyView`, and
  one-shot `CloudBusyAutoReloader` capped at 5 min (not with `busyTexts`)).
  Failed busy refreshes keep
  existing items under a busy notice; empty busy surfaces stay
  pull-to-refreshable / F5-refreshable and auto-reload once after `Retry-After`.
- **Library body (`library/`):** `LibraryCloudBody` switches `LibraryCloudTabs`
  (4 `KSecondaryTabBar` tabs keyed by `account.uid`, `KTabPager`,
  `NearEndListener`, pull-to-refresh, F5 `RefreshKeys`), tab-0 failures, and
  `LibrarySearchResults` (<= 5 songs + albums/artists shelves).
- **Folder body (`folder/`):** `FolderCloudBody` (`CloudBrowseView.folder`) opens
  at root (`FolderRootRow`, then `KFolderHeader` mobile / `KBreadcrumb` desktop),
  lists folders before files, scrolls/flashes left folder on step-up, switches to
  `FolderSearchResults` on search. `FolderCloudRow` shows server counts only when
  supplied + live `LibraryFolderCover` (`resolveFolderCover`). `openCloudFolderMenu`
  offers `addLibraryFolder` (Undo -> `undoAdd`), `removeLibraryFolder`
  (`confirmRemoveCloudFolder`), or dimmed ancestor-covered row. Files reuse
  `CloudSongRow`, `playCloudSongs`, `openCloudSongMenu`.
- **Song rows:** In folders, search and detail pages, a left swipe on
  `CloudSongRow` checks the account on release past the threshold. The
  song menu uses the same check when it opens. A playback block disables
  Next and Queue with the library's reason in the tooltip and screen
  reader label. A blocked swipe writes nothing and shows that reason with
  Sign in or Add again when available, without Retry. The root navigator
  owns the notice even if the row disappears. A ready copy covers offline,
  sign-in and expired-licence states. A song stored whole covers offline and
  an unreachable server, never a sign-in. A removed account or revoked access
  still blocks queueing. An unreachable server is advisory. If the check
  fails or times out, queueing proceeds through `queueCloudSongs`, except
  offline when only the song's row or stored state is unread: it stays
  blocked. A right
  swipe opens song info through the same guard as Alt+Enter.
- **A source's own rows in a folder (`CloudSourceEntry.folderInserts`):** a
  source of folders may put `FolderInsert(beforeSong, key, builder)` rows
  between the songs. The app draws nothing of them and knows nothing about
  them.
  - **When it is called:** on every build of the folder page, with the viewed
    account `uid` and the open `folderId` (`''` is the root). Not while
    searching, while the source is locked, or in the loading and error views.
    It must be cheap and start no work: watch a provider of the source through
    `ref` (`ref.watch`), which builds the page again when the rows change; no
    side effects and no `ref.read` of something that may change. Caching and
    fetching belong to that provider.
  - **Position:** before the song number `beforeSong` in the order shown, 0
    above the first. A position the pages read so far do not reach waits for
    them; after the last page one equal to the number of songs shows at the
    end and a larger one is dropped. Rows of one position keep the order
    given. Position 0 never waits: in a folder without songs (so far) it
    stands under the folders or under the empty line.
  - **Size:** the list's width (no padding on mobile, the card gutter on
    desktop) and as high as the row makes itself, so the row sizes and pads
    itself. A row that fills any height (an `Align`, a `Column`) gets that of
    its content; one whose content has none either (its build failed, or it
    holds a list or a `LayoutBuilder`) is cut to 800 dp (`FiniteRow`,
    `folder/folder_insert_layout.dart`). A row that comes, goes or changes
    height above the song in view leaves that song where it is
    (`SteadySliverList`); at the start of the list it shows and moves the
    songs down.
  - **`key`:** unique in the folder and stable, or the row's state is lost.
  - **What the app does not do:** rows are not played, queued, counted,
    selected or reached by the fast scroller. They stay while songs are
    selected elsewhere in the app. Buttons in a row take keyboard focus like any other. A builder
    or a `folderInserts` call that throws is left out and only the error type
    is logged; an error further down a row's own widgets is not caught.
  - A source without `folderInserts`, or a folder for which it answers null
    (never any rows), keeps the fixed-height list. An empty list means none
    yet: the heights may vary, so a row that comes later leaves the songs in
    view where they are, and a jump far down a long folder lays out the songs
    on the way. The answer for a folder must not change between the two.
- **Locked source (`CloudLockGate`, `page/cloud_lock_gate.dart`):** while
  `cloudSourceBlockProvider` answers `locked`, the root page and the album,
  artist, top songs and playlist pages show `CloudLockedView` with no search
  and no rows. A page already shown stays mounted underneath, so unlocking
  returns to the same folder, tab and scroll; a page opened locked is not
  built and asks the server nothing. A load the lock cut off runs again on
  unlock (`retryAfterUnlock`); a failure from before the lock stays.
  The text says why: no account kept = Pro was never there; an account kept =
  this device has no Pro now (signed out or revoked);
  `cloudSourceLapsedProvider` = Pro could not be checked again in time, where
  `CloudSourceEntry.lapsedText` may replace the common text.
- **A source this build does not have:** its stored paths may be its own ids,
  so song, album and artist menus link into no folder of it, offer no path to
  copy, and the tag editor shows none.
- **Detail pages (`library/detail/`):** `CloudDetailAccountGate` binds routes to
  `:uid` (switches viewed account if active; gone view if removed);
  `CloudDetailShell` checks `accountUidOf` to drop stale data. `DetailFrame`
  (`shellActions: false`) uses `watchCloudDetailTint` (`watchCoverTint` on
  `cloudLocalCoverKeyProvider`, else `CloudCoverColors` over `CoverImporter` +
  `RemoteCoverColors`, sharing `cloudDetailHeroCardPx`), `CloudDetailHero`,
  `CloudArtistTopSongsPage` (`›` when > 5), `loadCloudArtistSongs` (cap
  `maxPagedRows`), `CloudCover` (local hints -> `cloudBrowseCoverProvider`).
  `playCloudSongs`, `CloudFavoriteButton`, and queueing call
  `browseTrackWriterProvider.ensureTrack`. Saving a playlist (`_saveAsNewPlaylist`,
  deduped, cap `maxPagedRows`, guarded per item via `guardOnlinePlaylistSave`)
  uses `browseTrackWriterProvider.saveAsNewPlaylist`,
  and its Undo action runs `undoSaveAsNewPlaylist` to delete the playlist and
  release newly added unheld songs in one transaction (reporting failure when
  the playlist is already gone). On Subsonic song menus (`openCloudSongMenu`),
  the menu adds an Add (`MenuItemId.library`) or Remove (`libraryRemove`) from library row, driven by
  `OnlineLibraryLocators.read` (`cloudLibraryLocatorsProvider` in
  `cloud_play.dart`): adding calls `browseTrackWriterProvider.addToLibrary` with
  a plain toast, removing runs `removeFromLibraryAndSay`. On Subsonic album and
  playlist card menus (`openCloudCardMenu`) and the detail page ⋮
  (`openCloudPageMenu`, the same builder and footer, with Play and Shuffle running the page's buttons and no radio or link), `cloud_saved_actions.dart` reads saved state via
  `savedItemsProvider.savedRemoteIds` (`menuLoadLimit` timeout; errors or
  timeouts omit the row and log type only): unsaved saves via
  `browseTrackWriterProvider.saveItem` + `saveItemAndSay` (deduped, cap
  `maxPagedRows`, shared per-collection in-flight guard `guardOnlineLibrarySave`,
  rejecting mismatched response IDs); saved
  un-saves via `unsaveItemAndSay` (artist pages omit the row; saved items of
  tombstoned accounts are not reachable from cloud menus and can be un-saved by
  UID through `SavedItemStore` when another path reaches them). Saved Subsonic
  `CloudAlbumPage` and `CloudPlaylistPage` refresh on open via
  `CloudSavedDetailRefresher` and `refreshCloudSavedCollection` (at most twice
  per visit, skipped for unsaved items or mismatched response IDs, treating a
  response as complete only when uncapped and received entry count matches
  `songCount`, errors logged by type only); a saved album whose Subsonic ID
  changed after server re-tagging keeps its songs in v1. Both `CloudFavoriteButton` and `openCloudSongMenu` route favorites
  through `favoriteAndSay` and `unfavoriteAndSay` (clearing
  `CloudFavoriteButton`'s optimistic state if the un-favorite dialog is
  cancelled). While the favourite state cannot be read, the row heart and the
  menu's heart are dimmed; the menu waits for it at most `menuLoadLimit`. The
  header of a song menu says when the source is blocked (`cloudSourceBlockProvider`).
- **Keeping from the browse menus** (`LocalCopiesUi.menuRows`, only with an
  extension): song, album and playlist (card and page ⋮; not artist, not a page
  without a server id) and folder menus add its rows under the library row via
  `loadBrowsedKeepRows`. `KeepTarget.trackIds` holds only rows that already
  exist (`BrowseTrackWriter.existingIds`, songs only); opening writes and
  fetches nothing. `loadIds` reads the songs and calls `ensureTrack` (rows stay
  outside the Library), one run at a time. A read longer than a second shows a
  bar with Cancel (`guardedKeepIds`): only Cancel gives null at once and starts
  no further server call; leaving the page does not stop the read, and choosing
  keep again brings the bar back. Switching or deleting the account does stop
  it, with `libraryActionFailed`; the read listens to the browse service so this
  still happens once the page is gone. A folder is walked whole with
  `walkFolderSongs` over `FolderBrowseService.listPage` (no cache, page
  generation or account touch); any failure keeps nothing. More than
  `maxBrowseLibraryAdd` (1000) songs stops the walk at that page and is
  refused, as is a tree deeper than 32 levels or with more than 1000 folders.
  A song with a local copy shows no blocked line in its menu header.
- **Routes (`lib/src/online/ui/cloud/cloud_routes.dart`, `cloudRoutes(registry)`):**
  under `/online` (unknown `:kind` -> `/online`, except `.../accounts/:uid`,
  which opens `UnsupportedAccountPage`; `cloud/unsupported` lists those
  accounts): `cloud/:kind/accounts`
  (`CloudAccountListPage`), `.../add` (the source's `accountPage`,
  `CloudAccountFormPage` for the built-in ones, which wires the form of `hilody_server_ui`; `AccountPrefill`/
  `openCloudAccountReAdd`), `.../:uid/folder` (`CloudFolderPickerPage`,
  `FolderCloudPickerSource`, `afterAdd`), `.../:uid` (the source's `accountPage` to edit,
  `openCloudAccountPage`; probes use `checkingRepository`, 10 s route-cancel;
  `showCloudKindSheet` picks kind); detail routes `album/:uid/:id`
  (`CloudAlbumPage`), `artist/:uid/:id` (`CloudArtistPage`),
  `artist/:uid/:id/top-songs` (`CloudArtistTopSongsPage`), `playlist/:uid/:id`
  (`CloudPlaylistPage`).
- **Settings & First run:** `cloud_settings_section.dart` renders only with >= 1
  live account whose source scans into the Library (`cloud.useMeteredData`
  mobile-only, `cloud.fullRescanInterval`). In `lib/src/screens/first_run/`, `CloudSection`
  opens `showCloudKindSheet` -> the source's `accountPage`/`CloudFolderPickerPage` on
  `firstRunPath` (`/welcome`) via `state.extra` (`first_run_registration.dart`);
  any cloud account satisfies `FirstRunPage`'s gate.

## Settings keys

| Key | Type | Default | Owner / notes |
|---|---|---|---|
| `cloud.accounts` | JSON | `{}` | `cloudAccountPrefsProvider`: selected uid/kind + last-use |
| `cloud.fullRescanInterval` | `String` | `'1d'` | `cloudFullRescanIntervalProvider`: `launch`/`15m`/`1h`/`6h`/`1d`/`7d` |
| `cloud.useMeteredData` | `bool` | `false` | `cloudUseMeteredDataProvider`: scans on metered networks |
| `online.cloudKind` | `String?` | `null` | `cloudKindSettingProvider`: Online tab cloud kind; a kind this build has no source for stays stored and shows nothing (`activeCloudSourceProvider`) |
