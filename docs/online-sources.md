# Online sources

Read when changing `lib/src/online/` (streaming contract readers, per-install
run queue, source rows, `OnlineTrackWriter`, remote cover cache/colours,
`SourceLyricsPort`, or online browse/search/detail/genre/menu UI).
See [stream-proxy.md](stream-proxy.md) for `data/proxy/` and `domain/hls/`,
[cloud.md](cloud.md) for `ui/cloud/`, [plugin-host-api.md](plugin-host-api.md#streaming-scripts)
for schemas, [plugins.md](plugins.md) for `RunFault`/Free rule, and
`docs/lyrics-online.md` for online lyrics consumers.

## Module map and routes

`lib/src/online/` depends on `library`, `playback`, and `plugins`
(`architecture.yaml`) and **never imports `lyrics`** (it defines its own
`OnlineOutputException` and implements `SourceLyricsPort` from `plugins/domain/`).

- `domain/`: `contract/` (`contract_limits.dart`), `failure/` (`OnlineFailure`,
  `decideOnlineRun`), `link/` (`isPastedLinkText`, `checkPastedLink`), `paging/`
  (`card_page_merge.dart`), `source/` (`source_prefs.dart`, `source_list.dart`),
  `tracks/` (`persistableCoverUrl`, `playWindow`, `artist_spans.dart`,
  `online_play_context.dart`).
- `data/`: `contract/` (readers), `run/` (`InstallRunQueue`, `StreamingRunClient`,
  `OnlineBrowseClient`, `BrowseRunner`, `run_reads.dart`), `tracks/`
  (`ensurePluginSource`, `OnlineTrackWriter`, `card_refs.dart`), `cache/`
  (`OnlineCoverCache`, `DiskLru`, `CoverInstalls`, `OnlineCoverColors`),
  `lyrics/` (`OnlineSourceLyrics`), `link/` (`matchLinkPattern`), `lookup/`
  (`OnlineFavoriteLocators`, `LinkRuleInputs`), `playback/` (`OnlineRemotePlayback`),
  `proxy/` ([stream-proxy.md](stream-proxy.md)).
- `state/`: data/browse/cover/playback providers plus `source/`, `search/`,
  `browse/`, `detail/`, `genre/`, `paged/`, `see_all/`, `link/`, `song_info/`,
  `actions/`.
- `ui/`: `online_page.dart`, `online_root/`, `sheet/`, `search/`, `source/`,
  `detail/`, `genre/`, `see_all/`, `rows/`, `menus/`, `states/`, plus `cloud/`
  ([cloud.md](cloud.md)).

`OnlineExtension` (`lib/src/online/online_extension.dart`) registers the
`/online` nav tab (`order: 20`, `mobileOrder: 50`) and its child routes
(constructed via `OnlineLocations` and `moreLocation`):

| Route under `/online` | Page | Notes |
|---|---|---|
| `/online` | `OnlinePage` -> `OnlineSourceRoot` | Switches between `SourcePage` (`home`) and `OnlineSearchRoot` |
| `search/:installId` (`?q=`) | `OnlineInputPage` | Search box, recent searches, autocomplete, link row |
| `search/:installId/results?q=` | `OnlineResultsPage` | Search results or `OnlineLinkPage` for pasted links |
| `source/:installId/{album,playlist,artist}/:id` | `OnlineAlbumPage`, `OnlinePlaylistPage`, `OnlineArtistPage` | Shared `OnlineDetailPage`; `:id` encoded once (`encodeItemId`), checked with `detailRouteId` |
| `source/:installId/genres`, `.../genre?in=` | `OnlineGenreListPage`, `OnlineGenrePage` | Grouped `KColorTile` grid (colour from title); genre uses `onlinePagedPageProvider` |
| `source/:installId/more?from=...` | `OnlineSeeAllPage` | Loaded-cards-only view (`seeAllRefOf`, no plugin run) |
| `source/:installId/paged?sc=...` | `OnlineMorePage` | Plugin `more.script` paged view (`moreRouteOf`, never log URI) |
| `cloud/...` (`cloudRoutes()`) | Cloud accounts UI | [cloud.md](cloud.md#cloud-accounts-ui-settings-and-first-run) |

## Run queue, scheduling, and failures

`StreamingRunClient` (`search`, `stream`, `autocomplete`, `lyrics`) and
`OnlineBrowseClient` (`home`, `page`, `genres`, `album`, `playlist`, `artist`,
`related`, `resolve`) are the sole entry points into `PluginRunner` for
streaming plugins. All requests pass `kinds: {PluginKind.streaming}` and
`logInput: false`; timeouts are 5 s for `autocomplete` and 20 s for all other
scripts.

- **Serial per-install queue (`InstallRunQueue`, `onlineRunQueueProvider`).**
  Runs one script at a time per `installId` so whole-map `localStorage`
  write-backs never race. Priority waiters (`stream`) jump ahead of normal
  waiters (`search`, browse, `lyrics`); urgent `stream` (current track) jumps
  ahead of non-urgent priority waiters (prefetch, early refresh) with a 5 s
  `maxWait` (mid-track refresh passes up to 20 s) -> `busy`.
- **Preemption (cut rule).** `search`, browse, and `lyrics` runs are
  preemptible: an urgent `stream` for the **same install** cancels the in-flight
  run, which requeues behind priority waiters and retries once from the start
  (cut twice -> `QueuePreempted` -> `busy`). `lyrics` runs also set
  `yieldsToPriority: true` (cut by any priority waiter) and a 10 s queue cap.
  A caller's own cancel wins over preemption; a run that already completed is
  kept; cross-install runs never preempt each other (urgent `stream` uses
  `RunAdmission`'s priority FIFO instead).
- **`autocomplete` isolation.** Runs outside `InstallRunQueue` with
  `persistStorage: false` (empty storage, never saved) so typing never waits
  behind a search. Newer calls (or `cancelAutocomplete`) cancel older ones
  (`OnlineAbandoned`). Never logs rejected output.
- **`OnlineSourceLyrics` (`data/lyrics/online_source_lyrics.dart`).**
  Implements `SourceLyricsPort`: verifies the install is live, unlocked, and
  matches the track's `account` (failing closed on error) both before queueing
  and when its turn arrives, runs `StreamingRunClient.lyrics` with
  `pausesOnRateLimit: false` so lyrics rate limits never pause playback.
- **`OnlineBrowseClient` (`BrowseRunner`).** Requires `DeclaredScripts`
  (`onlineSourceScriptsProvider`, ready only when manifest parses and Free lock
  is off), re-checks the lock when its queue turn starts, refuses fixed script
  keys (`search`, `stream`, `autocomplete`, etc.) in custom calls, and validates
  ids (`idProblem`) and pasted links (`checkPastedLink`) before running.
- **Isolate output reading (`run_reads.dart`).** Outputs > 64 KiB parse on a
  worker isolate using top-level functions (never capturing client/DB closures).
  Rejected outputs call `reportRejectedOutput` with fixed reasons; `reportProxyFailure`
  logs post-`stream` proxy failures under script `stream`.
- **Failures (`OnlineFailure`, `decideOnlineRun`).** Classifies into **track**
  (`gone`, `unsupported`, `invalidOutput`, `blockedHost`, `pluginMissing`),
  **network** (`network`), or **source** (`rateLimited`, `paused`, `needsConfig`,
  `busy`, `timeout`, `pluginChanged`, `server`, `authFailed`, `authRequired`,
  `noScript`, `internal`) via `classifyFault` (see [plugins.md](plugins.md#canonical-runfault-mapping)).
  `auth` is always source-level (`authRequired` on `stream`, `authFailed` on
  pages). **Browse-only sticky rule (`run_finish.dart`):** on browse scripts, an
  unreadable or empty output after a sticky fetch failure reports that failure
  (while still logging the rejection); on `search`, unreadable output stays
  `invalidOutput`.

## Source identity, prefs, and track persistence

**`sources` row identity (`plugin_source_rows.dart`).** `ensurePluginSource`
creates one `sources` row (`kind = 'plugin'`, `root = installId`, no
`source_mounts` row) on first track write. Repository installs use `account = null`
(same uid after remove + reinstall); file/link installs use
`account = 'install:<installed_at>'` (new uid on reinstall so a different
package with the same name/author never inherits old tracks; update/repair
preserves `installed_at`). A track belongs to the live install only when
`sources.root == installId && sources.account == pluginSourceAccount(row)`.

**Sources state and prefs (`online/domain/source/`, `online/state/source/`).**
Setting `online.sources` stores `{used: {installId: epochMs}, pins: [installId]}`.
`OnlineSourcePrefsNotifier.pick(from, to, now)` updates `used` and writes
`plugins.streamingSlot` (`[to, from, ...rest]`, max 8); under Free it refuses
locked/unlisted sources without writing. Current source (`currentOnlineSourceProvider`)
is derived from `plugins.streamingSlot` and the Free lock rule
([plugins.md](plugins.md#free-rule-and-remotesources)). Order in the sources
sheet: current, pinned (Pro), rest (newest use, then install order).
*Implemented, not wired:* `lib/src/online/domain/source/source_labels.dart`
(`lastUseLabel`, `capabilityLine`) has 0 production callers;
`lib/src/online/ui/sheet/source_row.dart` currently implements `usedLine` and
`_capability` inline.

**`OnlineTrackWriter` (`lib/src/online/data/tracks/online_track_writer.dart`).**
Tracks are created **only** on user actions (`upsertCards` 1..200, `addToLibrary`
1..1000, `saveAsNewPlaylist` 1..1000); the proxy never writes.

- **Transaction and TOCTOU guard.** Reads plugin row, manifest, config, storage,
  and title languages (batches of 500 via `RustTitleLanguageDetector`, skipped
  when `LanguageSource.tagOnly`) before the DB transaction, then re-reads the
  plugin row inside the transaction and throws `OnlineWriteRefused` on remove,
  reinstall (`installedAt`), or update (`packageSha256`). `saveAsNewPlaylist`
  creates the playlist inside the same transaction. `notifyUpdates` fires only
  **after** commit.
- **Columns and album inference.** Writes `locator = rel_path = card.id`, keys
  (`albumKeyFor`), `track_artists`, `track_album_artists`, `duration_ms`,
  `cover_url`, `web_url` (never `codec`, `status`, or user columns). Absent
  optional fields never erase stored metadata. Inferred album-page albums
  (`albumInferred`) fill an empty album or link for the same title, never rename
  an existing one. Browse/search/resolve results trigger fire-and-forget
  `refreshAlbums` on existing remote Library members only (leaving membership
  and `updated_at` untouched).
- **Artist/album refs (`card_refs.dart`).** Stored in `track_details.extra_tags`
  as `{"v":1,"online":{"artists":[{id,name}],"album":{id,name}}}` (<= 4096 bytes;
  preserves other v1 keys and ignores unknown versions). Folded against stored
  text before upsert so valid ids replace, absent fields keep, and changed text
  without ids clears stale refs.
- **Persistable URLs (`persistableCoverUrl`, `cover_rule.dart`).** Both
  `cover_url` and `web_url` persist only for `https` URLs <= 2000 chars without
  userinfo, port, or fragment, targeting a declared manifest host (never a
  user-typed endpoint), with no credential-shaped query parameter (`token`,
  `key`, `sig`, `hmac`, `t`, `s`, `u`, etc.) and no query value or path segment
  matching user settings or plugin `localStorage` strings. Refused `web_url`
  clears stale stored links. `LinkOpener` (`hilody/links` on Android/iOS,
  `gio open`/`xdg-open` on Linux) opens validated `https` web links without
  logging them.

## Remote cover cache and colours

Code: `lib/src/online/data/cache/`, port `RemoteCovers` (`media/domain/remote_covers.dart`),
wired in `lib/hilody.dart` via `onlineRemoteCoversProvider` (app-lifetime) and
`onlineRemoteCoverColorsProvider`. Rendered via `OnlineCardCover` (hero, rows,
tiles, top result, menus).

- **Layout (`cover_names.dart`).**
  `<cacheDir>/online-covers/<group>/<itemKey>.<coverKey>.<thumb|full>.jpg`
  (`thumb` 256 px, `full` 1024 px JPEG). `itemKey` = sha256(installId, kind,
  itemId); `group` = sha256(installId, `pluginSourceAccount`), isolating file/link
  reinstalls while keeping repository folders across reinstall.
  `checkedOnlineCoversRoot` refuses any root not named `online-covers`.
- **Fetch, queue, and import.** `OnlineCoverCache.load` deduplicates per
  `(itemKey, account)` (`CoverJob`), holds against eviction while watched, and
  cancels on last `release()`. Non-live accounts read disk only (no fetch,
  queue, or lock). `CoverJobQueue` runs 4 concurrent fetches with `urgent`
  promotion. `cover_fetch.dart` checks manifest hosts + consent, fetches via
  proxy `fetchWhole` (<= 2 MiB, 15 s, redirects allowed off declared hosts to
  public IPs, PNG/JPEG/WebP header check), and imports via `RustCoverImporter`
  (60 s cap). `CoverFailureMemory` (512 entries) keeps definite failures for
  the session and temporary ones for 60 s.
- **Disk LRU and uninstall retention (`DiskLru`, `CoverInstalls`, `CoverRetain`).**
  Live folders share a 100 MiB cap; trimmed sealed folders share a separate
  100 MiB `sealedCapBytes` cap (evicted by mtime; active holds never evict).
  On uninstall, `CoverInstalls` seals synchronously, cancels jobs, and trims to
  covers referenced by `status = 'remote'` tracks (purging only if empty),
  emitting `CoverPurged`. Per-folder ops run on a `SerialChain` so reinstall
  waits for in-flight trim before reopening. Unreadable folders are never
  trimmed or swept.
- **Cover colours (`OnlineCoverColors`).** Lazy per-request extraction on the
  cached thumb via `CoverMaker.colorsFor` (1 native call at a time, 10 s caller
  wait, 512-entry miss memo for gray/bad images), stored in `cover_colors` by
  `coverKey` and watched through `remoteCoverColorsProvider` (shared request key
  with `remoteCoverProvider`).

## UI architecture and state invariants

- **Root and capability switch (`OnlineSourceRoot`).** Watches
  `onlineSourcesProvider` and `onlineSourceScriptsProvider(installId)`: shows
  `SourcePage` keyed by `BrowseKey(installId, installedAt, packageSha256)` when
  `home` is ready, `OnlineSearchRoot` otherwise, `NoSourcePage` when empty.
  `sourcePageBlocksSearchProvider` hides search on offline/server-down root
  failures.
- **Sources sheet (`ui/sheet/`).** Shows streaming plugins (and 5 dimmed
  placeholder cloud rows in `cloud_rows.dart`). Currently wraps itself in an
  interim `ScaffoldMessenger` for Free-locked taps until a Pro intro sheet
  exists.
- **Leave gate (`OnlineSourceGate`, `leaveOnlinePage`).** Sub-pages leave
  automatically after the frame (`OnlineLeaveAfterFrame`) if the source is
  removed, Free-locked, or route parameters are invalid, waiting until
  `onlinePageCanLeave` holds (visible, top route of every enclosing navigator,
  no back gesture). Pops its own navigator (never app `GoRouter.pop`), falling
  back to `/online` only if nothing sits below.
- **Search and pasted links (`state/search/`, `state/link/`).**
  `OnlineSearchController` keeps results/empty 5 min (`SearchLifecycle`, never
  keeps failures/spinners), merges paging into the last `list` section (cap 50
  pages / 1000 rows), and retries once on `pluginChanged` or on `ConfigRetry`
  edges. Filter chips use `onlineFilteredSearchProvider((SearchKey, filter))`;
  `more.script` is ignored on search. `SuggestController` debounces 250 ms (max
  6 suggestions) and stops on link text (`isPastedLinkText`). Pasted links never
  enter recent searches; `LinkOpenController` validates via `checkPastedLink`,
  runs `metadata.regexp` in a killed isolate (`matchLinkPattern`: 100 ms match
  cap, 2 s spawn cap), and calls `resolve`.
- **Source page, details, genres, and paged views.** `SourcePageController`
  saves the active tab title per install in `online.lastTabs` (capped at 50) and
  schedules loads via `BrowseScheduler` (pauses when covered via `onCancel`).
  `onlineDetailProvider(DetailKey)`, `onlineGenreListProvider(BrowseKey)`, and
  `onlinePagedPageProvider(PagedKey)` share `PagedRuns<R>` (generation guard,
  pause while covered, 1000-row / 50-page cap via `mergeCardPage`). Lazy
  sections in detail answers are dropped; shelves scroll via `KShelf` (no desktop
  chevron buttons).
- **Play, actions, and menus.** `OnlinePlayAction.playFrom` uses `PlayRequests`
  (newest tap wins, see [library.md](library.md#navigation-play-request-contract-layers-menus-and-cover-tint)),
  writes a 200-card `playWindow`, sets `onlinePlayContext` (`ref = null`), and
  tracks playing rows via `OnlineListKey` + `playedIdsProvider`. Heart state
  streams from `onlineFavoriteLocatorsProvider`; menus (`OnlineSongEntry`,
  `OnlineCardActions`, `OnlineSavePlaylist` / `SaveAllLoader`, `OnlineRadio`)
  write DB rows only on action and gate copy/open-link via `copyableLinkProvider`
  (`persistableCoverUrl`).

## Fixtures

Sanitised live outputs of real streaming plugins live under
`test/online/fixtures/<slug>/<script>.json` and run offline in
`test/online/contract/fixtures_test.dart` and `browse_fixtures_test.dart`.
Recording, sanitisation, and leak-guard rules (`fixture-guard.js`) are in
`test/online/fixtures/README.md` (note: `record-fixtures.js` still references
the old `tools/source_harness.js` path; the harness moved to
`tools/harness/source_harness.js` in `hilody-plugins`).
