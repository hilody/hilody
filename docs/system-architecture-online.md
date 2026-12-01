# Online sources architecture

The `online` module (`lib/src/online/`) sits above `library`, `playback` and `plugins` (`architecture.yaml`). It owns what streaming plugins (`metadata.type = streaming`) return and how the app turns it into rows and playback. This document grows with the module; today it covers the contract, the run client, failures, source rows, the track writer, the search UI and the playback proxy.

## Layout

- `domain/contract/`: pure Dart models and limits. No Flutter, drift or `data/` import.
- `domain/failure/`: `OnlineFailure` (kind + class), `OnlineResult`, and `decideOnlineRun` (outcome to decision).
- `data/run/`: `StreamingRunClient`, `InstallRunQueue`, the isolate runner.
- `domain/tracks/`: `persistableCoverUrl` (cover rule) and `playWindow`.
- `data/tracks/`: `ensurePluginSource`, `cardTrackRow`, `OnlineTrackWriter`.
- `data/proxy/`: the loopback playback proxy (see Playback proxy). `data/playback/remote_playback_impl.dart`: `OnlineRemotePlayback`, the `RemotePlayback` port.
- `state/online_data_providers.dart`: run client, writer and capabilities providers. `state/online_playback_providers.dart`: the app-lifetime port provider and its two test seams.
- `state/search/`: search controllers and play action (see Search UI). `ui/{search,rows,states,online_root}/`: the pages and their parts.
- `data/contract/`: readers that check plugin output once. They use `cleanText` and `pluginRequestHeaders` from `plugins/domain`.

`online` does not import `lyrics`, so it has its own output exception (`OnlineOutputException`) instead of the lyrics one.

## Contract

Script output formats and every limit: [plugin-host-api.md](./plugin-host-api.md) § Streaming scripts. Limits are constants in `domain/contract/contract_limits.dart`.

Models:

- `OnlineCard` (`kind` track / album / playlist / artist, `id`, `title`, optional subtitle, artist, `artists`, `album`, duration, artwork and web links). `toString` shows kind and id only.
- `OnlinePage` = `sections` (`PageSection`: layout `top|list|shelf`, cards, optional `moreFilter`) + `filters` + `next`. `PageRead` adds `notes` (positions and fixed reasons, never plugin text) and `rejectionSummary` for the app log.
- `StreamAnswer` (url, headers, mime type as the bare lower-case `type/subtype`, expected `StreamContainer`, bitrate, UTC expiry); `toString` hides url and headers. `StreamRead` is `StreamPlayable` or `StreamUnsupported(mediaType)` (HLS and any type outside the allow-list).
- `OnlineCapabilities.fromScripts(keys)`: optional scripts a plugin declares (`search` and `stream` are required by the manifest).
- `item_ref.dart`: `encodeItemId` / `decodeItemId` (one canonical spelling per id), `isUrlShapedId`, `hasUnpairedSurrogate`. `link_port.dart`: `writesPort`, shared by the readers and the cover rule.

Readers (`data/contract/`): `readSearchOutput`, `readStreamOutput`, `readAutocompleteOutput`, built on `readCard` and the helpers in `output_json.dart`. Rules in short:

- A wrong top-level shape throws `OnlineOutputException` (fixed reason text). A bad card, section or filter is dropped with a note (position and fixed reason); so are cards or filters over a limit, a lazy section, `more.script` and a too-large `next`. An optional field that breaks a rule (subtitle, artist, links, an artist or album id, duration) reads as absent with no note, and a `more` without a usable `filter` reads as absent with no note.
- Ids are never trimmed or rewritten; a URL-shaped id, `.`, `..`, a control character, an unpaired UTF-16 surrogate (it would not survive UTF-8) or a length over 200 drops the card (an artist or album id with one reads as absent).
- Links: `https` only, at most 2000 characters, printable ASCII only (no space, control or non-ASCII character: a link arrives already percent-encoded), no user info, no written port. The stream url allows 8 KiB and also refuses a written port.
- A page holds at most 200 cards over all sections; `sections` win over `items`; lazy sections and `more.script` are not read yet.

## Run client

`StreamingRunClient` is the only way the module runs a streaming plugin. Every request has `kinds = {streaming}` and `logInput: false` (the input holds what the user typed), and a time limit: `autocomplete` 5 s, `search` 20 s, `stream` 20 s.

- **Serial per install.** `search` and `stream` of one install run one at a time through `InstallRunQueue` (FIFO; a `stream` waits behind the run in flight but goes ahead of waiting searches, and waits at most 5 s: after that it returns the source-level failure `busy` and never runs; a caller's cancel while waiting stays `OnlineAbandoned`). Reason: a run writes the plugin's whole storage map back, so two runs of one plugin would overwrite each other.
- **Autocomplete is outside the queue.** It must not wait behind a search, so it runs with `persistStorage: false`: empty storage, nothing saved, no write-back race. A newer autocomplete (or `cancelAutocomplete`) cancels the older one, which returns `OnlineAbandoned`. It never reports rejected output and never logs: a broken autocomplete only shows no suggestions. A plugin that needs a cached token for autocomplete will not get it.
- **Cancel.** A caller's `RunCancel` while waiting in the queue leaves the queue, the runner is never called and the result is `OnlineAbandoned`; while running it is passed to `PluginRunner.run`.
- **Validation.** `search` / autocomplete query is trimmed, 1-2000 code points (else `ArgumentError` with a fixed text, never the query; an empty autocomplete query returns no suggestions without a run); a `stream` id is not empty.
- **Reading.** Output over 64 KiB is read on another isolate; the closure sent there holds only the output text and the page cursor (built by a top-level function, never inside a client method, whose closure would carry the client and its database). A reader exception is a failure `invalidOutput` and is reported to the plugin's log with its fixed reason; a page with dropped cards is still `OnlineOk` and its summary is reported. An `HLS` stream is `OnlineOk(StreamUnsupported)`: the caller maps it to the item-level `unsupported` cause.

## Failures

`OnlineFailure` has a `kind` and a class: **track** (this item only: `gone`, `unsupported`, `invalidOutput`, `blockedHost`, `pluginMissing`), **network** (`network`) or **source** (everything else: `rateLimited`, `paused`, `needsConfig`, `busy`, `timeout`, `pluginChanged`, `server`, `authFailed`, `authRequired`, `noScript`, `internal`). `decideOnlineRun` switches over every `RunOutcome` with no `default`, so a new case breaks the build; the failure of a failed run comes from the shared rules (`classifyFault`, plugins run contract), and only the mapping to `OnlineFailure` and the script role live here. A script's own `rateLimited` / `quota` is never overridden by a fetch.

| Outcome | Failure |
|---|---|
| `RunOk` | data; sticky: rate limit seen = `rateLimited`, else by the first failed fetch (network, rateLimited, invalidResponse = `invalidOutput`, blockedHost; consent / invalid request = `server`). Counts only when the answer is empty. |
| script error `rateLimited` / `quota` | `rateLimited` (retry-after) |
| script error `network` | by the failed fetch: `network` (DNS, connect, socket), `blockedHost`; else `server` (a plugin-reported 5xx is the source's) |
| script error `unavailable` / `unsupported` | `gone` / `unsupported` |
| script error `auth` | `stream`: `authRequired`; `search` / autocomplete: `authFailed`; both source level |
| script error `server` | by the failed fetch: network, `blockedHost`; else `server` |
| script error `invalidResponse` | by the failed fetch: network, `blockedHost`; else `invalidOutput` |
| `RunFailed` timeout | `network` if a fetch failed on the network, else `timeout` |
| `RunFailed` memory / stack / output too large / internal | `invalidOutput` / `invalidOutput` / `invalidOutput` / `internal` |
| cancelled by caller / by a plugin change | `OnlineAbandoned` / `pluginChanged` |
| busy / paused / needs config | `busy` / `paused(until)` / `needsConfig(fieldTitles)` |
| unavailable: not installed / unreadable / no script | `pluginMissing` / `internal` / `noScript` |

`auth` is source level on every script: a wrong login or key (Subsonic reports it from `stream`) fails every item, so one wrong password must not mark a whole queue bad. `stream` gets its own kind, `authRequired`, so the player can tell it from a failed search; a plugin that gates single items (age check, paid track) should report `unavailable` for them. A run of items that all end `authRequired` is one notice for the source, not one per item.

## Source rows

One `sources` row (`kind = 'plugin'`) per streaming install, made by `ensurePluginSource` when a track is first written for it. The uid is `sourceUidForRemote('plugin', account, installId)`, `root` is the install id, there is no `source_mounts` row.

| Install origin | `account` | Uid after remove + install |
|---|---|---|
| repository | null | same (the id comes from repository + slug) |
| file or link | `install:<plugins.installed_at>` | new (the id comes from name + author, so the same plugin would otherwise inherit the old tracks) |

An update or repair keeps `installed_at`, so it keeps the uid. Rows of an older install stay on their old source row; nothing is deleted on uninstall.

Rule for later PRs (playback, resolver): a track's source belongs to the live install only when `sources.root == installId && sources.account == pluginSourceAccount(row)`. Several `sources` rows can share one `root`; otherwise the track is unplayable (source removed). `ensurePluginSource` throws `ArgumentError` for a removed row or a plugin that is not streaming. A live source keeps its stored name when the plugin is renamed by an update.

## Sources

State of the streaming plugins as the list of online sources, and the sheet that shows it. Pure rules in `online/domain/source/`, state in `online/state/source/`.

- **Prefs.** Setting `online.sources`, JSON `{used: {installId: epochMs}, pins: [installId]}` (`OnlineSourcePrefs`; a bad shape falls back to the default, an old `current` key is ignored). `pick(from, to, now)` stamps the last use of both the source the user saw as current and the new one, and writes the slot setting. Under Free it refuses (returns false, no write) a source that is locked, unlisted, or while the list is unknown. Writes prune `used` and `pins` to installed ids, only when the installed list is known; write errors are logged.
- **Current source** is derived, never written back by the list: see the lock rule below.
- **Order.** Current, pinned (Pro only), rest; inside a group newest use first, never used by install order. Locked rows keep their place.
- **Lock rule = the Free rule** (`lockedStreamingIds`, `plugins/domain/install/free_rule.dart`) over the same inputs as the store: live streaming installs oldest first, `pluginActivityProvider` missing folders (none while it loads), `pluginStreamingUnlockedProvider`, and the last-used source `streamingSlotPreferenceProvider` (`plugins.streamingSlot`) as `preferred`. The gate needs the plugin activity known too, so `onlineSourceLockedProvider` stays false until it loads. The current source **is** that setting: `OnlineSourcePrefsNotifier.pick` writes it (and the `used` stamps of `online.sources`, which no longer stores a current); current = the setting when listed and not locked, else the first unlocked by pins, use, install order. After a Pro lapse the last-picked source holds the Free slot and the oldest is locked; a removed or folderless preferred source hands the slot to the oldest. `onlineSourcesProvider` passes loading and read errors through; `onlineSourceLockedProvider(id)` is true only when the list is loaded and the id is locked.
- Rows with a manifest that does not parse or a missing folder are listed with `broken` and still count for the lock. Labels (`source_labels.dart`): last use (in use, today, yesterday, n days, never) counts calendar days; the capability line comes from the manifest scripts. The UI passes `onlineClockProvider` as `now`.

### Sources sheet

`online/ui/sheet/`. `showOnlineSourcesSheet(context)` opens the "Tiện ích" side sheet (`showKSideSheet`, shell width, `rowArrows`, no `returnFocus`) and completes with `SourcesSheetResult.closed` or `.navigated`; the opener refocuses its button only on `closed`, because after `navigated` the user is on another page.  `OnlineSourceRoot` opens it from its header button.

- **Files.** `online_sources_sheet.dart` (show function, frame, body: chips, filter, list, footer), `sources_sheet_header.dart` (title with N, plugin store button, ✕ with the first focus), `source_row.dart` (one `SelectionRow`: `KSourceAvatar` 40, state line, ⚙ quiet action, 📌 toggled action with Pro, `proLabel` when locked), `cloud_rows.dart` (five dim announced rows), `sources_sheet_empty.dart` (`KEmpty` + add button), `sheet_actions.dart` (what a tap does).
- **Rows.** `onlineSourcesProvider`. The chip (Nguồn nhạc / Đám mây) and the filter reset on every open. The filter field shows from six sources, folds diacritics (`foldDiacritics`) and matches names of the chosen chip. N is the row count of the chosen chip. The list is a plain `Column` in a scroll view so the sheet's ↑ ↓ traversal reaches every row.
- **State line.** Locked: last use, else capability, never an error. Otherwise: manifest or folder broken (`pluginsPageBrokenTitle`, error tone, the row can still be picked), a required config field missing (`onlineNeedsConfigTitle`, error tone, read from `pluginConfigStatusProvider` by the row itself), current ("Đang dùng"), last use by calendar day, else capability from the manifest scripts.
- **Taps.** The current row only closes. An unlocked row calls `OnlineSourcePrefsNotifier.pick(from: currentId, ...)` and closes. A locked row, or a `pick` that returns false (Free refusal, list still loading), shows the Free line as a toast and the sheet stays. ⚙ and the plugin store button capture `GoRouter.of(context)` before the pop, then push `onlinePluginPageLocation(id)` / `onlineStreamingStoreLocation`. A guard ignores taps once the sheet is closing.
- **Interim locked tap.** The approved design opens the Kanaru Pro intro sheet over this sheet; that sheet does not exist yet, so the sheet is wrapped in its own `ScaffoldMessenger` and transparent `Scaffold`, which draws the toast inside the sheet above the scrim. That Scaffold also answers Esc with a disabled drawer action, so the frame adds a `DismissIntent` action below it that pops the sheet. When the intro sheet exists, only `SheetActions` changes.
- **Footer.** Under Free (and a lapsed license) the line "Bản Free dùng một nguồn nhạc. Pro dùng nhiều nguồn." closes the Nguồn nhạc list; never under the empty state.

## Track writer

Rows are written only when the user refers to them: `OnlineTrackWriter.upsertCards` (play from a list) and `saveAsNewPlaylist`. The proxy and search never write; the garbage collector keeps referenced rows, and `updated_at` is set on every write so its grace period restarts.

- **Transaction.** Plugin row, manifest and stored config are read before it; inside it `ensurePluginSource` and one `upsertTrackSnapshots` call for the whole window (multi-row, a repeated card id is merged like the old per-card loop, later present field wins). `saveAsNewPlaylist` also calls `PlaylistRepository(db).createPlaylist` inside the same transaction (a nested savepoint on the same database object), so the playlist and its tracks are one undo unit and any throw (a bad name, a URL-shaped id) leaves nothing. `OnlineWriteRefused` when the plugin is missing, removed, not streaming or its manifest does not parse. Inside the transaction the plugin row is read again: when it is gone, reinstalled (`installed_at`) or updated (package hash) since the first read, the write is refused with nothing written.
- **Caps.** `upsertCards` 1..200 cards, tracks only; `saveAsNewPlaylist` 1..1000, repeated ids dropped (first wins); else `ArgumentError`. `playWindow(items, tapped)` picks at most 200 around the tapped card.
- **Columns written:** `locator = rel_path = card id` (no format is derived), `title` + `title_search` + `title_sort`, `artist` + `artist_search`, the album triple (`album`, `album_title_key`, `album_artist_key` from `albumKeyFor`), `duration_ms`, `cover_url`. Optional fields are absent when the card has none, so a later write never erases a stored value. **Never written:** `track_artists`, `track_details`, `codec`, `status` (derived `remote`), user columns.
- **Cover rule** (`persistableCoverUrl`). `cover_url` is stored only for an `https` link without user info, port or fragment, to a public name the plugin's manifest hosts cover (a host the user typed never does), at most 2000 characters, with no query parameter named like a credential (`t`, `s`, `u`, `token`, `key`, `sig`, `api_key`, `x-amz-signature`, `x-amz-credential`, `key-pair-id`, `policy`, `hdnts`, `hmac`, ... compared in lower case) and no query value or path segment equal to a value the user entered in the plugin's settings. Otherwise null, including a link whose percent escapes cannot be decoded (the rule never throws, so one bad card does not stop the others). The card in memory keeps its `artworkUrl` for display.
- **Measured cost (Linux, load about 4.6, 200 new cards with artist and cover, median of 3):** about 210 ms in memory, about 260 ms on a file database on the background isolate. Measured before the multi-row `upsertTrackSnapshots` (one statement per row); `upsert_cost_test.dart` prints the current numbers.

## Playback proxy

`OnlineRemotePlayback` implements the `RemotePlayback` port (`system-architecture-playback.md` § Remote rows). It composes the pieces of `data/proxy/`; the provider `onlineRemotePlaybackProvider` is a plain `Provider` (never `autoDispose`, `ref.read` only, closes the server on dispose). Two narrow seams for tests: `onlineStreamingLocksProvider` (the Free / Pro locked ids; the proxy has no rule of its own and asks only `StreamingGate.lockedIds()`) and `onlineProxyLimitsProvider` (sizes and times). The proxy never writes the database.

- **URL.** `http://127.0.0.1:<port>/<token>/source-plugin/<installId>/<gen>/<item>`: a random 32-byte token per run (constant-time compare), `gen` = the install's `installed_at` (it changes on remove + reinstall, not on update), the item id in `encodeItemId` spelling. A path must equal its own re-encoding, so each id has one spelling. `urlFor` forms it from memory (see the playback doc); the failure memory is keyed by the canonical form.
- **Pre-check and caps.** Before shelf sees a request, `preCheck` on `dart:io` requires the raw `Host` to be `127.0.0.1:<port>`, no `x-forwarded-*`, no absolute-form target, `GET` or `HEAD` (else 405), and the path and token. Refusals are 404 with no body and no CORS header. At most 32 requests in flight (extras get 503; idle sockets do not count), idle 10 s, at most 2 bodies per URL and 6 in total. A server that dies ends every playthrough (busy) and binds again on the last port; if that port is taken, a new port breaks the URLs already handed out, so those entries fail and are retried at the next Play; `openOptionsFor` binds lazily and records busy when it still cannot.
- **Open sequence** (`openOptionsFor`, one 41 s deadline from entry, below the engine's 46 s): check A (install live and streaming, generation equal, Free / Pro gate answers free) → resolve `stream.js` through `StreamingRunClient` (at most 26 s) → the first upstream chunk → a full-window sniff (at least 64 KiB or end of file; ID3 up to 1 MiB plus a frame; marker scan over the head) that decides `mp3`, `mov` or `matroska` → check B (the gate once more, then synchronously: not ended, install, generation, free) → the call counts (refcount of completed, not abandoned calls). Every failure is recorded before the answer is null; the engine's own cancel is not recorded. A GET is served only while some call is counted.
- **Upstream rules.** Every hop (first URL, each of at most 3 redirects, the cached final URL before each chunk) is judged (`judgePluginUrl`: https, declared and consented host, no IP literal, port or userinfo) and dialled through `PluginHttpClient` with pinned public IPs. Ranges are closed 8 MiB chunks (a `200` to a ranged request is refused); each chunk must progress at least 256 KiB (except the last) and a request budget limits one playthrough. The final URL and headers are cached; a 403 / 410 on it is re-followed once. A hop to another host keeps only `user-agent`, `accept`, `accept-language`, cumulatively. The request asks `accept-encoding: identity`; any other encoding is refused. The head is served from memory, or refetched and checked against its sha256 once released (after serving or 60 s).
- **Failure mapping** (`remote_failure_map.dart`, `proxy_refusal.dart`; codes in the old spellings): track level `http-<status>`, `bad-answer`, `blocked-host`, `blocked-address`, `redirect-blocked`, `redirect-address`, `format-unsupported`; source level busy (plugin server / timeout / internal / changed, stalls, the open deadline, a head that never comes after a socket connected: code `timeout`), `rateLimited` with `until`, `authRequired`, `needsConfig`; `offline` for DNS, connect and TLS errors and connect-phase timeouts (lookup, dial, handshake) while opening; `sourceRemoved` and `proLocked`. A cancelled run or an own close records nothing.
- **Drop watcher** (`InstallWatcher` over `PluginRows.watchLive()`): an install that is gone or whose `installed_at` changed records `sourceRemoved`, cancels its tokens and cuts its bodies; an update changes the view and cuts nothing.
- **Free / Pro.** Checked at open start and end, on every GET and every chunk, through `LockGate`: single flight, a result reused for at most 1 s, a 2 s timeout; an error or timeout is `unknown` and fails closed at open and GET. A lock found at a GET is recorded before the 404.
- **Timeouts.** `urlFor` ready wait 1.5 s; open 41 s; resolve 26 s; later chunk head 15 s; body stall 15 s; head kept 60 s; server idle 10 s; failure memory 2 min and 256 entries (longer than the engine's open wait plus `network-timeout`).
- **Logging.** `Logger('online.proxy')`: install id, status, byte counts, code and error type only. Never a token, host, URL, header value or plugin text.
- **Left for later.** Expiry margin, one fresh resolve on 403, the dead mark, fine failure codes and the plugin log, the cut record (`onCut` is a no-op hook), `prepare` prefetch and a parked first chunk, serving upstreams that ignore `Range`, HLS.

## Search UI

Search-only slice (plan U0a, 2026-11-28). The Trực tuyến tab is live (see Root page): the search pages open from the root's 🔍 button and recent searches.

**Routes** (`ui/search/online_search_routes.dart`, children of `/online`; paths from `OnlineLocations`):

| Path | Page |
|---|---|
| `/online/search/:installId` (`?q=` pre-fills the box) | `OnlineInputPage`: field, recent searches, suggestions |
| `/online/search/:installId/results?q=` | `OnlineResultsPage`: header, `ResultsBody` |

A results link with a blank query or one over 2000 code points leaves the page after the frame. `OnlineSourceGate` gives each page the plugin's display name; a plugin that is gone, or locked by the Free rule (`onlineSourceLockedProvider`, false while the list or the activity is unknown), sends the user to `/online` once. `OnlineSearchRoot` (`ui/online_root/`) is the body of a search-only source's root page: the recent searches, or the needs-config strip while a required setting is empty.

**Root page** (`ui/online_root/`, live: `OnlinePage` at `/online` returns `OnlineSourceRoot`). `OnlineSourceRoot` watches `onlineSourcesProvider`:

- Loading or a failed read (logged once per change, error type only): the bare frame with the title "Trực tuyến", no buttons, empty body. No sources: `NoSourcePage` (`KEmpty` with a button to the streaming store, and the sources button; no search, there is nothing to search).
- A current source: the title is its name, the header holds `OnlineSearchButton` (opens the input page of the source) then `OnlineSourcesButton` (its `KSourceAvatar` 32, or the puzzle piece with no source; opens the sources sheet). The body is `OnlineSearchRoot` under a `ValueKey(installId)`, so a switch starts the body at the top. The current source is the `plugins.streamingSlot` setting. With sources but none usable (all locked) only the sources button shows.
- `OnlineRootFrame` is the frame shared by these states: readable width on desktop, the gutter around the header only, `PageHeader(shellActions: false)` so the shell's ✦ and ⚙ do not show.
- The sources button's `FocusNode` belongs to the root state (outside the re-keyed body) and takes focus only when the sheet returns `closed`.

**Controllers** (`state/search/`):

- `OnlineSearchController` (family by `SearchKey` = install id + trimmed query) is one search. Every load bumps a generation and cancels the run before it, so a late answer is dropped. State is `SearchLoading`, `SearchEmpty`, `SearchFailed(failure, retryAt, span)` or `SearchResults(sections, pagingSection, next, rowsLoaded, paging)` with paging `PagingIdle | PagingLoading | PagingFailed`. `retry` ignores a tap while `retryAt` is in the future. A `pluginChanged` outcome is retried once, silently. Never logs the query or what came back (error type only).
- **Lifecycle** (`SearchLifecycle`): results or "no results" are kept 5 minutes (`searchKeepAlive`) after the last viewer leaves; a failure or a spinner is never kept. With no visible listener the load is cancelled and rerun when seen again (an interrupted page load resumes as the same page).
- **Paging merge** (`page_merge.dart`): the last `list` section is the one later pages extend (none: `next` is ignored). Cards of the `top` and `list` sections of a later page are appended, repeats skipped, shelves dropped. Paging stops (`next = null`) when a page adds no row, after 50 pages or at 1000 rows, whatever token the plugin sends.
- **Config retry** (`ConfigRetry`): watches the plugin's config status. The last required field filled retries a needs-config / auth failure at once; any other settings change retries once after 1 s without a further change.
- `SuggestController` (autocomplete of one install): 250 ms debounce, at most 6 suggestions shown, a newer text cancels the older run, `submitted()` drops a late answer so it cannot reopen the list. Text is never logged. The run client keeps autocomplete outside the serial queue (see Run client).

**Play from a list** (`OnlinePlayAction.playFrom`): the queue is the tracks of the `top` and `list` sections in screen order (`playQueueCards`: shelves excluded, a repeated id once). `playWindow` takes at most 200 cards around the tapped one; `OnlineTrackWriter.upsertCards` writes them in one transaction; then `playTracks(ids, startIndex, context: PlayContext(selection, label: source name))`. The newest tap wins (`PlayRequests`, shared with the library): an older tap that finishes writing after a newer one began returns `superseded` and plays nothing. `playedIdsProvider` maps card id to track id so the page marks the playing row (the results body watches `playedIdsProvider`, so a page with no song row keeps it alive; `record` ignores a late write and a failed mark is logged by type and never stops the play). Results: `played | superseded | refused | failed`; logs hold kinds and counts only.

**Failure mapping** (`failure_style.dart`; the page shows one style per `OnlineFailureKind`):

| Style | Kinds | Shown as |
|---|---|---|
| offline | `network` | message + Thử lại, no heading |
| server down | `server`, `timeout`, `busy`, `gone`, `unsupported`, `pluginChanged` | message + Thử lại (heading kept) |
| rate limited | `rateLimited`, `paused` | strip with a countdown to `retryAt` (enabled retry when the end is unknown) |
| needs config | `needsConfig`, `authRequired`, `authFailed` | strip with the empty field names and a ⧉ icon action to the plugin's page |
| invalid | `invalidOutput`, `blockedHost`, `noScript`, `internal` | strip with "Kiểm tra cập nhật" (plugin store) |
| plugin missing | `pluginMissing` | leaves the page |

Under kept rows a failed page shows the same strips compact (title only) as a footer; `PagingFailed` keeps the rows. A paging 429 also shows the full strip on top of the rows ("Đang hiện…") with the footer on the same `retryAt`. A page that failed for a setting (`needsConfig`, `authRequired`, `authFailed`) loads again, with its own token and the rows kept, on the same edges that retry a first page (`onConfigReady`, `onConfigChanged`); the footer keeps its ⧉ action, and an unreadable-data footer keeps [Kiểm tra cập nhật] (the plugin store root: the store has no updates deep link). `retryAt` and the pause length (`span`) are decided once, when the failure arrives (`retryAtOf`, `rateSpanOf`), and live in the state; widgets never derive them from "now".

**Failure mapping fix (F0).** A plugin that ends a run with the script error `network` is now classified by the fetch that failed: a failed socket (DNS, connect) is `network` (offline), a refused host is `blockedHost` (invalid), and anything else, including a plugin-reported 5xx, is `server` (server down). Before, every `network` script error read as "no connection".

**UI pieces.** `OnlineSearchHeader` and `OnlineTopResultCard` live in `online/ui` and choose their layout from `FormFactor` (online-local; the shells stay the only place of width switching in app code). `KInlineNotice` (kanaru_ui) gained `iconAction` (`KInlineNoticeIconAction`: an icon-only action used instead of the text action; the ⧉ of the needs-config strip) and `retryAt` with `retryLabelOf`, `readyAnnouncement` and `retryNow` (the action is disabled and counts down, then enables and is announced once; the ticker rebuilds only the button). New `KIcons` (4): `fillQuery` (↖ of recent-search and suggestion rows), `offlineNetwork`, `serverUnreachable`, `rateLimited`. `OnlineTopResultCard` keeps its surface under a `GlobalKey` because `KFocusRing` wraps its child in a `Stack` once the ring shows, which would remount the surface and drop the focus that just arrived (the first Tab onto the card ended on the page again).

**Recent searches** are shared with the library: see [system-architecture-library.md](./system-architecture-library.md) § Search history. A query is recorded when the user opens its results (`openResults`), not while typing.

**Not in U0a** (later PRs): filters / `more` sections; shelf arrows and shelf cards that open albums, playlists and artists (shelf cards are shown, tapping does nothing); heart and ⋮ menus on rows; HLS and radio (v2). Device self-checks: `integration_test/online_search_selfcheck_test.dart` (search pages), `integration_test/online_sources_selfcheck_test.dart` (tab, sources sheet, Free / Pro / lapsed, keys, screenshots).

## Fixtures

`test/online/fixtures/{audius,jamendo,youtube}/{search,stream,autocomplete}.json` are live outputs of the three keyless streaming plugins, recorded once by `test/online/fixtures/record-fixtures.js` through the plugins clone's `tools/source_harness.js` (10 sends, 20 s, like the app runtime). `stream.json` urls keep scheme and path with the query replaced by `fixture=1` (a `googlevideo.com` host becomes a neutral one); the recorder skips and fails a file that still has `ip=`, `sig=`, `signature=`, `token=` or `key=`. `test/online/contract/fixtures_test.dart` reads each with the contract readers (host lists of the three manifests are copied into the test as constants, so it never reads the plugins clone) and checks covers against the cover rule: YouTube (`i.ytimg.com`) and Jamendo covers persist, Audius covers sit on content nodes outside its manifest hosts and never persist. Provenance (date, plugin version, sends, duration) and the two known plugin deviations (Jamendo autocomplete shape, Jamendo filter `id`) are in `test/online/fixtures/README.md`.
