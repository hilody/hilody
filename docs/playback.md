# Playback

Read when working on audio playback, queue logic, `media_kit` (libmpv),
playback settings, fades, ReplayGain, sleep timer, or system media controls.
Scope: `lib/src/playback/` (except seek bar/proxy) and
`lib/src/platform/data/media_controls/`. Related: [seek-bar.md](seek-bar.md),
[stream-proxy.md](stream-proxy.md), [shell-and-navigation.md](shell-and-navigation.md),
`docs/database.md`, [ARCHITECTURE.md](../ARCHITECTURE.md).

## Module map and seams

`lib/src/playback/` imports only `media`, `platform`, `database`, and `plugins`.
UI imports `state/`, never `data/`.

- **Commands (`lib/src/playback/domain/playback_commands.dart`):** `playTracks`
  replaces the queue (`false` on start-guard refusal; `ArgumentError` on empty
  list or bad `startIndex`). On an empty queue, `playNext`/`enqueue` act like
  `playTracks` (`PlayContextKind.queue`). `appendTo(owner, ids)` adds at the
  end of the queue started with that very `PlayContext` object (identity, not
  `==`), else returns `false`; it never starts or moves playback and keeps a
  sleep fade going.
- **Play after the queue ran out** goes to what was put behind the finished
  entry since, local or online; with nothing there it starts the queue over.
- **`PlayerController.playNow(id, replacing:)`** (not in `PlaybackCommands`):
  plays one song without replacing the queue, in one chain task. With
  `replacing` still queued the new entry takes its place and keys
  (`replaceEntry`); else it goes right after the current entry, ahead of the
  play-next run (`insertNow`). An empty queue becomes that one song.
- **Start guard (`lib/src/playback/data/start_guard.dart`):** guards
  `playTracks`, `playTracksForTool`, and empty-queue `playNext`/`enqueue`.
  Scans `trackInfoChunkSize` chunks from `startIndex`, passing on the first row
  that is not online or may play. All-online lists wait <=
  `startGuardWaitProvider` (2 s) for `streamingPluginRowsProvider` and
  `startLockedIdsProvider` (`StreamingGate.lockedIds`). Locks **never** come
  from `RemoteSources` (removed status only). Refusal leaves state untouched and
  emits `TrackSkipped` (`playTracksForTool` throws `AllTracksUnplayable`);
  errors/timeouts fail open.
- **Narrow providers (`playback_providers.dart`):** `playerControllerProvider`
  reads (never watches) dependencies; engine initializes lazily on first load.
  Lists watch `isCurrentTrackProvider`, `isPlayingProvider`,
  `hasCurrentTrackProvider`, `activeSpeedProvider`, `playbackLoadingProvider` —
  never `nowPlayingProvider` whole. `openedPlayingProvider` is ungated: only
  `cloudPlayTouchBootstrapProvider` reads it, after `playerCreatedProvider`. `hasCurrentTrackProvider` and
  `activeSpeedProvider` gate on `playerCreatedProvider` (`player_ready.dart`:
  `notCreated` -> `restoring` -> `ready`) so builds never create the controller.
- **Playable resolver (`playable_resolver.dart`):** `LocalPlayableResolver`
  joins `tracks`/`sources`/`source_mounts` in 500-id chunks. `remoteRefOf`
  selects live plugin rows (`remote`/`plugin` -> `PluginOrigin`) and live cloud
  rows (`present`/`remote`, any `SourceKind.isCloud` kind, excluding `#\d+` CUE
  and `scan_error == 'cloud_gone'` -> `CloudOrigin` carrying `trackId` in
  `RemoteTrackRef` so `urlFor` avoids SQL); deleted sources and blocked cloud
  sources never reach ports. `resolve` asks `cloudSourceBlockProvider` (through
  `blockOf`) for each cloud row; only a new load asks. The controller keeps the
  loaded entry playing when its source gets blocked (`_unlessPlaying`); any
  reload asks again and skips it.
  Each `urlFor` call times out at 2 s and accepts only `Unplayable`
  (`remote`/`sourceRemoved`/`proLocked`) or a matching-origin `RemoteStream` on
  `http://127.0.0.1:<port>/...` (no `userInfo`). Local fallback
  (`decidePlayable`): missing row (`unknownTrack`), deleted source (`remote` for
  tombstoned cloud sources, else `removedSource`), blocked cloud source
  (`sourceNotRegistered`/`sourceLocked`, no origin, so a local copy
  plays only when the licence has lapsed),
  cloud `scan_error == 'cloud_gone'` (`missing`), `missing`/`hidden`/`remote`, CUE
  `#\d+` (`cue`), non-local (`remote`), bad/disabled mount (`noMount`), else
  `LocalFile` with raw locator bytes. `RemoteStream.toString` hides the URI.
- **Remote routing (`routed_remote_playback.dart`):** `lib/hilody.dart` binds
  app-lifetime `remotePlaybackProvider` (`ref.read` only) to
  `RoutedRemotePlayback`: `urlFor` routes by origin (`PluginOrigin` ->
  `pluginRemotePlaybackProvider` -> `onlineRemotePlaybackProvider`; `CloudOrigin`
  -> `cloudRemotePlaybackProvider` -> `cloudPlaybackProvider`,
  `CloudRemotePlayback`, [cloud.md](cloud.md)); bare containers default to
  `NoRemotePlayback`. Engine calls route by 2nd segment
  (`source-plugin`/`source-cloud`). `RemoteStream` uses seek-bar fallback and
  empty `LocalLyricsRead`; plugin streams run online lookup
  ([lyrics-online.md](lyrics-online.md)) while cloud streams check file-tier
  `CloudLyrics` first ([lyrics.md](lyrics.md)).
- **Supporting helpers:** `RemoteDurationWriter` (`remote_duration_writer.dart`)
  backfills null `duration_ms` once on `EngineLoaded` (`<= maxStoredDurationMs`,
  24 h); `guardLoad` (`load_failure_guard.dart`) catches `load` throws, calls
  `onFailed`, emits `EngineFailed`; `cloud_account_resolver.dart` defines
  `openCloudAccountProvider`, `openCloudAccountReAddProvider`, and
  `cloudAccountResolverProvider` (default `null`, overridden in `lib/hilody.dart`
  via `cloudAppOverrides` to `openCloudAccountPage`, `openCloudAccountReAdd`,
  `cloudAccountStatesOverride`); `installedSkinSeekStylesProvider` and
  `seekRandomStateProvider` drive seek bar skins ([seek-bar.md](seek-bar.md));
  `PlaybackSettingsPage`
  (`lib/src/screens/settings/ui/playback/`) serves `/settings/playback`
  .

`TrackBytes` (`domain/track_bytes.dart`, `trackBytesProvider`) opens the bytes
of a remote track for work that is not playback. `trackBytesProvider` returns
`baseTrackBytesProvider`: the default `NoTrackBytes` refuses everything, and the
app overrides it with `CloudTrackBytes` for cloud accounts
([cloud.md](cloud.md)). An extension that opens other tracks overrides
`trackBytesProvider`, hands the rest to the base one and turns its own ranged
answer into a body with `acceptTrackBody` (format sniff, range and size checks). `localCopiesProvider` hands
the app the `LocalCopies` an extension registered (null without one); playback
does not read it yet.

## Queue model and persistence

Pure Dart in `lib/src/playback/domain/queue_*.dart` (no Flutter/`media_kit`).
Identity is `queue_entries.id` (duplicate tracks allowed). Schema:
`docs/database.md`.

- **Order and edits:** `QueueState.items` is in play order (`shuffle_key` when
  shuffled, else `sort_key`). Mutations return `QueueEdit` (negative
  provisional ids swapped via `QueueEdit.withRealIds`). `playNext` appends to
  contiguous `playNextRun` after current. `shuffleUpcoming` shuffles upcoming
  entries only (play-next run kept in place); `unshuffle` clears `shuffle_key`; `reshufflePass` rekeys all
  entries in one transaction without putting the finished entry first
  (length >= 2).
- **Keys and undo:** `placeKeys` (`queue_keys.dart`) rekeys colliding
  neighbours instead of requesting an empty range. `remove`/`cleanup`
  (duplicates keep first; current always kept for its track) return an
  `UndoToken` with no time limit (latest only; dropped on replace and clear; the
  toast that offers it decides how long). `undo` reuses a key
  only if free, handles shuffle flips, and restores current only if that
  removal took it out.
- **Persistence (`queue_repository.dart`):** sole player writer of
  `queue_entries`. `replace`/`apply` run single transactions in 500-row batches
  (`INSERT ... RETURNING id` + CTE updates; never `INSERT OR REPLACE`) and
  notify `queue_entries`. Memory updates only after commit.
- **Saved queues (`saved_queue_recorder.dart`):** `queueReplaced` fires on
  non-empty `playTracks`/`clearQueue` (never first play, restore, `playNext`,
  or `enqueue`). `savedQueueRecorderProvider` skips identical user-order
  replaces and writes async via `SavedQueueWriter`.

## Chosen versions of plugin songs

`ChosenVersionResolver` (`data/chosen_version_resolver.dart`) is the outermost
resolver. A plugin song answered with a stream, whose `play_matches` row has
`chosen = 1`, is answered with that version's own answer instead (a file, a
downloaded copy or a stream), one step only. The queue, ♥ and history stay with
the song; only the sound comes from the version.

- Both sources must be `available` by the player's own gate (`loadStartSources`,
  `state/start_sources.dart`, shared with the start guard). A stream answer does
  not prove that, and an unknown state changes nothing.
- A list without such a song costs one query per 500 and asks no lock.
- Anything else keeps the song: a removed or missing version, a failed read. A
  version that only fails when opened stops there; the app never moves to
  another source by itself.

## Local copies of remote tracks

`localCopiesProvider` is null unless an extension keeps copies; then
`playableResolverProvider` wraps the database resolver in `LocalCopyResolver`
(`data/local_copy_resolver.dart`). `ChosenVersionResolver` (below) wraps
either one.

- The inner resolver answers first. Only a `RemoteStream` (cloud or plugin),
  `Unplayable(remote)`, `Unplayable(missing)` with a cloud origin, or a locked
  track while the licence has only lapsed
  ([Pro lapse](cloud.md#pro-lapse-and-local-copies)) can become a `LocalCopy`
  (a `LocalFile` with the format to pin). Locked means
  `Unplayable(sourceLocked)`, `Unplayable(proLocked)`, or a plugin the gate
  locks now; for plugins the lapse is the one of the streaming plugins feature.
  Rows, menus, the start guard and the offline list follow the same rule
  (`playsLockedCopyProvider`). The track of a removed plugin never plays its
  copy.
- The keeper is not trusted. One query per batch requires a live source that is
  not `local` and a `present`/`remote` track. The file must be
  `<trackId>.<extension>`, a plain file (not a link) directly in
  `<dataDir>/offline` (the folder may be a link), with a format in
  `cloudSniffFormats`. Any doubt keeps the inner answer.
- Files are asked about off the UI thread, all of a batch at once, with one
  2-second limit: a disk that does not answer keeps the inner answer.
- The first bytes of a copy are sniffed (`sniffMedia`, once per path, size and
  time) and must be the recorded format, because mpv may neither open nor fail
  a wrong file pinned to a format. A mismatch is refused and reported.
- A copy that fails to open is refused at once (until the keeper offers a new
  entry; after two refusals of one track, until the app restarts) and its queue
  entry loads again from the stream: no notice, no bad mark, no skip. When the
  copy was the handed next, the song that just ended still counts.
- `reportBroken` needs proof that the file is at fault: it is gone from disk,
  or the stream of that same queue entry then opens. It is skipped when
  `ready` no longer offers the same file name and format. A lost network or a
  broken engine reports nothing; the next run tries the copy again.
- `LocalCopies.changes` does not touch the engine: the playing file and the
  handed next stay.
- Rows and song menu heads: `shownWithCopy` (`ui/track_block.dart`) shows a
  track with a copy as available when its account is `needsLogin`,
  `unreachable`, `offline` or the song is `gone`, and when it is `unusable`
  because the licence only lapsed. Any other state stays blocked. Rows follow `changes` through `localCopiesReadyProvider`, each
  selecting its own track.
- `resetRefusedDatabaseData` deletes `<dataDir>/offline` with the database (a
  linked folder, even a dangling link, loses only the link). The iOS
  old-database recovery moves it aside with the database instead.
- `integration_test/local_copies_selfcheck_test.dart` checks copies on the real
  engine (pin, refusal, gapless, a deleted next).

## Audio engine (libmpv invariants)

`AudioEngine` (`audio_engine.dart`) uses `MediaKitEngine` (`media_kit_engine.dart`)
in production and `SilentAudioEngine` (`silent_audio_engine.dart`, no native
lib, 180 s synthetic duration, 250 ms x speed ticks) under `FLUTTER_TEST=true`
via `audioEngineFactoryProvider`.

- **2-slot playlist:** mpv holds `[current, next]`; Dart owns the queue.
  Callbacks trigger fresh property reads into `MpvPlaylistTracker` (never
  stale `player.state.playlist`), matching by mpv entry id, never path.
- **Startup options (`mpv_options.dart`):** `sub-auto=no`, `gapless-audio=weak`,
  `keep-open-pause=no`, `cache-on-disk=no`, `demuxer=lavf`, `demuxer-lavf-o=protocol_whitelist=file`,
  `ytdl=no`, `vid=no`, `network-timeout=45`, `prefetch-playlist=no` (prefetch
  bypasses `on_load`), `audio-pitch-correction=yes`. Verifies `mpvExpected`
  (incl. `keep-open=yes`).
- **End of the last file (`media_kit_engine_tail.dart`):** `eof-reached`
  means the last data is queued, not heard, and `time-pos` jumps to the end with
  it. `keep-open-pause=no` keeps mpv from pausing (a pause flushes the output),
  and the engine sends `EngineEnded` only after the step from the last heard
  position to the end has passed (2 s at most), staying `sounding` meanwhile.
  The controller then pauses or loads as before. A load, seek, stop, dispose or
  handed-over next in that time drops the report. A song added during the tail
  cuts what is left of it: the user's command wins.
- **Pause at the end:** a finished pull output (Android's AudioTrack) no longer
  takes mpv's pause and would stream silence, so a pause at `eof-reached` also
  seeks to the end again, which resets the output. `ao-reload` is not used: it
  turns `eof-reached` off for good (mpv 0.35.1), and an added song would not be
  moved on to.
- **Android output (`androidAudioOutput`):** `ao=audiotrack,opensles` over
  media_kit's `ao=opensles`, which does not report the delay after its queue
  (position ran ahead of the sound). `audio-format=float` with
  `audiotrack-pcm-float=yes` keeps 24 bit files and the equalizer above 16 bit.
  `gapless-audio=yes` and `audio-channels=stereo` keep one output open for
  songs of any rate. `audio-buffer=0.3` covers the two blocks AudioTrack takes
  on start (less puts a gap 0.2 s in); `audio-samplerate=48000` is for the
  fall back to OpenSL ES.
- **`on_load` security (`remote_load_hook.dart`):** **never wait or send mpv
  commands in `on_load`** — `media_kit` awaits hooks inside its serial event
  handler, deadlocking pause/seek/stop. `runRemoteLoadHook` only gets/sets
  properties:
  1. Positive local match (non-empty absolute path with empty scheme, or
     `file://`) -> `HookOutcome.local`; empty/unreadable path is never local.
     A path that came with `EngineMedia.format` (a local copy; the engine keeps
     the last few) first gets the format pin and
     `protocol_whitelist=[none]`, read back, or is refused.
  2. Pops one per-load `LoadSlot` from `HandedOutSlots` (`handed_out_urls.dart`,
     keyed by load, not URL).
  3. Validates format in `remoteFormats(path)` — `pluginRemoteFormats`
     (`mp3`/`mov`/`matroska`) by default, or `cloudRemoteFormats` (`mp3`/`mov`/
     `flac`/`ogg`/`wav`/`aiff`/`ape`/`wv`/`dsf`/`aac`) for `source-cloud` —
     sets `file-local-options/demuxer-lavf-format`,
     `file-local-options/demuxer-lavf-o=protocol_whitelist=[none]` (plus
     `,usetoc=1` for `mp3`), and optional `start`.
  4. Reads back both pins (bracket-free). Missing `usetoc` warns only; mismatch
     or missing slot refuses via `stream-open-filename=hilody-refused://`
     (failure abandons slot so proxy rejects GET). Unpinned playback never occurs.
  5. Android/iOS (`androidRemoteCache`): caps per-file demuxer cache (16 MiB
     forward, 4 MiB back); failures warn only.
- **Open coordinator (`remote_open_coordinator.dart`):** resolves
  `openOptionsFor` outside the command chain before `loadfile`: 300 ms
  `remoteOpenGrace` for current (burst skips resolve last only), 46 s
  `remoteOpenWait` (> proxy's 41 s), no grace for next (adoptable), 10 s
  `remoteFailureAdoptWindow`. Pending opens absorb `play`/`pause`/`seek`/`setNext`
  and abandon synchronously on new `load`/`stop`/`dispose`.
- **Traps:** remote currents use raw `loadfile <canonicalUrl> replace` (never
  `Player.open`, which leaks tokens to temp playlists; `redactProxyToken` scrubs
  loopback logs, 5 lines/s cap); `setNext` uses `loadfile <uri> append` with no
  3rd arg (`mpv_append.dart`, mpv 0.35 + 0.38+ compatible, verified via
  `playlist-count` + entry id); resume (`mpv_resume.dart`) avoids `Media.start`
  (re-applied to loops/trims), polling duration <= 5 s then seeking once;
  early seeks (`SeekHold`, `mpv_seek_hold.dart`) poll 50 ms up to
  `seekHoldLimit` (2 x `remoteOpenWait`); `keep-open=yes` EOF + `setNext`
  unpauses directly (never `Player.play()`); per-file speed
  (`media_kit_engine_speed.dart`) writes `file-local-options/speed` in `on_load`
  after pinning; 10 s init watchdog, 5 s `dispose` cap (skips `unobserveProperty`
  if init never finished).
- **The next waits for the current:** the engine appends the next entry only
  once the current file has opened (it has a length, or reached its end).
  Otherwise mpv would go on by itself from a file that cannot open, and the
  next would be heard before the failure is handled.
- **Command errors:** `pause` and `setVolume` failures reach the caller; other
  engine commands log and go on.

## PlayerController orchestration

`PlayerController` (`lib/src/playback/state/player_controller.dart`) serializes
commands, media controls, and engine events via one `SerialChain` and coalesces
reconciles at the tail. `EngineToken(entryId, generation, handoff)` isolates
stale events and repeat-one loops.

| Part file (`lib/src/playback/state/`) | Responsibility |
|---|---|
| `player_controller_cut.dart` | Remote cut detection, jump-ahead seek check, 3-cut busy bound, start-lost |
| `player_controller_events.dart` | Engine events (`EngineLoaded`/`Advanced`/`Failed`/`Ended`/`Seeked`) |
| `player_controller_failure.dart` | Why a song failed (`failures` stream), grouped skip notices, stop after failures |
| `player_controller_loading.dart` | `PlaybackLoading` (`none`/`opening`/`stalled`), 0.5 s grace, 10 s `SourceSlow`, pause-while-loading |
| `player_controller_play_fade.dart` | Play/pause fade state machine, `_outVolume`, immediate-pause settle |
| `player_controller_reconcile.dart` | Coalesced reconcile (50-entry window, skip loop, `load`/`setNext`, `_halt`) |
| `player_controller_remote.dart` | Remote failure classes, origin/offline blocks, wall-clock rate-limit countdown |
| `player_controller_session.dart` | Restore, frozen state, position saves, listens, flush hooks |
| `player_controller_speed.dart` | General + per-song speed (`song_speeds`), background writer, engine resync |
| `player_controller_stall.dart` | 1 s monotonic stall ticker (5 s `failureOf` probe, 50 s busy give-up) |
| `player_controller_sleep.dart` | `SleepStopPolicy` query, natural `TrackEnd`, stop consumption |
| `player_controller_sleep_fade.dart` | Sleep fade ramp (50 ms ticks), command-prologue cancel, volume restore |
| `player_controller_silence.dart` | Pause-at-volume-0 hold (`silenceHeld`) and bounded resume |

- **Songs that fail to open:** a local file is asked about after the failure
  (`LocalFileCheck`, 2 s; gone or unreadable).
- **The asked song stops, the rest skip:** `_askedEntry` is the entry the user
  asked for and that has not opened since: a tap on a row (`playTracks` with a
  `startIndex`, or a list of one, not shuffled), a queue row, Play on an
  unopened entry, Previous, a seek. A shuffled start, Play all (no
  `startIndex`), an AI list, Next and playback moving by itself ask for
  nothing. It failing before it ever opened, or being known unplayable before
  the open, rests playback `paused` at 0:00 on it (`StoppedAtFailure`, with
  `next` and, for a refusal, `retry`). A song the source will not let this user
  play (`restricted`) or that is live (`live`) has its own words and no `retry`:
  asking again at once gives the same answer. A seek on an open song only keeps the
  player on it without a network.
- **Skips:** any other song is skipped and told in one notice per run of skips.
  After 3 failures in a row, or when no untried entry is left, playback rests
  the same way on the last one. Songs the library already knows are
  unplayable are passed over without counting.
- **Where the reason stays:** `play_failure_providers.dart` reads the
  `failures` stream (empty until the player exists) and `ui/track_block.dart`
  turns a reason into words: third line of song rows, grid cards and queue rows
  (also for a row the library knows is missing), the artist's place on the mini
  player and player bar, and the middle of the Now Playing time row. The current
  row that stopped is not dimmed and shows the reason in bold without the
  playing mark; while it plays (a retry) no reason shows. Online and cloud
  result rows say it only when they are the current row. After any finished
  scan `shell/state/scan_recheck.dart` calls `recheckFiles()`: a missing file
  that is back, or one the read permission is back for, loses its reason and may
  be picked again; "couldn't read" stays until the song opens. Nothing starts to play, and the playing song is never
  cut.
- **Remote failures:** `track` skips as above; `sourceRemoved`/`proLocked`
  re-resolve once for grouped `TrackSkipped`; `authRequired`/`needsConfig` ->
  `PausedNeedsConfig`; `rateLimited` pauses until wall-clock `untilMs` (default
  60 s, clamped to announced length, clock-lifted only); `busy`/`options-timeout`
  -> `PausedSourceBusy`; `offline` blocks all remote entries (`PausedOffline`).
  `PausedSourceBusy` names the plugin install and song, so the notice, the rows
  and the player bars can show an extension's `SourceProblem` for that run
  ([plugins.md](plugins.md#extension-hooks-on-a-run)): its sentence and action,
  beside the next song (else retry), or beside the one button it asks to keep
  (`SourceProblem.only`).
  User transport lifts `offline`/`busy`/`needsConfig`. Remote entries never
  auto-open while paused or blocked. `PausedOffline` and `PausedSourceBusy`
  carry `next` when a later entry exists.
- **Without a network:** where a remote failure would pause with
  `PausedOffline` while playing, the player goes on at the next entry that
  resolves to a `LocalFile` (a file or a local copy) or to a stored stream (see
  below), in play order, wrapping under repeat all, and tells the entries passed over in one
  `TrackSkipped(offline)` notice, outside the count of 3 failures. It looks at
  most 500 entries ahead and never past a sleep stop. It pauses as before when
  no such entry is left, under repeat one or a counted repeat, or on
  `_askedEntry`. No offline state is kept, so the next remote entry after that
  one is tried again. An entry that failed this way is not picked as a stored
  stream again before it opens or a user command, so two that fail cannot hand
  over to each other for ever.
- **Stored streams:** `RemotePlayback.urlFor` sets `RemoteStream.cached` when
  the stream cache holds the whole song and an open would take that copy (cloud:
  size and revision of the track row, not gone; plugin: the config signature).
  The flag never costs the stream: the cloud answer reads memory and the row the
  resolver already has; a plugin reads its config once for the songs asked
  together, and no answer within what is left of `readyWait` means `false`.
  Such an entry ignores `offline`, `busy` and `rateLimited` blocks, not
  `authRequired` or `needsConfig`.
- **Rows without a network:** `cachedTrackIdsProvider` holds the track ids of
  the same songs, by the same rules, with one query per change of the whole
  songs in the store, of the tracks table or of the plugin settings. A failed
  query keeps the last answer. Rows, menu heads and the offline note read it: a stored
  song is not dimmed for `offline` or `unreachable`, and is not counted as kept
  offline. A sign-in (also while there is no network), a gone song and a lock
  still dim it.
- **Cut, stall, jump, start-lost:** early remote end short by > `max(5 s, 1 %)`
  (or unknown duration) with a `failureOf` record is a cut (no `TrackEnd` or
  repeat/sleep decrement; 3 track cuts -> `busy`). A 1 s monotonic ticker
  probes `failureOf` at 5 s stall (and immediately for unopened `CloudOrigin`
  non-track cuts) and pauses as `busy` at 50 s. Ticks > 5 s
  past an unheard remote seek trigger jump-ahead checks. `startLost` is polled
  in memory and pauses immediately as `PausedOffline`.
- **Bad stored copy:** when a remote entry fails to open or is cut, or ends
  before half of its known length with nothing on record (mpv reports a file
  with a rubbish body as a plain end, resting or on the handed next), the player
  asks `RemotePlayback.dropCached` before anything else (after the local-copy
  case). True means the copy in the stream cache is to blame: its file failed a
  read, or it was played from an earlier copy (whole, or resumed from a part)
  and the port recorded nothing. An engine failure with a code of its own is
  not asked about.
  The copy is dropped and the same entry loads again from upstream at the
  furthest position, like a failed local copy: no notice, no bad mark, no skip,
  not counted as a cut or a failure. It answers once per copy; the reload, and
  an account that is gone or signed out, take the usual path; so does a plugin
  that was removed. A reload mid song stays one listen. A stored start
  that fails the format check is not the player's case: the route drops it and
  reads upstream within the same open. A next entry of the same URL still
  waiting for the engine is asked for again after a failed open.
- **Ticks after a seek (`_staleAfterSeek`):** ticks far from the target are
  dropped until one comes within 1 s of it; from then on nothing behind the
  target is shown (an output with latency reports the target, then slightly
  less) until a tick passes it, another file loads or 3 s run out. The 3 s
  start again at the first tick near the target (paused seek, slow source).
- **Loading:** `opening` locks seeks (`seekable == false`); `stalled` allows
  seeks. `shown` waits 0.5 s; `SourceSlow` emits once per remote load at 10 s.
  Pausing a published remote load bumps generation, halts keeping audio focus,
  forces reload on Play, and keeps any open listen attached. Stop or queue
  end releases that focus. Stop followed by Play reloads from zero even
  when both commands arrive in the same burst.
- **Repeat:** `RepeatMode` (`off`/`all`/`one`/`allShuffled`) + counted repeat
  `0..99`. Never uses `loop-file`; loops hand current as `next` with a new
  handoff. Each counted loop uses one play even when the engine reloads
  the entry without a gapless handoff. A repeat count belongs to the entry it
  was set on: restore and same-entry loops keep it, and running out naturally
  raises no notice. Any change of the current entry drops the count (persisting
  `0`): user navigation (Next, Previous, picking another row), queue replace,
  removing the current entry, undo that changes the current entry, and an
  automatic hand-over race emit `RepeatCountDropped` to offer applying the same
  count to the now-current entry; failure, unplayable-skip, cut-short, and
  sleep-stop paths still drop the count but emit no `RepeatCountDropped` so
  their failure or skip notice (and Retry action) stays on screen.
  `cycleRepeat` steps
  `off -> all -> one -> off` (revision-guarded
  undo from `allShuffled`/count). `previousPressed` obeys
  `playback.previous_button`; swipes call `previous()`.
- **Contracts:** a command completes after persistence, never after the
  engine load; a refused or invalid command changes no state. `trackEnds`
  fires only on natural ends (never failures, skips, seeks); a throwing
  `SleepStopPolicy` counts as stop. Manual Next/Previous ignore `one` and the
  count. Sleep fades never write `playback.volume`; an interrupted one is not
  restarted. Local entries never ask the port. Widgets change volume only
  through `volumeControlsProvider`; `volumeViewProvider` never creates the
  player. A user pause before or during an interruption is never undone.
- **Fades, volume, silence pause:** engine volume is always
  `base * sleepGain * playGain` (`base` = 100 when `systemVolume` is true and
  `playback.own_volume` is off, else `playback.volume`). Fade-out caps at
  `timeLeft / speed - 1000 ms` (< 50 ms skips); immediate pauses (unplug,
  focus loss, exit, `sleepPause`, silence) cut fades at once; failed pause
  stays silent and retries. `volumeViewProvider`/`volumeControlsProvider` unify
  Android system volume (`SystemVolumeWriter`) and app volume. `SilencePause`
  settles system audio 600 ms (immediate for own volume); zero/mute pauses
  without fade (`silenceHeld`) and resumes on the same output within
  `playback.resume_after_silence_min` (output change or hidden-return audible
  reading clears hold). The controller sends `PausedForSilence`;
  `PlaybackNoticeListener` shows it with a Settings action
  (`?section=silence`), closes it on Play and drops it while the app is hidden.
- **ReplayGain (`replay_gain_sync.dart`, `mpv_replay_gain.dart`):** sends
  `replaygain-preamp`, `replaygain-clip`, `replaygain` on its **own serial
  queue** after mpv starts. Mode `off` matches `engineDefault` (no mpv calls).
  `ReplayGainMode.auto` checks `isAlbumRun` via `AlbumKeyCache`.
- **Equalizer page (`ui/equalizer/`, `state/equalizer_editor.dart`):**
  `showEqualizer` is the one way in (sound sheet / panel row, Settings ›
  Playback › Audio): a pushed page below the desktop width, a 640 dialog from
  it. A drag or a held compare button is only previewed
  (`equalizerEditorProvider`); release saves once. Closing the page, leaving
  the foreground or a cancelled pointer goes back to the stored setting.
  One gesture at a time across bands, knobs and compare
  (`equalizerDragsProvider`); anything else that writes the equalizer cancels
  it first. A screen reader toggles compare instead of holding it. The wheel
  changes only the focused band or knob.
- **Equalizer (`equalizer.dart`, `equalizer_sync.dart`, `mpv_equalizer.dart`):**
  the ten stored levels are the response wanted at the band centres; the filter
  gains are solved from them (filters overlap, so a gain can pass ±12).
  `equalizerSyncProvider.preview` plays an unsaved drag, once the finger rests
  300 ms (`EqualizerEditor.restTime`): each change of the filter makes a tick.
  The mpv side is one
  `af` value and must stay so, do not split it:
  - **One `lavfi` graph** for all bands. On the Android libmpv two separate
    `lavfi` filters fail and three or more hang playback; desktop mpv does not,
    so local tests cannot catch it.
  - **`format=doublep` first:** the Android build has no `aresample`; without it
    mpv disables the filter and only logs.
  - **Level lowered inside the graph** (a very wide peaking filter, the Android
    build has no `volume` filter). mpv's `volume` applies after the conversion
    to s16, so a boost would already have clipped.
  - **A change replaces `af`**, coalesced to one per 150 ms (about 9 ms of audio
    is lost each time). `af-command` cannot address one band on Android and is
    lost on seek and track change.
  - **Off or all levels 0 -> empty `af`**, a clean path.
- **Headphone correction (`headphones.dart`, `autoeq_source.dart`,
  `headphone_providers.dart`, `ui/equalizer/headphone_page.dart`):** AutoEq's
  `results/INDEX.md` and `<name> FixedBandEQ.txt` from
  `raw.githubusercontent.com` (the only host this calls), through
  `HttpFetcher` (https, public addresses, generic User-Agent; 4 MB and 8 KB).
  Both files are untrusted: paths that could leave `results/` and lines over
  1,000 characters are skipped, shown names are stripped of control and format
  characters, the numbers must be exactly the ten filters. Entries alike in
  name, kind and source also show what they were measured on. The list is kept in memory only. A
  level is the response of the file's filter gains at the band centre (its
  `Preamp` is ignored). The pick is the one preset whose id starts with
  `headphone:`, first in the list; it takes the headphone's name, which the
  40-character and no-repeat rules do not apply to. Only the latest pick is
  applied, and none once the page is closed or the search is typed in again. The MIT license is registered at
  startup (`registerAutoEqLicense`).
- **Sleep timer (`sleep_timer_provider.dart`):** session-only, gated on
  `playerCreatedProvider`. Modes: `minutes` (1..720, wall clock + `onResume`,
  10 s `fadeOutForSleep`; `startAt` runs it to a clock time, up to 12 h ahead,
  with the deadline exactly there; `nextClockTime` in `domain/` turns hour and
  minute into that moment), `tracks` (1..20), `endOfTrack`, `endOfAlbum`
  (`albumRunFrom` + `AlbumKeyCache`), `endOfQueue`. Every expiry calls
  `mediaSessionBridgeProvider.cancelPendingResume()`. Estimates: `sleep_estimates.dart`.
- **AI tools:** `removeEntriesForTool` keeps undo; `playTracksForTool` keeps
  the current shuffle mode and returns prior queue snapshot.

## Session lifecycle, listens, and flush hooks

- **Restore (`session_restore.dart`):** first chain task; restores queue,
  volume, speed, `song_speeds`, shuffle, repeat, and count (ignored in `one`).
  Missing current -> index 0 at 0 ms; position >= `duration_ms - 1 s` -> 0.
  Starts **paused and frozen** (never writes settings or skips unplayable rows
  until load or user action; remote current makes 0 engine loads until Play).
- **Position saves (`position_saver.dart`):** immediate on pause/seek/track
  change/stop, and every 15 s of playing progress (tick-driven). Removing
  the current entry saves zero immediately, and undo restores the saved
  position when it restores that entry as current (including before the
  removal drain); both route through `PositionSaver.writeNow` so the 15 s
  checkpoint baseline moves with them.
- **Listens (`listen_accumulator.dart`, `listen_recorder.dart`):** one per full
  `EngineToken`. Counts forward speed-aware song time when duration > 30 s and
  heard >= earlier of `afterMs` and `percent` (`playback.listen_rule`). Writes
  `play_log` via `PlayLogWriter` (own `SerialChain`, updates every 10 s, pause,
  load change, flush). `playback.history_enabled` off stops new inserts only.
  `listenRecorderProvider` (keepAlive) outlives controller rebuilds;
  `clearHistory` parks the open listen and drops it on `clearTouches`.
- **Listens made elsewhere (`outsideListensProvider`, `listen_recorder_outside.dart`):**
  an extension records a listen with its own start time. Same rule and history
  switch, length from the database, and it never touches the open listen. It
  runs on the recorder's chain. Every clear remembers its range for 7 days
  (`playback.cleared_ranges`, flushed at once) and a start inside one is
  refused, as is a start older than those 7 days, so a late listen cannot bring
  deleted history back.
- **Dispose bound (`player_controller.dart`):** `dispose()` waits up to 5 s
  (`_disposeBound`) for the command chain to drain. On timeout the controller
  becomes abandoned: persistence freezes (`restoring = true`), queued and
  in-flight commands fail with `StateError`, and late continuations touch no
  settings, engine, notices, or published state while engine and stream
  cleanup proceeds immediately.
- **Hooks (`now_playing_registration.dart`, `playback_flush.dart`):**
  `addBeforeExitHook(pausePlaybackOnExitHook)` pauses immediately;
  `addFlushHook(playbackFlushHook)` is a no-op if controller does not exist
  (never waits on chain), flushing position, `SettingsStore`, listens, and
  `savedQueueRecorderProvider.idle` (<= 2 s) — see
  [ARCHITECTURE.md#flush-and-exit](../ARCHITECTURE.md#flush-and-exit);
  `addStartupHook` runs `initAndroidMediaSession()` (3 s timeout, Android/iOS).

## Spectrum (bars that move with the music)

`spectrumProvider` gives the playing track's `Spectrum`: 30 third-octave bands
(three around each band of a 10-band equalizer), 30 frames per second, one byte
per value (-96..0 dBFS). `Spectrum.levelsAt(position)` interpolates between
frames. It is the file as recorded: a drawer adds the equalizer response
itself. It comes from a decode of its own (`hilody_media::spectrum`, sharing
the waveform's packet loop) on its own pool, so it never makes a waveform wait,
and it runs only while something watches. A track change or the last watcher
going away cancels the job. The last two tracks stay in memory, keyed by path,
size and mtime; nothing is written to disk. Remote streams, files over 60
minutes, formats that are not decoded and any failure give no spectrum and no
message.

**Bars on the equalizer page** (`ui/equalizer/equalizer_spectrum_bars.dart`):
30 bars behind the curve. A bar's height is the level plus the equalizer
response at the band centre (not while the original is heard or the equalizer is
off) plus 3 dB per octave for the eye, -42..6 dB over the plot
(`spectrumBarHeight`). It rises at once and falls by time, not by frame
(`spectrumBarFall`). Between two position reports the clock runs on at the
playback speed, one second at most. The ticker runs only while playing and while
the bars still fall; `TickerMode` mutes it under another route. With reduced
motion nothing is drawn and `spectrumProvider` is not read.

## Media controls and audio session

`mediaControlsProvider` selects `MprisMediaControls` (Linux),
`AndroidMediaControls` (Android/iOS), or `NoopMediaControls` (other /
`FLUTTER_TEST=true`).

- **Bridge (`media_session_bridge.dart`):** also `playbackFocusProvider` (2 s
  timeout -> `FocusDenied`). Listens to plain controller streams, coalesces
  updates (150 ms), diffs snapshots, and publishes `file://` art only (local
  full cover or `RemoteArtTracker` cached 1024 px file). `MediaControlsState.loading` tracks `PlaybackLoading.shown`;
  `canSeek` is false while `opening`.
- **Repeat mapping:** `one`/count -> `track`, `all`/`allShuffled` -> `playlist`,
  `off` -> `none`. Incoming values equal to published are no-ops so clients
  cannot clobber `allShuffled` or clear counts.
- **Linux MPRIS (`lib/src/platform/data/media_controls/mpris/`):** claims
  `org.mpris.MediaPlayer2.hilody` (`.instance<pid>`, `_1.._5`) with `doNotQueue`
  (3 s timeout). `Position` has `EmitsChangedSignal=false` (never in
  `PropertiesChanged`). `Rate = 0` pauses; non-zero clamps to `MediaRate`
  (`0.5..2.0`). Loading keeps `Playing` and emits `Seeked` at start/end.
- **Android/iOS (`lib/src/platform/data/media_controls/android_*.dart`):**
  `initAndroidMediaSession()` runs `AudioService.init` once per process with
  monochrome `drawable/ic_stat_hilody` (coloured icons render grey), channel
  `io.github.hilody.hilody.playback`, and `androidStopForegroundOnPause: false`
  (Android 12+ refuses background restart on call end or silence-resume). While
  loading, Android sends `ready`, `playing: true`, **speed 0**
  (`stillClockWhileLoading: true`) to freeze the clock without hiding Pause
  (never `buffering`; never speed 0 on iOS). Noisy/interruption events emit
  `Pause(immediate: true)`. A user pause or unplugging headphones before or
  during a call cancels automatic resume when the call ends. `CommandBuffer` holds
  pre-attach commands 10 s.

## Settings keys

All keys in `lib/src/playback/domain/playback_settings.dart` (see
[seek-bar.md#settings-keys](seek-bar.md#settings-keys) for `seek_bar_*`).
Queue/shuffle/repeat/volume/own-volume/speed are written by `PlayerController`;
preferences from `playback.previous_button` down by `PlaybackSettingsPage`.

| Key | Setting | Default / rules |
|---|---|---|
| `playback.queue.current_entry` | `currentEntrySetting` | `null` (`queue_entries.id`) |
| `playback.queue.play_next_run` | `playNextRunSetting` | `[]` (contiguous play-next ids) |
| `playback.position_ms` | `positionMsSetting` | `0` (negative -> `0`) |
| `playback.shuffle` | `shuffleSetting` | `false` |
| `playback.repeat` | `repeatSetting` | `off` (`off`/`all`/`one`/`allShuffled`) |
| `playback.repeat_count` | `repeatCountSetting` | `0` (`0..99`, `maxRepeatTimes`) |
| `playback.context` | `contextSetting` | `null` (`{kind, ref, label}`, unknown -> `queue`) |
| `playback.volume` | `volumeSetting` | `100` (`0..100`) |
| `playback.volume_before_mute` | `volumeBeforeMuteSetting` | `null` (`1..100`) |
| `playback.own_volume` | `ownVolumeSetting` | `false` (used when `SystemAudio.available`) |
| `playback.speed` | `speedSetting` | `1.0` (`0.5..2.0`, step `0.05`, `PlaybackSpeed`) |
| `playback.previous_button` | `previousButtonSetting` | `alwaysPrevious` \| `restartAfter3s` |
| `playback.listen_rule` | `listenRuleSetting` | `240000` ms / `50` % (`ListenRule.standard`) |
| `playback.cleared_ranges` | `clearedRangesSetting` | `[]` (`[from, to, at]` per history clear, kept 7 days) |
| `playback.history_enabled` | `historyEnabledSetting` | `true` (off stops new `play_log` inserts) |
| `playback.replay_gain_mode` | `replayGainModeSetting` | `off` (`off`/`track`/`album`/`auto`) |
| `playback.replay_gain_preamp_db` | `replayGainPreampSetting` | `0` (`replayGainPreampPresets`, `-6..+6` dB) |
| `playback.replay_gain_prevent_clipping` | `replayGainPreventClippingSetting` | `true` |
| `playback.equalizer` | `equalizerSetting` | off, flat (`{enabled, gains, preset, auto_volume}`; levels ±12, 0.1 dB) |
| `playback.equalizer_presets` | `equalizerPresetsSetting` | `[]` (`{id, name, gains}`; broken entries dropped) |
| `playback.fade_in_ms` | `fadeInMsSetting` | `0` (`fadeLengthPresets`, `0..1000` ms) |
| `playback.fade_out_ms` | `fadeOutMsSetting` | `0` (`fadeLengthPresets`, `0..1000` ms) |
| `playback.pause_at_silence` | `pauseAtSilenceSetting` | `true` |
| `playback.resume_after_silence_min` | `resumeAfterSilenceMinSetting` | `5` (`silenceResumeStops`, `0` never, `-1` always) |
| `playback.stream_cache_mb` | `streamCacheMbSetting` | `1024` (`streamCacheSizesMb`, `0` off; Settings › Data and storage) |
| `playback.preload_next` | `preloadNextSetting` | `true` (next song downloaded ahead on Wi-Fi, see [stream-proxy.md](stream-proxy.md#downloading-ahead)) |

## Common tasks

- **Add a `playback.*` setting:** declare `Setting<T>` in `playback_settings.dart`,
  expose `settingNotifierProvider` in `playback_settings_providers.dart`, read
  in `PlayerController`, add row in `lib/src/screens/settings/ui/playback/`.
- **Plug a `RemotePlayback` backend:** build on `lib/src/playback/data/stream_proxy/`
  ([stream-proxy.md](stream-proxy.md)), extend `RoutedRemotePlayback`/`remoteRefOf`
  (`source-plugin`/`source-cloud`), keep `urlFor` in memory, allow formats in
  `remoteFormats`, bind in `lib/hilody.dart`.
