# Cloud sources

## Accounts

Override `cloudServicesProvider` at the application root. The repository
and sync providers share a controller with one queue per account uid.
The override supplies the authenticated provider factory, tag decoder, cover cache
writer and current metering signal. When no explicit `HostLimiter` is passed,
`cloudServicesOverride` creates one wired to `networkCostProvider` (4 scan slots
unmetered, 2 metered) and disposes it with the container; `SourceHttpClient`
shares that limiter across sync, playback, lyrics and Subsonic refreshes.
Reading the sync provider starts scheduling.
`cloudAccountsProvider` watches live accounts in newest-first order and omits credentials.

`CloudAccountRepository` connects before adding an account. It resolves the
normalized address and username in the same transaction that writes the source
and enabled mount. A live match returns `AlreadyAdded`. A tombstone restores
the original identity and its library folders. Removal retires tracks, strips
credentials and prunes preferences. Saved references keep their identity
while the source is unavailable. A re-add prefill contains no password.

Use `cloudAddressOf` to connect to an existing account. The synced root holds
its address and the mount reserves a place for a future device override.
Store the adapter’s `ConnectionResult.auth` unchanged and pass it back as
`storedAuth` for existing accounts. New logins supply a password instead.
Only `cloud_credentials.dart` handles the top-level `auth` field. Use
`cloudOptions` for non-secret configuration. Never log source rows, raw
configuration, provider arguments or prefills. Invalid credentials require
login. An empty edit password keeps the previous secret, even on a host change.

Display-name edits are local. For a new WebDAV address, the connected adapter
checks up to five existing locators with Depth 0 via `probe`, falling back to
folder keys when there are no songs. One hit, or no samples, permits an
address-only change. When all probes return not found, related roots are
rebased atomically after confirmation of any dropped keys. Unrelated roots
return an in-memory `DifferentRoot` prefill without cancelling the old scan.
Other probe errors abort the edit. Successful connection edits retain the uid
and invalidate the device scan state.

Subsonic accounts support connection and saved references. The scheduler skips
them, and direct folder and scan actions reject them. Browsing and playback
can still publish account errors via the controller.

`cloud.accounts` stores a selected uid per kind and last-use timestamps.
Call `select` for an explicit choice and `touch` for playback or opening
content. Supply newest-first live uids to `viewing` and `sorted` so ties
preserve creation order. Selection changes only settings.

## Library folders

WebDAV listing reads the live roots on each run. An empty key covers the
account. A parent absorbs its children and returns a receipt for undo.
`coverOf` uses opaque ids and the navigation trail. Database scope queries
use the indexed locator ranges from `libraryFolderTracks`.

Folder mutations cancel and drain the account queue before changing membership.
Removing a folder keeps saved songs as remote references and hides ordinary
tracks. Adding a folder requests a full scan for that key. Undo restores the
absorbed children and requests their scans. Unrelated checkpoints survive.

## Scanning

The controller checks WebDAV accounts at startup and every 30 minutes while
its provider is alive. `cloud.fullRescanInterval` defaults to `1d`.
A missing or expired folder checkpoint forces a full traversal. A reliable
unchanged tree etag permits a skip between full traversals. Servers such as
rclone may cache listings for several minutes. Metered access defaults off
(`cloud.useMeteredData`). An explicit full scan may override it for that run.

Each adapter page commits track changes, nodes and its checkpoint together.
A partial marker prevents a restarted traversal from declaring earlier pages
missing after losing the in-memory seen set. Unknown cursor versions restart
a full scan. The engine rejects out-of-scope entries and stops at configured
entry or node limits. Only a clean `completeScope` authorizes missing marks.
Move candidates and their checkpoints wait for one-to-one reconciliation by
file id or size and etag. When a delta cannot establish removal, the runner
drops both folder checkpoints. The next traversal reconciles the move,
preserving track identity and sidecars.

Tag workers read bounded prefixes at scan priority. The controller allows
four workers, or two on metered connections. Each tag write checks current
visibility, locator and revision inside the transaction. A transient failure
stays pending for the next pass. Permanent failures record the pass version.
Cover writes check the revision too. Call `CloudCoverRedo.evicted` when a
cached key disappears. Duplicate hiding and orphan collection run after a
completed pass.

File read and cover errors leave the affected file pending. The next pass
starts after the last failed id and wraps to retry earlier files.
Call `reportAuthFailed` on authentication failures during connect or listing.
The controller
cancels the account token, invalidates queued scans and blocks retries until
`clearAuthFailed`. Rate limiting and busy responses (429 and 503) honor the
retry delay with a one-minute fallback. Pausing enrichment preserves pending
work. Resuming runs the pending pass without listing again.

## Playback and lyrics

`CloudAccountSessions` (`library/data/cloud/playback/cloud_account_sessions.dart`)
watches live `sources` and `source_mounts` rows and caches one `StorageProvider`
per account uid, ignoring viewed-account preferences so every live account can
play, serve lyrics and refresh metadata. Credential or address edits and account
removals drop the cached session and terminate active playthroughs for that uid.

`CloudRemotePlayback`, `CloudRouteHandler` and `CloudUpstreamOpener` run a
dedicated loopback HTTP server (own `LoopbackListener`, `ProxyToken` and
ephemeral port) built on the shared `playback/data/stream_proxy/` core under
`http://127.0.0.1:<port>/<token>/source-cloud/<uid>/<trackId>`.
- `urlFor` runs in memory using `RemoteTrackRef.trackId` (with an indexed
  fallback lookup when absent), with no network calls, and returns
  `RemoteStream` with `CloudOrigin` when the account is live and not
  `needsLogin`, else `Unplayable(remote)`.
- `openOptionsFor` and `CloudRouteHandler` resolve `(locator, size_bytes, status, scan_error)`
  from the database in a single query; request URLs never carry server URLs or
  locators. Active playthroughs reject dead or uncounted streams before serving,
  record `sourceRemoved` on account drops and `busy` on listener death without
  releasing active holds, and refuse stale-port URLs after a fallback rebind.
- `CloudUpstreamOpener` opens byte ranges with `SourcePriority.playback`, keeping
  audio isolated from stalled scan slots on the shared `HostLimiter`. Servers
  that ignore `Range` and answer `200` fall back to the proxy's sequential mode
  (`rangeHonoured = false`). Errors map by class: 401/403 to `authRequired`
  (triggering `CloudSyncController.reportAuthFailed`), 404 to `track`/`gone`,
  device-offline to `offline`/`unreachable`, server-unreachable while online to
  `busy`/`timeout`, and 429/503 to `rateLimited`.
- `openOptionsFor` sniffs the first bytes against `cloudSniffFormats` (`flac`,
  `ogg`, `wav`, `aiff`, `ape`, `wv`, `dsf`, `aac`, `mp3`, `mov`), and
  `remoteFormats(path)` restricts mpv's `demuxer-lavf-format` allowlist per route
  while keeping `protocol_whitelist=[none]`. `prepare(uri)` pre-opens the first
  chunk of the next queued cloud track.

`CloudPlayTouch` (`library/state/cloud/cloud_play_touch.dart`) attaches to
`openedPlayingProvider` only after `playerCreatedProvider` flips true (never
creating the player during build). It fires only once the engine has loaded the
current entry with play intent active (never on play intent before open, focus
denial, or failed opens), deduplicating recency by `(entryId, loadId)` so
consecutive copies still update `cloud.accounts` recency via `touch(uid)`
(throttled to once per minute per account). For live signed-in Subsonic
accounts, it schedules an unawaited `SubsonicSongRefresh.refresh(trackId)` at
scan priority, throttled to once per track per session with all errors swallowed
(logging error kind/type only, never URLs or credentials). Opening
`songDetailsProvider` for a Subsonic track invokes the same function and shares
the session throttle. WebDAV tracks never run on-demand refreshes.

`CloudLyrics` (`library/domain/cloud/cloud_lyrics.dart`) and `CloudLyricsImpl`
(`library/data/cloud/lyrics/cloud_lyrics_impl.dart`) fetch Subsonic lyrics and
WebDAV `.lrc` sidecars (only when `track_details.lrc_locator` is present), with
an in-memory 512-entry LRU miss cache per session and per-account generation
checks that cancel and drop stale in-flight results or late 401s on account
edits/removals. Restored Subsonic clients lazily negotiate OpenSubsonic
extensions (`formPost`, `songLyrics`) on the first eligible API call with
independent per-waiter cancellation.

At the composition root (`lib/hilody.dart`), `buildHilodyRoot` installs
`cloudAppOverrides` (`cloudRemotePlaybackProvider`, `cloudLyricsProvider`,
`cloudSubsonicSongRefreshProvider`, `cloudAccountStatesOverride`, both
`openCloudAccountProvider` hooks sharing `cloudAccountPath` and
`openCloudAccountReAddProvider`) and watches `cloudPlayTouchBootstrapProvider`.
