# Online sources

Read when changing `lib/src/online/` (streaming contracts, run queue, source
rows, `OnlineTrackWriter`, remote cover cache/colours, `SourceLyricsPort`, or
online browse/search/detail/genre/menu UI). See [stream-proxy.md](stream-proxy.md),
[cloud.md](cloud.md), [plugin-host-api.md](plugin-host-api.md#streaming-scripts),
[plugins.md](plugins.md), and [lyrics-online.md](lyrics-online.md).

## Module map and routes

`lib/src/online/` depends on `library`, `playback`, and `plugins`
(`architecture.yaml`) and **never imports `lyrics`** (defines
`OnlineOutputException`, implements `SourceLyricsPort` from `plugins/domain/`).

- `domain/`: `contract/`, `failure/` (`OnlineFailure`, `decideOnlineRun`),
  `link/`, `paging/`, `source/`, `tracks/` (`persistableCoverUrl`, `playWindow`).
- `data/`: `contract/`, `run/` (`InstallRunQueue`, `StreamingRunClient`,
  `OnlineBrowseClient`, `BrowseRunner`, `AiRunOptions`, `run_reads.dart`),
  `tracks/` (`ensurePluginSource`, `OnlineTrackWriter`,
  `online_track_inserts.dart`, `card_refs.dart`), `cache/`
  (`OnlineCoverCache`, `DiskLru`, `CoverInstalls`, `OnlineCoverColors`),
  `lyrics/` (`OnlineSourceLyrics`), `link/` (`matchLinkPattern`), `lookup/`,
  `playback/` (`OnlineRemotePlayback`), `proxy/` ([stream-proxy.md](stream-proxy.md), with the stored copies of plugin
  songs under [Stored plugin songs](stream-proxy.md#stored-plugin-songs)).
- `state/`: `source/` (incl. `cloud_kind_setting.dart`), `cloud/`
  (`CloudCoverColors`, `cloudCoverColorsProvider`), `search/`, `browse/`,
  `detail/`, `genre/`, `paged/`, `see_all/`, `link/`, `song_info/`, `actions/`.
- `ui/`: `online_page.dart`, `online_root/`, `sheet/`, `search/`, `source/`,
  `detail/`, `genre/`, `see_all/`, `rows/`, `menus/`, `states/`, `cloud/`
  ([cloud.md](cloud.md)).

`OnlineExtension` (`lib/src/online/online_extension.dart`) mounts `/online`
(`order: 20`, `mobileOrder: 50`) and child routes (`OnlineLocations`, `moreLocation`):

| Route under `/online` | Page | Notes |
|---|---|---|
| `/online` | `OnlinePage` -> `OnlineSourceRoot` | `CloudPage` (`online.cloudKind`), else `SourcePage` (`music.home`), `OnlineSearchRoot`, or `NoSourcePage` |
| `search/:installId` (`?q=`) | `OnlineInputPage` | Search box, recents, autocomplete, link row |
| `search/:installId/results?q=` (`&open=1`) | `OnlineResultsPage` | Results or `OnlineLinkPage` for pasted links |
| `source/:installId/{album,playlist,artist}/:id` | `OnlineAlbumPage` / `OnlinePlaylistPage` / `OnlineArtistPage` | `OnlineDetailPage`; `:id` encoded once (`encodeItemId`), `detailRouteId` |
| `source/:installId/genres`, `.../genre?in=` | `OnlineGenreListPage`, `OnlineGenrePage` | `KColorTile` grid (title colour); `onlinePagedPageProvider` |
| `source/:installId/more?from=...` | `OnlineSeeAllPage` | Loaded-cards-only (`seeAllRefOf`, no run) |
| `source/:installId/paged?sc=...` | `OnlineMorePage` | `more.script` view (`moreRouteOf`, never log URI) |
| `cloud/...` (`cloudRoutes(registry)`) | Cloud accounts & detail pages | `accounts`, `album`, `artist`, `artist/.../top-songs`, `playlist` ([cloud.md](cloud.md)) |

## Run queue, scheduling, and failures

`StreamingRunClient` (`music.search`, `.stream`, `.suggest`, `.lyrics`) and
`OnlineBrowseClient` (`home`, `page`, `genres`, `album`, `playlist`, `artist`,
`related`, `resolve`: its Dart methods) are the sole entry points into `PluginRunner` for
streaming plugins. All requests pass `kinds: {PluginKind.streaming}` and
`logInput: false`; timeouts are 5 s for `music.suggest` and 20 s for all other
scripts.

- **Serial per-install queue (`InstallRunQueue`, `onlineRunQueueProvider`).**
  Runs one script at a time per `installId` so whole-map `localStorage`
  write-backs never race. Priority waiters (`music.stream`) jump ahead of normal
  waiters (`music.search`, browse, `music.lyrics`); urgent `music.stream` (current track) jumps
  ahead of non-urgent priority waiters (prefetch, early refresh) with a 5 s
  `maxWait` (mid-track refresh passes up to 20 s) -> `busy`.
- **Preemption (cut rule).** `music.search`, browse, and `music.lyrics` runs are
  preemptible: an urgent `music.stream` for the **same install** cancels the in-flight
  run, which requeues behind priority waiters and starts over each
  time (no limit: only the player asking for a link cuts it, and the
  caller's cancel ends it). `music.lyrics` runs also set `yieldsToPriority: true` (cut by any
  priority waiter; cut twice -> `QueuePreempted` -> `busy`) and a 10 s queue
  cap.
  A caller's own cancel wins over preemption; a run that already completed is
  kept; cross-install runs never preempt each other (urgent `music.stream` runs
  with `forPlayback: true`: `RunAdmission`'s playback queue and reserved slot).
- **`music.suggest` isolation.** Runs outside `InstallRunQueue` with
  `persistStorage: false` (empty storage, never saved) so typing never waits
  behind a search. Newer calls (or `cancelAutocomplete`) cancel older ones
  (`OnlineAbandoned`). Never logs rejected output.
- **`OnlineSourceLyrics` (`data/lyrics/online_source_lyrics.dart`).**
  Implements `SourceLyricsPort`: verifies the install is live, unlocked, and
  matches the track's `account` (failing closed on error) both before queueing
  and when its turn arrives, runs `StreamingRunClient.lyrics` with
  `pausesOnRateLimit: false` so lyrics rate limits never pause playback.
- **`OnlineBrowseClient` (`BrowseRunner`) and `StreamingRunClient.search` lock
  checks.** `OnlineBrowseClient` requires `DeclaredScripts`
  (`onlineSourceScriptsProvider`, ready only when manifest parses and Free lock
  is off), refuses the app's script names (those with a dot)
  in custom calls, and validates ids (`idProblem`) and pasted links
  (`checkPastedLink`) before running. Both `BrowseRunner` and
  `StreamingRunClient.search` (`streamingRunClientProvider` wired to
  `onlineStreamingLocksProvider`) check the Free lock before queueing and again
  when their queue turn starts, failing closed (`noScript`) on lock or read
  error.
- **AI caller options (`AiRunOptions`, `ai_run_options.dart`).** Optional
  `aiOptions` on `StreamingRunClient.search` and `OnlineBrowseClient` (`home`,
  `genres`, `page`, `album`, `playlist`, `artist`, `related`); `null` keeps the
  default Online-tab behaviour unchanged. Supports `yieldsToPriority` (cut once
  by any priority waiter including non-urgent prefetch), `maxWait` (queue wait
  cap -> `busy`, applied to retry waits too when yielding), `refreshAlbums:
  false` (skips the fire-and-forget album refresh in `finishOnlineRun`),
  `onStart` (awaited at the queue turn after the lock check and bounded by
  `onStartTimeout` = 5 s; `false`, a throw, timeout, or turn cancellation
  settles immediately as `OnlineAbandoned` without dispatching or retrying, no
  failure report, and any late completion never dispatches; after `true`, the
  Free lock is rechecked fail-closed and `turn.isCancelled` is rechecked before
  `PluginRunner.run`), and `onFinish` (synchronous `void Function(RunOutcome)`
  observer receiving the raw `RunOutcome` carrying `contactedHosts` and
  `hostsMore`; thrown errors are caught and logged by error type only without
  changing the run outcome or queue retry).
- **Isolate output reading (`run_reads.dart`).** Outputs > 64 KiB parse on a
  worker isolate using top-level functions (never capturing client/DB closures).
  Rejected outputs call `reportRejectedOutput` with fixed reasons; `reportProxyFailure`
  logs post-stream proxy failures under script `music.stream`.
- **Failures (`OnlineFailure`, `decideOnlineRun`).** Classifies into **track**
  (`gone`, `unsupported`, `restricted`, `live`, `invalidOutput`, `blockedHost`,
  `pluginMissing`),
  **network** (`network`), or **source** (`rateLimited`, `paused`, `needsConfig`,
  `busy`, `timeout`, `pluginChanged`, `server`, `authFailed`, `authRequired`,
  `noScript`, `internal`) via `classifyFault` (see [plugins.md](plugins.md#canonical-runfault-mapping)).
  `auth` is always source-level (`authRequired` on `music.stream`, `authFailed` on
  pages). **Browse-only sticky rule (`run_finish.dart`):** on browse scripts, an
  unreadable or empty output after a sticky fetch failure reports that failure
  (while still logging the rejection); on `music.search`, unreadable output stays
  `invalidOutput`.
- **Restricted and live pages (`refusedView`).** Album, playlist, artist and
  source pages, their tabs and the pasted-link page word `restricted` and `live`
  themselves, with Retry. A pasted link that answers `live` is a failure, not
  "no source can open this link". Search views keep the server-down look.

## Source identity, prefs, and track persistence

**`sources` row identity (`plugin_source_rows.dart`).** `ensurePluginSource`
creates one `sources` row (`kind = 'plugin'`, `root = installId`, no
`source_mounts` row) on first track write. Repository installs use `account = null`
(same uid after remove + reinstall); file/link installs use
`account = 'install:<installed_at>'` (new uid on reinstall so a different
package with the same name/author never inherits old tracks; update/repair
preserves `installed_at`). A track belongs to the live install only when
`sources.root == installId && sources.account == pluginSourceAccount(row)`.

**View-only sources** (no `music.stream` script, `OnlineCapabilities.plays` false).
`OnlineTrackWriter` refuses every write that could add a `tracks` row
(`OnlineWriteRefused`). A tapped song instead plays a version found elsewhere
([below](#playing-a-version-of-a-song-domainmatch-datamatch)). No radio
(`OnlineCapabilities.radio`), and the AI's source list leaves them out. Pages,
search, covers, links and a `music.lyrics` script work as for any source.

**Sources state and prefs (`online/domain/source/`, `online/state/source/`).**
Setting `online.sources` stores `{used: {installId: epochMs}, pins: [installId]}`.
`pins` also holds `cloud:<kind>` (`cloudPinId`), the pin of a cloud row of the
sheet (Pro), which stands for every account of the kind; `prunedTo` keeps it.
`OnlineSourcePrefsNotifier.pick(from, to, now)` updates `used` and writes
`plugins.streamingSlot` (`[to, from, ...rest]`, max 8); under Free it refuses
locked/unlisted sources without writing. Current source (`currentOnlineSourceProvider`)
is derived from `plugins.streamingSlot` and the Free lock rule
([plugins.md](plugins.md#free-rule-and-remotesources)). Order in the sources
sheet: current, pinned (Pro), rest (newest use, then install order).
**For extensions:** `lib/hilody.dart` exports `streamingRunClientProvider`
(search and `music.stream`) and `onlineTrackWriterProvider` (the rows of chosen
cards) with their types. The song menu of a result without a row also asks
`LocalCopiesUi.menuRows`, with the plugin's `KeepTarget.installId`; the row is
written only once a choice calls `loadIds`.

**`OnlineTrackWriter` (`lib/src/online/data/tracks/online_track_writer.dart`,
`online_track_inserts.dart`).** Tracks are created on user actions
(`upsertCards` 1..200, `addToLibrary` 1..1000, `saveAsNewPlaylist` 1..1000);
the proxy never writes. **AI-read exception:** AI source reads call
`insertMissingCards(installId, cards, {cancelled})` (0..200) to obtain track ids
for play/queue/playlist tools without mutating existing rows — it inserts hidden
remote rows only for cards missing `(source, rel_path)`, returns ids in input
order, leaves existing rows untouched (no snapshot, names, refs, or language
detection refresh, and no `notifyUpdates` when nothing new is inserted), returns
`[]` on an empty list without throwing, keeps the live-plugin TOCTOU check, and
checks `cancelled` after preparation reads and inside the transaction before
writing/committing (rolling back with `OnlineWriteCancelled` and notifying
nothing).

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
- **Persistable URLs (`persistableCoverUrl`, `cover_rule.dart`).** `cover_url`
  and `web_url` persist only for `https` URLs <= 2048 chars without userinfo,
  port, or fragment, on a public host name (no IP address or local name) that
  is not one the user typed in the plugin's settings (as a URL or as
  `host[:port]`; `localStorage` does not count). A query parameter named like a
  credential (`t`, `s`, `u`, `sig`, `jwt`, `sid`, ..., any name holding
  `token`, `auth`, `secret`, `session`, `signature`, `pass` or `credential`, or
  ending in `key`), or
  a query value or path segment equal to a setting or `localStorage` value,
  refuses the link. A refused `web_url` clears stale links; a refused picture
  is still shown while browsing. `LinkOpener` (`hilody/links` mobile,
  `gio open`/`xdg-open` Linux) opens validated `https` links without logging
  them.
- **Saved tag edits (`online_track_edits.dart`, `online/data/edits/`).** Upsert,
  insert and album refresh lay `track_edits` over the row in the same
  transaction. The artist and album ids in `extra_tags` stay the plugin's own,
  and the edit's `source` follows what the card says, so unlocking a field gives
  the newest plugin value. A card that omits an artist or album never records an
  edited column as the original ([library-scan.md](library-scan.md#saving-edits)).
  A removed song added again starts from the recorded `source`, so a sparse
  card keeps it.

## Playing a version of a song (`domain/match`, `data/match`)

`PlayMatcher` finds what plays for a song whose own source cannot: the version
remembered in `play_matches`, then the Library (no network), then the playing
sources in the order the caller gives. Tapping a song of a view-only source
uses it; a source that plays never does.

- **Sure means no doubt** (`rankPlayVersions`): same title and artist as
  `rankSongMatches` sees them, both lengths known and at most 3 s apart, no
  word for another recording (live, karaoke, remix, sped up, ...) in the title,
  album or artist that the wanted song lacks, or the other way round, and the
  same people on both sides: the artists plus the "feat." guests of the title,
  wherever each side writes them; "(with X)" in brackets is such a guest too. A
  guest only one side names, or anything unknown after "ft.", is never sure,
  with the one exception below. A leading "{artist} - ", notes made only
  of words like "official video", and channel suffixes (" - Topic", "VEVO",
  "Official") are ignored; the artist in the title never counts as the artist.
  Anything else with the same base title is `Unsure`: the user picks.
- **Guests a browse source leaves out:** when one source's whole answer is
  judged, a result whose artist list names the wanted artist first and then more
  people is sure if everything else fits and no result of that answer with the
  same base title names the wanted artist with another lineup (the song without
  the guest, another guest), at any length; a title that only holds the name
  ("Hello Official Video") counts when it names no other take. Not for guests
  named in the title or, in any form, in the album, for one channel name, for a
  wanted song with two names, or for the Library, which holds too few songs to
  show that no other lineup exists. A source that answers only the guest version
  of a two-version song would still be taken for sure.
- **"{title} | OFFICIAL MV | {artist}":** when only one part between the bars
  (`|`, `｜`) is more than advertising or the wanted artist, that part is the
  title. Such a version is offered, never sure.
- **Order and time:** the first source is asked alone. After 5 s, or an answer
  without a sure version, the others are asked, 3 at a time; one silent for
  5 s no longer holds one of the 3 places. The earliest source with a sure
  version wins; a later one waits for an earlier one at most 5 s from when that
  one was asked. With no sure version, a source silent for 5 s is given up once
  another has answered with a version of the song.
- **No answer:** `NotFound` needs at least one source that answered. Otherwise
  a network failure gives `Offline`, then a resting source `RateLimited`.
  `failed` keeps why each source gave no answer (`OnlineFailure`).
- **Lookups never sign in** (no web session, no album refresh). A background
  lookup leaves 1 s between runs of one source and does not pause the plugin on
  a rate limit (`pausesOnRateLimit: false`); the matcher rests that source
  itself. A new tap cancels the one before; a cancelled lookup writes nothing.
- **Remembered versions** are used while their source is installed, unlocked and
  the same account, or the Library still holds the song. A row that cannot play
  now is kept, so a repository reinstall brings it back. The user's own pick
  (`choose`) is never replaced by a lookup.

**On screen (`state/match`, `ui/match`).** `playOnlineCard` branches to
`playViewOnlyCards` for a view-only source: a tapped song goes through
`MatchController` and the rows after it follow; Play all and shuffle (page and
card) go to the list feeder. What was playing goes on until a version is there.
With the player's shuffle on, a tap or Play all keeps its first song and mixes
the rest, as for a source that plays (turning shuffle off does not bring back
the list's order).

- **Playing a list** (`state/match/list_feeder.dart`): the queue holds real
  tracks only, so the list (at most 200) is matched one song at a time, keeping
  3 ready after the playing one, and appended with `PlaybackCommands.appendTo`
  to the queue it started (told by the identity of its `PlayContext`). It never
  starts playback after the first song and never replaces a queue. It stops
  when that queue is replaced, cleared or emptied, and does not go on after a
  restart. It waits while the sleep timer is set to the end of the queue.
  Before the first song, a pause, Stop or another queue gives the list up.
- **Songs left out** (unsure, not found, every source failed) are told in one
  notice once a later song plays (`shell/ui/match_notice_listener.dart`); a
  single unsure one offers "Chọn bản". 5 in a row stop the list. A rate limit
  waits and asks for the same song again; when another source did answer "not
  sure" or "not found", only once for each song. Before the first song it ends
  the press with "could not play" instead. No network stops it. Reaching the end
  of the queue meanwhile says a version is still being looked for.

- **Newest intent wins:** the controller takes a `PlayRequests` number on the
  tap and checks it, and `PlayerController.overrules`, right before
  `playTracks`, with no await between. A newer request cancels the lookup at
  once, and so do picking a queue entry, Pause (the user's or one the system
  forces), Stop, clearing the queue and the sleep timer running out: the row is
  as untouched and nothing plays later. Next and a song ending do not. Leaving or covering the page does not either:
  a sure version still plays, but no sheet or dialog opens (`pageTakesKeys`),
  and an unsure row keeps saying so.
- **Rows** (`rowMatchProvider`, null for a source that plays): looking (ring on
  the cover), "playing from", not sure, not found (dimmed). The last three of a
  tap last for the session; "playing from" and the playing mark come from one
  stream of `play_matches` per source (`matchedTracksProvider`). "Not found" is
  said only when every source answered.
- **Sheet** (`showChooseVersionSheet`, "Chọn bản" / "Đổi bản"): writes and
  plays nothing and returns the picked version. "Đổi bản" asks the Library and
  every source, 3 at a time; so do the user's own words. A failed source has its
  own retry. On a keyboard ↓ goes from the search field into the list and ↑ on
  the first row goes back.
- **Saving and queueing** (`playableIdsOf`): ♥, a playlist, the queue and
  "add to library" write the version's row, never one of the view-only source.
  The lookup (`MatchController.find`) takes no play request, so a later play
  does not give it up. Unsure opens the sheet; a pick there saves and plays
  nothing, closing it writes nothing. Taking out of Favorites or the library
  reads `play_matches` only (`PlayMatchStore.matchedOf`): no lookup, no sheet,
  also when the version's source is gone or the network is off. The heart and
  the menu read the same rows. A version that is a file on the device has no
  library row in the menu: a file is hidden from its own menu.
- **Song menus:** "Chọn bản…" / "Đổi bản…" instead of radio; the Now Playing
  ⋮ adds it to "Advanced" when the playing song is the version last remembered
  for a view-only song (`playingVersionMenu`). A pick there plays at once
  (`PlayerController.playNow`) in place of the playing version.
- **A whole album or playlist** (save as playlist, add to library, play next,
  add to queue, add to playlist; `matchAll` over `state/match/match_all.dart`):
  the first 200 songs are looked up one at a time as background lookups that
  keep what they find (`keep: true`), under a progress dialog ("Đã tìm n / N
  bài", read out every 10). Nothing asks about a single song: unsure and not
  found are left out and counted in the toast. A song left out while a source
  did not answer (timeout, server error, failed lookup) is counted apart:
  "not searched", never "no playable version". Nothing is written for the
  action until the run ends, so Cancel, Esc and Back add nothing; versions
  already found stay remembered. The run stops with "Try again" and says why:
  no network, every source resting, 5 songs in a row no source answered for
  (Try again starts from the first of them), or the source list not read. A
  source resting behind a "not found" is waited for (2 min at most) once per
  song, and never again after a wait that did not help; the dialog says about
  how many minutes. "Add to library" adds the versions and
  creates no saved album (its row never turns into "Remove from library"); the
  playlist is written by `saveTracksAsNewPlaylist` (a repeated version stays,
  Undo releases only what this save put into the library).
- **Listen on another source** (songs of sources that play; `open_other_source.dart`,
  `state/match/other_places.dart`). The menu row is `MenuItemId.otherSource`,
  always first in "Advanced" and outside the count of five; `library` gets it
  through `OtherSourceEntry`. Shown when another installed source plays (a
  Library copy alone is not enough), or when a version is remembered; not for cloud or
  local songs, nor a song without a length (a live station) unless it is marked
  `restricted` / `gone`. "Change version…" replaces it, never both. The stop
  notice of a refused or dropped song offers [Other source] after the same check
  (500 ms at most).
  - The sheet always asks and never plays by itself. Its own source is not
    searched. A song that still plays is swapped for this play only
    (`playNow`, no row written). A blocked song (marked, or with a remembered
    version) writes `play_matches` with `chosen = 1` and plays the song itself;
    see [playback](playback.md#chosen-versions-of-plugin-songs). Picking the
    original again deletes that row.
  - "{source} · playing from {place}" shows in the song menu head and on the
    Now Playing info card only.
- **Note:** a view-only source's first tab shows a card saying so until closed
  (`online.infoNoteClosed`, not backed up). It is closed per install
  (`infoNoteId`), so installing the source again shows it again. A removed
  source also takes the "not sure" and "not found" rows of the session.

## Remote cover cache and colours

Code: `lib/src/online/data/cache/`, port `RemoteCovers` (`media/domain/remote_covers.dart`),
wired in `lib/hilody.dart` via `onlineRemoteCoversProvider` (app-lifetime) and
`onlineRemoteCoverColorsProvider`. Rendered via `OnlineCardCover` (hero, rows,
tiles, top result, menus).

- **Which plugins.** Live `streaming`, `metadata` and `lyrics` installs
  (`coverPluginKinds`); the proxy stays `streaming` only. Nothing in the
  library needs a `metadata` or `lyrics` cover, so removing such a plugin
  deletes its whole folder.
- **Layout (`cover_names.dart`).**
  `<cacheDir>/online-covers/<group>/<itemKey>.<coverKey>.<thumb|full>.jpg`
  (`thumb` 256 px, `full` 1024 px JPEG). `itemKey` = sha256(installId, kind,
  itemId); `group` = sha256(installId, `pluginSourceAccount`), isolating file/link
  reinstalls while keeping repository folders across reinstall.
  `checkedOnlineCoversRoot` refuses any root not named `online-covers`.
- **Fetch, queue, import:** `OnlineCoverCache.load` dedupes per
  `(itemKey, account)` (`CoverJob`), holds against eviction while watched, and
  cancels on last `release()`. Non-live accounts read disk only (no fetch/queue/lock).
  `CoverJobQueue` runs 4 concurrent fetches with `urgent` promotion.
  `cover_fetch.dart` takes any URL `judgeRequestUrl` allows, fetches via proxy
  `fetchWhole` (<= 2 MiB, 15 s, redirects never from `https` to `http`, plain
  `http` to local addresses only, PNG/JPEG/WebP header check), and imports via
  `RustCoverImporter` (60 s
  cap). `CoverFailureMemory` (512 entries) keeps definite failures for session
  and temporary ones 60 s.
- **Disk LRU and uninstall retention (`DiskLru`, `CoverInstalls`, `CoverRetain`).**
  Live folders share a 100 MiB cap; sealed folders share a separate 100 MiB
  `sealedCapBytes` cap (mtime LRU; active holds never evict). On uninstall,
  `CoverInstalls` seals synchronously, cancels jobs, trims to `status = 'remote'`
  tracks (purging if empty), and emits `CoverPurged`. Per-folder ops run on a
  `SerialChain` so reinstall waits for trim. Unreadable folders are never
  trimmed/swept.
- **Cover colours (`OnlineCoverColors`).** Lazy extraction on cached thumb via
  `CoverMaker.colorsFor` (serialized, 10 s wait, 512-entry miss memo), stored
  in `cover_colors` by `coverKey` and watched via `remoteCoverColorsProvider`
  (shared key with `remoteCoverProvider`).

Releasing the last hold of a pair runs the eviction that holds had blocked,
without waiting for another commit.

**Clearing (storage page).** `DiskLru.clearUnheld` deletes every pair no load
holds, in live and sealed folders alike, so a cover on screen stays and the size
may not reach zero. Temporary folders of running imports are not touched. Covers
of a removed plugin come back only after it is installed again.

## UI architecture and state invariants

- **Root and capability switch (`OnlineSourceRoot`):** checks
  `activeCloudSourceProvider` (the registered source of `online.cloudKind`,
  separate from `plugins.streamingSlot` so Free's 2-plugin rule stays intact)
  first and renders `CloudPage` even with 0 streaming plugins. Else watches
  `onlineSourcesProvider` + `onlineSourceScriptsProvider(installId)`:
  `SourcePage` keyed by `BrowseKey(installId, installedAt, packageSha256)` when
  `home` is ready, `OnlineSearchRoot` otherwise, `NoSourcePage` when empty;
  `sourcePageBlocksSearchProvider` hides search on offline/server-down root fails.
- **Sources sheet (`ui/sheet/`):** two chips, `music` and `cloud` (`CloudRows`:
  one tappable row per registered cloud source, dimmed Coming Soon Pro rows for
  Drive/Dropbox/OneDrive; last, under a divider, one entry for the accounts
  whose source this build does not have, when there is one); opens on cloud while `activeCloudSourceProvider` has a
  source (a stored kind without one stays stored and counts as none).
  `SheetActions.pickCloud` sets `online.cloudKind` (leaves
  `plugins.streamingSlot` untouched); `SheetActions.pick` clears
  `online.cloudKind` (keeps `plugins.streamingSlot` when returning to current
  plugin). Interim `ScaffoldMessenger` handles Free-locked taps. The filter
  field (six rows or more) sits at the foot of the sheet, above the system bar
  and the keyboard; on a low window the header and chips scroll to make room.
  Under the name a row shows the site of the plugin's `webPage` (or the address
  its source group gives) with "In use" before it or the last use after it;
  without a site, the last use or what the plugin can do. A problem takes the
  whole line. On the phone layout ⚙ is only on the row in use, a locked row and
  a row with a problem. `HoldMenuRow` (`source_hold.dart`) gives a row its menu
  (hold, right click, Menu key, Shift+F10, screen reader): website, settings,
  pin with Pro; a cloud row only pins, and a row with no item swallows the hold.
- **Holding a source (`source_hold.dart`):** on the phone layout the header
  icon opens the source's `metadata.webPage`, else its plugin page, and a cloud
  icon the account sheet (none while the source is locked). The holds are for
  touch and pen: a mouse button held and let go is still a click, and right
  click opens a row's menu. The web page is opened through
  `onlineWebPageProvider`, which the app overrides (`online` cannot import
  `screens`); a page that plugin already has comes back as it was left. Without
  a web view (Linux) there is no website item.
- **Results outside the Online tab:** for one source the Search screen uses
  `ResultsBody(onSearchScreen: true)`: no "Kết quả cho" heading, the owner
  draws the chips, "offline" and "nothing found" name the places instead, and a
  plugin that is gone leaves no page (the place falls back to the library).
  While the first answer is awaited, both pages draw the chip line already
  ("Tất cả" chosen, the kinds dimmed, not usable, not read out). Its
  `lead` is the line of a failed source, and `failedBody` stands for the
  failure views (not for "offline"). A kind chip that loads draws grey rows, or
  a grid of grey cards of its kind (`cardListSlivers`; only albums are filled, a
  playlist is a bare square like its card); the songs chip keeps the
  play bar (off, 0 songs) above them. A source's own filter that declares its
  kind waits in the same shape, with no play bar; one that declares none keeps
  the general skeleton. An artist grid waits as round tiles on the cloud Artists
  tab and on a more page opened from an artist shelf (`MoreRoute.artists`). A
  lazy section declares no kind, so its shelf stays square.
  Album, artist and playlist cards push their `/online/source/…` page.
- **Every place at once:** `everywhereProvider(query)` joins the
  library's search reads and each playing source's `OnlineSearchController`,
  at most `everywhereMaxRuns` (6) under way. `orderHits` interleaves one result
  per place; the order locks when all answered or after 5 s of being on screen,
  late results join the end, and the lists live as long as a kept search (a
  page only covered, not closed, keeps them longer). `EverywhereView.locked`
  says the answers are in. A failed general search is the place's failure (with
  `retrying` while asked again); a failed filter or next page is its
  `pageFailure`.
  "Tất cả" lists `everywhereSongRows` (6) songs, a place still asked holding
  all its turns among them; elsewhere it holds 2 grey rows. A chip starts with
  what "Tất cả" showed of its kind, but at most 6 rows of the library, so
  online results never sit behind a whole library shelf.
  `PlayHitsAction` plays such a mixed list. The screen (`screens/search/`,
  `docs/library.md`) passes each row its own playing mark (`trackOf`), since
  two sources may use one card id, and asks a source again when its settings
  change (`ConfigWatch`).
  Cloud accounts follow the sources, one place each (`CloudPlace(uid)`), only
  for a source that is registered and not locked
  and only while `pluginStreamingUnlockedProvider` holds
  (`searchCloudAccountsProvider`); see `docs/cloud.md`. They take no turn of a
  source: of the library accounts at most `everywhereMaxCloudRuns` (3) ask their
  servers at once, folder accounts start at once. Only songs have next pages. A
  source of folders gives songs only. A song found on the device has
  `listedCover` off, so neither its row, its menu nor writing it asks the server
  for a picture; playing it does what playing it on the Cloud page does. A failed
  next page is a strip under the list. The ⋮ of an album card is absent there.
  `everywhereScopeProvider` narrows the places: `search.scope` (`pinned`, only
  while a place that can be searched is pinned) keeps the library and the
  pinned ones; a chosen `CloudPlace` is that account alone, without the
  library. Each scope keeps its own order and nothing answered is asked again;
  a run of a place that left the scope is cancelled and frees its turn. While
  the pins cannot be matched yet (lists still read), "pinned" stays narrow.
  The same query sent again (`resubmit`) asks what failed. Only if a place has
  answered since "Tất cả" locked, the lists are ordered anew (a new `sorts`
  starts a new view at its top); otherwise no row moves. It waits until every
  place has answered and is dropped (`keepOrder`) when the list is not at its
  top, is touched or scrolled, or the chip, the scope or the screen is left.
  The retry of a line keeps the order.
- **Leave gate (`OnlineSourceGate`, `leaveOnlinePage`):** sub-pages leave
  post-frame (`OnlineLeaveAfterFrame`) if removed, Free-locked, or params
  invalid once `onlinePageCanLeave` holds (visible, top route of enclosing
  navigators, no back gesture). Pops its own navigator (never `GoRouter.pop`),
  falling back to `/online` if empty.
- **Search and links (`state/search/`, `state/link/`):** `OnlineSearchController`
  keeps results/empty 5 min (`SearchLifecycle`, never failures/spinners), merges
  paging into the last `list` section (50 pages / 1000 rows), and retries once
  on `pluginChanged`. `ConfigWatch` (results and link page) retries a failure a
  setting can fix when the source's settings change. `more.script` ignored on
  search. `SuggestController` debounces 250 ms (max 6) and stops on
  `isPastedLinkText`. Pasted links never enter recents; `LinkOpenController`
  checks `checkPastedLink`, runs `metadata.regexp` in a killed isolate
  (`matchLinkPattern`: 100 ms match, 2 s spawn), and calls `music.link`.
- **Results by kind (`domain/results/`, `ui/results/`):** chips are the app's
  kinds (songs, albums, artists, playlists; only those the source has cards or
  a filter for), then
  the source's filters that stand for no kind. `kindFilters` maps a filter to a
  kind only from the unfiltered answer: first the filters that declare `kind`,
  then, for the undeclared ones, a section whose `more.filter` is that filter
  and whose cards are all of one kind (names are never guessed; the first
  filter of a kind wins). "Tất cả" shows the top result (not repeated
  below), 5 songs and one shelf per other kind, and never pages. A kind chip
  shows the cards already seen first (`chipCards`) and appends its filter's
  answer, asked through `onlineFilteredSearchProvider((SearchKey, filter))`;
  a failed filter keeps the seen cards above a retry strip. A kind without a
  filter shows the seen cards and pages the general search one page per scroll
  of the user (`NearEndListener.byScroll`), never by itself. The play queue is
  the songs on screen.
- **Opening a link from elsewhere:** `linkTargetsProvider((url, openerId))`
  lists the installed streaming plugins that declare `music.link` and whose
  pattern takes the address (opener first, then install order; patterns run
  one at a time, no `music.link`), each with `ownSite` (the host is the site of
  `metadata.webPage` or a name under it, a leading `www.` / `m.` of the page
  dropped; never for a shared suffix such as `github.io`; the plugin's own
  claim and only a hint) and `locked` (Free rule). The caller debounces
  the address, asks before using a plugin that is not on its own site, and
  calls `openOnlineLink(context, installId, url)`. The link page then keeps the
  skeleton and, once on screen (`onlinePageCanLeave`), is replaced by the
  album, playlist or artist page, or plays the track, leaves and opens Now
  Playing once the song has started (`NowPlayingPanel.openForStarted`; the page
  below may have no mini player, as in Settings); a card with
  no page of its own is shown as for a pasted link.
- **Source page, details, genres, paged:** `SourcePageController` listens to
  `pluginConfigStatusProvider` (`PageConfig`): missing required field ->
  `SourcePageNeedsConfig` (runs nothing); settings change while
  needs-config/auth retries once after 1 s. Turning the plugin's signed-in
  switch on or off, clearing the cookies, or updating the plugin rebuilds the source page, album /
  playlist / artist pages, search (the results kept for 5 minutes go too),
  genre list, paged pages and the pasted-link page of that plugin only
  (`watchPageScripts` / `watchSourceChanges`). An `authFailed` / `authRequired` strip
  says the sign-in or key was refused; its button opens the plugin page at the
  top when the switch is on, else at the settings. Saves active tab in `online.lastTabs`
  (cap 50); schedules via `BrowseScheduler` (pauses on `onCancel`).
  `onlineDetailProvider(DetailKey)`, `onlineGenreListProvider(BrowseKey)`, and
  `onlinePagedPageProvider(PagedKey)` share `PagedRuns<R>` (generation guard,
  pause while covered, 1000-row / 50-page `mergeCardPage`). Lazy sections in
  details drop; shelves use `KShelf` (no desktop chevrons).
- **Song row gestures:** Only tracks in `OnlineCardRow` take horizontal drags.
  Opening the song menu and releasing a left swipe past the threshold both
  check the current plugin and network state. A locked or removed plugin,
  or an offline device with neither a ready copy of this song nor the song
  stored whole, disables Next and
  Queue. Both tiles give the library's reason in the tooltip and screen
  reader label. A blocked swipe shows that reason without Retry and writes
  nothing. Otherwise the swipe runs `OnlineMenuActions.queue`, including
  when the check fails or times out; offline, a song not looked up in time
  stays blocked. The root navigator keeps the notice
  visible if the results change. A right swipe shares the guarded
  `RemoteSongInfoOpener` with Alt+Enter. Both actions are available to screen
  readers. Other cards leave horizontal drags to the pager.
- **Play and menus:** `OnlinePlayAction.playFrom` uses `PlayRequests` (newest
  tap wins, [library.md](library.md#navigation-play-request-contract-layers-menus-and-cover-tint)),
  writes a 200-card `playWindow`, sets `onlinePlayContext` (`ref = null`), and
  tracks playing rows (`OnlineListKey`, `playedIdsProvider`). Hearts stream from
  `onlineFavoriteLocatorsProvider` (stays loading while `installedPluginProvider`
  loads and surfaces plugin-load errors; loaded missing/non-streaming plugins
  yield `{}`), so `OnlineFavoriteButton` stays disabled until favourite state is
  known and `openOnlineSongMenu` awaits the first value within `menuLoadLimit`
  (disabling the favourite row on timeout/error). `onlineCardInLibrary` /
  `onlineLibraryLocatorsProvider` / `pluginSourceUid`
  (`state/actions/online_library_state.dart`, shared with
  `cloudLibraryLocatorsProvider` in `cloud_play.dart`) wait for
  `installedPluginProvider` while loading, rethrow plugin-load errors, and
  check library membership for `buildBrowseSongMenu` (disabling the library
  row on failure/timeout so an unknown state never offers an actionable Add);
  the browsed song menu is `MenuKind.short`: library, radio, Go to, Copy and
  Open on source, never Advanced and no Select, with Next, Queue and Playlist
  tiles and the heart in the header (dimmed while it cannot be read). The
  library row (`library` to add, `libraryRemove` to remove) is omitted for live
  stations with `card.duration == null`, and
  `menuArtistOf` skips `ownArtistId` to pick the next artist with an id.
  `OnlineFavoriteButton` and `OnlineMenuActions.setFavorite` upsert via
  `OnlineTrackWriter.upsertCards` and route through `favoriteAndSay` /
  `unfavoriteAndSay` (cancel restores the row heart with no write);
  `OnlineMenuActions.addToLibrary` calls `OnlineTrackWriter.addToLibrary` and
  `OnlineMenuActions.removeFromLibrary` routes through `removeFromLibraryAndSay`.
  Saved albums and playlists (`online_library_state.dart`: `savedItemKindOf`,
  `savedArtistLine`, `onlineSavedStateOf`, `readOnlineSavedStateOrUnsaved`):
  album and playlist card menus (`buildOnlineCardMenu` / `openOnlineCardMenu`)
  show `MenuItemId.library` ("Add to library" / "Remove from library", no
  subtitle) before "Save as playlist" (omitted for artists and cards without a
  page). Card menus and the page's ⋮ share `onlineCollectionMenu` (plugin and
  cloud), then Go to, Copy and "Open on <source>", placed by `placeMenu`: an
  album or playlist card is `onlineCard`, an artist card or a card without a
  page `short`, a plugin page's ⋮ `onlinePage`, a cloud page's `cloudPage`.
  Above five rows the rest is under Advanced. The footer is Next, Queue and
  Playlist (`onlineCollectionBar`), with the dimmed heart and its reason in the
  header. A card's Playlist slot loads the songs
  while the menu stays usable (`MenuActionBarSpec.playlistLoad`) and opens no
  picker when the menu was closed or covered meanwhile. Artist cards and cards
  without a page have no footer. Opening reads local `savedRemoteIds` within `menuLoadLimit` (never
  calls the plugin; errors fall back to Add). An album, playlist or artist
  page's hero is one line, [▶] [⤮] [⋮] (an artist: a worded ⤮ and ⋮); the
  filled button drops its word when there is no room. The page's ⋮
  (`openOnlinePageMenu`) has Play and Shuffle (they run what the two buttons
  run; an artist page has Shuffle only; dimmed with the reason while no song is
  loaded), Library, Save as new playlist, Start radio (`music.related` and a loaded
  song), Go to (artists), Copy, Open on source, and the footer once a song is
  loaded.
  The top result card's "Add to…" (`buildOnlineAddToMenu` /
  `openOnlineCardAddToMenu`) shows `MenuItemId.library`
  ("Library", before "Your playlist…"; saved adds subtitle "Saved · tap to
  remove from library"; omitted for artists). Saving runs through
  `saveDetailCardToLibrary` (`online_card_save.dart`) and `saveToLibrary`
  (`online_save_flow.dart`, guarded in-flight per `(installId, kind, remoteId)`
  via `guardOnlineLibrarySave`), reusing `SavePlaylistDialog(forLibrary: true)`
  and `SaveAllLoader` (1,000-song cap) for paged playlists, then calls
  `OnlineTrackWriter.saveItem` through `saveItemAndSay`; un-saving calls
  `unsaveItemAndSay`. Opening an album or playlist detail page
  (`OnlineDetailPage` in `detail_page.dart`) fires unawaited
  `OnlineTrackWriter.refreshSavedItem` on the first `DetailLoaded` and at most
  once more when paging reaches `next == null` (`complete` only when
  `next == null`, the list is not capped and has at most 1,000 tracks; a page
  over 1,000 tracks refreshes as capped; failures logged by `runtimeType`
  only). A paged save whose loader stopped early (repeated token or page
  limit) passes `complete: false`.
  Menus (`OnlineSongEntry`, `OnlineCardActions`,
  `OnlineSavePlaylist`/`SaveAllLoader`, `OnlineRadio`) write DB only on action
  and gate copy/open via `copyableLinkProvider` (`persistableCoverUrl`).
- **Song links (`OnlineSongEntry`, `state/song_info/compose_song_links.dart`).**
  `nowPlayingSongLinksProvider` and song menus read per track (prior answers
  never leak); online songs never open library pages. Artist/album pages link
  only while `available` and declared (album via stored ref). `songWebLink`
  checks `persistableCoverUrl` (live: with the settings; removed/reinstalled:
  without them). `composeSongLinks` runs no plugin/network.
  An edited album name keeps the stored album link. For an edited artist
  (`watchEditedArtists`) the stored names are matched against the plugin's: an
  equal name keeps its link, the others take the remaining plugin artists in
  order only when the counts are equal, else they are plain text.

## Fixtures

Sanitised streaming plugin outputs live in `test/online/fixtures/<slug>/<script>.json`
and run offline in `test/online/contract/fixtures_test.dart` and
`browse_fixtures_test.dart`. Rules (`fixture-guard.js`): `test/online/fixtures/README.md`.
