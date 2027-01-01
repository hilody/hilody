# Online lyrics and `SourceLyricsPort`

Read when changing online lyrics lookup, plugin output parsing, matching/ranking,
caching, backoff, playing-source lyrics (`SourceLyricsPort`), or the lyrics
picker and source modal. Covers `lib/src/lyrics/{domain,data,state,ui}/online/`,
`lib/src/plugins/domain/run/source_lyrics_port.dart`,
`lib/src/plugins/state/source_lyrics_port_provider.dart`, and
`lib/src/online/data/lyrics/online_source_lyrics.dart`. See also
[lyrics.md](lyrics.md), [database.md](database.md), [plugins.md](plugins.md),
[online-sources.md](online-sources.md), and
[plugin-host-api.md](plugin-host-api.md).

## `SourceLyricsPort` (lyrics from the playing streaming source)

Streaming plugins may declare an optional `music.lyrics` script. Because `lyrics/`
cannot import `online/` (which owns per-install streaming queues), the contract
crosses a port in `plugins/`:

- **Port:** `SourceLyricsPort` (`lib/src/plugins/domain/run/source_lyrics_port.dart`)
  exposes `run(installId, itemId, {account, cancel}) -> Future<RunOutcome>` and
  never throws (`RunCancelled(caller)` only when `cancel` fired; queue wait
  timeout or twice-preempted runs return `RunBusy`). Default implementation is
  `NoSourceLyrics` via `sourceLyricsPortProvider`
  (`lib/src/plugins/state/source_lyrics_port_provider.dart`).
- **Implementation:** `OnlineSourceLyrics`
  (`lib/src/online/data/lyrics/online_source_lyrics.dart`), wired in
  `lib/hilody.dart` (`sourceLyricsOverride` -> `onlineSourceLyricsProvider`),
  runs in the streaming install's `StreamingRunClient.lyrics` queue. It checks
  Free lock (`lockedIds`), live install, and `view.account == account` twice
  (before queueing and via `guard:` at turn start), failing closed
  (`noScript`/`notInstalled`) on errors. Item IDs are never logged.
- **Outcome mapping (`LyricsRunClient.fetchSourceLyrics`):** `RunScriptError`
  with `unavailable`, `unsupported` or `live` maps to `SourceOk(null)` (cached as a
  miss, not a source failure). All other outcomes share `_decide` with lyrics
  plugins.

## Plugin contract and output validation

- `LyricsRunClient` (`lib/src/lyrics/data/online/lyrics_run_client.dart`) is the
  sole `PluginRunner` caller for `PluginKind.lyrics` (`lyricsRunTimeout = 30 s`)
  and `SourceLyricsPort`. Only track tags (or manual search text) are sent —
  never file paths, `uid`s, or filenames.
- `lyricsScriptInput(remoteId)` sends `lyrics.get` `{id}`, as `music.lyrics`
  takes it; the runner hands a plugin of the old form the bare id (see
  [plugin-host-api.md](plugin-host-api.md)).
- `readLyricsSearchOutput` (`candidate_reader.dart`) and `readLyricsOutput`
  (`lyrics_output_reader.dart`) parse outputs > `lyricsIsolateThreshold`
  (`16 KiB`) on a worker isolate using top-level functions (never capturing
  client/runner closures).
  - Search output must be an array; malformed/duplicate items and items past
    `maxProviderResults` are dropped with numbered reasons; a non-empty array
    with zero valid items throws `PluginOutputException` (broken plugin, not a
    miss). `durationMs` over 24 h is ignored.
  - Lyrics body cap is 1 MiB (`maxLyricsTextBytes`); `{instrumental: true}` wins
    over text and drops readings; `\r\n`, lone `\r`, `\u2028`, and `\u2029`
    normalize to `\n`, and C0 controls (except `\n`/`\t`), DEL and bidi
    overrides/embeddings/isolates are stripped via shared
    `lib/src/foundation/text/unsafe_text.dart`. Lyrics and search labels retain
    C1 (U+0080–U+009F) and LRM/RLM/ALM. Readings strip both groups.
    Blank/unparseable text becomes
    `null` (no lyrics).
  - Optional plugin readings (`romanized: {language?, data}` <= 512 KiB
    JSON block, `ruby: [{text, segments: [{text, ruby?}]}]` <= 512 KiB JSON,
    depth <= 8) are parsed on both `lyrics.get` and inline `lyrics.search` outputs
    (`plugin_reading_reader.dart`) inside an error-isolating boundary into a
    sanitized `LyricsReading` with `PluginReadingSource`. The host measures each
    reading block as compact UTF-8 JSON after decoding and before filtering.
    Synced LRC aligns timed
    romanized LRC by timestamp, or untimed (plain) romanized lines in order when
    non-empty line counts match exactly; plain text aligns in order only when
    non-empty line counts match exactly (mismatch drops the whole romanized
    part). For timestamped `txt`, the LRC parser sorts and expands timed rows
    on both sides. For untimed lyrics, the host removes up to 100 leading
    timestamps and any word tags on timed reading rows without reordering.
    Ruby joins `segments[].text` to assign spans to matching trimmed lines.
    The host skips an item if filtering would change its `text` or any
    `segments[].text`, even if direction marks match the lyrics verbatim.
    It filters `segments[].ruby` labels separately. Missing `language`
    falls back to script detection (`detectSongReadingLang`); malformed or
    oversized reading parts are dropped while keeping the lyrics.
  - Rejected outputs call `PluginRunner.reportRejectedOutput` with fixed reason
    strings (never raw plugin text).
  - **Sticky failure rule:** Using shared `classifyFault` ([plugins.md](plugins.md)),
    an empty search/lyrics answer paired with a sticky fetch failure during the
    run maps to `SourceFailed`, never "no lyrics".

### Storing and reading plugin transliterations

- **Shared `ruby_json` codec:** `lib/src/lyrics/data/reading/ruby_json_codec.dart`
  is the single encoder/decoder for `online_lyrics.ruby_json` and
  `lyrics_pins.ruby_json` (`Map<String, LineReading>` keyed by trimmed line
  text, validated via `LineReading.sanitized`, capped at `maxStoredRubyJsonBytes`
  = 2 MiB — separate from the 512 KiB plugin input cap `maxRubyBytes` so dense
  offset-encoded spans survive storage; oversized `ruby_json` is dropped with a
  warning log). Malformed JSON decodes as empty without throwing.
- **Persistence & replacement:** `OnlineCacheStore.putFound`, `PinStore.put`
  (raw SQL `INSERT ... ON CONFLICT DO UPDATE`), `own_source_store`,
  `LookupWalk`, and `OnlineLyricsCommands` (`keep`, `keepAuto`, `keepPlaying`,
  `storePlaying`) all persist and copy `romanized_text`, `romanized_language`,
  and `ruby_json`. Replacing a `found` row or re-pinning overwrites/clears prior
  reading columns; `OnlineCacheStore.putNotFound` explicitly sets all body and
  reading columns to `NULL` to satisfy `online_lyrics_status_columns`.
- **Byte stats:** Both `OnlineCacheStore.statsByProvider` and
  `savedLyricsStatsProvider` (`lib/src/plugins/state/plugin_run_info_provider.dart`)
  count UTF-8 bytes of `synced_text`, `plain_text`, `romanized_text`,
  `romanized_language`, and `ruby_json` for `found` rows.
- **Row mapping & resolution:** `online_row_mapper.dart` counts `romanized_text`
  and `ruby_json` lengths toward `lyricsIsolateThreshold` (16 KiB) and attaches
  the reconstructed `LyricsReading` to `OnlineText`, `OnlinePick`, and
  `OnlineCacheEntry`. `online_cache_pick.dart` and `online_resolution.dart`
  populate `PluginReadingSource.pluginName` and propagate the reading on
  `OnlineLyricsRef.reading` (exposed via `LyricsResolution.pluginReading`).

## Match gate, title cleaning, and cache key

- **Auto-search gate (`lyrics_match.dart`):** `isAutoSearchable(query)` requires
  non-empty title, non-empty primary artist that is not `isUnknownArtist`, and
  `duration > 0`. Otherwise only manual search (or the track's own streaming
  source) runs.
- **Candidate gate (`matchCandidate`):**
  - Rejects candidates matching `LyricsRejects` by `(providerId, remoteId)` or
    by `lyricsContentHash` (normalized lyric text, timestamps ignored).
  - Duration must be within `maxDurationDelta` (`3 s`, inclusive). If the
    candidate omits duration while the track has one, it passes only on exact
    normalized title and exact artist match.
  - Title passes when normalized similarity >= `titleSimilarityMin` or
    space-stripped `joinedTitle` equals.
  - Two-step results arriving without a body pass on `metadataGood`; their body
    is fetched (up to `maxLookupFetches = 3` per search) and re-checked against
    rejects.
- **Title cleaning & video fallback (`lyrics_match_keys.dart`, `run_online_lookup.dart`):**
  - `searchArtist` strips YouTube channel suffixes (` - Topic`, trailing `VEVO`).
  - `searchTitle` (skipped above 500 chars to avoid regex backtracking) strips
    bracketed/` - `/` | ` noise (official/lyric video, remaster, radio edit,
    trailing `ft. X`) and a leading `Artist - ` matching `artistNameKeys`, while
    preserving version words (`live`, `remix`, `acoustic`, `cover`, `demo`,
    `karaoke`).
  - `splitVideoTitle` builds a `fallbackQuery` when a streamed track's raw title
    does not contain its channel/artist name and its cleaned title has
    `Head - Rest`. On a `LookupMiss`, `runOnlineLookup` retries once with
    `fallbackQuery` (at most 2 `lyrics.search` and `2 * maxLookupFetches` = 6 `lyrics.get`
    calls per source).
- **Cache key (`onlineLyricsCacheKey`):** `sha256` of
  `v1|folded primary artist|normalized title|folded album|rounded seconds` built
  from the **raw tags** (never `searchTitle`, never `tracks.song_key`, which
  omits album and duration). Own-source rows use `SourceItem.cacheKey` instead.

## Resolution priority and `openSources`

`resolveTrackLyrics` (`lib/src/lyrics/domain/online/online_resolution.dart`) is
the single pure priority ladder:

1. `LyricsChoice.off` -> `LyricsOff(available)`.
2. `LyricsChoice.file` with local/cloud file lyrics -> `LyricsShown(local)` (beats pin).
3. Usable `LyricsPins` row -> `LyricsShown` or `LyricsInstrumental`.
4. Local or cloud file-tier lyrics (`tag` / `lrc`) -> `LyricsShown(local)`.
5. `!sourcesLoaded` (plugin list or own-source manifest still loading) ->
   `LyricsLoading` (nothing asked).
6. Cached online result of a known source (within `maxDurationDelta`, not
   rejected) -> shown immediately (never `LyricsSearching`), picked by rank
   (below). `openSources` decides whether sources still search in background.
7. No sources -> `LyricsNoSource`; `!autoOn` (neither `lyrics.auto_search` nor
   one-song `lyricsSearchOnceProvider`) -> `LyricsNone(autoOff)`.
8. No eligible sources: held own source -> `LyricsNone(notPlaying)`; no lyrics
   plugins -> `LyricsNoSource`; not auto-searchable ->
   `LyricsNone(notSearchable)`.
9. No open sources (all have fresh misses within `notFoundTtl = 14 days`) ->
   `LyricsNotFound` (or `LyricsNoSource(missedAt:)` when only own source).
10. Live `LookupOutcome` (before `liveUntil`, ignoring stale `overLyrics` ends
    when no lyrics are shown yet) -> mapped state with `wakeAt`; else askable
    open sources -> `LyricsSearching` (exception: when only the own source is
    open alongside closed lyrics plugins and `ownAskedBefore` is true, stays
    `LyricsNotFound` without reverting to a spinner); else all open sources are
    paused/backed-off/needs-config -> `endOutcome`.

- **Rank of a cached result** (`lyricsFromCache`). "This recording"
  (`sameRecording`) is the playing source's own answer, or a length less than
  1 s off the track (`durationExact`; an unknown length is not).

  | Rank | Result | Still searching? |
  |---|---|---|
  | 1 | synced, this recording | no |
  | 2 | synced, another or unknown length | yes; a miss closes its source for good |
  | 3 | plain | yes |
  | 4 | instrumental | this recording: no; else as rank 2 |

  The best rank wins (between instrumentals, this recording first); within a
  rank the row saved first (`fetchedAt`), then source order, so what is on
  screen only gives way to a better rank. A row with word times of this
  recording stands above all four; over a rank 1 row it does not drop that
  row's plugin reading.
- **No paid run while searching:** `LyricsShown.searching` is true while the
  playing track has sources to ask. No AI translation or AI reading starts by
  itself then; saved lines show, and "Dịch lại" / "Thử lại" still run.
- **Single open-source rule:** Both `resolveTrackLyrics` and `OnlineLookups`
  call `openSources` (`open_sources.dart`) so UI state and background jobs never
  disagree.
- **Which sources:** every installed lyrics plugin, from a repository, a file
  or a link (`lyricsSourcesProvider`). There is no per-source switch or user
  order: installing is using, uninstalling is how to stop it.
  `LyricsSource.enabled` is false only for the track's own plugin after it was
  removed.
- **In what order (`source_order.dart`):** the playing source; then one plugin
  with no row in `online_lyrics` (the first installed); then those with rows,
  highest `(synced + 1) / (answers + 2)` first; then the other plugins with no
  row. Ties keep the install order. The automatic walk, manual search, the
  picker and the word-times pass all use it; song info lookup keeps the install
  order, and the settings list sorts by name.
  - The counts are one `GROUP BY` over the newest 2000 rows, by first write
    (`OnlineCacheStore.historyByProvider`): counting a large cache would hold
    the only database connection. A plugin with no row among them counts as
    one with no row. Read once for each set of installed
    lyrics plugin ids. Saving or deleting lyrics, a pause or a configuration
    change do not reorder, so they never restart a lookup.
  - `lyricsSourcesLoadedProvider` waits for the first read only; after an
    install or uninstall the old order stands until the new count is in. When a
    read fails the install order stands.
  - While synced lyrics of another or unknown length show, a plugin that has
    answered and never with synced lyrics plus a length
    (`LyricsSource.neverTimed`) is not asked.
- **Playing-source placeholder (`playing_source_row.dart`):** `playingSourceId`
  (`'playing-source'`) holds the first place of the list for the track's own
  streaming plugin. `sourcesForTrack` substitutes the track's live `SourceItem`
  or drops it for local tracks. In `storedTrackLyricsProvider` only, a removed
  own plugin is retained (never asked) when it still has a cached result.

### Online lyrics settings (`lib/src/lyrics/state/lyrics_settings.dart`)

| Key | Default | Role |
|---|---|---|
| `lyrics.auto_search` | `true` | Automatic online lookup for playing tracks without local lyrics |

## Lookup engine, backoff, own-source runs, and tapped fetch

- **`OnlineLookups` (`lib/src/lyrics/data/online/online_lookups.dart`):**
  App-lifetime engine (never touches a Riverpod `Ref` so late answers cannot hit
  a disposed provider). Jobs key on `LookupTarget.jobKey` (tag cache key +
  own-source item key). Asks open sources in list order, `sourcesAtOnce` (3) at
  a time; every match is cached and shown while remaining sources look for a
  better rank; synced lyrics or an instrumental flag of this recording end the
  walk. Failed lookups are never cached (`outcomes` holds
  in-memory `LookupOutcome` with `wakeAt`). `resolveLyricsState` owns the wake
  timer (`_armWake`) and enforces the `startIfIdle` invariant whenever
  `resolution.needsLookup` is true. Skipped (busy/plugin-changed) sources retry
  after `skipRetry` (`30 s`).
- **A walk (`lookup_walk.dart`, `lookup_runs.dart`):** one loop reads the rows
  and rejects, judges and writes; only the questions run at once, and the next
  source starts when one returns. A question to a source that is no longer open
  (a result of this recording landed) is cancelled and not waited for: what it
  returns later is not written, not a failure and no rest. A source is asked
  once a walk; an unexpected error fails that source only. A pause of a plugin
  that starts or ends only rechecks the lookups; any other change of the
  sources restarts them.
- **`OnlineBackoff` (`online_backoff.dart`):** In-memory per-source failure
  pause: `minBackoff = 60 s` (or clamped `Retry-After` in `1 s..15 min` if
  longer), plus `0..30%` random jitter (`maxBackoffJitter = 0.3`), never
  shortened. Failures while lyrics are already on screen count toward
  `maxTriesOverLyrics = 3`, resting that source for that `jobKey` for
  `songRest = 15 min` after its next askable time. `lyricsRetryProvider` clears
  all backoff/rest state and invalidates `trackLyricsProvider`.
- **`PlayingSourceRuns` (`playing_source_runs.dart`) & started gate:**
  Tracks at most one in-flight run per own-source item key. While a tapped fetch
  runs, the automatic walk waits for it (`whenEnded`) without giving it one of
  the three places; the other sources are asked. Records last failure and
  `ownPassedOver` (suppressing repeat spinners). Automatic own-source runs wait
  until `playbackStartedProvider` confirms the track actually started playing.
- **Tapped fetch (`playing_source_fetch.dart`):** Tapping the track's own
  source row in the modal ignores `lyrics.auto_search`, the started
  gate, and backoff, and never feeds backoff. If the row was not in a failure
  state (or a prior failed tap set `PlayingRun.wanted = true`), the tap carries
  `use = true` (pin + clear choice on success, unless `PlayingChoiceSnapshot`
  changed mid-flight); otherwise it retries an automatic failure (`use = false`,
  cache-only). Closing the modal does not cancel it; changing the loaded track
  cancels it.

### Word times for saved lyrics (`word_times_refresh.dart`)

`WordTimesRefresh` asks again when the playing track shows lyrics the automatic
lookup saved before this queue entry was loaded and no line has word times
(`wantWordTimes`, called from `resolveLyricsState`; also needs: playback
started, auto search on, nothing else to look up, searchable tags, a known
length). One pass per queue entry, 10 s after it qualifies: the askable
lyrics plugins whose manifest says `lyrics.wordTimed`, without a mark
and not in backoff, one at a time in list order; the track's own source
is never asked. It reuses `runOnlineLookup` with `accept`: less than 1 s off,
word times, and a plugin reading when the shown lyrics have one. A translation
never blocks a result.

- A result is held in memory, so the lyrics on screen do not change, and written
  when the queue entry changes or no view of the track's lyrics is left.
- Deleting saved lyrics or a reject drops the pass and the held result
  (`forget`), so neither comes back.
- A plugin that answered with nothing acceptable gets a mark: a `not_found` row
  with `provider_id = 'words:<installId>'`. It has no expiry and is deleted with
  the plugin's saved lyrics.
- A failed, skipped or partial answer leaves no mark and feeds no backoff; the
  next play asks again. While the device is offline the pass does not run.
- Limits: only network errors, time limits, 429 and 503 make an answer partial,
  so a plugin that swallows other errors is still marked.

## Commands, modal, and manual picker

- **`OnlineLyricsCommands` (`online_lyrics_commands.dart`):** All mutations run
  inside DB-only transactions (no network inside a transaction; size checks run
  before parsing, and both payload validation and content hashing run before the
  transaction via top-level isolate helpers above 16 KiB): `keep` (manual pick
  -> pin + drop `file` choice), `keepAuto` (verifies `found` status and matching
  `remoteId` before pinning the shown auto result), `keepPlaying` (pin cached
  own-source result + clear choice), `storePlaying` (atomic cache + conditional
  pin after `PlayingChoiceSnapshot` check), `reject` (writes `lyrics_rejects`
  with `contentHash`, deletes non-own cache row, clears pin if shown, notifies
  lookup), `useFile`, `useOnline`. `reject` writes nothing and returns
  `notStored` when the kept copy is no longer the shown one, including one
  kept while the hash ran. `PinStore` / `RejectStore` use
  `INSERT ... SELECT ... FROM tracks WHERE id = ?` so GC'd tracks return
  `StoreResult.notStored` instead of throwing.
- **Manual search (`online_search.dart`, `online_search_provider.dart`):**
  `OnlineSearch` queries every installed lyrics plugin with free text,
  `sourcesAtOnce` (3) at a time in list order: the next starts when one ends,
  and each source's results show as they arrive. A new search gets a new
  `RunAdmission`, so it never waits for cancelled runs. It never feeds automatic
  backoff; `rankCandidates` keeps rejected results marked so the user can still
  inspect/override them, and candidate bodies are fetched on
  demand (`fetchBody`).
- **UI entry points:** `showLyricsForTrack` (`lyrics_for_track_modal.dart`)
  opens the source modal; `showLyricsPicker` / `LyricsPickerHost`
  (`lib/src/lyrics/ui/picker/lyrics_picker.dart`) runs manual search/preview.
- **Picker list (`picker_order.dart`, `picker_controller.dart`):** the results
  of every source are one list, never merged when two sources give the same
  song. Groups, from the searched text and the song's artists: the song itself
  (length within 3 s or unknown, no title), "May be another version" (longer or
  shorter, or the same song where only one side has a take note, a bracket or
  a ` - ` suffix other than featuring, release or video noise, however alike
  the titles; or only the take notes differ) and "Other results", rejected ones
  last. Inside a group: Karaoke, synced, plain, instrumental, not known yet;
  then the smaller length difference, the order of the sources and the source's
  own order. Each result is placed once, so lyrics fetched later move nothing.
  For `pickerSettleAfter` (5 s) after a new search a later source may reorder
  the list; after that, or once a listed result is touched, scrolled or focused (on
  the desktop also with the pointer over the preview or footer), what is shown
  stays and later results go under "More results". One source alone is listed
  in that order without "More results".
- **Picker status card (`SourceStatusCard`):** above the results, one card of
  the visible sources still searched (one line each while nothing is listed,
  then one line for all) or without an answer: failed ("No answer", Retry asks
  that source alone), busy (Retry only from that time) and needs setup (opens
  the plugin page). A source without results is not in it. It sits in a
  `SteadySliver`, so a scrolled list does not move when its lines change. The
  "Search sources" sheet says the same words and has no retry.
