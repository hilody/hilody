# Stream proxy and flattened HLS

Read when working on remote audio streaming, the loopback HTTP proxy,
mid-stream recovery, URL refresh, or fMP4 HLS flattening. Scope:
`lib/src/playback/data/stream_proxy/` (core), `lib/src/online/data/proxy/`
(plugin route, refresh, HLS), `lib/src/online/domain/hls/` (HLS parser),
`lib/src/online/data/playback/`, `lib/src/library/data/cloud/playback/` (cloud
route). Related: [playback.md](playback.md), [online-sources.md](online-sources.md),
[cloud.md](cloud.md).

## Role and callers

Remote tracks never pass upstream URLs directly to libmpv. Every remote stream
is served over an ephemeral loopback server (`127.0.0.1`) so the app controls
pinned DNS/TLS, redirect rules, header stripping, mid-stream reconnects,
signed-URL refresh, and HLS flattening while libmpv stays pinned to
`protocol_whitelist=[none]`.

- **Shared core (`lib/src/playback/data/stream_proxy/`):** owns the loopback
  listener, pre-check, token validation, route registry, byte-range parsing,
  media sniffing, playthrough lifecycle, body pacing, progressive chunk pump,
  recovery/backoff loop, network wake, failure memory, and `CachedOpener`
  ([the stream cache](#the-stream-cache), below).
- **Plugin route (`lib/src/online/data/proxy/`, `lib/src/online/data/playback/remote_playback_impl.dart`):**
  `OnlineRemotePlayback` registers `source-plugin` on its own `LoopbackListener` and
  supplies `StreamingRunClient` resolution, `PluginHttpClient` pinned dialling,
  `LockGate` Free/Pro checks, `InstallWatcher`, `StreamRefresh`, and flattened
  fMP4 HLS serving. `onlineRemotePlaybackProvider` is a plain app-lifetime
  `Provider` (never `autoDispose`, `ref.read` only; closes listener on dispose)
  and never writes the database.
- **Cloud route (`source-cloud`, `lib/src/library/data/cloud/playback/`):**
  `CloudRemotePlayback` (`cloudPlaybackProvider`, bound to
  `cloudRemotePlaybackProvider` in `lib/hilody.dart`) runs its own dedicated
  `LoopbackListener`, `ProxyToken`, and ephemeral port on the shared core for
  live Subsonic and WebDAV accounts (`CloudAccountSessions`).

## Loopback listener and request lifecycle

1. **Bind and rebind (`loopback_listener.dart`, `proxy_token.dart`):**
   `LoopbackListener` binds `127.0.0.1` on an ephemeral port with a per-run
   32-byte random `ProxyToken` (constant-time compare) and `serverIdle = 10 s`.
   Active requests are capped at `maxConnections` (32; overflow returns `503`,
   idle sockets do not count). If the OS kills the listener, `onDown` ends all
   playthroughs and the listener rebinds (trying the last port first, then any
   ephemeral port; new ports invalidate old URLs so the next Play re-resolves).
2. **Pre-check (`proxy_precheck.dart`):** runs on raw `dart:io` `HttpRequest`
   before `shelf` sees the request:
   - `Host` must equal `127.0.0.1:<port>`, no `x-forwarded-*` headers, and
     origin-form target (no scheme/authority) -> else `404` (DNS rebinding guard).
   - Method must be `GET` or `HEAD` -> else `405`.
   - No query string, valid path shape, and matching `ProxyToken` -> else `404`.
   All refusals close the connection with no body and no CORS headers.
3. **Route dispatch (`proxy_routes.dart`; `proxy_handler.dart` plugin,
   `CloudRouteHandler` cloud):** each listener routes by the segment after its
   token (`source-plugin` or `source-cloud`). Each handler caps its streaming
   bodies at `maxBodiesPerUrl` (2) and `maxBodies` (6). A `GET` past the
   per-URL cap is served and the oldest body of that URL ends short, with no
   failure recorded: a client that left (mpv seeking) is not noticed before the
   next byte is written to it. A `GET` past `maxBodies` gets `503`, and a
   `busy` failure is recorded first so playback pauses with a notice. A
   `GET` is served only while the playthrough is not dead/ended and has at least
   one counted engine call (`refs > 0`).
4. **Failure memory (`failure_memory.dart`):** stores the last `RemoteFailure`
   per canonical URL (`failureCap = 256`, `failureTtl = 2 min`). While the
   engine counts a URL (`hold`/`release`), its record never expires and is never
   evicted; TTL begins when the last holder releases. Sequence numbers (`seq`)
   prevent older episodes from overwriting newer ones and prevent milder errors
   from replacing `sourceRemoved` or `proLocked` in the same episode.

## Shared pump, pacing, retry, and recovery

- **Playthrough (`playthrough.dart`):** tracks one stream URL's shared open,
  cancel token, sniffed `format`, `total` bytes, cached sniffed head (released
  after first full read or `headKeep = 60 s`; refetched and SHA-256 checked if
  needed again, `head-changed` on mismatch), `answerGen`, `dead` failure,
  `cuts`/`cutAt`, `fed`/`delivered`, and the `CacheSession` a route may set
  before the open (null = nothing is stored; closed by `end()`).
- **Body lifecycle (`body_stream.dart`, `body_pace.dart`):** `BodyStream` owns
  stream pause/resume/cancel, a never-listened guard (`chunkHeadDeadline = 15 s`),
  paced emission, and cut recording. Every cut (a body that gave up its place
  to a newer one is not a cut) records into `FailureMemory`
  **before** closing the socket short so the engine's `failureOf` sees it
  immediately.
  - **Cut-clear rule:** a cut record is cleared only when the playthrough is not
    dead and a body that began at or before `cutAt` sends past `cutAt` (or sends
    the final byte) after upstream answered a request started after that cut
    (`_cutsAtStart == p.cuts`). Stale buffered bytes from an older connection
    never erase a cut record.
- **Progressive pump (`body_pump.dart`, `pump_source.dart`, `pump_read.dart`, `pump_admit.dart`):**
  serves the sniffed head first, then opens closed `chunkBytes` (8 MiB)
  ranges via `StreamHub.connectionFor`, through `CachedOpener` when the
  playthrough has a cache session. Before
  every open, `admit()` checks lock/drop/ended state and triggers early refresh
  if eligible.
  - **Sequential fallback (opt-in per route):** if an opener accepts a `200`
    full GET for a range request (`rangeHonoured == false`), `Playthrough.sequential`
    turns true and the pump consumes one GET across chunk boundaries. Seeking
    reopens from byte 0 and discards up to `PumpSource.maxSequentialSkip`
    (32 MiB); larger skips, or a discard that stalls, hits EOF, or exhausts its
    deadline while bytes remain to skip (`pump_read.dart`), fail that body with
    `seek-unsupported` (`SequentialRefusal.seekUnsupported`), not a
    transient retry. Cloud enables sequential fallback; the plugin route
    refuses `200` (`range-ignored`).
  - **Request budget (`pump_budget.dart`):** each body gets
    `max(2 * chunks(range) + 8, requestBudget(total))`, `requestBudget(total) =
    4 * chunks + 8`; a seek is a new body; refilled whenever upstream delivers at least `minChunkProgress` (256 KiB).
- **Silence deadline (`silence_deadline.dart`):** every body has one
  `demandBudget` (40 s, below mpv's 45 s `network-timeout`) measured from
  `max(lastByteAt ?? bodyStart, resumedAt)`. Every await (read stall 15 s,
  head 15 s, lock gate 2 s, backoff, refresh) is capped by `deadline.left()`.
  Client pause freezes the budget and prevents idle upstream connections.
- **Recovery and network wake (`pump_recover.dart`, `reconnect_wait.dart`, `network_wake.dart`):**
  - Transient errors (network errors, connect/head timeouts, stalls, 0-byte
    reads, early EOF, 5xx) reconnect at the exact next unread byte with
    exponential backoff (`0.5 s`, `1 s`, `2 s`, `4 s`, capped at `reconnectDelayCap`)
    until `demandBudget` or `RequestBudget` expires, then cut with the last
    transient failure without marking the stream dead.
  - `NetworkWake` holds one `NetworkCost.changes` subscription; transitions to
    `metered` or `unmetered` wake waits longer than `wakeMinWait` (1 s) at most
    `wakeTries` (3) times per incident (reset on progress). Each extra try is
    granted `1 + maxRedirects` requests and is excluded from start-lost
    accounting.
  - Non-transient refusals (`429`, `404`, `bad-answer`, `range-ignored`,
    `head-changed`, blocked links) cut immediately; track-class failures mark
    `p.dead` unless `Setback.partial` is set (e.g., single HLS segment failure).
  - `size-changed` on generation 1 is track-dead; after a refresh (`answerGen > 1`)
    it retires the playthrough as `busy` so the engine reloads and re-sniffs the
    new variant.
- **Start lost (`playthrough.dart`, `playthroughs.dart`):** in-memory check on
  the live playthrough (never `FailureMemory`). If no upstream byte has been
  received (`fed == false`; cached heads/segments do not count) and every
  scheduled try has been `unreachable` (DNS failure or no-route/network-down)
  for `startLostAfter` (3 s), `startLost` returns an offline `unreachable`
  failure so the controller pauses immediately. Client pause resets the window.

## Plugin route (`source-plugin`)

URL format (`proxy_paths.dart`):
`http://127.0.0.1:<port>/<token>/source-plugin/<installId>/<gen>/<item>`, where
`gen` is `installed_at` (changes on remove + reinstall, not update) and `<item>`
uses canonical `encodeItemId` spelling (paths must equal their own re-encoding).
Test seams: `onlineStreamingLocksProvider` and `onlineProxyLimitsProvider`.

- **Open sequence (`open_flow.dart`, `playthrough_open.dart`, `open_retry.dart`):**
  one `openDeadline` (41 s, below engine's 46 s `remoteOpenWait`):
  1. **Check A:** verify install is live, streaming, matching `gen`, and
     unlocked via `LockGate` (single-flight, 1 s cache `gateReuse`, 2 s
     `gateTimeout`, fails closed on error/timeout).
  2. **Resolve:** run `stream.js` via `StreamingRunClient` (`resolveDeadline = 26 s`).
     If origin returns `403`/`410` on playlist, init, or first chunk, retry
     `stream.js` once with `fresh: true` inside the same deadline (`open_retry.dart`).
  3. **Sniff or HLS open:** progressive streams fetch the first chunk and run
     full-window sniff (`media_sniff.dart`: >= `markerScan` 64 KiB or EOF, ID3
     skip up to `maxTagBytes` 16 MiB, going on into further chunks when the tag runs past the first) deciding `mp3`, `mov`, `matroska`, `flac` (bare or behind ID3) or `ogg` from the bytes, whatever `mimeType` says.
     `StreamContainer.hls` branches to `openHls` (below).
  4. **Check B:** re-check `LockGate`, install, `gen`, and not-ended
     synchronously before incrementing `refs`. Any failure is recorded in
     `FailureMemory` before returning `null`; engine abandonment records nothing.
- **Upstream URL, redirect and header rules (`upstream_judge.dart`, `upstream_fetch.dart`, `upstream_request.dart`):**
  the stream URL, every redirect hop and every URI a playlist derives may name
  any host, port or IP address (`judgeRequestUrl`: `http` or `https`, no user
  info), dialled through `PluginHttpClient`, where plain `http` reaches only
  local addresses. A redirect (at most `maxRedirects = 3`) or a playlist may
  not go from `https` to `http`. Plugin headers go only to the origin (scheme,
  host, port) of the stream URL: from the first hop off it, only `user-agent`,
  `accept`, and `accept-language` are kept, cumulatively. Once an HLS playlist
  was reached through another origin, everything it names is requested with
  the cut headers, URLs back on the stream origin included. Responses must use
  `accept-encoding: identity`. A `403`/`410` on a cached redirect target
  re-follows the origin URL once before triggering refresh.
- **Install watcher (`install_watcher.dart`):** watches `PluginRows.watchLive()`.
  A removed plugin or changed `installed_at` records `sourceRemoved`, cancels
  tokens, and cuts active bodies; an in-place update refreshes the view without cutting
  playback.
- **Expiry and `StreamRefresh` (`answer_validity.dart`, `stream_refresh.dart`, `refresh_adopt.dart`):**
  `validUntil = expiresAt - expiryMargin` (2 min; already inside margin counts
  as unknown). `StreamRefresh` is single-flight per playthrough with per-caller
  deadlines and linked `RunCancel` tokens:
  - *Early refresh:* triggered unawaited (`urgent: false`) once per `answerGen`
    when a chunk open sees `validUntil` passed before actual expiry.
  - *Forbidden refresh:* triggered urgently on `403`/`410` for the current
    `answerGen` (older-generation 403s simply reopen with the new answer). If
    not refused (`refreshCap = 3` reactive refreshes, `refreshReserve = 8 s`
    minimum time left), it cancels any running early refresh so 403s never wait
    in the background queue. Refusals spend neither cap nor early slot.
  - *Atomic adopt:* `RefreshAdopt` prepares the swap (`adoptProgressive` or
    `adoptHls`), then `StreamRefresh` applies it and increments `answerGen`
    synchronously only if the playthrough was not dropped.
- **Logging (`failure_log.dart`):** `Logger('online.proxy')` logs only install
  id, status, byte counts, code, and error type — never tokens, URLs, hosts,
  headers, or plugin text. `ProxyFailureLog` writes proxy-originated failures
  (skipping `isScriptFailure` already logged by the runner, plus removed, locked,
  config and sign-in failures) to the plugin run log (deduplicated per `(code, host)` per URL, max
  3 lines per 2 min, 32 URLs), the sole place where upstream hostnames appear.

## Flattened HLS (fMP4 + AES-128)

Audio-only fMP4 HLS streams are flattened into a single virtual progressive MP4
body (`ftyp moov sidx slot_0 ... slot_n-1`) where each slot holds one stripped
segment (`moof mdat`) padded with a `free` box, so every byte offset is
determined from the playlist and init alone (`format = mov`, `total = layout.total`).

- **Playlist parser (`lib/src/online/domain/hls/`):** pure Dart (no Flutter or
  `dart:io`). `parseHlsPlaylist` parses master/media playlists and
  `chooseHlsVariant` selects the audio media playlist. Enforces `hls_limits.dart`:
  4 MiB playlist, 20 000 segments, 200 variants/renditions, 100 000 kept lines,
  16 KiB line, 8 KiB URI, 24 h total duration, `2^53` byte-range end. Refuses
  live playlists (`live`), non-AES encryption (`protected`), and blocked URLs
  (`blockedHost`). Exception text never includes URLs.
- **HLS open (`hls_open.dart`, `hls_media_load.dart`, `hls_flat_rules.dart`, `fmp4_init_check.dart`, `flat_layout.dart`):**
  1. `fetchWhole` (`hls_fetch.dart`) reads closed range `0..cap-1` with
     `identity` encoding and per-read stall caps. Playlists > 64 KiB parse on
     `Isolate.run` returning a sealed result. Master-behind-master is refused.
  2. `checkFlatRules` enforces: 1..20 000 segments; one unencrypted whole-file
     `EXT-X-MAP`; uniform key state (all clear or one `AES-128` `HlsKey`, never
     keyed init); no `BYTERANGE`, `DISCONTINUITY`, or `EXT-X-GAP`; every
     `EXTINF` in `(0, 60 s]`.
  3. Init (`<= 256 KiB`) passes `checkInit` (`ftyp` first, one `moov`, one
     `soun` `trak` with `mvex`, one `mp4a` with `esds` OTI is AAC (`0x40`, `0x66`-`0x68`)
     and AOT `1`, `2`, `4`, `5` or `29` (SSR refused), channels `1..7`, rate `8..96 kHz`, self-contained `dref`).
  4. `FlatLayout.build` computes per-slot sizes from `EXTINF`, sample rate, and
     channels, builds a global `sidx` v0 pointing at every slot, and indexes
     slots by `Int64` prefix sums for `O(log n)` `slotAt(offset)`.
- **Segment fetch, AES-128, and key store (`hls_segment_fetch.dart`, `hls_aes.dart`, `hls_key_store.dart`, `fmp4_segment_check.dart`):**
  - `HlsKeyStore` is per-playthrough, single-flight per key URI, caches valid
    16-byte keys only (never caches failures/cancels; never logs keys, URIs, or
    IVs), fetches with the headers and header origin its caller passes (cap 64 B, must be 16 B else
    `bad-answer`), and exposes `forget(uri, stale)` by object identity so a
    decrypt/check failure evicts only the exact failing key instance.
  - Keyed segments allow +16 bytes for PKCS7, decrypt via `decryptAes128Cbc` in
    `Isolate.run` using `key.iv ?? hlsIv(mediaSequence + k)` (16-byte
    big-endian), then validate plaintext with `checkSegment` (only `styp`,
    `sidx`, `prft`, `moof`, `mdat`; <= 64 `moof`; no `tfhd` base-data-offset;
    no playlist markers outside `mdat`; first `tfdt` within
    `max(1 s, 1 %, EXTINF / 2)` of cumulative `EXTINF`). Stripped lengths are
    recorded per slot so refetches with a different length fail (`bad-answer`
    in gen 1, `size-changed` after refresh).
- **Segment store and body pump (`hls_segment_store.dart`, `hls_body_pump.dart`, `hls_adopt.dart`):**
  `SegmentStore` deduplicates `demand(k)`, prefetches `k + 1` fire-and-forget,
  caps memory at `segmentsKept` (3) and `segmentStoreBytes` (24 MiB) LRU, and
  caps concurrent fetches at `segmentFetches` (3, cancelling the oldest
  unawaited fetch for new demands). `HlsBodyPump` extends `BodyStream` with
  per-body budget `hlsBodyBudget(slots) = 4 * slots + 16`, serving the layout
  header then slot segments + 8-byte `free` padding through the shared
  `PumpRecover` / `SilenceDeadline` loop. Before the first segment is delivered
  (`Playthrough.delivered == false`), a gap cuts after 2 tries (non-dead) so
  mpv retries; after delivery, mid-song gaps ride out up to 40 s. `adoptHls`
  reloads playlist + init on refresh and requires `sameFlatStream` (identical
  layout header bytes, media sequence, and IV state; refreshed key URI allowed),
  retiring as `busy` (`size-changed`) on mismatch.

## Cloud route (`source-cloud`)

URL format (`cloud_proxy_paths.dart`):
`http://127.0.0.1:<port>/<token>/source-cloud/<uid>/<trackId>` (canonical
spelling checked by `matchCloudProxyPath`; server URLs and locators never
appear on the loopback wire).

- **`urlFor` (`cloud_remote_playback.dart`):** waits <= `readyWait` (1.5 s)
  for `CloudAccountSessions.ready` + `listener.ready`, checks live account and
  `!needsLogin` in memory (zero network calls), and uses `RemoteTrackRef.trackId`
  (indexed DB fallback if absent) -> `RemoteStream(CloudOrigin)` or
  `Unplayable(remote)`.
- **Open, sniff, serving (`cloud_remote_playback.dart`, `cloud_route_handler.dart`):**
  refuses stale-port URLs after fallback rebind (`serverDown`); queries
  `(locator, size_bytes, status, scan_error)` once (missing/`cloud_gone`/other
  status -> `track`/`gone`); a missing provider is `sourceRemoved` when the
  account is gone or its source is not registered, `badAnswer` when the source
  is misconfigured, else `authRequired`; sniffs first chunk with `sniffMedia` +
  `cloudSniffFormats` (`mp3`/`mov`/`flac`/`ogg`/`wav`/`aiff`/`ape`/`wv`/`dsf`/`aac`;
  ID3 skip also checks `flac`/`aac`; when the tag states too small a size, three
  chained layer III frames within 4 KiB after it count as `mp3`, for plugin
  streams too); sets `Playthrough.sequential = !rangeHonoured`;
  serves `GET`/`HEAD` via `CloudRouteHandler` + `BodyPump`
  (`maxBodiesPerUrl`/`maxBodies`, as above). Rejects dead/uncounted streams without
  overwriting failures; account drops record `sourceRemoved` and listener death
  records `busy` without releasing holds; `startLost` also surfaces non-track
  `dead` failures when `fed == false`.
- **Upstream opener (`cloud_upstream_opener.dart`):** opens byte ranges via
  `StorageProvider.openRange` at `SourcePriority.playback` (isolated from scan
  slots on `HostLimiter`), requires `identity` encoding, accepts `206`
  (`Content-Range` + `minChunkProgress`) or `200` (`rangeHonoured = false`,
  `Content-Length`/`knownSize`), and maps `SourceError` via
  `failureOfCloudError`: 401/403 (`authFailed`/`authUnsupported`) ->
  `authRequired` + `reportAuthFailed`, 404 (`notFound`) -> `track`/`gone` (only
  `SourceError.trackGone`, Subsonic code 70, also marks the song lost),
  429/503 (`rateLimited`) -> `rateLimited` (`Retry-After` or 1 min), offline ->
  `offline`/`unreachable`, online `unreachable`/`timeout`/5xx -> `busy`/`timeout`,
  other protocol -> `badAnswer`.

## ProxyLimits reference

All defaults live in `lib/src/playback/data/stream_proxy/proxy_limits.dart`:

| Group | Defaults |
|---|---|
| Chunk & sniff | `chunkBytes` 8 MiB, `readBytes` 64 KiB, `markerScan` 64 KiB, `maxTagBytes` 16 MiB, `minChunkProgress` 256 KiB |
| Open & gate | `openDeadline` 41 s, `resolveDeadline` 26 s, `readyWait` 1.5 s, `gateReuse` 1 s, `gateTimeout` 2 s |
| Body & server | `demandBudget` 40 s, `chunkHeadDeadline` 15 s, `stall` 15 s, `headKeep` 60 s, `serverIdle` 10 s, `maxConnections` 32, `maxBodies` 6, `maxBodiesPerUrl` 2, `maxRedirects` 3 |
| Stream cache | `storedFedBytes` 1 MiB |
| Retry & memory | `reconnectDelay` 0.5 s -> `reconnectDelayCap` 4 s, `wakeTries` 3, `wakeMinWait` 1 s, `startLostAfter` 3 s, `failureTtl` 2 min, `failureCap` 256 |
| Refresh | `expiryMargin` 2 min, `refreshCap` 3, `refreshReserve` 8 s |
| HLS | `maxPlaylistBytes` 4 MiB, `maxInitBytes` 256 KiB, `maxSegmentBytes` 4 MiB, `segmentsKept` 3, `segmentStoreBytes` 24 MiB, `segmentFetches` 3, `maxMoofs` 64, `tfdtMinTolerance` 1 s |

## The stream cache

`StreamStore` (`lib/src/playback/data/stream_cache/`) keeps remote audio on
disk, under `<cacheDir>/stream`. `streamStoreProvider`
(`lib/src/playback/state/stream_store_provider.dart`) opens the one store of
the app and closes it with the container; nothing waits for its opening scan.
Its limit is the setting `playback.stream_cache_mb` (Settings › Data and
storage: off, 512 MB, 1 (default), 2, 5 or 10 GB). The store is made also while
off: a limit of zero stores nothing and empties the folder. A new limit goes
into the running store (`setCap`, plus `clear` for off), so playback is never
rebuilt. Both routes
use it: cloud ([cloud.md](cloud.md#stored-cloud-songs)) and plugins
([below](#stored-plugin-songs); progressive and clear HLS streams).

- **Layout:** `<root>/<cloud|plugin>-<sha256(sources.uid)>/<item>.<code>.data`
  plus `<item>.json` (copy code, `tracks.uid`, size, format, present byte
  ranges, version stamps; never a URL, header, token, locator or title). `pad`
  counts the bytes of those ranges that are holes of a sparse file (the padding
  of a flattened stream): every limit and size counts `ranges - pad`.
- **Copies:** each copy has its own code and data file. Replacing one deletes
  the JSON first, so a late write or a crash cannot mix two copies. The JSON is
  written to a temp file and renamed after the data is flushed. A copy whose
  data failed to flush is dropped; a failed JSON write is tried again at the
  next commit. `dropCopy` drops a copy only while it is still the current one.
- **Ownership:** an exclusive lock on `.lock` and a random code in `.owner`.
  A second window or process runs without the store; a folder deleted while
  running is taken again. Nothing is read or written before the opening scan.
  The in-process half of the lock works within one isolate, so only the main
  isolate opens a store.
- **Source owners:** `claimGroup` empties a source's folder when its owner
  changed; claims and deletions run one at a time, and the owner mark is
  written back whenever the store recreates the folder.
- **Deletions:** `drop`, `dropCopy`, `deleteGroup`, `sweepGroups` and `clear`
  wait for the scan, run once more after taking a lost folder back, and return
  false when something may still be there.
- **Limits:** a size cap and 500 MiB left free on the disk
  (`platform/data/free_space.dart`). Songs outside the play queue go first,
  least recently used first; then queued ones, what was played before what is
  still to come from the far end, the current song last
  (`streamEvictionOrder`). The queue is read only when something has to go.
  Held songs stay. `capBytes` reads the cap; zero turns storing off.
- A disk error never reaches the caller: the song is just not cached.

### Playing through the cache

- **Session (`cache_session.dart`):** all store state of one playback: the
  copy, its read handle, the size. A route sets it on the playthrough before the
  open; `CachedOpener` (`stream_proxy/cached_opener.dart`) is made per chunk.
- **When a copy starts:** only after the format check passed on the head (a
  login page is never stored), and only for a file up to 512 MiB and half the
  cap. An optional `mayKeep` is then asked; until it answers, the head and up to
  4 MiB stay in memory, freed when the playback ends. False drops the song's
  stored copy, however late it comes; false, an error or no answer within
  `openDeadline` stores nothing. Storing never waits for the disk or the
  answer. Opening a song does wait for the store: the claim of the source's
  folder and a stored copy go through its queues, behind a deletion that is
  running.
- **A disk slower than the network:** once the write queue (or the 4 MiB above)
  is full, nothing more is taken until the queue has drained to half (after the
  wait: nothing held further), so a copy gets a few large holes.
- **Spans:** a stored position is read from the file (no upstream request, no
  request budget); a missing one is asked from upstream up to the next stored
  span, and stored on the way. A `200` body is stored from byte zero. A request
  cut short at a stored span that arrives whole is given back to the body's
  request budget, so many holes do not end a healthy stream.
- **Complete copy (`openStored`):** opened with `NoUpstreamOpener` through the
  same `sniffPlaythrough`; when that fails the copy is dropped and the route
  opens from upstream. An open that ran out of time fails and keeps the copy.
- **Partial copy:** the first request of a later playback checks it before a
  stored byte is served: the 64 KiB right before its first gap are asked from
  the route's ordinary opener (it counts against the body's budget), and the
  size, the `ETag` (when both have one) and every byte must match. Another
  file, a `200`, or a first gap under 64 KiB drops the copy and the song opens
  as usual. A track failure of that request (a shorter file refuses the range,
  but so does a dead link) leaves the copy unused: the song opens as usual, and
  only then does a new copy replace it. Any other error (network, sign-in, rate
  limit) fails the open and keeps the copy. A stored start that
  no longer passes the format check is dropped. `mayKeep` is asked again, and
  nothing is added before it allows it.
- **Versions:** the `ETag` comes from `OpenedChunk.etag`, which the route's
  opener fills. An answer with a strong one (no `W/`) unlike the one before
  drops the copy, and the playback leaves the store alone.
- **Renewed link:** `PumpSource` passes `answerGen`. Before the first request
  of a newer answer, the 64 KiB right before what is to be downloaded are
  compared again. Another file drops the copy; when they cannot be compared
  (request failed, or those bytes are not stored) nothing more is read or
  stored. The song plays as without a cache either way.
- **Last bytes:** when a playback ends with at most 1 MiB missing, the rest is
  fetched once through `CacheSession.background`, the route's low-priority
  opener that reports nothing (none = no such work). Each gap is asked with
  the stored 64 KiB before it, which must match. A `200`
  with the same size and `ETag` ends the work and keeps the copy: a server
  that ignores ranges says nothing about the file. Bytes are stored as they
  arrive; a failure keeps what came, and closing the store cancels the work.
  For a song the player read a byte of this runs on any network and does not
  depend on the preload switch. A song nobody played (a dropped next song) is
  completed only while downloading ahead is allowed (below), checked again as
  the bytes arrive; reopening with a new link and HLS complete nothing.
  A flattened stream does not take the place of the song heard before it.
- **Stored bytes prove nothing about the network:** they refill no budget and
  clear no cut record. A body counts the song as started (`fed`) only after more
  than `storedFedBytes` (1 MiB) from the cache.
- **A failed read** of the stored file drops the copy, sets
  `CacheSession.broken` and ends the body with a track failure; it never goes on
  over the network, where the file may have changed.
- **A copy the player could not use:** `ServedCopies` remembers the last 16
  URLs played with the store. `dropCached` answers true once when the file
  failed a read, or when an earlier playback's copy was read and no other
  failure is on record; the copy is dropped and the reload is not blamed again.

### Downloading ahead

`NextFiller` (`stream_cache/next_filler.dart`, `nextFillerProvider`), shared by
both routes, completes copies nobody is waiting for.

- **When:** setting `playback.preload_next` (default on), network `unmetered`,
  cache on. Every stream the player read a byte of must have sent its last byte
  (a song played whole from the store does not count) and no open may be in
  progress; then it waits `settle` (2 s), since a player reads the end of some
  files first and then goes back. A local file is no stream, so it holds
  nothing back.
- **What:** the next song, which is the stream the engine holds open and has
  not asked a byte of. After it, what the last song heard to its end still
  lacks (a seek leaves holes larger than the 1 MiB above).
- **How:** `CacheSession.fill` over the background opener, so it touches no
  failure record, account, track row or body slot. A request for bytes of that
  song, a new body of the song played, the switch, or a paid network cancels it
  at once; what arrived is kept. The engine dropping the stream ends it.
- **One try:** a failure is logged by its kind and not repeated for that
  playback. HLS copies are never completed this way; `no-store`, a source that
  forbids keeping and a file over the size limits have no copy, so nothing is
  asked.

### Stored plugin songs

`PluginStreamCache` (`lib/src/online/data/proxy/`) joins the plugin route to the
store. With the limit at zero it reads and asks nothing.

- **Key:** the `sources.uid` of the install (worked out from its account and
  install id, no query) and the item id. No plugin field opts in or out.
- **Order:** the install and lock checks run first, as without a cache. A
  complete copy then opens without `stream.js` or any request, and plays with
  no answer (`NoUpstreamOpener`). The second check runs as always.
- **Partial copy:** `stream.js` runs as usual, then the check above.
- **Config:** a SHA-256 of the saved config goes with the copy; no value is
  written. A copy with another hash is neither played nor continued, and
  `stream.js` is asked with `fresh`, since a plugin may hold the link of the old
  setting. The copy stays until a new one replaces it, so an abandoned or failed
  open, or a restart, still asks `fresh`; going back to the old setting uses it
  again. An answer that is never stored (encrypted HLS, `no-store`, too large)
  drops it.
- **A new link at open** (the retry after 403 / 410) starts a new session.
- **Not stored:** encrypted HLS (known from the playlist, so no byte reaches
  the disk); live or open-ended HLS (refused at open); an answer with
  `Cache-Control: no-store`, on any request of the playback, which also drops
  what was stored of the song.
- **Clear HLS** is stored as the virtual file itself, at its full length. The
  layout header goes in at open. Each checked segment and its `free` header is
  written at its slot, whether mpv asked for it or it was only fetched ahead,
  and the slot is marked present, padding included, only once both are written.
  A half stored song is still read from the network: the next playback adds to
  the same copy when it starts with the same header and length, and drops the
  copy when a slot it has already now comes with other bytes. A refresh that
  finds another layout drops it too. Nothing completes it by download. A
  complete copy opens like any stored file (no playlist, no segment, no
  `stream.js`). The 512 MiB and half-the-cap limits count bytes on disk; a song
  that passes them while being written is dropped.
- **Last bytes:** asked with the link the playback already has, if the plugin is
  still installed and not locked; no new link is asked for.
- **Removed plugins:** at start and after a removal, stored songs of plugins
  outside the installed list are deleted. Nothing is deleted before that list
  is read. An update keeps them.
- A read failure of a stored file is not written to the plugin's run log. At
  open, the song is read upstream instead.

