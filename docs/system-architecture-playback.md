# Playback

> Owner: lane B (playback). The command, now-playing and provider
> declarations below are frozen contracts; the bodies are the player.

## Contents

- Commands and now playing: this file.
- Queue table and its helpers: this file.
- Queue model, persistence, playable resolver, play log writer, settings keys: this file.
- Restore, position saves, listens and the exit flush: this file.
- Media controls (MPRIS, `audio_service`) and audio focus: this file.
- Loading state (opening, stalled, pause while loading, seek lock): this file, section Loading.
- Sleep timer (modes, ranges, policy seam, wall clock): this file, section Sleep timer.
- Waveform (Rust decode, cache, loader, seek bar): this file, section Waveform.
- Remote streams (port, per-file pins and the `on_load` hook, failure classes, restore): this file, sections Playable resolver, Audio engine, Player controller, Restore.
- Android notification icon: `android/app/src/main/res/drawable/ic_stat_hilody.xml` is the monochrome (white) status-bar icon. `AudioServiceConfig.androidNotificationIcon` must be `'drawable/ic_stat_hilody'`; the launcher icon is coloured and shows as a grey square in the status bar.

## Commands

`lib/src/playback/domain/playback_commands.dart`:

```dart
abstract interface class PlaybackCommands {
  Future<bool> playTracks(
    List<TrackId> tracks, {
    int startIndex = 0,
    bool shuffle = false,
    required PlayContext context,
  });
  Future<void> playNext(List<TrackId> tracks);
  Future<void> enqueue(List<TrackId> tracks);
}
```

- `playTracks` replaces the queue with new entries in `tracks` order and starts
  `tracks[startIndex]`. With `shuffle`, the queue is shuffled and the started
  track comes first. Throws `ArgumentError` (no state change) when `tracks` is
  empty or `startIndex` is out of range. It answers `true` when the queue was
  replaced and `false` when the start guard refused the list (below).
- `playNext` inserts new entries right after the current one, keeping their
  order. Consecutive calls queue up behind each other.
- `enqueue` appends new entries at the end.
- With an empty queue, `playNext` and `enqueue` behave like
  `playTracks(tracks, context: queue)`.
- The implementation runs every call, and every media-control command, through
  one serial command queue, in call order.
- Library menus call `playNext` and `enqueue`; a tap calls `playTracks` with the
  visible ids and the index of the tapped row.

### Start guard

Every way to replace the queue ends in `PlayerController.playTracks` (the
library through `playIds`) or `playTracksForTool` (AI tools), so one guard
inside those two commands protects the running queue for every button. It is
injected (`StartGuard`, `playback/data/start_guard.dart`; the controller
imports nothing of plugins) and made in `playback_providers.dart`.

- **When it refuses.** Only when every song of the list is an online row whose
  source is removed or locked. A song that is not online or has no row lets
  the list through, and so does any failure of the guard (logged by type
  only): the player still skips what cannot play.
- **Order inside the command.** (a) `checkStart` reads the rows (`loadStartRows`,
  one light query) in chunks of `trackInfoChunkSize`, the chunk of `startIndex`
  first, and lets the list through at the first song that is not online: a
  normal list costs one chunk and never waits. (b) Only a chunk with nothing
  but online rows asks for the plugin state (`StartSources`) and waits, inside
  one limit (`startGuardWaitProvider`, 2 s), for the plugin rows
  (`remoteSourcesProvider` answers `unknown` until they arrive) and for
  `gate.lockedIds()` of `pluginActionsProvider` (read through `startLockedIdsProvider`, so a screen test can answer it). An error, the limit or a state
  that is still `unknown` lets the list through. (c) A song is blocked when
  `RemoteSources.stateOf` says it is removed (a loaded state without any
  streaming row means removed), or when its install id is in the gate's locked
  ids (removed wins). **The lock never comes from `RemoteSources`**: the gate
  is what the player itself uses (live rows, package folders on disk, Pro
  state, last-used sources), so the guard cannot refuse a source the player
  would play. The rows on screen still read the lock from
  `remoteSourcesProvider`, which follows the plugin activity (the startup
  scan of the package folders, then every later scan and every look of the
  gate itself in Free); a folder lost while the app runs reaches the rows at
  the gate's next look.
- **Reading early.** Building the player also starts `remoteSourcesProvider`
  (its inputs stay live for the life of the container), so the wait for the
  rows is normally zero.
- **A refusal changes nothing**: queue, order, current entry, position, play
  intent, shuffle, repeat, undo token, saved-queue history, play context, open
  listen and a running sleep fade all stay (it does not go through the
  command wrapper that ends the fade and publishes). It emits one
  `TrackSkipped(title of tracks[startIndex], its reason, tracks.length)` and keeps
  its place in the serial chain, so two quick plays keep their order.
  `playTracks` returns `false`; `playTracksForTool` throws `AllTracksUnplayable`
  (the tool reports a failed call without text). A controller closed while the
  guard waits ends the same way, with no notice and nothing replaced.
- `playNext` and `enqueue` are not guarded: they replace nothing.

## Now playing

`lib/src/playback/domain/now_playing.dart`. `NowPlaying` is the snapshot of what
is loaded. Identity is the queue entry: the same track can be queued twice.

| Field | Type | Meaning |
|---|---|---|
| `entryId` | `int?` | `queue_entries.id` of the loaded entry; null when nothing is loaded |
| `trackId` | `TrackId?` | The track of that entry |
| `playing` | `bool` | Playing or paused |
| `index` | `int?` | Zero-based position in the queue |
| `length` | `int` | Queue size |
| `context` | `PlayContext?` | Where playback started (the source line of a saved queue; `ref` only for library items, null for an online page; a named `queue` is an online list or the AI assistant) |

`NowPlaying.none` is the empty state. Position and duration are not part of
the snapshot: they tick, so they live on the player's own provider.

## Providers

`lib/src/playback/state/playback_providers.dart` (declarations are frozen; the
bodies are lane B's):

| Provider | Type | Body |
|---|---|---|
| `playbackCommandsProvider` | `Provider<PlaybackCommands>` | the `PlayerController` |
| `nowPlayingProvider` | `StreamProvider<NowPlaying>` | the controller's replay-1 stream |
| `isCurrentTrackProvider(id)` | `Provider.family<bool, TrackId>`, `isAutoDispose` | reads `nowPlayingProvider` |
| `hasCurrentTrackProvider` | `Provider<bool>` | reads `nowPlayingProvider` |
| `isPlayingProvider` | `Provider<bool>` | reads `nowPlayingProvider` |

Lists and tiles watch only the narrow providers. Watching `nowPlayingProvider`
in a list rebuilds every row on every change.

`trackInfoProvider` (single-item screens only) and `TrackCover` are foundation
contracts; their description is in
[system-architecture-library.md](./system-architecture-library.md).

`TrackInfo.remote` (`media/domain/remote_track_info.dart`: source id, install
id, account, locator, cover link, song link) is set for a `remote` row whose
source is a plugin with a `root` (also after the plugin is removed). It says
which install the row came from, not whether it can play: playback decides
that. `trackInfoFromRow` takes the source (`pluginSource`, required) from one
query on `sources` per chunk, run only when the chunk holds remote rows; the
live watcher does not follow `sources` (`kind`, `root`, `account` never
change). A remote row's `format` is its `codec` only (null until audio info is
stored), never derived from the locator.

## Cover colours (read side)

`lib/src/playback/state/cover_providers.dart`:

- `coverColorsProvider`: `StreamProvider.family<CoverColors?, String>`,
  `isAutoDispose`. Argument is the cover key; the value is null until the
  scanner computed the colours.
- `CoverColors` (`media/domain/cover_colors.dart`): `seed` (ARGB) and `palette`
  (ARGB ints, most dominant first). `coverColorsVersion` is the algorithm version.
- Used for the Now Playing gradient, the queue strip and, through the seed of
  the playing cover, the app theme (next section).

## Playing cover and app theme

- `player_ready.dart`: `playerPhaseProvider` (`notCreated` -> `restoring` ->
  `ready`), with `playerCreatedProvider` and `playerReadyProvider` derived from
  it. It never creates the player: `AppShell`'s post-frame callback creates it
  and calls `attach(player)`, which waits for `settled()` (the restore is the
  first task of the player's chain). Anything that would read the player in a
  widget build goes through these first. `hasCurrentTrackProvider` is false
  until the player is created, so the shells no longer create it while
  building; the restored track shows as soon as the player publishes it.
- `playing_cover_colors.dart`: `playingCoverColorsProvider` is a
  `PlayingCoverColors`: `Pending` (player not ready, or a step still loading),
  `Found(CoverColors)` or `None` (settled, no colours: nothing playing, no
  cover, gray cover, colours not computed). It is one declarative `ref.watch`
  chain: playing track id, `trackInfoProvider(id)`, then the art of the track
  (`TrackArt.of(info)`): its local cover key first (`coverColorsProvider(key)`,
  unchanged), else its plugin cover through
  `remoteCoverColorsProvider((ref: remote, urgent: true))`
  (`media/state/remote_cover_colors_provider.dart`: loading -> `Pending`,
  data(null) -> `None`, data(colours) -> `Found`; no key and no remote ->
  `None`). The request is the one Now Playing's full cover uses, so both share
  one load. Before the first cover answer the result is `Pending`; after a
  temporary miss it is `None`, and when the retry finds the files it goes
  `None` -> `Pending` (colours computing) -> `Found`. The theme ignores
  `Pending`, so it keeps `None`'s look until `Found`.
  A track change drops the old track's subscriptions, and a track info answer
  about another track is ignored, so a late result of a skipped track cannot
  show. Consumers ignore `Pending` (keep the previous colours).
- `app_cover_seed.dart`: `appCoverSeedProvider`, a stored `Setting<int?>`
  (`app.coverSeed`, internal, no UI), read synchronously, so the first frame of
  a launch has the last seed. `HilodyApp` reads colours only from it, through
  `appThemeProvider` (`router/ui/app_theme_provider.dart`, both `ThemeData`
  from the seed, default `hilodySeed` when null). `AppShell` starts
  `ref.listenManual(playingCoverColorsProvider, ..., fireImmediately: true)`
  right after creating the player and closes it in `dispose`; `syncAppCoverSeed`
  stores `Found`'s seed, clears the seed on `None`, does nothing on `Pending`,
  and never writes an equal value. This is also where a later user-chosen seed
  would be decided.
- `MaterialApp.themeAnimationDuration` is zero: the theme switches at once.
  Buttons (icon, filled, text, outlined, elevated, segmented) have `animationDuration` zero in `buildHilodyTheme` (no per-button
  theme lerp), the closed mobile sidebar is not mounted (`MobilePushLayout`),
  and `appThemeProvider` is a family keyed by brightness: `HilodyApp` resolves
  the brightness (theme setting, else platform) and builds only that theme, so a
  cover change makes one `ColorScheme`. One slower frame per cover change
  remains (accepted).
- `buildHilodyTheme` replaces the dark `error` colour (tone 65, chroma 84, same
  hue) when it is within CAM16 distance 7 of `primary`; this also applies to the
  default seed.

## Cover misses (write side)

`coverMissesProvider` (`Provider<CoverMissSink>`): `TrackCover` calls
`report(coverKey)` when a valid key has no file. The sink drops a repeat of the
same key within 60 s, keeps the newest 256 keys while nobody listens, and
exposes them as `misses`. The scanner listens and re-extracts the cover.

`TrackCover(art:)` (`TrackArt`, `media/domain/track_art.dart`): one value for where a picture comes
from. `TrackArt.of(TrackInfo)` carries the local key, the seed and (plugin song) the remote ref;
`TrackArt.local` is for album / folder / artist art that never has a remote; `TrackArt.remote` for a
plugin card; `TrackArt.none` is the placeholder. There is no constructor with an optional remote, so a
surface cannot forget it. A track without a valid `coverKey` that came from a plugin
watches `remoteCoverProvider((ref: art.remote, urgent: size == CoverSize.full))` (`TrackArt` already holds the ref) and
shows the cached `thumb` (256 px) file, or the `full` one for `CoverSize.full`; until then, or on none,
the placeholder. A local cover always wins and the port is not read for it. Call sites that show a
song pass `TrackArt.of(info)` (every track surface: tiles, grid, selection row, song info hero, track
history hero, AI rows, menu header, Now Playing, queue, mini player, player bar). The media-session
(notification) art path works on `RemoteTrackInfo` and applies the same local-wins rule on its own. Fetch, cache and failure rules: [system-architecture-online.md](./system-architecture-online.md) § Covers.

## Queue table

`queue_entries` (`database/tables/playback_tables.dart`):

| Column | Type | Notes |
|---|---|---|
| `id` | INTEGER PK autoincrement | Entry identity; never reused |
| `track_id` | INTEGER | FK to `tracks.id`, `ON DELETE RESTRICT` |
| `sort_key` | TEXT | Fractional key: the order the user sees |
| `shuffle_key` | TEXT, nullable | Order while shuffle is on; NULL when off |
| `added_at` | INTEGER | Epoch ms |

Indexes: `queue_entries_track` on `(track_id)`, `queue_entries_order` on
`(sort_key, id)`, `queue_entries_shuffle` on `(shuffle_key, id)` where
`shuffle_key IS NOT NULL`.

Helpers (`database/queue_store.dart`):

```dart
Future<List<QueueEntryRow>> readQueue(DatabaseConnectionUser db, {required bool shuffled});
Future<void> replaceQueue(DatabaseConnectionUser db, List<int> trackIds, int now,
    {List<int>? shuffleOrder});
```

- `replaceQueue` replaces the whole queue in one transaction, 500 rows per
  insert. An unknown track id fails the foreign key and leaves the old queue
  untouched. `shuffleOrder` is a permutation of the indexes of `trackIds`: `shuffleOrder[k]` is the index in `trackIds` of the track that plays k-th; an
  invalid one throws `ArgumentError` and writes nothing.
- `readQueue(shuffled: true)` orders by `shuffle_key IS NULL, shuffle_key,
  sort_key, id`. A row without a shuffle key sorts after the others, so no row
  is dropped.
- Richer edits (remove, move, undo) are written by `QueueRepository` (see below).

## Queue model (pure domain)

`lib/src/playback/domain/` (plain Dart, no Flutter, no `media_kit`):

| File | Holds |
|---|---|
| `queue_state.dart` | `QueueItem` (entry id, track id, `sortKey`, `shuffleKey`), `QueueState` (`items` in play order, `current` index, `shuffled`, `repeat`, `playNextRun`) |
| `queue_logic.dart` | `insertPlayNext`, `enqueue`, `remove`, `move`, `nextIndex`, `previousIndex`; re-exports the rest |
| `queue_shuffle.dart` | `shuffleUpcoming`, `unshuffle` |
| `queue_cleanup.dart` | `cleanupCounts`, `duplicateEntryIds`, `entriesBefore`, `entriesAfter`, `allButCurrent` |
| `queue_undo.dart`, `undo_token.dart` | `undo`, `UndoToken` |
| `queue_edit.dart` | `QueueEdit`: next state plus the rows to write |
| `queue_keys.dart` | `KeyGen`, `placeKeys` |

- `items` is in play order: `shuffle_key` order while `shuffled`, else `sort_key` order. Every
  function returns a `QueueEdit {next, inserted, removedIds, rekeyed, clearShuffleKeys, undo}`;
  the repository writes exactly that.
- New entries carry a negative provisional `entryId`; `QueueEdit.withRealIds` swaps in the
  table's ids. A restored entry (undo) keeps its positive id.
- **Play next:** new entries go right after the current one and behind the earlier "play next"
  entries (`playNextRun`, a contiguous run). Moving an entry into the run or out of it, removing
  run entries, or changing the current entry recomputes the run as the run entries that still follow
  the current one without a gap. Shuffled: the sort key goes between the key of the entry before
  and the next larger sort key; the shuffle key goes between the neighbours in shuffle order.
- **Enqueue:** keys after the last key of each order.
- **Remove:** the current entry hands over to the next one; the last entry to the previous one;
  the only entry leaves `current` null.
- **Move:** changes only the key of the active order (sort key, or shuffle key while shuffled). A
  played entry moved below the current one becomes upcoming and the reverse.
- **Shuffle:** `shuffleUpcoming` shuffles only the entries after the current one (the play-next
  run included) and turns shuffle on. The first time, played entries and the current one get keys in
  their present order; a reshuffle writes keys for upcoming rows only. `unshuffle` returns to
  `sort_key` order, keeps the current entry and clears every `shuffle_key`.
- **Repeat:** see [Repeat](#repeat). `nextIndex(s, auto, loops)` is the pure rule; `previousIndex`
  returns null at the first entry (the caller seeks to 0), except under plain `all`, where it
  wraps to the last entry (a one-entry queue goes to itself). `allShuffled` does not wrap: the end
  of the previous pass is no meaningful place in a new random order.
- **Reshuffled pass:** `reshufflePass` gives every entry a fresh `shuffle_key` (one transaction, sort
  keys untouched), turns shuffle on, makes the first entry current and never puts the entry that just
  played first (two or more entries; fewer stay as they are).
- **Cleanup:** duplicates keep the first entry of each track in play order; the current entry is
  always kept and stands for its track (every other entry of that track counts as a duplicate).
- **Keys never collide.** `placeKeys` gives entries that sit next to equal or unordered keys fresh
  keys right after the new ones instead of asking the generator for an empty range. `undo` keeps a
  restored key only when no live entry has it in that order (a "play next" in the 4 s window can
  regenerate the same deterministic key); otherwise the row gets a key between its live neighbours.
  Undo also copes with shuffle toggled inside the window.

## Queue persistence (`playback/data/queue_repository.dart`)

`QueueRepository(DatabaseConnectionUser)` is the only writer of `queue_entries` for the player.

- `load(shuffled:)`: wraps `readQueue`.
- `replace(trackIds, now, {shuffleOrder})`: own SQL, not `replaceQueue`. One transaction:
  `DELETE`, then `INSERT … VALUES (…),(…) RETURNING id` per 500 rows. Keys come from one
  `generateNKeysBetween` call per order, ids from `RETURNING` (sorted ascending, because ids of one
  statement ascend in VALUES order), so nothing is read back. Returns the entries in play order.
- `apply(edit, now)`: one transaction: `DELETE … WHERE id IN (…)`, `shuffle_key = NULL` when
  asked, inserts (restored rows with their id, new rows with `RETURNING`), then key updates as
  multi-row statements, 500 per statement:
  `WITH v(id, k) AS (VALUES …) UPDATE queue_entries SET shuffle_key = (SELECT k FROM v WHERE v.id = queue_entries.id) WHERE id IN (SELECT id FROM v)`
  (same for `sort_key`). Returns the edit with real ids. A failure (unknown track: foreign key)
  rolls the whole edit back.
- Both notify `queue_entries` by table name. No `INSERT OR REPLACE`.

## Playable resolver

`domain/playable.dart`: `Playable` is `LocalFile(path, durationMs)`, `RemoteStream(uri, durationMs, origin,
sourceName)` or `Unplayable(reason)`; `UnplayableReason` is `missing | hidden | remote | cue | noMount |
removedSource | unknownTrack | sourceRemoved | proLocked`. `PlayableResolver.resolve(ids)` returns one entry per
distinct id. `RemoteStream.toString` never prints the URI (it holds the proxy token).

`data/playable_resolver.dart` (`LocalPlayableResolver`) joins `tracks`, `sources` and
`source_mounts` (500 ids per query) and decides in this order (`decidePlayable`, pure):

1. no track row: `unknownTrack`;
2. `sources.deleted_at` set: `remote` for tombstoned cloud sources (`webdav`, `subsonic`), else `removedSource`;
3. status `missing`, `hidden`, `remote`: the same reason;
4. locator ending in `#\d+` (the foundation CUE rule): `cue`;
5. source kind not `local`: `remote`;
6. no mount, mount without a root, or mount disabled: `noMount`;
7. else `LocalFile(join(root, locator segments))`. The locator is used byte for byte (no Unicode
   normalisation).

**Remote rows.** Before the local decision, `remoteRefOf` selects live sources for the
`RemotePlayback` port. A plugin row with status `remote` uses `PluginOrigin(sources.root)` and
the row's account. A cloud row (`webdav` or `subsonic`) with status `present` or `remote`
(excluding locators with a `#\d+` CUE suffix and rows marked `scan_error = 'cloud_gone'`,
which resolve to `Unplayable(missing)`) uses `CloudOrigin(sources.uid, kind:)` regardless of
which account is currently viewed in the browser. A deleted source never reaches either port:
local and plugin sources resolve to `Unplayable(removedSource)`, while tombstoned cloud
sources (`webdav` or `subsonic`) resolve to `Unplayable(remote)`. Cloud refs carry the
selected `trackId` in `RemoteTrackRef` so `urlFor` stays in memory without repeating SQL.
The start guard looks up locks only for remote plugin rows.

`loadTrackInfos` reads cloud account identity in each chunk of tracks. `TrackInfo.cloudSourceUid`
and `cloudSourceKind` identify the source independently of the active account in the browser.
`cloudGone` marks a cloud row with `scan_error = 'cloud_gone'`. Plugin rows keep `RemoteTrackInfo`.

**Shared stream proxy.** `data/stream_proxy/` owns the loopback listener, token pre-check,
route registry, range parsing, media sniff, playthrough lifecycle, failure memory and body pump.
`StreamHub` supplies admission, source names and a current `UpstreamOpener`. The opener returns
a bounded pull stream and classifies transport errors. A normal response is read in closed
ranges of up to 8 MiB. An opener that accepts a full GET for a range marks it
`rangeHonoured = false`. The pump consumes one GET across chunk boundaries. A seek reopens
and discards up to 32 MiB; larger skips, or a sequential discard that stalls, hits EOF, or
exhausts its deadline, fail that body with `seek-unsupported` rather than restarting from
byte 0.

`BodyPump` asks `StreamCache` for bytes at the current offset and offers each upstream read
at its starting offset. The default `NoStreamCache` retains nothing. `NetworkWake` and
`ReconnectWait` let every route resume retries on connectivity changes within its existing
deadline. `PausedNeedsConfig` uses the origin to open plugin settings or invoke
`openCloudAccountProvider` (overridden in `lib/hilody.dart` to push the account edit page
`/online/cloud/<kind>/accounts/<uid>`; `openCloudAccountReAddProvider` pushes the prefilled
add-account page for removed sources).

- **Port:** `urlFor(ref)` is an in-memory lookup: it never runs a script, never queries the database and never
  registers the URL. It may wait up to 1.5 s for the first plugin rows snapshot and the proxy's first bind, both
  started when the provider is built. The URL carries the install's generation (`installed_at`). It answers a
  `RemoteStream` of the ref's own origin, or `Unplayable(remote | sourceRemoved | proLocked)`. `openOptionsFor(uri, abandoned:)` resolves the stream, sniffs it
  and re-checks installed, unlocked and install generation at that moment; null means refused, with the failure
  recorded first; it stops its work when `abandoned` completes. `failureOf(uri)` answers from memory. `prepare(uri)`
  warms a next stream (no caller yet; the online implementation does nothing until the prefetch exists). `RemoteOpenOptions(format)` carries only the demuxer format; the engine adds the
  whitelist.
- **Implementation.** `lib/hilody.dart` installs `RoutedRemotePlayback` as `remotePlaybackProvider`.
  The resolver selects a port by origin. Subsequent engine calls use the second path segment
  (`source-plugin` or `source-cloud`). The app binds `pluginRemotePlaybackProvider` to
  `onlineRemotePlaybackProvider` and `cloudRemotePlaybackProvider` to `cloudPlaybackProvider`
  (`CloudRemotePlayback`).
- **Default:** `NoRemotePlayback` (a bare container, or a test) answers `Unplayable(remote)` for every ref, which is
  what `decidePlayable` returns for a remote row. The provider is
  app-lifetime (a plain `Provider`, never `autoDispose`, watches nothing); every reader uses `ref.read`.
- **Isolation:** each `urlFor` call is bounded by 2 s and has its own catch; a throw, a hang or an answer that is not
  its own origin's `RemoteStream` (a local file, another origin) leaves only that entry `Unplayable(remote)`. Other
  rows of the same window are unaffected.
- **Lyrics and waveform:** `RemoteStream` has no local waveform path (the seek bar uses
  its fallback). Plugin streams have no local lyrics (`LocalLyricsRead()`); cloud streams
  resolve file-tier lyrics through `CloudLyrics` (see
  [system-architecture-lyrics.md](./system-architecture-lyrics.md)).

## Play log writer

`data/play_log_writer.dart`: `insertListen(trackId, playedAt, listenedMs, deviceId, context, now)`
returns the row id (ULID `uid`, `skipped = 0`, `updated_at = now`); `updateListened(id, listenedMs, now)`
sets `listened_ms`. Rows are only inserted and updated, never replaced; the triggers keep
`play_stats` in step. Both notify `play_log`.

## Audio engine

`domain/audio_engine.dart` (no media_kit import): `AudioEngine` with `load(current, next?, play, start)`,
`setNext`, `play`, `pause`, `stop`, `seek`, `setVolume`, `setSpeed(speed, next:)` (mpv `speed`, pitch kept), and streams `events`, `position`, `playing`, `sounding`.
Events: `EngineAdvanced`, `EngineLoaded(token, duration)`, `EngineFailed`, `EngineEnded`, `EngineSeeked`.
`EngineToken{entryId, generation, handoff}`: `generation` grows on every `load`, `handoff` on every
`load` and `setNext`, so two loops of one entry (repeat one) carry different tokens.

- **`MediaKitEngine`** (`data/media_kit_engine.dart`): mpv holds only `[current, next]`. The queue
  stays in Dart. Commands run on one internal chain; a failing command does not block the next.
  Property callbacks (`playlist-playing-pos`, `playlist-count`, `duration`, `idle-active`,
  `eof-reached`) trigger a fresh read of mpv (never `player.state.playlist`, which lags) that
  `MpvPlaylistTracker` turns into events.
- **Per-file speed** (`media_kit_engine_speed.dart`). Each `EngineMedia` supplied by the controller carries
  its initial speed. `load` and `setNext` register the current and next speeds by `EngineToken`. An adopted
  pending open takes its speed to the new token unless the caller supplies a newer value. A new load
  replaces the map and stop clears it. `setSpeed` updates the map immediately, even during a remote
  open, then writes mpv's current speed on the engine chain.
  After the remote load checks, the `on_load` hook reads the latest speed by slot token for a pinned
  stream or by path for a local file (plain paths and percent-encoded file URIs). It sets and reads
  back `file-local-options/speed` before the file starts. A failed speed write logs a warning and
  leaves the load decision alone. A refused stream gets no speed write. A seek keeps the file speed.
- **Options** (`mpv_options.dart`): `sub-auto=no`, `gapless-audio=weak`, `cache-on-disk=no`,
  `demuxer=lavf`, `demuxer-lavf-o=protocol_whitelist=file`, `ytdl=no`, `vid=no`, `network-timeout=45` (media_kit's 5 s
  fails a slow first byte; it covers only the GET after `on_load`, which the proxy serves from the chunk it already
  sniffed, never the open wait) and `prefetch-playlist=no` (prefetch would open the next URL before `on_load` could pin
  it: while per-file pins are the barrier it stays off). Read back with a warning: `gapless-audio`, `demuxer`,
  `prefetch-playlist`, `demuxer-lavf-o`, `keep-open` (must be `yes`, media_kit's own) and
  `audio-pitch-correction` (`yes`: a speed other than 1 keeps the pitch through `scaletempo2`; set so a libmpv
  with other defaults shows in the log).
- **keep-open / end of file:** at the end of the last entry mpv pauses with `eof-reached` instead of
  going idle. `Ended` fires once for that entry when nothing is handed after it; the pause flip is
  not a user pause. A `setNext` that arrives after the end of file appends, then `playlist-next`,
  and unpauses mpv directly if the last request was play. media_kit's `play()` is not used there: while its
  `completed` flag is still set it seeks back to the first playlist entry, which would replay the finished
  one. The controller pauses the engine when the queue ends, so a song added later waits, paused.
- **Resume** (`mpv_resume.dart`): the file opens paused as a plain `Media(uri)`, without `start:`. `load` waits (polling, up to 5 s) until mpv reports a duration, then sends one `seek <offset> absolute`, clamped to the duration, before it hands the next entry and honours the play intent. It is not a user seek: no `EngineSeeked`. media_kit keeps a `Media.start` for the life of its playlist and its `on_load` hook re-applies it to every re-appended copy (repeat one) and, after a trim, to the entry that follows, so a `start:` made every loop begin at the resume offset. Commands run on one chain, so a user seek made while the load waits runs after the resume seek and wins.
- **A user seek before the file has loaded** (`mpv_seek_hold.dart`): a remote entry is released to mpv (`loadfile`) well before the file is open (an HLS stream needs its playlist, init and first segment), and mpv rejects a `seek` sent in that window. `seek` reads `duration`: unknown means not loaded, so the position is held (the latest seek wins), `EngineSeeked` is emitted at once, and the seek is sent on the command chain when mpv reports a duration (polled every 50 ms). A seek made after the load replaces a held one; any new load, stop or dispose (`_loadGen`) drops it, and so does a change of mpv's playing entry (the held seek remembers the entry id; if the current file fails and the appended next plays, the seek is not applied to it). It gives up after `seekHoldLimit` (twice `remoteOpenWait`: the proxy's first byte plus a segment demand). A seek while the open still waits for its options is not this: it becomes the start offset of the pending open.
- **`setNext`:** promote first if mpv already moved on, then append with `loadfile <uri> append` (`mpv_append.dart`), the only form valid on every mpv: 0.35 (Android's libmpv) reads the third argument as options and rejects `append -1 start=0`, and from 0.38 it is the index, which rejects `append start=0`. mpv reports a rejected command through its log, never by throwing, so the append is verified: `playlist-count` must grow by exactly one and the new entry id must differ from the current one (the tracker refuses such a next too). Re-read: idle drops the append; the old next is removed only after the new one is in. After each promotion the entries before the playing one are removed, so the playlist holds at most two.
- **Failed append:** logged at WARNING, no next is handed, and the current entry is not failed (it plays fine). A previous next still in mpv is removed so it cannot advance. At the end of the current entry the tracker reports `Ended`, and the controller loads the entry that follows (a non-gapless advance) instead of finishing the queue.
- **mpv log:** `PlayerConfiguration.logLevel` is `warn`; `MpvLogFilter` (`mpv_log_filter.dart`, pure) forwards `error`/`fatal` of any prefix and `warn` only of `cplayer`, `main`, `file`, `media_kit`, at WARNING, at most five distinct lines per second with one "N messages suppressed" line after a busy second. Paths and `file://` URIs are reduced to the file name (the app logger keeps messages out of release output because they may carry paths). The `lavf` line "Edit lists are not correctly supported" (Android ffmpeg, per file) is dropped before the budget. `stream.error` is not listened to: it repeats the log stream. After a failed append, `removeEntriesAfter` clears everything after the playing entry.
- **Tracker rules** (`mpv_playlist_tracker.dart`, pure, driven by `MpvSnapshot`): entries are matched
  by mpv entry id, never by path. Promote only when mpv plays the handed-over id. An entry failed iff
  mpv left it without ever reporting a duration; idle with a next queued fails the current only if
  it never loaded, and the next. A promoted entry re-reports its duration.
- **Remote streams** (`EngineMedia.remote(token, canonicalUrl)`; `EngineMedia.path` holds the URL, `uri` is not
  `Uri.file`d). The remote side lives in `media_kit_engine_remote.dart` (a `part` of the engine), `remote_open_coordinator.dart`,
  `handed_out_urls.dart` and `remote_load_hook.dart`.
  - **Nothing waits in `on_load`.** media_kit awaits its hooks inside its serial event handler and every async
    command waits for a reply event behind that handler, so a wait or a `command` in the hook freezes pause, seek and
    stop (the old app measured it). The options are resolved **before** `loadfile`, outside every command chain.
  - **Pending-open coordinator** (`RemoteOpenCoordinator`, a port of the old `OpenCoordinator`). A remote current
    `load` stops the old file (quick, on the chain), waits a 300 ms grace (a burst of skips asks for the last one only),
    then calls `openOptionsFor(uri, abandoned:)` for up to 46 s (the proxy's 41 s first-byte budget plus 5 s, so the
    proxy's recorded failure wins). Only with options in hand does `loadfile` enter the chain. While it waits, `play`,
    `pause`, `seek` and `setNext` update the pending open and return at once (`EngineSeeked` is emitted for a seek); a
    newer `load`, `stop` or `dispose` abandons it **at the call**, never when the chain gets to it. A remote next is
    resolved at hand-over (no grace) and appended once its options arrive (not ready by the end of the current entry:
    mpv has no next, the controller loads the entry itself and adopts that resolve). A later load of the same URL
    adopts a fresh pending resolve; a failure or a timeout is reused only for 10 s. Timers are cancellable `Timer`s.
  - **Raw `loadfile`:** a remote current is loaded with `loadfile <url> replace` (paused, then an unpause), never
    `Player.open`, which would leave the URL, with its token, in a temporary playlist file for seconds. media_kit's own
    `current` list then goes stale (harmless: only `open` ever reloads from it), and `play` unpauses mpv directly.
    The URL is the canonical `Uri.parse(u).toString()` for both mpv and the slot (media_kit re-serialises network URIs).
  - **Per-load slots** (`HandedOutSlots`, `LoadSlot(token, url, options, start, abandoned)`): one per remote load mpv
    holds (at most current + next), consumed once, first unconsumed slot whose URL equals mpv's `path`. They are keyed
    by load, not by URL, because repeat one and the same track queued twice share a URL. `replace` and `stop` clear
    them; a promoted entry drops the slots of earlier loads; clearing completes their `abandoned` signals. Once a next is slotted the slot owns its abandon signal (the coordinator lets go of it), so a later `setNext`, `begin` or `beginNext` cannot abandon the track that is playing.
  - **The hook** (`runRemoteLoadHook`, pure over `MpvProperties`; registered on media_kit's `on_load` after the
    player is created) only reads and sets properties:
    1. read `path`; a **positive local match** (non-empty, starts with `/` and parses with scheme `''`, or starts with
       `file://`) returns at once, nothing set. An empty or unreadable path is **not** local (media_kit's
       `getProperty` returns `""` on error);
    2. take the slot for `path`; none means refuse;
    3. the format must be in `remoteFormats(path)` — `mp3`, `mov`, `matroska` for
       `source-plugin` (unchanged), or `mp3`, `mov`, `flac`, `ogg`, `wav`, `aiff`, `ape`,
       `wv`, `dsf`, `aac` for `source-cloud` — else refuse with code `options-not-applied`;
    4. set `file-local-options/demuxer-lavf-format`, `file-local-options/demuxer-lavf-o=protocol_whitelist=[none]`
       and, for a resume offset, `file-local-options/start`;
       (mp3 only: `protocol_whitelist=[none],usetoc=1`, so ffmpeg seeks by the Xing/Info TOC instead of reading up to the target; no TOC = normal seek);
    5. **read both pins back** (mpv returns its own bracket-free form: `protocol_whitelist=none[,usetoc=1]`); a wrong or missing whitelist, an extra item or a throw
       refuses with `options-not-applied`; a missing `usetoc=1` only logs a warning (slow seeks, not security);
    6. **refuse** by setting the plain property `stream-open-filename=hilody-refused://` and reading it back: mpv opens
       nothing, the entry fails with **no request** and mpv goes on to the next entry. If the read-back fails the hook
       logs a warning and completes the slot's `abandoned` (the proxy then refuses its GET). The hook never sends a
       command (`stop` from the hook wipes a queued `replace` and deadlocks under media_kit).
    7. **cap the demuxer cache** (Android only, via the engine's `remoteCache`; local files and desktop keep media_kit's 32 MiB + 32 MiB): `file-local-options/demuxer-max-bytes` 16 MiB and `demuxer-max-back-bytes` 4 MiB, read back numerically; a failure only logs a warning and never refuses.
    Result `HookOutcome`: `local | pinned | refused`. Unpinned play never happens: every doubt refuses.
  - **Codes:** a refused entry's `EngineFailed.code` is `options-not-applied`; an open that timed out is
    `options-timeout`; a port that returned null gives `EngineFailed` without a code (the controller reads
    `failureOf`). Codes are keyed by `EngineToken`, consumed once and cleared on reset; one helper attaches them for
    both the poll path and the event path.
  - **Read-back list** of a remote load, at hook time: `file-local-options/demuxer-lavf-format` (`mp3`),
    `file-local-options/demuxer-lavf-o` (`protocol_whitelist=none,usetoc=1` for mp3), `file-local-options/start` (`2` for a 2 s resume;
    `none` when unset, as read on Linux mpv 0.41), `stream-open-filename` (the URL, or `hilody-refused://` when refused). A local entry reads
    `''` for the format and `protocol_whitelist=file` for the options.
  - **Log redaction:** `redactProxyToken` (first step of `scrubPaths`) replaces everything after `host:port` of any
    loopback `http(s)` URL by `/<redacted>`, so neither the proxy token nor a query secret reaches a log line.
  - **Init watchdog:** a warning when player init has not finished after 10 s and one `info` with the total when it
    took longer; `dispose` bounds each wait (unobserve, subscriptions, the command chain, the player) at 5 s, and skips
    `unobserveProperty` when init never finished, so a hung init cannot wedge teardown.
- **Test engines:** `SilentAudioEngine` (no native library, synthetic 180 s duration, ticks only
  while playing, the position moving tick x speed) is the default under `flutter test` (`FLUTTER_TEST=true`) through
  `audioEngineFactoryProvider`. `test/playback/support/fake_audio_engine.dart` is the scripted one;
  `fake_remote_playback.dart` and `fake_mpv_console.dart` (which models media_kit's real contract: `set` never throws,
  `get` returns `""` on error) serve the remote unit tests.
  The libmpv smoke test runs only with `HILODY_MPV_SMOKE=1` (`ao=null`). Its `remote loopback` group runs
  `MediaKitEngine` against an in-test `shelf` server on `127.0.0.1` (token path, `audio/mpeg`, Range, request counts,
  a held first byte) and a test port: pin and read-back, local entries untouched, refusal with 0 requests and the next
  entry playing, a never-handed-out URL refused, commands under 1 s while an open waits, a 10 s first byte, no token in
  logs or temp files, and mpv's cache numbers. `integration_test/remote_playback_seam_test.dart` drives the same seam
  through the real app (fake port, seeded plugin rows) on Linux and on the phone.

## Player controller

`state/player_controller.dart` implements `PlaybackCommands` and adds transport (`play`, `pause`,
`playPause`, `stop`, `next`, `previous`, `previousPressed`, `playEntry`, `seek`, `seekRelative`, `setVolume`,
`setOwnVolume`, `setSpeed`, `changeSpeedBy`, `setShuffle`, `reshuffleUpcoming`, `setRepeat`, `setRepeatTimes`) and queue edits (`remove`,
`cleanup`, `undo`, `move`) and `clearQueue`.

- **Clear queue:** `clearQueue` empties `queue_entries` in one transaction (a database error leaves
  memory untouched), keeps shuffle and repeat, drops the context, stops playback and resets the
  saved position, so nothing is restored on the next start. No undo. It emits the old queue on
  `queueReplaced`; an empty queue does nothing.
- **Replaced queue event:** `queueReplaced` (`ReplacedQueue`: `tracks` in play order, `userOrder` in
  `sort_key` order, `context`, `next` = the tracks of the replacing `playTracks`, null for a clear;
  `isClear`) fires inside the command chain after the queue write succeeded, only when the old queue
  had tracks. So the first play, `playNext` / `enqueue` (on an empty or a filled queue), a database
  error and the session restore emit nothing. `playTracks` over a filled queue and `clearQueue` emit.
- **Saved queue recorder** (`saved_queue_recorder.dart`, own provider `savedQueueRecorderProvider` in
  `saved_queue_recorder_provider.dart`, like `listenRecorderProvider`): `playerControllerProvider`
  subscribes it to `queueReplaced`; on dispose the subscription is cancelled before
  `controller.dispose`, while the recorder is stopped by its own provider (a rebuilt player keeps saving). A replace whose `next` equals the old queue in user order is skipped;
  every other event queues a write through `SavedQueueWriter` (`playback/data/saved_queue_writer.dart`, like `PlayLogWriter`: it turns the `PlayContext` into plain strings and calls `recordSavedQueue`) on a tail chain, so writes run in event
  order after the command returned. A failed write is only logged (`playback.saved_queue`, warning with
  stack): history never breaks playback. After `dispose` no new write starts (one already running finishes); `idle` completes when
  the queued writes ended.

- **One chain** (`foundation/async/serial_chain.dart`): UI commands, media-control commands and engine events run in
  call order. Debug builds assert on a call to the chain from code running in a still-running task's zone (awaited or not); callbacks that fire after their task ended are fine. After the last
  queued task the chain runs the reconcile once, so ten taps on Next give one `load`.
- **Completion:** a command's future completes after validation and persistence, never after the
  engine load. Validation errors (`ArgumentError`, `RangeError`) leave the state untouched. Memory
  changes only after the database accepted the edit. `playNext([])` and `enqueue([])` do nothing;
  on an empty queue they behave like `playTracks(context: queue)`.
- **Reconcile:** resolve the current entry (unplayable entries are skipped forward, one
  `TrackSkipped` notice per run; not while `restoring`), then `load(current, next)` when the entry
  changed or a reload is forced, else `setNext` when the wanted next differs from `_handedNext`, then
  play or pause to match the intent. Entries are resolved in windows of 50 (one query), so skipping
  many dead entries costs a few lookups. The next entry is the following one (the same entry under
  repeat one or while a counted repeat has plays left, the first one under repeat all, none at the end of a reshuffled pass); unplayable or failed entries after the current are
  passed over (looking at most 50 ahead), and the skip is announced when the engine arrives. `seek`,
  `setVolume`, `setSpeed` and `changeSpeedBy` do not trigger a reconcile.
- **Position:** a load starts at `_startAt`, set by commands (a jump, an undo, a restore), never at the
  live position. Ticks are ignored while a reload is pending and until the new token reports it
  opened, so an old file's tick cannot become the next start.
- **Tokens:** `_generation` and `_handoff` are the controller's counters; `_loaded` is the token the
  engine plays, `_handedNext` the last next given to the engine. Events of another generation are
  dropped. When mpv cannot open the handed next, `_makeHandedNextCurrent` forgets the hand-off, makes that
  entry current and drops the remote stream URIs of the forgotten tokens, as `_halt` does. `Advanced(t)`
  means the current entry C finished. It is accepted when `t` is the handed next, or the entry that now
  follows C. Otherwise the entry after C in the queue as it is now loads at position 0 (a next that was
  replaced or removed meanwhile). C is never played again. A pending reload (a jump, a removal of C) wins
  over the event.
- **Failures:** `Failed` posts `TrackFailed`. A failed current entry moves on to the next one. A failed
  next means mpv is empty: the failed entry becomes current, is skipped, and the one after it loads, so
  playback continues. After one failure per queue entry in a row the intent becomes stopped. A user
  action resets the counter. `Ended` with repeat off pauses the engine and the intent at the end of the
  last entry (the entry stays current; Play starts it over; an entry added later waits paused). A seek
  back from the end makes a second `Ended` possible.
- **Remote entries** (`player_controller_remote.dart`, a `part` of the controller; every branch is gated on
  `RemoteStream` or a remote token, so local playback follows the code above unchanged). The controller holds the port
  (`remotePlaybackProvider`, read once), `_blocks` (per origin) and `_offline`.
  - **Failure classes** (`RemoteFailureKind` to `RemoteFailureClass`), from `failureOf(uri)` (bounded by 2 s):

    | Kind | Class | What happens |
    |---|---|---|
    | `track` | track | `TrackFailed`, skip to the next entry (today's path) |
    | `sourceRemoved`, `proLocked` | track | no `TrackFailed`: the entry is re-resolved once, the skip loop groups it into one `TrackSkipped` notice ("plugin đã gỡ" / "cần Pro"); still a `RemoteStream` means the track path |
    | `authRequired`, `needsConfig` | source | pause on the first one: `PausedNeedsConfig` (opens the plugin page) |
    | `rateLimited` | source | pause until the wall-clock end (`PausedRateLimited`, countdown); the end is the port's `until`, capped by its `pauseLength`; without `until`, 60 s |
    | `busy` | source | `PausedSourceBusy` with Retry |
    | `offline` | network | `PausedOffline` with Retry, blocks every remote entry |

    Order of classification (`_onRemoteFailed`): the port's record, else code `options-timeout` as `busy`, else code
    `options-not-applied` or no record as a track failure.
  - **Cut rule** (`player_controller_cut.dart`): an opened remote entry that ends early is a cut, not a natural end.
    Checked on `EngineAdvanced` away from it, on `EngineEnded`, and when mpv goes idle and the handed next fails
    (the current is checked first). The controller asks `failureOf(uri)` (2 s); a record counts as a cut when the
    furthest position reached since load / seek / advance (`_furthest`, ticks are ignored during the check) is short of
    the duration by more than max(5 s, 1 %), or the duration is unknown. A cut writes no `TrackEnd`, uses no sleep
    stop and no repeat count. Track class: when mpv already moved to the entry that follows, that advance is kept
    (`_promote(natural: false)`), the cut entry is marked bad and `TrackFailed` shows; otherwise the generation is
    bumped and the entry is skipped. Source / network class: paused at `_furthest` (saved at once), one notice with
    Retry, which reopens there. Three track-class cuts of one install in a row (`_cutsInRow`, reset by a natural end or
    a user jump) pause as busy. `EngineEnded` is ignored while a reload is decided, so a late end after a cut does not
    count (also once the queue ended). Local entries never ask the port.
  - **Stall check** (`player_controller_stall.dart`): after a dead cut mpv may neither re-request nor advance, and an
    idle mpv with no next emits nothing. A 1 s ticker (`stallTicker`, made in the home zone, cancelled in `dispose`)
    runs from `EngineLoaded` of a remote entry and on every play / resume while the entry is opened and playing. The
    progress clock (monotonic, `monotonicMs`) is reset on load, seek, play / resume, advance and jump; a tick past the
    furthest progress moves it. After 5 s without progress one chain task asks `failureOf`: a record short of the end
    goes through the cut rule; a record within the margin of the end is a natural end (the generation is bumped so the
    late `EngineEnded` is dropped); no record asks again 5 s later, and after 50 s without progress it pauses as source
    busy at the furthest position (saved). The task re-checks token, generation and activity first, so a user move queued
    before it wins; a pending flag keeps one task at a time.
  - **Jump check** (`player_controller_cut.dart`, `_jumpedAhead` / `_checkJump`): when a seek of a remote entry cannot be
    opened (the proxy cut the request after its silence budget), ffmpeg can fall back to its old connection and mpv
    plays on where it had read, far past the target. The target of the last seek (`_unheardSeek`, with its file) stays
    armed until a tick lies 2 s or more past it (real play) or the file changes. A tick more than 5 s past it, before
    that, makes one chain task ask `failureOf` (ticks held while the port is asked). A record: the position is set back
    to the target and the cut rule runs (network / source class pause there with the notice, a track class skips the
    entry, as the cut rule does). No record: the position is accepted. A newer seek (`_seekSerial`) or another file
    drops the check. Clear rule of a record: it goes when a body sends past the cut point and upstream has answered a request
    that body began after the cut (`Playthrough.cuts`; HLS: a segment fetched after the cut, not one read ahead before
    it), so an old connection sending buffered bytes never erases it, but one that really fetches again does. Ticks are
    held (`_jumpPending`) from the jump until the check ends. Local entries never arm it.
  - **Start lost** (same file): the ticker also runs while the current entry is remote and the engine should play, opened
    or not (it starts at a load and at a promote, so a file whose kept window was dropped gets it too). Each tick asks
    `RemotePlayback.startLost(uri)`, in memory: "this stream got no byte from upstream and could not reach the network for
    3 s" (`system-architecture-online.md` § Start lost). Only a yes opens a chain task (`_lostPending`), which checks token,
    generation and activity, asks again, puts the position back to `_startAt` (0:00 after a change) and calls `_pauseAt`
    with the offline failure: one `PausedOffline`, intent paused, the local song behind never becomes current. It does not
    wait for the kept window to play out and does not use the 5 s record rule, which stays as it is. A user move queued
    before it wins.
  - **Open rule:** a remote current is loaded only while the intent is `playing` and its install is not blocked
    (`_holdRemote`). A held entry stays current, nothing is loaded or resolved by the engine, and its row duration is
    shown (`_heldDuration`). A new remote next is handed over only while playing and not blocked; one already handed
    over stays handed across a pause (its resolve is not thrown away, the resume starts no new run); the paused drain
    never reopens a failed entry.
  - **Block rule:** a blocked entry is never loaded and never skipped, whatever the intent. Reaching one (a natural
    advance or a jump) sets the intent to paused, halts the engine and keeps the entry.
  - **Notice rule:** the pause notice shows when the block takes the intent from playing to paused (an automatic
    advance included), or when the pair (block episode, entry) differs from the last one noticed; a paused drain on the
    same entry says nothing.
  - **`_pauseAt`:** `_generation++` and `_forceReload = true` **before** `_halt()`, so the rest of that load's events
    (a failed + advanced pair arrives in one snapshot) cannot make the next entry current; it jumps to the failed entry
    if mpv had advanced, sets the intent to paused and posts one notice. Nothing is marked bad or skipped.
  - **Bound:** three track-level failures in a row from one install with no `EngineLoaded` between (`_trackFails`)
    turn into a `busy` pause, so a plugin that fails every track does not spend a run per queue entry. The local bound
    (`_failuresInRow >= queue length`) stays for local files.
  - **Lifting:** an explicit user command that moves or starts playback (play, `playPause`, next, previous,
    `previousPressed`, `playEntry`, a new queue, Retry) lifts offline, busy and needs-config blocks; one try follows. A
    rate limit ends only by the wall clock (a user command during it shows the notice again without a load). The
    controller keeps the end as a wall-clock time (`untilMs`), so a sleeping phone does not stretch the pause; a
    backwards clock jump moves the end back by the jump seen, and the remaining time never exceeds the announced length.
    The snack bar's countdown display reads the wall clock too (`showCountdownSnackBar` in `hilody_ui`, `now` defaults to `DateTime.now`).
  - **Retry** (`_retry`) is a `play()` on the chain; after `dispose` it returns and a closed chain's error is caught.
  - **Notices:** `TrackSkipped(title, sourceRemoved | proLocked, n)` has its own one and "and n more" texts
    (`playbackNoticeSkippedRemoved{,Many}`, `playbackNoticeSkippedLocked{,Many}`) in `playback_notice_listener.dart`.
- **Stop policy and `TrackEnd`:** `domain/sleep_stop_policy.dart` holds `SleepStopPolicy`
  (`stopsAfterCurrent(queue, repeatTimes)`, `trackEnded()`) and the `TrackEnd` value. The owner installs a
  policy with `setSleepStopPolicy` (null removes it) and calls `sleepPolicyChanged` when its answer may
  have changed; both are chain commands (dirty, then reconcile) and do nothing after `dispose`. The
  answer is read synchronously in `_nextCandidate`, with the queue as it is at that moment: while it says
  stop, no next is handed over (a queue edit, repeat or shuffle change in the same burst cannot leave a
  stale next). A policy that throws counts as stop. Stopping: at `Ended` the next entry loads paused at 0
  (repeat one: the same entry; repeat all: the first; reshuffled: the new pass, saved, shuffle on; no next:
  the usual queue end); in an `Advanced` race the engine already started the next entry, so the
  controller follows it, pauses and seeks to 0, and a counted repeat is dropped, not decremented. A stop
  consumes the policy; `clearQueue` drops it; `playTracks`, `stop` and edits keep it. `trackEnded()` runs
  inside the chain, before the reconcile, for every natural end that is not a stop.
- **`trackEnds`** (`Stream<TrackEnd>`, async broadcast, closed on dispose): one event per entry the
  engine finished by itself (accepted or replaced advance, a loop, `Ended` with or without a next;
  `queueEnded` when nothing followed; `sleepStop` when the policy stopped it), emitted after the
  handler's publish. Never for failures, next, previous, jumps, seeks or plays.
- **Volume factors** (`_outVolume`, `player_controller_play_fade.dart`): every engine volume call sends
  `_baseVolume * _gain * _playGain` from this one getter (`_applyVolume`, the sleep step, the restore, a new
  engine, the play / pause ramp); no site computes its own level and none writes `volumeSetting`.
  `_baseVolume` is 100 when the constructor flag `systemVolume` is set (a platform with a system volume;
  `playerControllerProvider` passes `SystemAudio.available`, so Android plays at engine level 100) and the own-volume setting is off, else `_volume`. `setOwnVolume(bool)` switches it
  and writes `playback.own_volume`; `_volume` is never changed by the switch, so the own level is
  remembered. `_gain` is the sleep fade, `_playGain` the play / pause fade.
- **Play / pause fade** (`player_controller_play_fade.dart`): settings `playback.fade_in_ms` and
  `playback.fade_out_ms`, each Off (0, default), 100, 200, 300, 500 or 1000 ms. One state `_playFade`
  (`off`, `armed`, `waiting`, `fadingIn`, `fadingOut`) and `_playGain` (1 except in `waiting` 0, `fadingIn`,
  `fadingOut`). Ramp ticks (25 ms) come from the same injected periodic factory as the sleep fade, made in
  the home zone; each tick queues at most one chain step that computes the level from the monotonic clock
  and drops itself when its generation (`_playGen`) is stale. With both settings Off the engine calls are
  the old ones.
  - **Pause.** The intent flips at once. The reconcile's pause branch decides: a remote load whose loading
    state is published is stopped as before (no ramp); any other silence (`!_loadedOk || !_sounding`: a file
    opening, the first 0.5 s) gets `engine.pause()` at once, then the level back; an open, sounding song
    with a fade-out set ramps down instead (`_enginePlaying` stays true until the end, then `pause`, gain 1,
    level sent, position saved and emitted on `seeks`). Length = setting x current gain, at most `time left / speed - 1000 ms`
    of clock time (mpv moves on to the next entry some 300 to 380 ms of clock time before the audible end on desktop and up to 650 ms on Android, counted from the app's own position;
    the rest of the 1000 ms is headroom for a ramp step and a slower output, not measured on Bluetooth, so
    the ramp must be over by then); under 50 ms is a plain pause. A ramp that runs makes later reconciles (enqueue,
    reorder) do nothing there. A sleep fade's level is taken over by the ramp, so the level only goes down.
    A step that finds `_sounding` false ends the ramp at once. The stall watch (`_watchActive`,
    `_stallActive`) is off while `fadingOut`; turning around starts it again.
  - **Play.** `_startPlaying` arms the fade-in when the intent was not playing before the call, also when it was stopped after the queue ended (Play, `playPause`, Retry; not
    `playTracks`, `playEntry`, Next, Previous). The reconcile sends level 0 first, forgets the sound
    (`_sounding = false`, so the next report or forward position tick counts as proof even when the
    engine says nothing on a quick pause and play), starts the **fallback timer** (2 s, from the constructor's
    `oneShot`) and calls `engine.play()` or loads (`waiting`). The ramp starts from `_setSounding(true)`,
    with the time of the event. Fallback: an open file the engine plays ramps; a file still opening waits
    again, up to 10 s in total, then the level comes back without a ramp. A reconcile that finds the engine
    already playing the entry disarms `armed` only. Play during `fadingOut` turns the ramp around over the
    matching share of the time, with no engine call and no focus request.
  - **Settle** (`_settlePlayFade`) is the only way out: it pauses the engine when a fade-out waited for its
    pause, cancels the ramp and fallback timers, sets gain 1 and sends base x sleep gain. Called by `_seekTo`,
    `_halt` (so Stop, an emptied queue, a paused source, a paused load), the failure, advance and end
    handlers, a denied focus, a held remote entry and a reload of another file; `dispose` only cancels the
    timers. An advance during a fade-out settles, then rests at the start of the new entry like a sleep
    stop. A pause that fails (at the end of a ramp or in settle) keeps today's rule: the engine stays silent,
    the restore stays pending and the controller is marked dirty, so the next reconcile pauses again and only
    then restores (a volume change or seek in between cannot make the song audible). A last ramp step whose
    level send fails marks the restore pending and dirty too. Before the engine is emptied (`_halt`, the
    stopped and empty-queue branches, a held remote entry) only a fade-out is settled at once; any other fade
    is reset and the level comes back after the stop (`_settleForStop`), and a reload of another file settles
    after the focus answered, right before `load`, so the old song is never heard at full level first. After
    `dispose` no ramp or fallback timer is made.
  - **Immediate pause.** `pause({immediate})`, and `Pause({immediate})` in `MediaCommand`: the engine is
    paused at once and a fade that runs is cut short, whatever the intent. Immediate: headphones unplugged
    and focus loss or a call (`AndroidMediaControls`, Android and iOS, posted for every interruption that
    asks for a pause once something has played), the exit hook, `sleepPause`. Not immediate: the
    notification and headset, MPRIS `Pause` and `Rate` 0, `playPause`.
- **Speed** (`player_controller_speed.dart`). The general setting `playback.speed` defaults to 1.
  `PlaybackSpeed` clamps finite values to 0.5–2 before counting whole steps of 0.05. Non-finite values
  become 1. At restore the player reads `song_speeds` into a map by track id. A read failure is logged
  and playback continues with the general speed. All queue entries for the same song share one speed.
  - `setSongSpeed(track, on: true, restoreGeneral: ...)` keeps the speed heard now and restores the general speed from when the sheet or panel opened on this queue entry. Switching it off removes the row and
    returns to the general speed. A switch for a song that is no longer current is ignored.
    `setSpeed(speed, forEntry: ...)` ignores a stale entry id. Without that argument it acts on the
    current entry, as does `changeSpeedBy(steps)`. Both target the song's speed if present, otherwise
    the general setting. Each step counts from the value seen inside the command chain. Speed
    commands keep sleep and play/pause fades running and need no reconcile.
  - The map changes immediately. One background writer retains the last pending value or deletion
    per track. A failed write logs a warning and leaves the in-memory speed in effect.
    `flushPlayback` waits for that writer. A general setting change also updates the handed-over next.
  - `_ensureEngine` sends the active speed after volume. Each load carries both file speeds. On
    promotion the player always resends both speeds to repair a missed hook or a key sent for
    the preceding entry after mpv moved. If reconcile skips an unplayable next it supplies the
    replacement with its own speed.
    The pause fade margin and listen observations use the active speed. Positions stay in song time.
    The media session publishes the item, position and speed together. MPRIS `Rate` uses the same
    speed and writes through `setSpeed`.
- **Sleep fade** (`player_controller_sleep_fade.dart`): `fadeOutForSleep(length)` ramps a gain (1 to 0) over
  `length`; the engine gets `_outVolume` (so `volume * gain` without a play / pause fade), play state, position and media controls are untouched, and
  `volumeSetting` is never written. Ticks (50 ms) come from an injected `Timer Function(Duration, void
  Function())` (`sleepTickerProvider`, shared with the sleep timer); each tick queues one chain step that
  computes the level from the controller's clock (`nowMs`) and drops itself when its generation is stale.
  Ignored while not playing. `endSleepFade()` ends it at once (gain 1, user volume sent). `sleepPause()` is
  `pause()` for the timer. **Every command ends the fade** (`_cmd` prologue), except `setSleepStopPolicy`,
  `sleepPolicyChanged`, `fadeOutForSleep`, `endSleepFade`, `setSpeed`, `setSongSpeed` and `changeSpeedBy`; engine events do not, so a track change keeps
  fading. Ending it from a command cancels the ramp and marks the volume restore pending; the user's volume
  is sent only after the reconcile finished (so after `pause`/`stop`/`load`), or, for commands without a
  reconcile (`seek`, `setVolume`...), after their body. If `pause` throws, the restore is skipped (the
  engine stays silent), `_enginePlaying` stays true and the next reconcile retries the pause, then restores.
  A new engine gets `_outVolume`. Sleep methods never throw and complete at once after `dispose`;
  `dispose` stops the ticker first.
- **Intent** (`PlayIntent`: playing, paused, stopped) is the only source of play/pause. Stop empties
  the engine and gives focus back; the entry stays.
- **Audio focus:** every transition to playing awaits `PlaybackFocus.activate()` (2 s timeout = denied).
  Denied: the intent stays paused and `FocusDenied` is posted. The focus is the media-session bridge
  (see Media controls); a test overrides `playbackFocusProvider`.
- **Undo:** `remove`/`cleanup` return an `UndoToken`; `undo` works for 4 s and only for the latest
  token; replacing the queue drops it. It restores ids, keys, the current entry and the position. If
  the removal emptied the player (intent stopped), the intent comes back from the token.
- **Streams:** `nowPlaying`, `queueView` and `transport` (the `TransportView` fields are `intent`, `volume`,
  `silenceHeld`, the active `speed`, `generalSpeed`, and `ownSpeed`, a flag that remains true even
  when the stored song speed equals the general speed) are replay-1 and distinct; `position` ticks apart from `nowPlaying`; `seeks`
  carries the position after each explicit seek; `notices` is a broadcast stream of `PlaybackNotice`.
- **Providers:** `playerControllerProvider` (reads, not watches, its dependencies, so a rebuild of the
  focus provider cannot dispose the controller; it asks focus through the provider's current value and
  attaches a rebuilt media bridge again; created by `nowPlayingProvider` or a command; the engine is made
  on the first load), `playbackPositionProvider`, `queueViewProvider`,
  `queueRemainingProvider` (one `SUM(duration_ms)` query after the current entry; re-run on queue
  changes at once and on `tracks` changes after 1 s).
- **Tests without a database:** a bare `ProviderContainer` has no `appDatabaseProvider`, so
  `nowPlayingProvider` is in an error state, `isCurrentTrackProvider` is false and no engine is made.
  Widget tests that need playback state override `nowPlayingProvider` or use the app harness.
- **Debug bound:** `playTracks` with 20 000 entries stays under 2 s in debug (test). The profile-mode
  budget (150 ms of UI-isolate work) is not measured yet.

### Tool variants of queue edits

Two controller commands for the AI tools; both run through `_cmd`, so they keep command order with user edits.

- `removeEntriesForTool(Set<int>)` removes entries like `remove` and returns the `RemovedQueueEntry` list (entry id + track id) of those really removed (unknown ids are ignored). It does not call `_remember`: the user's pending undo token stays valid and the tool gets no token.
- `playTracksForTool(List<TrackId>, {startIndex})` replaces the queue with `PlayContext(queue, label: contextLabel)` (required; the `ai` module passes its l10n text, `Trợ lý AI` in vi) and turns shuffle off. It returns `ToolPlayResult = (previous, previousIndex, shuffled)`: `previous` is the replaced queue (null when it was empty), `previousIndex` its current position in play order (null when nothing was loaded), `shuffled` whether shuffle was on (`previous.tracks` is then in shuffled play order). To restore: play `previous.userOrder` and turn shuffle back on when `shuffled`; `previous.tracks[previousIndex]` was playing. Like any play it drops the user's pending undo. An empty list throws `ArgumentError`, a bad `startIndex` `RangeError`; nothing changes. Callers pass ids already checked with `TrackLookup.visibleOf`.

## Loading

`domain/playback_loading.dart`, `state/player_controller_loading.dart`, provider `playbackLoadingProvider`.
The player says whether the user waits for sound, as one value with one clock.

- **State:** `PlaybackLoading{entryId, kind, shown}` on a replay-1 stream. `kind`: `none`, `opening`
  (the file of the current entry is not open: seek bar empty and locked) or `stalled` (open, no sound:
  seeking works). `kind != none` means the bars stand still. `shown` turns true after 0.5 s of silence:
  ring and "Đang tải…". The controller owns the clock, so the four places that draw it agree.
- **Sources:** `AudioEngine.sounding` (mpv `core-idle`, observed outside the command chain like
  `position`), the controller's intent, current entry, open file (`_loaded`, `_loadedOk`, `_forceReload`)
  and `_atEnd`. One function, `_updateLoading`, computes the value after every publish and every change of
  `sounding`; nothing else writes it. Second way out should `core-idle` be wrong: a tick of the open file
  past the progress mark, with no seek pending and the engine playing, counts as sound. A tick at the
  target of a seek does not.
- **Rules:** the user wants sound = intent playing, a current entry, not at the end. Wanted and file not
  open: `opening`; open and silent: `stalled`; sound: `none` at once. A jump to something not loaded
  shows `opening` from the first moment, but `shown` waits 0.5 s. Silence that grows out of music or a
  paused open file (data ran out, gapless change, repeat one, Play on an open file) publishes `none` for
  the first 0.5 s, so the 30 to 400 ms gaps of a gapless change never show. The engine's move to the
  next entry (`_promote`) keeps that grace whatever its order with `core-idle` (on the phone: idle yes,
  the move 100 to 120 ms later, sound 145 to 270 ms after the yes; `_ldSoundedFor` is set by the
  promote). Next / Previous inside one
  silence keep `shown` and the silence clock; the 10 s clock starts over. Pause, Stop, sleep stop, focus
  loss, a failure (a pause with notice) and the queue end give `none` at once.
- **Timers:** two one-shot timers, 0.5 s (`shown`) and 10 s (`_onSlowLoading`, the slow-source
  notice), made through the injected `loadingTimer` in the home zone and dropped by a serial when the
  silence ends. None runs while music plays or after dispose.
- **Slow-source notice:** when the 10 s clock runs and the same load still has no sound (opening or
  stalled), `_onSlowLoading` emits `SourceSlow(sourceName)` once, for an entry whose loaded token is a
  `RemoteStream` only (a local song, a pause, sound or a new load before the clock: nothing). Loading
  goes on. One notice per load (the loaded token): a new load (Next, Previous, Play after a pause, Retry,
  pause then Play) may tell again; opening turning into stalled, or a second long silence of the same
  load, does not. No action, normal 4 s bar, text from `playbackNoticeSourceSlow` (the name comes
  from the data). `PlaybackNoticeListener` drops it (`slowNoticeStillUseful`, never queued for later)
  when the app is `hidden`, `paused` or `detached` (a window without focus still shows it) or when
  `PlayerController.loadingNow` is `none` by the time it would be drawn; a bar already on screen is closed
  when the loading goes `none` (sound, pause, stop), other bars are left alone. The ends stay: opening
  41 s and a stall 50 s, both `PausedSourceBusy` with Retry.
- **Pause while loading:** a pause body (`_pauseBody`, `playPause`; `sleepPause` goes through the first)
  notes the load token in `_stopLoadOf` when the current entry is remote and its loading is published
  (kind not `none`). The command publishes before the reconcile runs, so the state already reads `none`
  by then. The reconcile, before it chooses the entry, finds the intent not playing and `_loaded ==
  _stopLoadOf`: it bumps `_generation` first (as `_pauseAt` does, so a late `EngineFailed` of the old
  load is dropped, not taken for a bad track), empties the engine through `_halt(releaseFocus: false)`
  (the focus stays, so a pause for a phone call still resumes), sets `_forceReload` and keeps position
  and length (the engine's when the file was open, else the row's). Play loads again from there. Play, Next / Previous, any jump, a promote and a new load
  clear `_stopLoadOf`. A local file, a load not made yet and the first 0.5 s of a stall pause as usual
  (the sleep timer's rest at the start is unchanged).
- **UI:** the screens only pass state, `hilody_ui` draws it.
  - `playback/ui/play_pause_button.dart` binds `isPlayingProvider` and `loadingShownProvider` (`shown`) to
    `KPlayButton` (`loading` morphs the disc, label "Pause, loading", a tap still calls `playPause`). Every
    play button of the app is this widget.
  - `playback/ui/play_mark_for.dart`: `playMarkFor(ref, current:)` gives the row's `KPlayMark`; `loading`
    (three still bars) from the first silence (`isWaitingForSoundProvider`, kind not `none`), before `shown`.
    `currentRowLabel` swaps the row's spoken "now playing" for "loading" once `shown`. Only the current row
    watches either; other rows return without subscribing.
  - `playback_time_row.dart` shows "Loading…" in place of the format line while `shown`;
    `playback_time_label.dart` shows `–:––` for an unknown total.
  - `playback_waveform_seek_bar.dart` feeds its styles `playing && !isWaitingForSoundProvider`, so moving styles
    and skins stand still while waiting (seekability is the controller's, not this).
  - `shell/ui/playback_loading_announcer.dart` (driven by `PlaybackNoticeListener`) announces "Loading {title}"
    once when `shown` turns true, again for another entry while shown, never when sound comes.
- **Listen over that stop:** `_listenAs` keeps the old token and length of an open listen, so
  `_observeListen` reports under it, paused while the engine is empty or reopening, until the entry
  leaves (jump, promote, stop, queue end) or a failure pauses at it (Retry splits the listen as before).
  A stall itself adds nothing: only forward moves of the position count.
- **Seek lock:** `seek` and `seekRelative` do nothing (their future completes) while `kind` is `opening`:
  bar, arrow keys, lock screen, MPRIS. A tap on a lyric line does nothing either (`PlaybackPosition.seekable`
  false). Previous as a restart still works.
- **Total time:** until the file opens the published length is the one the entry's source gave
  (`_heldDurationMs`, set from the first reconcile; local and remote both have one). `PlaybackPosition`
  has `seekable` (false while `opening`) and `seekDuration` (null when not seekable): the four bars read
  `seekDuration` and draw empty and locked for null. The total-time label shows the published length,
  else the track's own, else `–:––` while an entry is current (`0:00` with nothing current).

## Sleep timer

`playback/state/sleep_timer_provider.dart`: `sleepTimerProvider` (`NotifierProvider<SleepTimer,
SleepTimerState>`). Session only: nothing is saved, a restart or kill loses it. The UI is in "Sleep timer UI" below.

- **Gate:** `build()` returns off and touches nothing until `playerCreatedProvider` is true; then it
  watches `playerControllerProvider` (a new controller rebuilds it, off) and subscribes `trackEnds`.
  Before the player phase is attached (only the shell's `attach` flips `playerCreatedProvider`; reading
  the controller does not) every `start*` is ignored and logged (fine): UI tests must attach the player
  phase first. `onDispose` removes the policy, ends the fade,
  cancels the ticker, the lifecycle listener, the `trackEnds` subscription and the album requests. Every
  fire-and-forget call goes through `_send`, which logs a failure (warning, type).
- **State** (`domain/sleep_timer_state.dart`): `mode` (`minutes`, `tracks`, `endOfTrack`, `endOfAlbum`,
  `endOfQueue`; null = off), `remaining` (whole seconds, rounded up), `endsAt` (wall `DateTime`, minutes
  only, null while held), `countingPaused`, `tracksLeft`; immutable with `==`. `canSubtract(m)` needs
  more than `m` minutes left.
- **Ranges** (clamped in the notifier): `startMinutes` 1 to 720, `startTracks` 1 to 20, `addMinutes`
  stays within 720 and a subtraction is refused unless `canSubtract`, `addTracks` stays within 20 and is
  refused below 1. Only the running mode's `add*` acts. Starting a mode replaces the running one;
  `cancel()` undoes all (policy removed, fade ended, ticker and album requests dropped).
- **Minutes, wall clock:** the deadline is `controller.nowMs + n * 60 000` (the controller's clock,
  epoch ms). A ticker from `sleepTickerProvider` (250 ms) recomputes `remaining = ceil((deadline - now)
  / 1 s)`, also while playback is paused; `AppLifecycleListener.onResume` runs one tick at once, so a
  device that slept catches up. With 10 s or less left and playing, once per arm: `fadeOutForSleep(left)`.
  A tick that finds the deadline gone while playing with no fade run for this arm (the device slept, or
  the window was skipped) starts a 10 s fade and moves the deadline 10 s on, then pauses. A fade the
  user interrupted (pause, play, seek, volume) is not started again: the timer calls `sleepPause()` at
  zero. Gone while paused: `endSleepFade()` and off, no pause. Time added above 10 s during a fade ends
  the fade and arms it again. A wall-clock jump (NTP, manual change) moves the stop by the same amount.
  `pauseCounting()` stores the time left, drops the deadline and ends a fade; `resumeCounting()` sets a
  new deadline from it.
- **Track modes** install a `SleepStopPolicy` (`domain/sleep_policies.dart`) with
  `setSleepStopPolicy`; the player asks it in its chain, at the moment it picks the next entry:
  `EndOfTrackPolicy` always stops; `EndOfQueuePolicy` stops at the last entry whatever repeat says;
  `TracksPolicy(left)` stops when `left <= 1` and `trackEnded()` counts one off (`addTracks` changes it
  and calls `sleepPolicyChanged()`); `EndOfAlbumPolicy` compares the album key of the current and the
  next entry in play order (`neighboursOf`: repeat one is ignored, a reshuffled pass end or no neighbour
  stops). A key not known yet stops, and a track without an album key is an album of its own (stops).
- **Album keys** (`album_key_cache.dart`, `AlbumKeyCache`, one instance per user): read from `queueRowInfosProvider` first;
  misses go to `queueRowInfoLoaderProvider` for the current, next and following entry (one query),
  into a map of the last 32 answers (the oldest go first) guarded by a generation number. An answer calls
  `sleepPolicyChanged()`, so the player decides again; a failure is logged and the keys stay unknown
  (stop, not asked again until a `queueTracksChangedProvider` event clears the map). The request runs
  in the zone the keys were made in, because the policy is asked inside the player's chain.
- **Clear and stale events:** a clear (`queueReplaced` with `isClear`) turns a track mode off (the player dropped its policy; the
  minutes mode keeps counting). `TrackEnd.policy` is the policy a stop consumed: the timer ignores a
  stop whose policy is no longer the installed one (a new `start*` landed while the stop was being
  published). `cancel()` always sends the removal. `sleepPolicyChanged()` forgets the hand-over decision
  (`_withheldFor`), so the freshest answer wins; the withhold only decides when the end event arrives
  with no change announced.
- **Engine contract:** `AudioEngine` calls never throw (`MediaKitEngine` swallows and logs); the retry
  after a failed pause in the fade restore is defensive.
- **`trackEnds`:** `sleepStop` or `queueEnded` in a track mode turns the state off; a natural end that
  did not stop in the tracks mode updates `tracksLeft` from the policy.
- **Every end of a sleep** (pause at zero, expiry while paused, `TrackEnd(sleepStop)`) calls
  `mediaSessionBridgeProvider.cancelPendingResume()`.

### Sleep timer read models

Figures for the timer UI; they change no engine behaviour.

- **Fields of `SleepTimerState`** (with `copyWith`): `setLength` (minutes mode), `tracksAtStart` (tracks
  mode), `startedAt` (wall `DateTime` from the controller's `nowMs`) and `startSerial`. They are set only
  by the public `start*` methods (a fresh state, so a start of another mode drops the old mode's
  fields) and carried by every later state of the run: tick, hold, resume, `addMinutes`, `addTracks`,
  track end. `_arm` is shared with `resumeCounting`, so it never sets them. `addMinutes` raises
  `setLength` when the time left would exceed it, `addTracks` raises `tracksAtStart` likewise.
  `startSerial` grows by one per `start*` and survives a cancel (the counter lives in the notifier).
  `sleepEndOfFraction(left, startedAt, now)` is the end-of modes' bar: `left / (elapsed + left)`,
  clamped to 0..1, 0 when there is nothing to divide by.
- **`albumRunFrom`** (`domain/sleep_policies.dart`, pure): walks the play order from the current entry
  while the next one has the same album (`neighboursOf`, so repeat one, a repeat all wrap and the end of
  a reshuffled pass behave as Next does); stops at another, unknown or missing key, at a track without an
  album, and never goes past one queue length or `limit`. `EndOfAlbumPolicy` is `albumRunFrom(limit: 2)`
  with length at most 1 (plus asking for the entry after the pair); the estimate uses the same walk, so
  the two cannot disagree.
- **`playback/state/sleep_estimates.dart`**, all `autoDispose`, null until `playerCreatedProvider`:
  `currentTrackLeftProvider` and `currentTrackPlayedProvider` (whole seconds, selected from
  `playbackPositionProvider`, so one rebuild per second like the time labels; the "left" time is divided by the
  active speed from `activeSpeedProvider`, which follows `transportViewProvider` and falls back to
  `speedProvider` before the player exists. The played time stays in song time).
  `albumRunProvider` (`AsyncValue<AlbumRun?>`: `tracks` of the run with the current entry, at most 100
  with `capped` for "100+" or a one-album repeat all queue, `restDuration` after the current entry,
  `noAlbum`). Keys come from the engine's source (`queueRowInfosProvider` first, the loader for the
  rest, at most 101 ids in one query) and it looks again on a queue view change, a `tracks` counter event
  or a change of the infos, never on a position tick; a failure is an `AsyncError`, logged once with the
  exception type. `albumLeftProvider` (current seconds plus `restDuration`) and `queueLeftProvider`
  (`(tracks, time)`: entries from the current one on, with `currentTrackLeft` plus
  `queueRemainingProvider`), both with the rest divided by the general speed (`speedProvider`). All are cheap providers over these, so a second tick never
  queries. The track counts and the queue header's own length are not divided.

### Sleep timer UI

`playback/ui/sleep_timer/`; `showSleepTimer(context, returnFocus:)` (`sleep_timer_modal.dart`) opens one modal on the root
navigator (bottom sheet on phones, dialog from 600 px): tiles, custom and running screens. It opens on the running screen
while a timer runs. Focus goes back to `returnFocus` when it closes.
  Under repeat one the end-of-queue line (running view and tile) reads "Đang lặp một bài" with no count and a full bar, or "Đang lặp một bài · dừng sau bài này" with the bar counting down the song when it is the last entry (`queueStopsAfterThis`, `queueBarTime`), because `EndOfQueuePolicy` stops there whatever repeat says.

- **Entries** (`sleep_timer_entries.dart`, each watches small `select`s, so only the entries rebuild per second):
  `SleepTimerDesktopEntry` (player bar, desktop Now Playing header: the icon while off, a `KPill` while running, one
  `FocusNode` for both looks), `SleepTimerTile` (mobile: third tile of the Now Playing button row, always in the tree: the timer icon and the caption "Hẹn giờ" while off; while
  running, in every mode, `KDotIcon` (filled timer with a dot, no ring) and the short value as caption (`23:41`, `3 bài`, `Album`, and for the end of the queue the songs left, `7 bài`, from `queueEndShortProvider`: the dialog's own `queueLeftProvider` count, "Cuối hàng" when unknown or under repeat one; the pill and the "Đang chạy · …" chip show the same text through `SleepTimerTexts.pillLabel`), primary, `onSurfaceVariant` at 70 % while counting is held. Whether captions show is
  `KActionTileRow`'s decision; it measures the idle caption and `SleepTimerTexts.reserved(...).texts` (every text the run can show: the widest clock value, two-digit hours included; for the end of the queue a count with the digits of the whole queue's length, so it never shrinks as songs pass, plus "Cuối hàng"; `ReservedTexts` has value equality, so the row rebuilds only when they change). `KPill.reservedLabels` takes the same list and lays it out invisibly, so the pill is as wide as the widest and a tick never changes its width).
  Focus returns to the tile after the modal, Tắt included, because the tile never leaves. `SleepEntryFocus` and `SleepReturnFocus` (`sleep_timer_return_focus.dart`) pick the
  node to focus at close time, because the entry's own node may be gone.
- **Announcements (policy)**: the modal says by itself when it closes on a timer that ended. The entries never announce an
  expiry (a bar, a header and the modal can be on screen together; each speaking would repeat it). Tooltips show seconds; the
  semantic labels round to minutes so a screen reader does not talk every second.
- **⋮ row** (`now_playing_song_menu.dart`): "Hẹn giờ ngủ" sits before "Nguồn lời bài" (`MenuItemId.sleepTimer`, `aroundLyrics.before`); its title is live (`MenuItemSpec.liveTitle`, "· còn 23:41").
  The row's action runs with the root navigator's context (`MenuActionRunner`), so the modal opens on the root after the
  menu closed; on desktop `returnFocus` is the ⋮ button. The label is a `ValueNotifier` fed from `SleepTimerTexts.menuLabel`.
- **Desktop chrome pin**: the menu item and the header entries open the modal between `NowPlayingChrome.pinFloating()` and
  `unpinFloating()` (skipped when the owner is gone), so the header stays shown while the modal is open; focus returns to the
  ⋮ button or the pill.

## Repeat

Ported from the old app (`core/player/repeat_mode.dart`, `player_settings_commands.dart`,
`play_queue_pass.dart`). Two parts: the **base mode** `QueueState.repeat` (`RepeatMode`: `off`, `all`,
`one`, `allShuffled`) and, on top of it, a **count** `_repeatTimes` (0 to `maxRepeatTimes` = 99): the
current entry plays that many more times, then the base mode goes on.

- **Commands** (all on the chain, nothing on `PlaybackCommands`): `setRepeat(mode)` sets the base and
  ends the count, even for the mode already set. `setRepeatTimes(n)` arms the count (`n` clamped to
  0-99; 0 ends it); armed over `one` the base becomes `off` (endless looping would make the count
  meaningless); it does nothing with an empty queue, while stopped, or after the queue ran out.
- **`cycleRepeat()`** (the button's tap, on the chain): off → all → one → off; from a counted repeat
  or `allShuffled` it goes to off. The next mode is read inside the command, so quick presses make one
  step each; an empty queue is a no-op. It raises `RepeatCycled(mode, undo)`. `undo` is set only when a
  count or `allShuffled` was left: it restores the mode and the remaining count through the chain (and
  the settings) and does nothing once `_repeatRevision` moved: it is bumped by every change of the
  mode or the count (a change and back also blocks it), by a replaced queue, and by `_publish` when
  the current entry or the stopped state differs from the last publish (so Next + Previous, or Stop +
  Play, also kill it). It does nothing after `dispose` either.
- **Engine mechanism:** no `loop-file`. Every loop is the current entry handed again as "next" with a
  new handoff, so each loop is its own load, its own listen and its own event match. `nextIndex(auto:
  true, loops: _repeatTimes)` returns the current entry under `one` or while the count has plays
  left. `Advanced(t)` for the current entry itself is a loop: the count goes down by one; at 0 the
  next reconcile hands the entry that follows (or nothing). A manual Next / Previous ignores `one` and
  the count.
- **The count ends** on any change of the current entry (`_jump`, a new queue, the current entry
  removed, a pick from the queue), on `setRepeat`, and when playback stops or the queue ends
  (`_publish` drops it whenever the intent is stopped or the queue ran out). Pause, seek, shuffle and
  queue edits that keep the current entry leave it. The count is persisted (below) and restored.
- **`allShuffled`:** wraps like `all`, and every pass is a new random order of the whole queue. On
  the last entry of a pass no next is handed (`nextIndex(auto: true)` is null); at its `Ended` (or an
  `Advanced` to a replaced next, or a manual Next, or a failure there) `_newPass` runs `reshufflePass`
  and the first entry of the new order loads. A short gap at the pass boundary is accepted (as in the
  old app). With a count armed on the last entry, the entry loops first and the pass ends after it.
  The shuffle toggle is independent: shuffle off restores the user's order and keeps the mode; the
  next pass shuffles again and turns shuffle on.
- **Views:** `QueueView.repeat`, `repeatTimes` and `stopped` (stopped, or the queue ran out: the
  stepper of the menu is dimmed). The repeat button reads them through `queueViewProvider`; the
  settings providers still hold the stored values.
- **Toast:** `RepeatCycled` text is "Lặp: tắt" / "Lặp: cả hàng đợi" / "Lặp: bài này" (`allShuffled`
  reads as the whole queue); Undo is the existing `playbackUndo` string. `RepeatNoticeToast`
  (`shell/ui/repeat_notice_toast.dart`) shows it: a newer one removes the repeat toast on screen at
  once (the text is never stale, the 4 s restarts) and a repeat toast still queued behind another
  removes itself when it would show (once per toast: every root Scaffold builds the same toast). The
  look comes from `showAppSnackBarOn` (`wrapContent`, `hideCurrent: false`). It never calls `clearSnackBars`: that drops queued toasts
  without completing their `closed` future, and the removal toasts commit their work there.
- **Time left** ("còn …" in the queue head): hidden under any repeat mode (the queue never runs out),
  as in the old app; with "stop at the end" it stays "after the current entry", counted loops not
  added.
- **Previous** at the first entry goes to the last entry under `all` and back to 0 (with the
  "first track" notice) in every other mode; see `previousIndex`.
- **Previous: buttons vs gestures.** `previous()` is always the previous entry. `previousPressed()` is
  for button presses (`PreviousButton`, the media session `Previous()` command: MPRIS, notification,
  media keys): with the setting `playback.previous_button = restartAfter3s` and the position past 3 s
  it seeks to 0 (no notice), otherwise it is `previous()`. The policy and the position are read when
  the command runs. Swipes (Now Playing cover, mini-player carousel and its semantics action) keep
  `previous()`: they animate to the previous card.

## Settings keys

Pure `Setting<T>` constants in `playback/domain/playback_settings.dart`; one top-level
`settingNotifierProvider` per key a widget watches in `playback/state/playback_settings_providers.dart`
(`shuffleSettingProvider`, `repeatSettingProvider`, `volumeSettingProvider`).
The UI only reads the queue, shuffle, repeat and volume keys. (`shell.right_panel` is the shell's own key, see UI: widgets and shell.) Their changes go through a player controller command, which writes
`SettingsStore` (single writer). The keys from `playback.previous_button` on are preferences the Settings page writes itself through `SettingNotifier`; the player reads them from the store when it needs them. A bad stored value reads as the default.

| Key | Setting | Holds |
|---|---|---|
| `playback.queue.current_entry` | `currentEntrySetting` | `entryId` of the loaded entry (null = none) |
| `playback.queue.play_next_run` | `playNextRunSetting` | `List<int>` entry ids of the play-next run waiting right after current entry |
| `playback.position_ms` | `positionMsSetting` | Last saved position, ms (default 0) |
| `playback.shuffle` | `shuffleSetting` | Shuffle on or off |
| `playback.repeat` | `repeatSetting` | `'off'`, `'all'`, `'one'` or `'allShuffled'` (the first three are the original values) |
| `playback.repeat_count` | `repeatCountSetting` | Plays of the loaded entry still to come under a counted repeat, 0-99 (default 0; clamped; ignored on restore while the mode is `one`) |
| `playback.context` | `contextSetting` | `{kind, ref, label}` of the `PlayContext`; an unknown kind reads as a plain `queue` without its label and ref |
| `playback.volume` | `volumeSetting` | 0-100 (default 100; out of range is clamped) |
| `playback.speed` | `speedSetting` | 0.5-2 on a 0.05 grid (default 1; snapped on read, non-finite reads 1) |
| `playback.volume_before_mute` | `volumeBeforeMuteSetting` | Level 1-100 to restore on unmute when muted (null otherwise) |
| `playback.seek_bar_style` | `seekBarStyleSetting` (built-in names) / `seekStyleChoiceSetting` (`SeekStyleChoice`) | `bars` (default), `dots`, `line`, `mirror`, `squiggle`, `flat`, or `plugin:<installId>`; a stored `'waveform'` reads as `bars`; a plugin value with a bad id shape reads the default (never rewritten on read) |
| `playback.seek_bar_fallback` | `seekBarFallbackSetting` / `seekFallbackChoiceSetting` (`SeekFallbackChoice`) | `squiggle` or `flat` (default), or `plugin:<installId>`: the style shown while the chosen one has no waveform |
| `playback.seek_bar_tuning` | `seekStyleTuningSetting` (`seek_style_tuning.dart`) | JSON `{styleName: {key: valueName}}`, only values that differ from that style's origin (built-in origin = `*SeekOptions.defaults`). Keys per base group: wave `density rest feedback`; squiggle `amplitude wavelength motion thumb`; flat `thickness stroke thumb effect`; a plugin style (`plugin:<installId>`, id shape checked) may hold the keys of any group plus `colour` (`plugin` \| `mine`), read and written against the group of the plugin's base and its origin (see Seek bar plugin styles). Lenient decode: non-map = empty; unknown style / key / value skipped (removed from the store at the next write). The old `playback.seek_bar_wave` / `_squiggle` / `_flat` keys are not read (no migration). |
| `playback.seek_bar_paint` | `seekPaintSetting` (`seek_paint.dart`) | `{mode: solid\|gradient\|height, a: app\|#RRGGBB, b: app\|#RRGGBB}` of the Màu section (see Shared seek bar colour); each field decoded on its own (bad mode reads solid, bad box reads `app`; a non-map reads the default) |
| `playback.previous_button` | `previousButtonSetting` | `'alwaysPrevious'` (default) or `'restartAfter3s'`; read by `previousPressed()` when it runs |
| `playback.listen_rule` | `listenRuleSetting` | `{afterMs, percent}` (default 240000 / 50; snapped to the stops; a non-map, missing or non-finite number reads as the default) |
| `playback.history_enabled` | `historyEnabledSetting` | Bool, default on; off stops new `play_log` rows |
| `playback.fade_in_ms` | `fadeInMsSetting` | 0 (Off, default), 100, 200, 300, 500 or 1000; a stored number is snapped to the nearest preset (`fade_lengths.dart`); read when Play runs |
| `playback.fade_out_ms` | `fadeOutMsSetting` | Same presets, for a user's pause |
| `playback.own_volume` | `ownVolumeSetting` | Bool, default off; written by `setOwnVolume`; counts only where the controller has a system volume (`systemVolume`). Settings › Playback › Âm thanh shows it as the first row of the block ("Âm lượng riêng cho Hilody", `KSwitchRow`) only where `SystemAudio.available` (Android), never by form factor; the switch calls `setOwnVolume`, so the engine level follows (the own level back on, 100 off), and building the page never creates the player. The block is a `KRevealTarget` for `?section=sound` (`playback_settings_link.dart`) |

## Restore

The controller's first chain task (`player_controller_session.dart`, `session_restore.dart`) reads the
saved session; commands made meanwhile queue behind it and apply to the restored state.

- `loadSession(repo, settings)` returns null for an empty queue. It reads `queue_entries` in the saved
  shuffle order and the `playback.*` keys; it never writes. The current entry is the saved one; an id
  that no longer exists falls back to the first entry at position 0. A position at or after
  `duration_ms - 1 s` restores as 0. A context that cannot be read becomes the plain `queue`. The
  volume comes back with the session, and so do `playback.repeat` (`allShuffled` included) and the
  counted-repeat count (`playback.repeat_count`, ignored while the mode is `one`).
- The entry loads **paused**, with the saved position as the load's start offset (the engine seeks once after the open, see Resume), through the normal reconcile.
- **Frozen:** until the restored file reports a duration, or the user starts something (play, a new
  queue, next/previous, a seek on a loaded file, undo, removing the current entry), nothing about the
  position, the current entry or the context is written (`PositionSaver.frozen`, the controller's
  `restoring`). An unplayable restored current stays current: no skip, no write, no notice. The same holds
  when the library lists the file but the engine cannot open it (drive unplugged, file moved): the
  failure is swallowed, the rest of that load's events are dropped, and nothing walks through the queue.
  A user Play lifts the freeze, retries the file once, then skips forward with a notice. A missing drive therefore keeps the good session.
- **Remote current on restore:** it loads **nothing**: the open rule above holds a remote current while the intent is
  not `playing`, so a restore makes 0 engine loads and no `openOptionsFor` or `prepare` (`urlFor` may run: it starts no
  run). The entry stays current with its row duration and the saved position; the first Play opens it (the session is
  never rewritten by a restore, so a plugin that is gone does not lose the queue).

## Position saves

`state/position_saver.dart` keeps the controller's last entry, context and position, and writes
`playback.position_ms` right away on pause, seek, track change and stop, and again every 15 s of progress
while playing (tick-driven, no timer, on every platform; the store coalesces writes). A crash or an OEM
kill therefore loses at most 15 s; a normal Linux close is covered by the exit flush.
The controller's position follows engine ticks only while playing (a paused open reports a stray 0).

## Listens

`domain/listen_accumulator.dart` (pure) and `state/listen_recorder.dart`.

- One accumulator per full `EngineToken` (entry, generation, handoff), so each loop of repeat one, each
  pass over a one-entry queue with repeat all and each side of a gapless advance is its own listen.
- Time counts between two playing samples whose position moved forward; a position jump beyond the
  clock (times the playback speed) by more than 1 s (a seek) counts only the clock time (times the speed). Listening time is
  song time: each observation carries the speed, and across a speed change the faster one sets the limit and the slower one
  the credit of a jump. The track length is locked at the first
  value seen (gapless reports the next track's length at the end).
- A listen counts when the track is longer than 30 s and was heard for the earlier of `afterMs` and
  `percent` of its length (kept below the length minus 1 s). The rule is `playback.listen_rule`
  (`ListenRule`, default 4 min or 50 %; `afterMs` 0 = no time rule; unknown length needs `afterMs`, or
  4 min without one). The recorder reads it from the store at listen start and at most once a second
  after, so a change applies to the next check of the open listen. `played_at` is the wall time of the load's first playing sample.
- `playback.history_enabled` (default on): off stops new rows only; rows already written, and the
  update of a row already inserted for the open listen, are kept. Turning it on mid-track inserts one
  row once the listen counts.
- The row is inserted when the listen counts; `listened_ms` is updated every 10 s of listening, on
  pause, when the load changes (final value) and on flush. `context_kind`/`context_ref` come from the
  `PlayContext`, `device_id` from `deviceIdProvider` (read when a row is written).
- Writes run on the recorder's own `SerialChain`, are never awaited by a command, and a failed write is
  logged; a row is never inserted twice. Skips write nothing.
- **Owner:** `listenRecorderProvider` (`state/listen_recorder_provider.dart`, keepAlive) builds the one
  recorder and closes it when the container goes. The controller only feeds it: its dispose ends the open
  listen (`observe(null)`) and flushes, it never closes the recorder, so a player rebuild cannot drop a
  clear in flight.
- **Clear:** `clearHistory({from, to})` deletes the live rows with `played_at` in `[from, to)` (open side =
  no bound) through `PlayLogWriter.deleteRange` (`runPlayStatsBulk`, so `play_stats` is recomputed for the
  touched tracks) and returns the count, `null` when the delete failed (logged by type only; history and
  open listen stay as they were). The delete runs on the recorder's chain, so every write queued before it
  lands first, and clears run one after another, each with its own count.
- **Parking:** the first pending clear parks the open listen (`_held`) and `clearing` (a `ValueListenable`)
  turns true. While any clear is pending `observe` only remembers the last observation; nothing is counted
  or written. After a successful delete the parked listen is dropped when `clearTouches(bounds, playedAt)`
  (a listen that never played counts as touched) and `cleared` (broadcast stream of `ClearBounds`) emits.
  When the last clear is done a kept listen resumes if the player is still on its token, else it gets its
  final write; counting then restarts from the last observation, so a dropped listen whose track still plays
  is counted anew. `flush()` and `close()` wait for pending clears (also one started by a `clearing`
  listener); a clear queued before `close()` still returns its count. `domain/listen_clear_scope.dart` holds
  `ClearBounds`, `boundsCover` and `clearTouches`.

## Flush and exit

`screens/now_playing/now_playing_registration.dart` registers three hooks:

- `addBeforeExitHook(pausePlaybackOnExitHook)`: pauses the controller at once, no fade-out (exit only, before the normal
  flush, within half the 2 s cap). It goes through the chain, so a command stuck on the engine leaves
  it running in the background; a pause racing the flush is harmless.
- `addFlushHook(playbackFlushHook)`: does nothing (and creates nothing) if the controller does not
  exist. Otherwise it writes `playback.position_ms`, `current_entry` and `context` from the saver's
  last snapshot (not when frozen), calls `SettingsStore.flush()`, then flushes the open listen through
  the recorder's own chain (so a busy database cannot delay the position). Last, if the saved queue
  recorder exists, it waits for its `idle` for at most 2 s (a timeout or an error is logged). On exit the
  whole flush is capped at `exitFlushCap` (2 s, shared with the other flush steps), so the hook's own
  2 s only bounds background (hidden / paused) flushes. A replace that already left the command chain
  is saved before exit when the cap leaves time (best effort); one still waiting in the chain is not
  (the hook never waits on the command chain), so that queue can be lost. Playing the new tracks
  is not affected.
- `addStartupHook(mediaSessionStartHook())`: `initAndroidMediaSession()` with a 3 s timeout and a
  catch; Android only, returns at once elsewhere; a failure is logged and never stops bootstrap.

On Linux the window-close guard runs the exit flush on close (hide, flush within 2 s, destroy).
Flushes also run on pause and hide (see [ARCHITECTURE.md](../ARCHITECTURE.md#flush-and-exit)).

`play_log` has no entry column (it holds `track_id`, `context_kind`, `context_ref`): the listen belongs
to the track of the entry whose token the accumulator was made for.

## Media controls

`platform/domain/media_controls.dart` (pure): `MediaControls` with `start`, `update(item, state)`,
`updatePosition`, `seeked`, `commands`, `activate`, `deactivate`, `cancelPendingResume`, `dispose`; `MediaControlsItem`
(id = queue entry id, title, artists, album, duration, `file:` art), `MediaControlsState` (equality
ignores the position) and the sealed `MediaCommand` (`Play`, `Pause`, `PlayPause`, `Stop`, `Next`,
`Previous`, `Seek(offset)`, `SetPosition(id, position)`, `SetShuffle`, `SetRepeat`, `SetVolume`, `SetSpeed`). `MediaRate` holds the speed range the controls may ask for (0.5 to 2; platform cannot import `PlaybackSpeed`, a test keeps them equal). `Pause`
carries `immediate`: true for pauses the system forces (unplug, call), which skip the fade-out.
`updatePosition` is silent: the live position for readers that ask (MPRIS `Position`); it is never
signalled.

`playback/state/media_session_bridge.dart` (`MediaSessionBridge`, also the `PlaybackFocus`):

- Follows the controller's plain streams (`nowPlaying`, `queueView`, `transport`, `position`,
  `seeks`), not Riverpod providers. Changes are coalesced (150 ms) into one `update`, diffed against
  the last one. Ticks update the stored position only. A seek waits for any update already running, sends the pending
  changes, then calls `seeked`.
- The item comes from `loadTrackInfos`; the art is the `full` cover file under the cache folder, only
  when the file exists.
  For a plugin's song without a local cover (`RemoteTrackInfo`), `RemoteArtTracker`
  (`media_session_remote_art.dart`, built by the bridge when `remoteArtOf` is given) starts an urgent
  `RemoteCovers.load` for the current entry only. When the load ends with `RemoteCoverFiles`, the
  `file:` URI of the cached 1024 px JPEG goes to the controls as a later update (`onArt`); a link a
  plugin gave is never handed out. A new entry takes its load before the old one is released (the cache
  cannot evict the file the controls still show); an answer for an entry that is no longer current is
  dropped. A temporary miss (`retryAt`) is retried once at that time; `clear()` on stop, queue cleared
  or a local entry releases the load. The length is the engine's once loaded.
- `start()` runs on Linux as soon as the restored session has a current entry (media keys and
  `playerctl` work after launch), and on any platform at the first play. `AppShell` creates the
  controller after its first frame (an explicit `ref.read(playerControllerProvider)` in a post-frame
  callback, for both shells; no widget build reads it before: the shells' has-track read waits for `playerCreatedProvider`, and the desktop shell mounts a right panel saved on the queue only once the player exists, with an empty box of the panel's size until then), so the restore and MPRIS start at launch without a tap on the mini player.
  Android keeps
  `processingState: idle` (no notification) until something played.
- Commands go through the controller's chain (`Seek` is `seekRelative`; `SetPosition` is ignored for
  an entry that is no longer current). A request that came before the controller existed is held by the
  platform's command buffer (Android) and arrives after the attach.
- **Loading:** the bridge also follows `loading`; `MediaControlsState.loading` (part of equality) is
  true only while the published loading is `shown` (0.5 s of silence, the moment the ring appears), so a
  short load never reaches the system controls, whatever the 150 ms window does. `playing` stays the intent (the button stays Pause, a tap stops the load). `canSeek` is false
  while `opening` (the player refuses the seek; Android leaves `seek` out of `systemActions`) and true
  while `stalled`.
- Focus: `activate()` asks the controls with a 2 s timeout (timeout = denied); `deactivate()` on stop.
- `cancelPendingResume()` (controls, forwarded by the bridge, which logs a failure): drops the resume
  the system would send after an interruption that paused playback; a no-op where there is none
  (MPRIS, the no-op controls, Android with nothing pending). The sleep timer calls it at every end of
  a sleep, so a call that interrupted playback just before cannot start it again.
- `mediaSessionBridgeProvider` builds it; `playbackFocusProvider` is the bridge; `mediaControlsProvider`
  picks the implementation (MPRIS on Linux, the audio service on Android after its startup hook, a no-op
  elsewhere and under `flutter test`).

### Linux: MPRIS (`platform/data/media_controls/mpris/`)

- `org.mpris.MediaPlayer2` and `.Player` on `/org/mpris/MediaPlayer2` over `dbus`. Bus name
  `org.mpris.MediaPlayer2.hilody`, then `.instance<pid>`, then `.instance<pid>_1` to `_5`,
  always with `doNotQueue` (without it the bus queues and never refuses). None free: idle and one
  log line.
- Root: `Identity` Hilody, `DesktopEntry` `io.github.hilody.hilody`, `CanRaise` false,
  `CanQuit` false, `HasTrackList` false, empty scheme and MIME lists.
- Player: `PlaybackStatus` (Stopped comes from the app state), `LoopStatus` (see Repeat mapping), `Shuffle`, `Volume`,
  `Rate` (from the state's speed), `MinimumRate`/`MaximumRate` 0.5 and 2 (`MediaRate`), `Position` (microseconds, live), `Can*`, `CanControl`.
  Metadata keys: `mpris:trackid` (object path of the entry), `mpris:length` (only when > 0),
  `xesam:title`, `xesam:artist` (array), `xesam:album`, `mpris:artUrl` (`file://` only, `#` and other
  characters escaped); empty strings are left out.
- Every handler is guarded and replies at once; a throw answers `Failed`. Methods check their
  signatures (`InvalidArgs`) and post a command. `Seek` past the end is `Next`, before the start goes
  to the start, `SetPosition` is ignored for another track id or a position outside the track.
  `Set`: `LoopStatus`, `Shuffle`, `Volume` are validated; `Rate` 0 pauses, a negative or non-finite value or a non-double is
  `InvalidArgs`, any other value is clamped to 0.5 to 2 and posted as `SetSpeed`, which the bridge sends to
  `setSpeed` (the controller snaps it to 0.05); `PropertiesChanged` carries the new `Rate` once the speed
  changed. Android has no speed command and the notification gets no speed button. Other properties are read-only.
- Introspection marks `Position` and `CanControl` with `EmitsChangedSignal=false`; `Position` is never
  in `PropertiesChanged`. `Seeked` goes out after pending properties.
- Loading: `PlaybackStatus` stays `Playing` (MPRIS has no loading status, Paused would show Play) and
  `Rate` stays 1 (0 is not allowed). One `Seeked(position)` goes out when a published load starts and
  one when it ends (both follow `shown`), so clients that count on their own are put right; none at a
  gapless change (its silence is not published).
- `start()` never throws: the connect is bounded to 3 s, a client that cannot be built or a missing bus
  leave the controls idle. A connection that finishes after the timeout releases its name and closes. The first failed send marks the bus as lost. Dispose bounds each step to 1 s
  and is never awaited on the exit path.

### Repeat mapping

`MediaRepeat` is `none` / `track` / `playlist` (MPRIS `LoopStatus` `None` / `Track` / `Playlist`;
Android `AudioServiceRepeatMode` none / one / all). Out: `one` and a running count give `track` (the
count wins over the base), `all` and `allShuffled` give `playlist`, `off` gives `none`. In
(`MediaSessionBridge._setRepeatFromSystem`): `track` sets endless `one`, `playlist` sets `all`,
`none` sets `off`. Asking for what is already shown does nothing (a client that sets `playlist`
must not turn `allShuffled` into `all`, nor end a count by saying `track`); `playlist` while a count
runs over a wrapping base only ends the count. Same mapping as the old app.

### Android and iOS: `audio_service` and `audio_session`

- `initAndroidMediaSession()` (startup hook, once per process) runs `AudioService.init` with the
  `drawable/ic_stat_hilody` icon, channel `io.github.hilody.hilody.playback`, and
  configures the audio session for music. `AndroidMediaHandler` maps `play/pause/stop/skip*/seek/
  setShuffleMode/setRepeatMode/click` to commands; headset `click` is `PlayPause`.
- **Loading:** while `state.loading`, `_publish` sends `playing: true`, `ready`, **speed 0** and the
  fixed position (the session stays `STATE_PLAYING`, so the button is Pause and works; the system
  counts position by speed, so the clock stands still); sound sends speed 1 and the true position.
  Never `buffering` (Android 13+ would draw a spinner without an action instead of Pause). The 0 is
  set only in `_publish`, by the constructor flag `stillClockWhileLoading` that
  `media_controls_provider.dart` sets on Android; iOS keeps speed 1 (rate 0 turns the button into
  Play). `seeked` goes through the same method and keeps the 0. `MediaControlsState.speed` is not
  touched (it feeds the MPRIS `Rate`). A phone maker's own player may ignore speed 0 and run the clock.
- `AndroidMediaControls.update` publishes the `MediaItem` and a `PlaybackState` (previous, play or
  pause, next; the seek action; `idle` until started). Identical updates publish nothing.
- **Audio focus:** `activate()` = `setActive(true)`, before every transition to playing (denied: stay
  paused with a `FocusDenied` notice); `deactivate()` on stop. Becoming noisy pauses, at once (immediate).
  An interruption that asks for a pause pauses at once whenever something has played (`state.started`) and
  remembers it only if playback was running (`_wasPlaying`, which lags by up to 150 ms); its end with
  "resume" plays again. A user pause before or during the interruption is never undone. `cancelPendingResume()`
  clears that memory, so the end plays nothing. Ducking is left to the system.
- Commands that arrive before anyone listens are held (the last, if younger than 10 s) and replayed to
  the first listener (`CommandBuffer`).
- iOS uses the same classes. libmpv also switches the shared audio session off and on when it
  closes and opens its output, which the app cannot turn off.
- Not covered by tests, checked on the phone later: the notification on Android 13, lock screen,
  headset and Bluetooth buttons, focus taken from another app, calls and alarms, cold start from the
  notification.

## UI: widgets and shell

Playback widgets and where each lives (UI layers import `state/`, never `data/`; no width APIs in
`playback/ui` or `screens/`, width logic is in `hilody_ui` and `shell/`):

| Widget | Where | Notes |
|---|---|---|
| `KProgressLine`, `KSeekBar`, `KToggleIconButton`, `KRepeatIcon`, `KCountStepper`, `CoverTintBackground` | `packages/hilody_ui/.../widgets/media/` | Flat 2 dp line; flat 4 dp seek bar (tap, drag, Left/Right 5 s, `onSeek` once per drag); toggle with a dot when on; cover tint (see "Cover tint"). No app imports. |
| `MiniPlayer({onOpen, onOpenQueue})` | `playback/ui/mini_player.dart` | Mobile, 72 dp card on a `KFloatingBlock` (radius 24 = `KRadius.floating`, soft shared shadow, no elevation); cover 56 with radius 16 (`MiniPlayerBody.coverRadius`, also the carousel's neighbours, the empty slot and the queue flight's `FlightLook`; song rows keep `KMediaCard.coverRadius` 10), text 15/13, text scale capped so it never grows; a 6 dp strip after Next (`MiniPlayer.endPadding`) belongs to the card, so a tap there opens Now Playing. The whole card (not Play/Next) takes: tap/Enter/Space call `onOpen` (the panel); swipe up feeds the panel's drag (`onPullUp`, release rules in Now Playing mobile); long press 500 ms (cancelled by a 10 dp move) gives a haptic and opens the queue; the rest of that touch (a drag, its release) does nothing. The touch layer is `MiniCardLayer`; every drag on it is decided by one `MiniCardDragRecognizer` (`mini_card_drag.dart`): after 10 dp it locks to `x`, `up` or `down` and wins the arena, so the tap never also fires; released earlier it gives up and the tap wins. It does not take a touch that starts in the seek band (track has a duration) or inside `MediaQuery.systemGestureInsets` left/right (touch only), and follows only the first finger of a touch (`MiniCardLayer` ignores every other pointer until it lifts: no lock reset, no long press from it). `MiniSeekBand` (16 dp strip at the card's bottom edge, inside the tap layer) is drag only: a tap falls to the card. Its line grows up from the edge (2 rest, 4 hover or keyboard focus, 6 drag), clipped by a `ClipRRect` as tall as the whole card (bottom aligned, the card's radius 24; the band's hit area stays 16); a 12 dp thumb centred on the line shows while hovering, dragging or focused (never clipped, at most 5 dp below the card), and a time bubble floats above the card in the overlay while dragging. Seeks on release; ±5 s from the keyboard and the slider semantics. Only the band listens to the position. `MiniPlayerCarousel` (cover and text only; Play, Next and the band stay put, the area clips itself to the card's left corners) follows an `x` lock: left = Next, right = Previous, the neighbour peeking in 12 dp away. Neighbours come from `neighboursOf` (`domain/queue_neighbours.dart`), which reuses `nextIndex(auto: false)` / `previousIndex`: known entry, none (rubber band to 40 dp; a release that is a real swipe, the same third / fling threshold on the raw finger distance, runs the button command: "end of the queue", or back to 0 with the "first track" notice; a shorter release springs back with no command), or unknown (last entry of a reshuffled pass: a bare cover). A release past a third of the width, or faster than 0.5 px/ms, runs `next()` / `previous()` at once and slides the neighbour in with `KSpring.gentle`; the three entries are pinned from the lock until the entry id changed and the slide is done (1 s give-up), and the release is dropped (no command, also towards a missing neighbour) when the entry changed under the finger. Only the current body hosts the flight pieces; no drag while the queue sheet is up. `MiniPlayerVertical` moves the whole card: down follows the finger and fades (fully gone at 120 dp); past 48 dp or a fling over 0.5 px/ms `clearQueue()` runs at release on the controller taken before any await (so a card removed mid-drop still stops playback) while the card drops out (`KSpring.snappy`, visual only; a new entry arriving resets the card to its place and it takes touches again), and "Playback stopped" is announced to screen readers (`SemanticsService.sendAnnouncement`); no question, undo or snack bar; a failing clear logs and the card comes back. Up follows at most 30 dp (never below the start), opens past it, and the card springs back. Semantics actions: open Now Playing, Queue, Next, Previous, "Stop playback" (clear without the drop). |
| Sound sheet: `showSoundSheet(context)` | `playback/ui/sound/` | Bottom sheet over the whole window (`alwaysBottom`), title "Âm thanh" fixed, the sections scroll. `SoundVolumeSection` (mute `KIconButton`, exclusive `KSlider` on `volumeViewProvider` / `volumeControlsProvider`, percent; with the own volume on Android a "system volume" line opens the phone's panel), `SoundSpeedSection(value, onChanged, lockedReason, songSpeed)` (value field that types in place, − / + around an exclusive slider with `KHoldRepeat`, ends, `PlaybackSpeed.chips`; it reads no provider, reports once on release, a tap, key, typed number or chip at once), `SoundSpeedBinding` (uses `activeSpeedProvider` like the sound bar and header pill, keys edits by queue entry and sends `setSpeed(forEntry:)`. Below the chips, the sheet and panel share a `KSwitchRow` for `setSongSpeed`, hidden without a song or when locked. While on, its subtitle shows the general speed), `SoundOutputSection` (Android only: current output row, opens the system picker), `SoundReplayGainRow` (leads to `playbackSoundSettingsLocation`, `playback_settings_link.dart`; the sheet closes itself and Now Playing first). Sizes come from the container through `SoundDensityScope` (`SoundDensity.sheet`), never the window width. `replayGainModeLabel` is shared with Settings › Playback. `NowPlayingSoundBar` (speaker mute, a sideways-only volume strip, the options button that opens the sheet and shows the speed when it is not 1x; 48 high, never dimmed, a fixed-volume output makes it do nothing) is the bar of the Now Playing page; its sizes (`height`, `gap`, `overhang`, `blockHeight`) are constants of the widget. |
| `PlayPauseButton`, `NextButton`, `PreviousButton`, `ShuffleButton` | `playback/ui/` | Watch narrow providers; call the controller with `ref.read` on tap. |
| `RepeatButton` (`repeat_button.dart`), `RepeatMenuRows` (`repeat_menu.dart`) | `playback/ui/` | One button for the player bar, both Now Playing shells (the mini player and the queue head have no repeat control). A tap calls `cycleRepeat()` (a tap while the menu is open closes it instead); a hold (haptic) opens the menu and a `KContextRegion` adds right click, the Menu key and Shift+F10; none of them step (custom semantics action "All repeat modes…"; no hint text; `iconSize`, `padding`). A `KEdgeInsetMenu` (`MenuAnchor` plus `KMenuEdgeInset`; `menuAbove: true` measures the menu and puts its lower edge at the button's top, below when there is no room above; while open, system Back closes only the menu through a `BackButtonListener` in its overlay content) opens five `SelectionRow`s: Stop at the end, Repeat this song, Repeat this song N more times (the row carries the count; a `KCountStepper` minus/plus inside it, 1-99, dimmed while stopped), Repeat the whole queue, Repeat the whole queue reshuffled every pass. Rows are dense (sort dropdown size: 40 dp rows, 36 dp tint, no gap, width 200-360 following the content). Selected row = tonal fill + bold title, no check mark; the surface comes from `KMenuEdgeInset` so it stays 16 dp from the window's side edges. A counted repeat selects the counted row, not the base row. The number the row arms with while no count runs (`draft`) lives in the button state. Icon: `KRepeatIcon` (plain arrows, repeat-one, arrows with a shuffle badge, the remaining count in a circle) inside `KToggleIconButton(iconWidget:)`; lit (primary + dot) unless the mode is stop-at-the-end; disabled with an empty queue. Tooltip = the mode label. |
| `PlaybackTimeLabel`, `PlaybackSeekBar`, `VolumeControl` | `playback/ui/` | Labels select whole seconds. Volume goes through the volume facade (below). `PlaybackSeekBar` is the flat bar (mini player, player bar); `PlaybackWaveformSeekBar` is the Now Playing one (see Waveform). |
| `FavoriteButton(trackId)` | `screens/now_playing/ui/` | `isFavoriteProvider` + the library's `FavoriteToggle` mixin (`library/ui/favorite_toggle.dart`): ignores a tap while its write runs, shows a failure. |
| `PlayerBar` | `shell/ui/player_bar.dart` | Desktop, 88 dp, under the page. Left part < 1000 dp: no volume, sleep timer, heart; < 760: no shuffle/repeat. Lyrics, cover and expand open Now Playing (the bar is offstage while it is open); Queue toggles the shell's right panel and is tonal while it is open. The heart sits right after the title/artist block (the text takes only the width it needs; user decision, matches 02) and goes with the volume and sleep timer under 1000 dp. |
| `PlaybackNoticeListener` | `shell/ui/` | Wraps both shells. `AppShell` creates the player and calls `start()` in the same post-frame callback, so no notice falls between the two (a test or another host leaves `autoStart` on and it starts after its first frame). Listens for good, track or not, so a notice raised as the last track goes is not lost; the child never moves. Only the remove/undo toast belongs to the UI action (the controller emits no notice for it). "Queue is empty" (Play or play/pause with nothing queued, also from media keys and MPRIS) comes from the controller like the other notices. The listener subscribes to the controller's `notices` stream directly, so the same notice twice in a row shows twice. Online notices (data shape and snack bars only; nothing emits them yet): `TrackFailed` takes optional `sourceName`, `cause` (`RemoteFailureCause`), `code` and `retry`; the sealed `PlaybackPaused` (`PausedOffline`, `PausedRateLimited`, `PausedNeedsConfig`, `PausedSourceBusy`) means playback paused at the same entry, nothing skipped. The emitter supplies every callback (`retry`, `installId`). `noticeText` holds the words, `noticeAction` the action (Thử lại, or Mở cài đặt which pushes `PluginPaths.plugin`). `PausedRateLimited` shows a countdown snack bar (`showCountdownSnackBar` in `hilody_ui`, `app_snack_bar_countdown.dart`): the sentence ticks each second, Thử lại is disabled until 0:00, the bar stays until the count ends plus 4 s. |
| `NowPlayingPanel` | `playback/state/now_playing_panel.dart` (one import path; no re-export) | `{open, covered}`. `covered` makes the desktop left region `Offstage`; `close()` clears it. |
| `RightPanel` | `shell/state/right_panel.dart` | `closed`, `queue` or `chat`; one at a time. `show`, `toggle`, `close`; every change is stored in `shell.right_panel` and read back at the next launch (chat last time but no chat surface in this build: starts closed; a chat request without a surface is ignored). `chatPanelSurfaceProvider` is the extension registry's `PanelSurface` with id `chat` (`registry.panelSurface('chat')`); the public build registers none, so it is null there and the AI button is dimmed; a Pro extension adds the surface with `addPanelSurface(PanelSurface(id: 'chat', order, body, menu?))`. |
| `RightPanelHost` | `shell/ui/right_panel/` | 420 dp, no drag handle, header (name, the chat's own ⋮, ✕) over `QueuePanel(host: panel)` or the chat body. Opening from closed and closing do not animate; switching slides the content sideways in top-bar button order (Queue to Chat left, Chat to Queue right, 340 ms, `AnimatedSwitcher`; none under reduced motion). |
| `DesktopHistoryInput` | `shell/ui/desktop_history_input.dart` | Alt+Left/Right and mouse Back/Forward walk `NavHistory` (a page that closes by itself replaces its entry instead of adding one, forward entries stay); Esc goes back unless a text field is focused. `interceptBack` is asked first for Esc and the mouse Back button: the shell passes "close Now Playing", so an open screen closes before history moves. |
| `MobilePushLayout`, `MobileSidebar` | `shell/ui/` | Push sidebar (256 dp plus the left system inset; the page slides by the sum) driven by `KSpring.gentle`; open state in `mobileSidebarOpenProvider`, which also remembers the menu button that opened it (`openedFrom`, the sleep dialog hands focus back there) and counts openings (the shell keys the sidebar by it, so it always opens at the top). Both sidebars are one scrolling list (`SidebarList`) ending in the theme control, the sleep timer row and the footer items (`SidebarTail`); the rail change lays the content out at its final width and only clips. |

Rules:
- Nothing in `shell/` reads `playerControllerProvider` while building. The shell reads it once, after the
  first frame, and buttons read it on tap.
- `MiniPlayer` appears when `hasCurrentTrackProvider` is true; with no track there is no mini player and
  no player bar.
- Mobile dock (`MobileDock`, in the shell Scaffold's `bottomNavigationBar` with `extendBody: true`): the selection slot,
  the `MiniPlayer` and the `KBottomBar`, top to bottom, the bar painted last so a card swiped down slides behind it. The
  Scaffold pads the page with the dock's height (the page's bottom `MediaQuery` padding, so lists and `KPage` end above
  it) and places SnackBars above it. The three blocks share one surface, `KFloatingBlock` (`surfaceContainerHigh`, shadow offset 0 / 2, blur 10, `shadow` at 16 %, no Material elevation; a touch in a cut corner or on the shadow reaches the page): the bar is a 60 high stadium, the mini player and the docked selection panel (`LibrarySelectionBar(docked: true)`) are radius 24 cards. The dock owns every distance, the blocks have no margin of their own: 8 between
  shown blocks, nothing above the top one, left / right system inset + 16 at the sides (`dockSideMargin`), and `dockBottomGap` under the last
  block (system inset, at least 8; iOS capped at 20). A hidden block (no song, no selection, no bar items) leaves no gap.
  "There is a song" is one condition, `hasCurrentTrackProvider`, read by the shell; the card itself no longer checks it.
  The bar exists only below 600 dp (`dockHasBar`: `KBreakpoints.compactSheet`, measured after the left and right system
  insets, from `MediaQuery` in `MobileShell`, before layout). From 600 (a landscape phone, a tablet, a narrow Linux window
  up to 1199) the shell passes no bar: the mini player takes the whole row (72 high, 16 + inset at the sides), the selection
  panel stays above it, and every destination is reached from the menu button and the sidebar (`mobileTab` items are listed
  there too). Wide with no song and nothing selected the dock is `null`, like Settings, so pages keep the system bottom
  inset. `MobileDock` is one `Column` of the blocks it is given, with keyed children (`dock-selection`, `dock-mini`,
  `dock-bar`), so the single `MiniPlayer` (its app-wide `GlobalKey`s) and the selection slot keep their state when a block
  comes or goes or the window rotates; the page below is never remounted. `MobileShell` wraps its Back handling in
  `StableBackListener` (registers once): a `BackButtonListener` with a new closure moves itself in front of the panel's on
  every rebuild, so a rotation would send Back past an expanded selection panel. In a window too short for every block the
  dock cuts its top (bottom aligned, clipped) and the last block stays whole; nothing throws.
  Gaps are not hit targets (a touch there reaches the page). The dock's height is capped so the page header and a
  two-line SnackBar still fit above it (`dockRoomAbove`); only the selection panel shrinks for that (its body gets what the
  header leaves, `KSelectionPanel` under a bounded height). While the keyboard is open the dock is `Offstage` (state kept)
  and adds no padding. Settings passes `null`, not an empty dock, so its pages keep the system inset. A
  `SnackBarTheme` (`insetPadding`; only the SnackBar data, so sheets opened from a page still follow the app theme) around the shell's Scaffold puts SnackBars 8 above the dock; pages pushed over the
  shell and Now Playing keep Material's margin.
- Desktop layout: `DesktopHistoryInput > Column[top bar, Row[Expanded(Stack[Offstage(left region),
  Now Playing overlay]), RightPanelHost]]`. Now Playing covers only the left region; the right panel is a
  sibling of that Stack and stays visible and tappable while the left region is covered. The left part
  shrinks by 420 dp and stays the desktop layout (the form factor follows the whole window). When the
  left part is under 1000 dp the sidebar is forced to its 72 dp rail whatever the toggle says, and the top bar sidebar toggle is dimmed meanwhile (it would flip a state that shows nothing; the ☰ drawer is not built yet).
  Top bar: a Queue button (tonal while the queue panel is open, Ctrl+Shift+Q) next to the AI button (tonal
  while the chat is open, Ctrl+J; dimmed "Coming soon" when the build has no chat and no registered top
  bar action). The shortcuts are taken by the shell's global key handler and work while Now Playing is open.
- Key handling: Alt+arrows are taken by the shell's global key handler (a text field would keep them);
  Esc is taken there only when nothing in the shell has focus, otherwise by the focus-tree handler. Focus in
  a dialog, sheet or popup menu route disables both, and the mouse buttons too. A `MenuAnchor` menu that
  has not taken focus is not detected for the mouse buttons.
- `MobilePushLayout` starts where `mobileSidebarOpenProvider` is (the state outlives the shell across the 1200 dp swap). While `covered`, the left region is also `ExcludeFocus` and Ctrl+F/K do nothing. Only the mini player body takes the long press; it also exposes "open Now Playing" and "queue" as custom semantics actions.
- **Edge swipe back** (Android and iOS, every `KDetailPage`; `packages/hilody_ui/lib/src/widgets/back_swipe/`). A drag to the right from a 48 px strip at the page's left edge leaves the page; the page follows the finger and the page below stays still. One transition for every platform (the app's own slide, 280 / 240 ms; the release settles in 350 ms with `fastEaseInToSlowEaseOut`, tokens in `KMotion`). Pieces:
  - `KBackSwipeZone`: the strip, placed by the route on top of the page's transition, so its recogniser joins the arena before rows, shelves and fields; translucent, so taps, long presses, vertical scrolls and drags to the left pass through to the page. `KBackSwipeRecognizer` accepts only a rightward move past the device touch slop (`MediaQuery` gesture settings) that is at least as long as it is tall; touch and stylus only, one pointer at a time; a pointer cancel never leaves the page.
  - `KBackSwipeDrag` (owned by the route, so it survives a change of transition, rotation and the motion setting): maps the finger to the distance the slide covers (one screen, also in landscape with side strips), and at release leaves when the speed is at least one page per second to the right, else when past half. It tells the navigator about the gesture (`didStartUserGesture`) and closes it exactly once, when the page is at rest or gone; changes made by routers run in the build phase, so they are handled after the frame. A page of a tab that is hidden meanwhile returns to rest and is never popped. The host hands out one callback of its own that answers false once the host is gone (the app swapped its shells), and an error from `canSwipe` is reported like any callback error and counts as false, so the page settles back and the gesture closes. A refused pop (a page with an exit guard) is decided after the frame: still there, back to rest; removed, it leaves on the same settle.
  - `KBackSwipeHost` (mobile shell, inside `KPageBleed` around `SafeArea`; the desktop shell has one without a bleed): in landscape the page box starts after the cutout, so the host lays a listener over that strip, asks what lies at the page edge at the same height and hands the touch to the swipe zone only if the zone is there (a hidden tab, a covered page, an open popover refuse it through the hit test). It carries `canSwipe`, asked at pointer down, start and release: false while the selection panel is expanded and mounted (the phone shell mounts none in Settings, where the selection can stay expanded in state) and while Back at the router's top page returns to the chat (`chatReturnAt` with `routerTopPath`).
  - Rules: not on the first route of a navigator, nor while a page blocks Back (`PopScope`), nor while the page is still arriving; on Android not inside the system's own back gesture inset (`systemGestureInsets.left`); no mouse. Not sub-pages, so without it: tab roots (the Settings root included), the library list pages (tab header and tab swipe, `NoTransitionPage`), Now Playing, the lyrics screen, the chat, song info, plugin install, dialogs and sheets. With motion off the page still follows the finger and the release is instant. On Linux, macOS and Windows the page has no zone. A library detail restored after the chat is pushed over the library list so it has a page to leave to.
- Mobile Back order (`MobileShell` listener, one place for every tab): sidebar, top layer (popover, filter, pushed page, Folders level: the branch navigator's `maybePop`), then in a tab other than Home: at a root (`NavItem.atRoot`; Library declares its six list pages) to Home, inside the tab with nothing to pop (a detail opened with `go`) to the tab's own page (Library redirects to its last list); at Home the shell calls `SystemNavigator.pop`. It exits itself because a hidden branch with a pushed page keeps go_router's `PopScope(canPop: false)`, which would swallow Back at Home. The shell's `PopScope` claims Back (predictive back) in the same non-Home cases.
- Widget tests that run controller commands from a widget callback must alternate real delays and pumps
  (`UiHost.tap` runs the tap in the real zone and settles; `UiHost.letStreamsArrive` alternates for streams); the controller keeps the zone it was built in.

### Row cover and playing overlay

`TrackRowCover(picture, current, selecting, selected)` (`playback/ui/track_row_cover.dart`) is the shared
"picture + playing mark" of a track row. The mark shows only when `current && !selecting && !selected`
(the row keeps its playing background either way). In the number column of a numbered row the selection
mark wins over the bars or play glyph. It stacks `SongPlayingOverlay`, which watches `isPlayingProvider` and
feeds `KPlayingOverlay` in `hilody_ui`: a 45 % `scrim` with a white equalizer, or the white play glyph while
paused. The number badge is not part of it: `KMediaCard` draws it. `SongTileCover`, `SongGridCard`, the
queue row and the online card row and tile (`online_card_row.dart`, `online_card_tile.dart`) use
`TrackRowCover`, so every playing mark on a cover is the same white one. `SongTile` also watches `isPlayingProvider`, for its
current row only, to pass `paused` to the card; the play button and the waveform seek bar watch it too.

## Queue UI

The queue content is shared by the mobile sheet and the desktop right panel. Widgets live in
`playback/ui/queue/` (no library imports); the row menu, the ♥ and navigation to the library live in
`screens/now_playing/ui/` (`queue_row_menu.dart`, `track_navigation.dart`; the ♥ is the library's `SongFavoriteButton`) and are handed
to the list as hooks (`QueueRowMenu`, `QueueRowFavorite`, `QueueRowSelection`). `QueuePanel(host: sheet | panel)` composes them. On the panel the shell draws the header ("Queue" and ✕); `QueuePanel` adds the line under it: counts left (`N tracks · time left`; the tooltip has the playing position, and the whole line first when the panel cut it short; 40 dp action buttons with 8 dp between them, about 164 dp for the line), Shuffle, Add tracks (soon), Clean up, Save as playlist | ⋮ right, no footer.

- **List** (`queue_list.dart`): one `ReorderableListView.builder`, fixed row extent (`KMediaCard.extentOf` for the text scale in effect, the same height as a library song row; `QueueRowSize` picks the handle size, 48 dp mobile and 40 dp desktop, long press selects on both shells when the host gives a selection hook (without one: menu on mobile, nothing on desktop), and Delete on desktop), keys by
  entry id, `buildDefaultDragHandles: false`, bottom padding 72 (plus `bottomInset` while the sheet floats the selection panel). A drop is resolved by the dragged entry's id, not by
  the index the list reports, so an edit during the drag cannot move another entry. A drop is shown at once: the list keeps the pending moves and folds them over the controller's view with `moveInView` (`domain/queue_view_move.dart`, the position rule of `move`), because `ReorderableListView` needs the new order in the next frame while `move` is async; the pending move is dropped when `move` completes (success or failure), in the frame the new view arrives. `QueueScrollController` keeps the
  start offset inside the content (a short queue starts at the top). On open the current row is the second visible. When the text scale changes the extent changes and the list re-anchors to the current row.
- **Rows** (`queue_row.dart`): a flat `KMediaCard` on both shells (full width, no radius): 56 dp cover (radius 10),
  title / artists (`trackArtistLine`) / `album • year` (`trackAlbumLine`, both in `media/domain/track_lines.dart`),
  duration over the host's ♥ (`QueueRowFavorite`, null = none), then the drag handle and a ⋮ (`KMoreButton`, always
  visible). The handle is the card's `accessory`, right before ⋮, on both shells (cursor grab on desktop); it is a
  `ReorderableDragStartListener` that swallows taps and has no long-press of its own. Current = the `KRowColors.playingGradient` (`primaryContainer` to `tertiaryContainer`)
  (icons take the card ink) plus `KEqualizerIcon` over the cover under a scrim (play glyph when paused), announced as
  "Now playing"; other rows have the neutral `KRowColors.fill`; played rows are dimmed to 50 %; tap plays (the current row ignores it); Enter plays and Delete removes a focused desktop row.
  Both shells: a long press on the row selects it (light tick on mobile; while selecting it toggles, so it also deselects; the
  screen-reader action reads "Select" / "Deselect"), except one that starts on the handle (a custom long-press
  recognizer skips it), so hold-then-move drags. Without a `QueueRowSelection` the long press opens the menu on mobile and does nothing on desktop. The menu
  is on ⋮ (and right click / Menu key on desktop). The ⋮ passes `viaKeyboard`, and a menu opened that way focuses its
  first row. A row whose info has not loaded is the card's `loading` skeleton of the same height.
- **Selection** (`QueueRowSelection` in `queue_row_hooks.dart`, optional on `QueueList` / `QueueRow`; null = no
  selection): the host supplies `isSelected(trackId)` (a `ProviderListenable<bool>` per track, so a row rebuilds only
  when its own track flips), `selecting` and `onSelect(item, {range})`. Every occurrence of a selected track shows
  selected (`KMediaCard.selected`: tint and ✓ over the cover; the ✓ replaces the equalizer and stays fully opaque on a
  dimmed played row). A tap goes through `songClick` (`hilody_ui`): Shift = range, Ctrl / ⌘ or an existing selection =
  toggle (also on the current row), else play. Swipe-remove and handle reorder work while selecting. The host
  (`screens/now_playing`) wires it to the app-wide selection: `QueueSelection` (`state/queue_selection.dart`) keeps the
  Shift anchor as an **entry id** (a track can be queued twice), selects the tracks of the entries between the anchor's
  and the clicked entry's current positions (read from `queueViewProvider` at click time), and ignores the anchor
  (Shift is a plain select) when the selection is empty, the anchor's track is no longer selected or its entry left the queue. Entry points: long press on
  a row (both shells), Ctrl / Shift click, row menu "Select" / "Deselect" (placed like the library song menu), and the head ⋮ "Select
  several" (`QueueMoreMenu.onSelectMany`: selects the current song; dimmed with no current entry).
  On the sheet host `QueuePanel` floats `LibrarySelectionBar` over the end of the list, above the footer (which stays),
  while the selection is not empty; the list takes `bottomInset` so its last row and the locate button clear the
  collapsed panel (`KSelectionPanel.heightFor` plus the gaps; the sheet gives the panel its 8 dp sides and the 12 dp above the footer, the panel has no margin of its own); an open panel may cover the last rows. Known gap: in a
  very short sheet (landscape) the open panel's header can be clipped (Back still collapses it). The desktop panel host shows no selection panel (the shell hides its own under Now Playing).
- **Row infos** (`state/queue_row_infos.dart`): `TrackInfo`s are loaded for the viewport ± 50 rows into a 1 000-entry
  LRU; the window is O(1) from the scroll offset. A `tracks` change reloads only the last window, 1 s after the last
  change. Rows read their own entry with a `select`. The header time ("còn …") is `queueRemainingProvider`.
- **Remove** (`KSwipeActions.remove` from `hilody_ui`, `queue_remove_action.dart`): a horizontal drag covering 70 % of
  the row width (counted from the pointer-down point, either way; a fling alone removes nothing) slides the row out and
  removes it. The side is locked when the drag starts and the offset never crosses zero, so the row never flips side;
  below 70 % the row springs back. The drag reveals no icon and no strip (an icon halfway would read as already
  removed). The moving row fades with its offset: opacity 1.0 at rest down to 0.3 at 70 %, flat at 0.3 beyond, then on
  to 0 during the slide-out after release (`KSwipeGeometry.opacityFor`, derived from the same offset, so a snap-back
  returns to exactly 1.0). The removal starts at release, together with the slide-out; the list hides the row through its
  `_leaving` set with its own `AnimatedOpacity`, which multiplies on top of the row's fade; and if the removal fails the row springs back and shows again. The swipe is also a semantics action
  ("Remove from queue"). A row being removed is kept hidden by the list (`_leaving` entry ids) even if it is remounted
  by an undo above it. Trackpad pans are ignored. It is not a `Dismissible` because that one wants the row gone in the
  same frame while the removal is persisted first. The toast ("Removed …" / "Removed N tracks", Undo, 4 s) is shown from
  the root navigator's context, so it survives the host closing; undo never reopens a closed host. The player emits no
  notice for a removal, so there is one toast. Removing the last entry calls `onEmptied`.
- **Buttons**: every queue, transport and Now Playing button is a `KIconButton` (icon plus padding, sizes from `KIconSize`); the filled play buttons, the locate button and an open panel toggle keep the Material disc. The mini player ends the flight at a large play (32) and a medium next (24) glyph; the strip glyphs follow `lerpDouble` of the Now Playing and mini player sizes. Title and artist use the M3 text roles (`titleLarge`/`bodyLarge` on Now Playing, `titleMedium`/`bodyMedium` in the strip, interpolated during the flight). On desktop Space presses a focused `KIconButton` instead of play/pause.
- **Locate button** (`queue_locate_button.dart`): 48 dp, bottom right, only while the current row is out of view; arrow by
  direction; rebuilds only when the side changes.
- **Actions** (`queue_actions.dart`, `queue_header.dart`): Shuffle (reshuffles the upcoming and turns shuffle on), Add
  tracks (dimmed "Coming soon"), Clean up (`MenuAnchor`, four choices with counts worked out when
  it opens; 0 = dimmed; opens up on the sheet, down on the panel; the toast counts what the controller removed when the choice ran, not what the menu promised), ⋮ (only "Select several": selects the current song). `QueueSaveButton(onSave:)` is
  enabled while the queue has a track; the host supplies the callback (`playback/` does not import `library/`), and without one it is dimmed "Coming soon". `screens/now_playing` passes
  `saveQueueToPlaylist` (ids in play order, repeats kept, taken at the tap).
- **Row menu** (`screens/now_playing/ui/queue_row_menu.dart`): the **song menu** of that entry (`openSongMenu`, the library's
  renderer: a sheet with handle on mobile, a centred 400 dialog on desktop; ⋮, right click, Menu key). Order: header (`›` = song
  info) | [Play this, Play next (queues a **copy**)] (`leadingGroup`) | the song menu's groups (Go to, lyrics source, add to
  playlist, ♥, edit, Select / Deselect = the **queue selection** (`selectReplacement`, `QueueSelection.toggle`), Ask AI) |
  [Remove from queue] (`beforeAdvanced`, danger, "Delete" hint on the panel only) | Advanced. `queueButtons: false` (no
  footer) and no Now Playing rows. Every queue action first checks the entry is still queued ("That track is no longer in the
  queue"); a track not in the library shows the "not in your library" toast. "Go to" closes the Queue sheet and Now Playing
  (`beforeNavigate`). Delete on a focused row still removes directly.
- **Undo** restores the entry that was current at removal time only if that removal took it out; if the player moved on
  meanwhile, the live current entry stays.

## Now Playing mobile

On mobile, one value in `MobilePlayerPanel` moves between the mini player (0), Now Playing (1) and the queue (2).
The shell keeps routes for lyrics and chat. Each Back action descends one step after the top route or expanded selection panel has closed.

- **State**. The desktop overlay reads `nowPlayingPanelProvider.open`. Mobile also reads `queue`, which survives a round trip through the desktop layout. `goTo` interrupts any live drag and writes the destination before settling. Closing clears both flags and dismisses lyrics.
- **Drag**: a neutral layer in `hilody_ui` (`widgets/pull/`) that knows nothing about the panel. `KPullController` runs the drag and the settle (`KPullDrag` per gesture). `KPullScope` is the ancestor that feeds drags and tracks the first pointer's y. `KPullArea` is the vertical drag area (`DragStartBehavior.down`). `KPullScrollController` / `KPullScrollPosition` hand the list over at the top edge: each move decides whether the list scrolls or the panel moves. The finger slop the list swallowed is carried over, so the panel moves 1:1 from where the page was touched. A downward pull that began while the page was scrolled releases by distance only; a hard fling there stops at the top and does not close.
- **Release**: commits past `KPanelFeel.commitDistance` (100 dp) in either direction, or at any distance on a fling over `KPanelFeel.commitFling` (500 dp/s); otherwise it springs back. A new touch takes over a running movement from where it is. Reduced motion: the panel still follows the finger, release and tap jump, no dip, pieces fade.
- **Feel numbers**: `hilody_ui/lib/src/tokens/k_panel_feel.dart` (`KPanelFeel`). Tests read these values, never copies. Starting values, tuned on the phone:

| Constant | Value | Meaning |
|---|---|---|
| `commitDistance` | 100 dp | slow release commits past it |
| `commitFling` | 500 dp/s | fling commits at any distance |
| `openClose` | spring, stiffness 200, ratio 0.8 | open and close, about 300 ms; the settle stops on arrival |
| `queue` | `KSpring.snappy` | Now Playing ↔ queue |
| `landing` / `landingDip` | `KSpring.gentle` / 6 dp | card dip on landing, critically damped |
| `arriveTolerance` | 1 dp | a settle has arrived within this |
| `pageFadedInAt` | 0.6 | value where Now Playing is fully in over the veil |
| `seekFadeInStart` | 0.75 | Now Playing seek bar fades in over 0.75..1 |
| `tilesFadeInStart` | 0.80 | row of four tiles fades in over 0.80..1 |
| `detailFadeInStart` | 0.90 | heart, time labels and lyric line fade in over 0.90..1 |
| `cardEdgeCollapseStart` | 0.90 | mini card side margins and corners collapse over 0.90..1 |
| `queueFadeOutEnd` | 1.25 | Now Playing controls fade out into the queue, over 1..1.25 |
| `queueTimeFadeOutEnd` | 1.10 | time labels fade out into the queue, over 1..1.10 |
| `pageBehindMinScale` | 0.95 | page behind scales 1.0 → 0.95 over 0..1 |

  `controlsHorizontalProgress(t)` is t² (`KPanelFeel`): Play and Next move sideways late, so they clear the growing cover first.
- **Flying pieces**: cover, title and artist, Play and Next (`FlightSource`, `playback/ui/flight_source.dart`). The cover decodes at one constant size during a flight and swaps gaplessly (`KCover` keeps `gaplessPlayback`). The seek bar and the other Now-Playing-only parts do not fly: they fade in the staggered windows above. The page behind scales (`panelPageBehindScaleKey`) and the bottom bar slides down (`panelBottomBarSlideKey`).
- **Covered layer**: `PanelCoveredLayer` keeps the same widgets in the tree in every state, so pages keep their state. `HeroMode` is off while the panel is up. Once settled open it is `Offstage` (no paint, tickers, focus or semantics).
- **Back**: `MobileShell` asks the panel first (`handleBack`: one stage down, also during a drag or a settle). Routes pushed above the shell (lyrics screen, chat) get Back before the panel, as they sit on top.
- **Links**: a location change to a shell page closes the panel first (a router safety net, `_onRouteChange` → `goTo(0)` after the frame). Going back from chat to Now Playing reopens it without animation (`ai/ui/chat_return.dart`, `open(animate: false)`).
- **Route removed**: `/now-playing` and `NowPlayingPage` no longer exist. `now_playing_registration.dart` registers only the playback seams. `nowPlayingPath` (`screens/now_playing/now_playing_path.dart`) stays as a constant: the chat's page location while the panel is open (`AppShell._syncChatPageLocation`).
- `MobileNowPlaying` (`ui/mobile/`), from top to bottom:
  - Header (`NowPlayingHeader`): 56 at every text size, two bare `onSurface` buttons `[⌄]` and `[⋮]`, no text. It scrolls with the cover
    on a single tinted background. A pull down from the top of the page (header or body) moves the panel; the drag rules are in the section above.
  - Cover: the only flexible block. `NowPlayingScrollPage` (hilody_ui) gives it what the viewport leaves after the fixed blocks, and
    `NowPlayingCoverBox.sideWithin` clamps that to 184..`min(420, width - 64)`, down to a whole dp; the page hands over `giveUp` = 44 (the
    sound bar block of 64 less the old gap of 20), so the least cover is 140. With V the viewport height less the 56 dp header, B the title
    block to the tiles with the sound bar in it (`reservedBelow`, 359.2 at 100 % text) and L the height of the lyric line (88 at 100 %):
    `withLine = V - 8 - 24 - L - 8 - B + 48`. Of the 56 dp tile row, at least 8 stay visible below the sound bar.
  - **Line or card.** If both the width cap and `withLine` reach 192, the sung line stands 24 under the cover and 8 above the title
    in its own tight repaint boundary. The cover takes the smaller limit rounded down. Overflow with full bottom air is
    `side - withLine + 64`. Keep all 16 dp of air when everything fits. For overflow up to 16, spend air first. Between 16 and 17,
    shrink the cover by one dp and spend air. From 17 through 64 the page scrolls by the full overflow. Vertical drags on the
    volume strip or straight up after holding the seek bar can then scroll the page. In card mode the cover gets
    `V - 8 - 24 - B - 16`, the `LyricsCard` stands 20 under the tiles and the page scrolls. The scroll page decides, for every window (landscape
    and 600 to 1199 wide too), and builds only one of them, because a mounted lyrics view asks for the translation. Both do what their state
    offers, else open the lyrics screen through `onOpenLyrics` (see `system-architecture-lyrics.md`).
    It is a `CustomScrollView` with one box, because `SingleChildScrollView` snaps an iOS overscroll back on every relayout.
  - Title block: always three lines, title, artist, album; a missing one keeps its empty line, a long one scrolls (`KMarqueeText`). The ♥ is
    at its end. The queue flight carries title and artist; the album and the ♥ hide meanwhile.
  - `NowPlayingSeekControls`: seek slot, `PlaybackTimeRow`, gap 8, controls. On this page the format line in the time row is a button
    (`onFormat`, the row and the gap under it) that opens the song info at its audio group; every tap on the band seeks, the two times do
    nothing. The lyrics footer has no such button: there a translucent strip exactly over the time row and the gap, as wide as the play disc,
    plays / pauses on a tap and adds no semantics.
  - Controls (`NowPlayingControls` in a `KTransportRow`: `[Previous 32 · Play 72 · Next 32]` centred, Previous and Next `prominent` (`onSurface` at rest, also in the lyrics footer; the player bar, mini player and desktop column keep `onSurfaceVariant`; the flying Next of the queue sheet blends the two with the flight progress when it starts from the page, `FlightLook.prominentNext`), gap 12, Shuffle and Repeat 24 each centred between the column edge and the outer glyph; Repeat opens its menu above).
  - Sound bar (`NowPlayingSoundBar`, `playback/ui/sound/`): between the controls and the tiles, 8 above and 8 below (`blockHeight` 64),
    48 high, no ground, always shown on every system, never locked or dimmed. It reaches 12 outside the 24 column of the tiles on both
    sides (the page pads it by 12) and is tappable there. Mute speaker, a volume strip that changes only by a sideways drag (a drag that is
    more vertical than sideways never changes the level, it scrolls the page where there is something to scroll; a tap does nothing; it does not swipe the cover; on a fixed-volume output the strip and the speaker look the same but take no finger, focus or reader step, and the level is still read; the bar has its own repaint boundary), and the options button that opens the sound sheet
    (`showSoundSheet`, focus back on the button) and shows `1,25×` (the speed always has two decimals: `1,00×`, `0,50×`) when the speed is not 1,00×. The window keeps the hold of the bottom bar
    while a keyboard is up (`SafeArea.maintainBottomViewPadding`), so the cover does not grow behind a dialog's keyboard.
  - Tiles (`NowPlayingButtonRow`): a `KActionTileRow` of four 56 dp `KActionTile`s, icon 24, gap 4, caption under it: the place in the queue
    (`2/11`), Hỏi AI (disabled), Hẹn giờ, Playlist (adds the playing song). Captions show on all four or none, never an ellipsis; the row's
    captions list holds the widest queue place and sleep value, so nothing is measured again on a tick.

  - **Hide lyrics** keeps the cover calculation unchanged. The line and its 8 dp gap collapse together (96 dp at normal scale, 184 at double scale), or the card and its gap disappear. Only hiding animates. Show again in the SnackBar and Show lyrics after Lyrics source in the mobile menu restore the block immediately. On entry change, restoration waits for all page pointers to lift and for `kDoubleTapTimeout` after the last Next or Previous button or cover swipe.
  There is no card with the play count; that is in the song info. Except for Hide, every block has a height fixed per text scale, so nothing moves between
  songs, lyrics lines or lyrics states. It sits on `CoverTintBackground` fed by `playingCoverColorsProvider`; the seed of the playing cover also themes the app (see "Playing cover and app theme").
  It owns a `FlightSource` (cover, text, play, next pieces) for the queue flights.
- **Lyrics screen** (`ui/mobile/lyrics_screen_route.dart`, `lyrics_screen.dart`, `lyrics_screen_header.dart`): a full-screen
  `KPullPageRoute` on the root navigator at every width. It springs up over Now Playing on the cover tint
  (`KPanelFeel.openClose`, instant under reduced motion). The page is opaque at rest. A pull reveals the dimmed panel underneath.
  Header 56 (`[⌄]`, cover 40, title / artist, the lyrics source button, the live `TranslateButton` (opens "Dịch lời"; see
  `system-architecture-lyrics-translation.md` § Entry points), `[♥]`), `LyricsBody(surface: screen)`, footer (waveform seek slot, time row, gap 8, then
  Shuffle 20 · Previous 24 · Play 56 (icon 32) · Next 24 · Repeat 20 in a `KTransportRow`, the compact `NowPlayingControls`).
  Close with ⌄, Back, Esc or a downward pull on the header, footer or past the top of the lyrics.
  A fling of at least 500 dp/s takes priority in either direction (down closes, up returns). Otherwise a pull of at least
  100 dp closes the page. Shorter pulls and cancellations spring back.
  The route pops itself on a committed pull. `closeLyricsScreen(route, {animated})` handles explicit dismissal and loss of the
  current track. It skips inactive or closing routes, pops the top route when animated and otherwise removes that specific route.
  `MobilePlayerPanel` keeps the route it opened and removes it without animation before collapsing or leaving stage 1.
- The cover box is `hilody_ui` `NowPlayingCoverBox` (`min(420, width - 64)`, radius 20); the page gives it the full
  width and pads the other rows.
- `CoverSwiper` is a plain widget (entry id, has previous/next, callbacks): left = next, right = previous; 25 % of the
  width of the drawn cover (`heightBudget`, as the cover box) or a fling over 160 dp/s commits; where there is no track to go to the cover moves at most 30 % and
  springs back (the buttons raise the notices). With either repeat-all mode the last entry's left swipe wraps to the first, like Next (reshuffled: a new pass); under plain repeat all the first entry's right swipe goes to the last, like Previous. The new cover slides in when the entry id changes; if it never does, the
  cover comes back after 800 ms.
- **⋮ = the song menu** (`now_playing_song_menu.dart`, `openNowPlayingSongMenu`; both shells, the old "More" sheet and dropdown are gone): `openSongMenu` for the
  playing song with `aroundLyrics` (Hẹn giờ ngủ before the lyrics row; Dịch lời… soon and Hiệu ứng hình ảnh Pro after it), no Select row, no queue footer.
  The lyrics row opens "Lời cho bài này" with `followsPlaying: true`. "Đi tới …" closes Now Playing first (`beforeNavigate`). Sleep timer opens on the root navigator
  with the ⋮ as `returnFocus`. A song not in the library (or nothing playing) shows the "not in your library" toast. The menu keeps the song it was opened for. The ♥ row is `isFavoriteProvider`, the same value as the Now Playing ♥.
- **Lyrics source** (`LyricsSourceButton`, `lyrics/ui/`): opens "Lời cho bài này" (`showLyricsForTrack(followsPlaying: true)`).
  Mobile: first of the trailing buttons of the lyrics screen header (source, Dịch, heart sit together in one `Row`, no gap),
  the lyrics screen's off-state button, and the ⋮ sheet item; the sheet's opener is built from the page context before
  the sheet opens and runs after its pop. Desktop: header button after playlist-add and before Dịch (right-click turns the
  song's lyrics off or on), `L` (same guards as `V`: no modifier, no text field, no floating surface), the ⋮ item. The
  header and `L` open the modal through `NowPlayingChrome.whilePinned` (the header stays shown; the unpin is skipped when
  Now Playing left the tree). The side pane's off-state button opens it without a pin (it has no chrome handle).
- The header line under the position is the current track's album (empty when it has none). It opens nothing.

## Queue stage and flights (mobile)

The Queue tile opens stage 2. Holding the mini player or using its Queue accessibility action goes through stage 1 in a single settle. Closing always returns to Now Playing.

- A swipe up opens the queue only if it started at the end of the page. A fitting page accepts both directions. A downward drag that reaches the top of the queue list continues into the panel in the same gesture. Reordering and horizontal swipes keep their own gestures.
- A swipe mounts `QueueStage` as soon as the value exceeds 1. The Queue tile builds the sheet before starting the spring. A hold from the mini player builds Now Playing in one frame and the queue in the next, then starts the spring. Restoring stage 2 or jumping there without animation mounts both in the same frame. The queue unmounts when the panel settles at 1 or 0.
- Panel rebuilds reuse the Now Playing page for each opening and the queue sheet for each queue visit. Now Playing keeps its scroll offset under the sheet. The library stays offstage at values of 1 and above, including during queue motion. At rest the covered pages have no paint, tickers, focus, semantics or heroes.
- The cover tint fades into the strip alone. The list travels from the bottom edge to just below `KQueueStripGeometry.height`. The panel owns the two `FlightSource` objects. `KSharedFlight` draws the cover, title, Play and Next at progress `clamp(value − 1, 0, 1)`. At rest those pieces are live controls. Tapping the cover, title or strip ground closes the queue.
- Removing the last entry collapses the panel. Undo restores the mini player. The queue has its own scaffold for notices above the footer.
- Chat opens a full-height `showKSheet` with `QueuePanel` and no strip. Back returns to the conversation. A library link first closes the sheet, the panel and chat so the shell can open its destination.

## Now Playing desktop

A port of the old app's screen (`~/dev/hilody/lib/features/player/now_playing/`), as an overlay of the desktop shell.

- **Overlay** (`shell/ui/desktop_now_playing_overlay.dart`): a child of `DesktopShell`'s left `Stack`, after the left region, so
  it covers the sidebar, the page and the player bar's place, under the top bar, and never the right panel (a sibling of that
  `Stack`). It slides up in 500 ms with the old curve `Cubic(0.65, 0.05, 0.36, 1)` (the one timed curve kept over a spring).
  The screen exists only while the panel is open or leaving. When the slide ends it sets `covered`, and the shell takes the left
  region `Offstage` (state kept, nothing painted); when closing starts `covered` is cleared in the same frame. Under reduced motion
  both are instant. The overlay is pointer-opaque and gives focus back to what had it before. The screen has its own `Scaffold`,
  so toasts show on top of it.
- **Closing**: the chevron, Esc (handled inside the screen's focus scope, before the history input), the mouse Back button and
  Esc with no focus (`interceptBack`), a location change (`DesktopShell` closes the panel after the frame), the shell turning mobile
  (`DesktopShell.dispose` does nothing; on a phone the panel is `MobilePlayerPanel`, see Now Playing mobile).
  Widening with the mobile page open is the page's job (see Now Playing mobile).
- **Screen** (`screens/now_playing/ui/desktop/`): `DesktopNowPlaying` (focus, Esc, `V`, tint, transparent `Scaffold`) over
  `DesktopNowPlayingBody` (auto-hiding header, then the body of the current view, 300 ms cross-fade, the outgoing body ignores
  pointer and focus). Three views, `NowPlayingViewMode` (`state/desktop_view.dart`): split (column + lyrics), lyrics only (lyrics with
  the strip) and cover only (the column over the whole body). `V` and the header button go to the next one, only with no modifier, no
  menu open, no text field focused and no pointer held on a seek bar; the choice lives in `nowPlayingViewModeProvider` for the session
  and a new container starts in split. `L` and `T` work in every view (the lyrics modal and the translation setting do not need the
  lyrics on screen); `T` is ignored without lyrics, both with the same guards. Ctrl+R (`handleDesktopPlaybackKey`) steps the Repeat
  mode like a tap (one step per press, same guards as Ctrl+S). A view switch with the focus inside the leaving body gives the focus to
  the screen first, so it does not fall back to some other button.
- **Header** (`desktop_now_playing_header.dart`, 64 dp): `[⌄] [view button: icon = view on screen, tooltip = next view (V)] | [♥] [sleep timer] [volume]`
  and, on the right, `[add to playlist] [lyrics source] [Translate chip] [ask AI] [⋮]` (Tab follows this order). No Shuffle or Repeat (they are in the track column), no window buttons. The ⋮ (a `KIconButton`) opens the song menu (a 400 dp dialog) inside `NowPlayingChrome.whilePinned`,
  so the header stays shown until the menu and any dialog opened from it close (dismissed, chosen, or the header disposed). `now_playing_auto_hide.dart` is the old controller
  as it was: hides after 3 s still, shows on a move (throttled to 300 ms) or any key, pinned while the pointer is on the header or the
  track column or a menu is open, hidden at once when the pointer leaves the window; after a seek drag that left it hides at the release, unless the pointer came back
  (`pointerBack`); a menu or dialog over the screen is no reason, its close starts the usual 3 s; a touch shows it too (touch sends no hover).
  A pointer pressed on the column or the strip is a hold (`AutoHidePin.holdPointer`, `AutoHideController.holdPointer` / `releasePointer`):
  from the press to its up or cancel, or until the area leaves the tree, the chrome stays shown wherever the pointer goes and `V` and
  the view button and the strip's cover button do nothing (`isHeld`), so a seek drag can neither fade away nor outlive its body. In the cover-only
  view only the block (cover, text, controls) pins, not the empty sides of a wide body. The Repeat menu lies outside the column, so
  `RepeatButton.onMenuOpen` / `onMenuClose` (`NowPlayingChrome.pinFloating` / `unpinFloating`) hold the header while it is open; `V`, `L` and `T`
  ignore keys meanwhile.
- **Split geometry** (`hilody_ui` `now_playing_split_geometry.dart`, `now_playing_split_layout.dart`): column 42 % of the body clamped
  to 300..600; padding 24 / 16; cover side = min(column inner width, 500, body height - reserve - padding), at least 96; gaps 24 / 16, time row (16 dp, grows with the text scale; `KTimeRow.heightFor`) right under the seek slot, 4 dp to the
  transport row of 52; the text reserve counts two title lines (26 bold), an artist line and an album line under the text scale. The
  reserve is fixed, so a wrapping title or a late album moves nothing; a window too short even for 96 scales the block down
  (`FittedBox`). `DesktopTrackColumn` draws cover (radius 32, shadow), title, artist and album lines (each a link to the library),
  the 72 dp seek slot, the shared `PlaybackTimeRow` (elapsed, format line, total) and a `KTransportRow`: Shuffle 24 · Previous 32 ·
  Play (filled disc 48, icon 24) · Next 32 (20 apart) · Repeat 24, whose menu opens upwards. `RepeatButton` wraps itself in a
  `Semantics(container: true)` group: its `KContextRegion` gesture handler above the button's node otherwise trips a semantics assertion
  (`!child.attached`) when a sibling's semantics change, e.g. the header fading out while a snack bar goes (`translate_entry_test`,
  "right-click and T toggle translation", fails without it). The time row has its own repaint layer.
  `SplitMetrics` carries two widths: `blockWidth` (cover and title) and `seekWidth` (band, time row, transport row); equal in the split
  view. The seek length is `splitSeekWidth(bodyWidth)` (`clamp(0.42 x width, 300, 600) - 48`) in every view.
- **Cover only** (`now_playing_cover_only_layout.dart`): the column over the whole body; cover as large as the height allows (side
  margin 32, at least 96, no 500 cap, radius 32); cover and title in a block `max(cover, 560)` wide, the seek band, time row and
  transport row at the shared length, centred in it. They stay shown when the header hides. Toasts stand above the seek band there, above
  the strip in lyrics only, beside the column in split (`DesktopSnackBarTheme`; cover only: `coverOnlyControlsInset`, from the same
  geometry as the layout, so it also holds when the block is scaled down or has room under it).
- **Lyrics only** (`desktop_lyrics_strip.dart`): `DesktopSidePane(mode: lyricsOnly)` (no tab bar, lines 36, margin 12 %) with the
  strip height free under it (`KNowPlayingStrip.heightFor`, kept when the strip hides). `KNowPlayingStrip` (`hilody_ui`) over the
  bottom: gradient clear to 85 % surface at a quarter; cover button 48 (back to split), title 16 and artist 12 taking the room left,
  elapsed, the shared-length seek band, total, Shuffle, Previous, Play, Next, Repeat (menu upwards, holds the chrome). The seek group is
  centred in the body while both sides fit. A narrow body (780 with the chat open) gives way in order: the title is cut and dropped below
  72, the group moves off centre, only then the bar shortens (not under 160); times and controls are never cut (`KStripPlan`). Height =
  `max(72, two text lines)`. Play has 8 dp of air on each side. The strip is inside `AutoHide(holdPointer, excludeWhenHidden)`: hidden,
  it is not clickable or read by a screen reader and Tab skips it (a button that already has the focus keeps it, so its first key acts and
  shows the strip). The cover button is a `KPressable` with the keyboard ring. Nothing is shown without a song.
- **Side pane** (`desktop_side_pane.dart`): only the lyrics, titled like one tab with no other tab in split view; the body is `LyricsBody(surface: tab,
  coverColumnShown: mode == split)` (the pane takes its `mode` as a parameter, so a fading pane keeps its look): sizes 28 / 40 with the cover column, 36 / 12 % without, 22 / 24 below a 900 dp pane. The queue is not here: it is the shell's right panel (see UI: widgets and shell). The player bar's Lyrics, cover and
  expand buttons open the screen.
- **Queue nav item**: a dimmed "Coming soon" on both shells (saved queues, no mockup yet). The live queue is the right panel (desktop;
  top bar or player bar button) and the sheet (mobile; mini player long press, Queue button of Now Playing).
- **Left out of the port**: the narrow tabs layout (it is the mobile page).
- **Waveform**: `NowPlayingSeekSlot` holds `PlaybackWaveformSeekBar` in a 72 dp slot (`nowPlayingSeekSlotHeight = seekBandHeight`), the same on the mobile page, the desktop track column and the lyrics screen footer (see Waveform).

## Waveform

Levels for the Now Playing seek bar on both shells. The mini player and the player bar keep the flat `KSeekBar`.

A remote (plugin) entry has no waveform: the loader's `pathOf` is null for anything but a `LocalFile`, so the bar shows its ★ fallback (see Playable resolver).

**Style setting.** `playback.seek_bar_style` (`playback/domain/seek_bar_style.dart`, `SeekBarStyle` bars (default) | dots | line | mirror | squiggle | strands | flat, stored through `seekStyleChoiceProvider`), chosen on Settings > Appearance > Seek bar (cards below); fallback and option groups in the settings table. `needsWaveform(style, squiggleOptions, strandsOptions)` is true for the wave kinds and for a chosen squiggle or strands with `motion: music`; `SeekStyleDraw.needsWaveform` applies it to the resolved main (plugin base included). `PlaybackWaveformSeekBar` reads the style through `seekMainDrawProvider` / `seekFallbackDrawProvider` (see Seek bar plugin styles), never the stored choice directly, and watches `waveformProvider` only then; otherwise no decode job starts. Squiggle and strands as the fallback never decode (music behaves as drift). The style picks the bar: the wave kinds a `KWaveformSeekBar` (shapes below), `squiggle` a `KSquiggleSeekBar` (it gets the levels only while its motion is music and they are ready; no levels means drift), `strands` a `KStrandsSeekBar` (2–4 interwoven sine strands, `StrandsSeekOptions` default `count: four`, `amplitude: mid`, `motion: music`, `thumb: bar`; contrast-stretches and window-averages `levels` over `levelsDuration`, falls back to drift when no levels, settles to 72 % at 0 fps on pause, pinches through `dot` or custom plugin thumb, `SeekPaintMode.height` blends across strands), `flat` a `KFlatStyledSeekBar` (no status, no phase machine, no ticker of its own unless an effect runs). A squiggle or strands that follows the music never draws the waveform bar.

**Seek bar page** (`screens/settings/ui/appearance/`, no `data/` or `database/` imports; content width `KLayout.settingsWide` = 760 through `SettingsScaffold(maxWidth:)`, every other settings page keeps 720). No caption under the header and no plugin block. Two blocks:

- **Preview** (`seek_bar_preview_card.dart`): `SeekPreviewCard` holds a `SeekDemoBar` (the chosen style at its group's stored options, drawn by `buildSeekStyleBar` in `seek_bar_previews.dart` over a fixed sample waveform that is always ready, so the ★ fallback never shows), the elapsed and total time, a play / pause button and the hint line. Tap, drag, drag-up cancel and the keys seek only the pretend clock; the page never reads `PlayerController` or any real playback provider.
- **Style** (`SetupSection` with the ⓘ `settingsSeekBarStylesHint`, long form): one `KPreviewCardGroup` card per `SeekBarStyle` (names and captions in `seek_bar_style_labels.dart`; `seekBarStyleTitle` is also used by the Appearance row). Choosing a card writes `seekStyleChoiceProvider` only (a stored `waveform` still shows Bars without being rewritten). Columns come from the group (`KPreviewCardGroup.columnsFor`: 2 mobile, 3 desktop, 1 from 200 % text). Each card preview (`SeekStylePreview`) is the real renderer, drawing the whole 72 dp band scaled to a 56 dp card (`KScaledBand`, `seekPreviewHeight`), at the stored options of its group (so styles compare at the same density and colour) and position 0.38; it has no input and no semantics. Only the chosen card animates (`SeekStylePreview(animate:)`; the others draw the still frame). The ★ on a card (`fallback`) is a passive mark of the style shown while a track has no waveform: it is never a button. The last row of the section, "While a track has no waveform · Use ★ {style}" (`SetupValueRow`), opens `showSeekBarFallbackPicker` (`seek_bar_fallback_picker.dart`): a `SelectionPickerPresentation.sheet` single-choice picker of the styles that need no waveform (Squiggle, Strands, Flat bar) as icon rows with a still 96 x 48 picture, chosen row tinted and bold with no ✓, closing on choice. What is marked and selected is the **shown** value (`seekBarFallbackShownProvider` in `installed_seek_styles_provider.dart`: the resolver's drawn ★ reduced to the built-in kind it is based on, so an unreadable or ineligible ★ plugin reads Thanh phẳng; the stored built-in value while a plugin ★ is pending); a choice is written to `seekBarFallbackProvider` whenever it differs from the **stored** value and never touches the chosen style. The chosen card ends its title line with a passive ⚙; a second tap (Enter / Space with focus) on it — or a long press (`KSeekStyleCard.onLongPress`) on any built-in or plugin card, selected or not — opens `SeekBarStyleSheet` (`showSeekBarStyleSheet`) through `showKAdaptiveSheet` (bottom sheet on the mobile shell, 400 side sheet on desktop, over the whole window). The page header carries one 🛍 button that opens the plugin store filtered to seek bar styles (`PluginPaths.storeForKind('seekbar')`).

**Shared seek bar colour** (`playback/domain/seek_paint.dart`, key `playback.seek_bar_paint`, `seekPaintProvider`). One `SeekPaint {mode, a, b}` for every built-in kind (the Màu section of the page): `mode` is `SeekPaintMode` solid (Một màu) | gradient (Chuyển màu) | height (Theo độ cao); `a` is Màu / Đầu / Thấp and `b` is Cuối / Cao, each a `SeekBoxColour`: `SeekBoxApp` (JSON `"app"`) or `SeekBoxCustom(argb)` (`"#RRGGBB"`, alpha always opaque; `parseHexColor` also reads `RRGGBB` and drops the alpha of `RRGGBBAA`). `b` is kept while hidden in solid mode, so `isDefault` (the ↺ rule) is false for any difference. A bad field takes its own default (`enumFieldOr` for the mode, `app` for a box); a non-map throws, so the setting reads the default. Equal objects compare equal, so decoding the same JSON again does not notify twice. The retired keys `playback.seek_bar_color` and `playback.seek_bar_plugins_follow` are never read, and `played` is gone from the wave and flat options: there is no migration (unreleased; a dev build shows Một màu on app colours once).

### Seek bar plugin styles

A seek bar plugin (kind `seekbar`, declarative, no code) is a style stored as `plugin:<installId>` in `playback.seek_bar_style` and `playback.seek_bar_fallback` (install id: stable across updates). `PlaybackWaveformSeekBar` renders it (Now Playing, desktop track column and lyrics footer share it); the style page selects nothing yet (it comes with the plugin settings UI), so only a stored value reaches it.

- **Choice** (`playback/domain/seek_style_choice.dart`): `SeekStyleChoice` = `BuiltinSeekStyle` | `PluginSeekStyle(installId)`, `SeekFallbackChoice` = `BuiltinFallback` | `PluginFallback(installId)`, value equality. `seekPluginPrefix` and the codec live there; an id that fails `isInstallIdShape` is a bad value (default). Providers `seekStyleChoiceProvider` / `seekFallbackChoiceProvider` hold the stored choices; `seekFallbackChoiceProvider` reads the same key as `seekBarFallbackProvider`, which still reads built-in names only (a stored plugin value reads its default).
- **Installed styles** (`state/installed_seek_styles_provider.dart`): `installedSeekStylesProvider` lists every `seekbar` plugin as `InstalledSeekStyle` (name, author, description, parsed `SeekbarSpec`, `packageDir`, `revision`), sorted by name then id, inside `InstalledSeekStyles` (value equality). A stored manifest is read with the `seekbar` block lenient when the strict check no longer accepts it (`parseManifest(lenientSeekbar: true)`, install stays strict). A plugin is **unreadable** (`UnreadableReason`) when its manifest no longer parses otherwise, or `pluginAlertsProvider` flags it `broken`, `packageMissing` or `reinstallFromFile`: the app's one broken-plugin detection, not a second check. The first load is `AsyncLoading` (plugins and alerts); later alert reloads (a new plugin installing) keep the last list.
- **Resolver** (`domain/seek_style_resolver.dart`, `resolvedSeekStyleProvider`): stored choices + installed styles give `ResolvedSeekStyles {main, fallback, shownMain, shownFallback, unreadableMain, unreadableFallback}`. `main` / `fallback` are the stored values, never rewritten; `shown*` is what is drawn and marked. A missing or unreadable main plugin shows Vạch (`bars`) and (when the row exists) sets `unreadableMain`; a ★ plugin that is missing, unreadable or whose base is not flat or squiggle shows Thanh phẳng. **Pending:** Now Playing holds its band on `mainPending` only (`fallbackPending` matters only while a song has no waveform). While the installed styles load, a stored `plugin:` value has `shown* == null`: Now Playing holds its band empty (no Vạch frame, no waveform decode, no notice); built-in values resolve at once. `drawnNeedsWaveform` is the waveform rule for the resolved main (wave base: yes; squiggle base: only motion `music`; flat: never).
- **Origin and locks** (`domain/plugin_style_origin.dart`, imports the spec with `as spec`): Callers use the `PluginStyleOrigin` methods (`waveOptions`, `squiggleOptions`, `flatOptions`, `withValue`, `withoutKey`, `changedKeys`, `usesMyColour`) so origin and locks always travel together. `pluginOrigin(spec)` gives the values the plugin starts from (its `track` values over the app defaults; plugin `hide` is the app's `hidden`) and the locked rows: wave `feedback` and flat `effect` are always off; squiggle / flat `thumb` is `none` and locked when the spec has an image or Lottie thumb. `SeekStyleTuning` stores only differences from that origin under `plugin:<id>`, ignores locked keys on read and write, ignores keys of another group when the plugin's base changed (dropped at the next write), and keeps `colour` (`plugin` \| `mine`) only for a plugin with own colours. `hasOwnColours(spec)` is true only when `colors.primary` or `colors.secondary` is a `#hex`; role-only colours follow the page Màu.
- **Skin loading** (`state/seek_skin_providers.dart`, `data/seek_skin_loader.dart`, `state/seek_skin_queue.dart`): `seekSkinProvider((style: InstalledSeekStyle, dpr))` (autoDispose family; the key comes from a loaded, readable `DrawnPlugin`, so the provider never reads the plugin list) decodes the sprite thumb and the emitter image into a `DecodedSkin` which owns them. It never rebuilds (an update changes the style's `packageDir` and `revision`, so a new key), decodes at most two skins at once through `SeekSkinQueue`, drops a queued job whose provider was disposed, and disposes images that arrive after dispose and every image with the provider, each exactly once. The loader re-checks the header caps, decodes at most 3 x the box (device pixels), refuses a multi-frame image, and returns errors as values (a skin without that image, reason in `DecodedSkin.problems`); its 2 s time box only stops waiting, and an image that arrives late is disposed. Consumers use a skin only while `hasValue && !isLoading`. A Lottie thumb is held to the Lottie rules again by `SeekSkinLoader.decodeLottie` (a failing file gives a refusal, reason in `problems`, the skin is drawn without the thumb), then parsed by `KLottieThumb.decode` (hilody_ui, 2 s time box) into `DecodedSkin.lottie`. `packageSkinProvider(HeldSkinPackage)` decodes a package the install screen still holds.
- **Skin layer** (`packages/hilody_ui/.../media/k_seek_skin*.dart`, `skin_overlay_painter.dart`, `skin_particles.dart`): `KSeekSkinLayer` draws a plugin's decor around any built-in seek track and has no input or semantics (`IgnorePointer` + `ExcludeSemantics`; the host's gesture area keeps both). The data is app-agnostic: `KSeekSkin` (`primary` / `secondary` as `KSkinRoleColor` | `KSkinFixedColor`, `baseline` 0.2..0.9, `glow` 0..16, `KSkinThumb` (`KSpriteThumb`), `KSkinEmitter`); the app maps `SeekbarSpec` + `DecodedSkin` into it. `resolveSkinColours(skin, app, page, source:)` (`KSkinColourSource` plugin / mine / page) gives the track colours and the tints: own (plugin `#hex` colours kept) = plugin track, roles `primary` -> its primary, `secondary` / `tertiary` -> its secondary (else primary); not own = the page colours (`primary` -> `page.a`, `secondary` / `tertiary` -> `page.b`), `#hex` tints fixed under `page`, `page.a` under `mine`; `onSurface*` always from the app. The glow is not the layer's: the caller sets `look.glowSigma = skin.glowSigma` (and `look.colors = colours.track`) and each painter (waveform band, squiggle, flat) draws its body once into a `saveLayer` (blur + colour A at 0.9, `seek_glow.dart`) before drawing it normally: one track widget, one ticker. The layer clips to the band (squiggle and flat too: the layer sits outside their 6 dp padding), shifts track + overlay by `(baseline - 0.5) x seekBandHeight` (the `underlay`, the waveform bar's ★ fallback, is not shifted), then the overlay (in its own `RepaintBoundary`, so ticks never repaint the track): particles (one 60-slot `Float32List`, seeded xorshift, dt <= 50 ms, spawn only while playing and seekable, alpha follows the clock's energy) and the thumb (sizes capped at 64 x 72). One `SeekClock` runs only while the skin has an emitter or an animated thumb, motion is allowed and `playing`; `animate: false` or reduced motion = paused frame, no particles, no frames. Hosts: `KSeekBand` (squiggle, flat; layer over the whole band with `inset: seekInset`, track inside the 6 dp padding), `KWaveformSeekBar` (layer over the whole band with `inset: seekInset`; its keyboard focus line is drawn by `SeekFocusLinePainter` outside the shift).
- **Wiring in the bar** (`state/seek_style_draw_provider.dart`, `domain/seek_style_draw.dart`, `ui/seek_style_render.dart`, `ui/seek_skin_mapping.dart`, `ui/playback_waveform_seek_bar.dart`): `seekMainDrawProvider` / `seekFallbackDrawProvider` give a `SeekStyleDraw` per shown style (null = pending): the drawn style, its base, the options of that base only (built-in: the style's tuning; plugin: `PluginStyleOrigin` origin + the user's sparse overrides with the locks applied) and `SeekColourSource` (`plugin` = own `#hex` colours kept, `mine` = the user chose "Màu của tôi", `page` = no own colours or a built-in style). Compared by value, so another style's tuning never rebuilds the bar. `renderSeekStyle` turns a draw into the looks: the skin comes from `skinBaseOf(spec)` (colours, baseline, glow; no images) and, once `seekSkinProvider((style, dpr))` has a settled value, `skinOf(spec, DecodedSkin)` (sprite thumb and emitter; a missing, refused or disposed image leaves its decor out; a Lottie thumb becomes `decoded.lottie.configured(size, anchor, recolor, pausedFrame)`, sharing one parse); `resolveSkinColours` gives `track` colours that go on the look (`look.colors`, `look.glowSigma = skin.glowSigma`). Colour rule: with own colours (`plugin`) the fill is the plugin's `track.color` (wave `solid | grad | height`, flat `solid | grad`, squiggle solid); under `mine`, `page` and for built-in styles the fill is the page Kiểu tô (`SeekPaint.mode`), never `track.color`. The bar holds the slot empty (`SizedBox.shrink`, the slot keeps its 72 dp) while the main style is pending, decodes no waveform and starts no skin decode; an unreadable or removed main plugin draws Vạch and keeps the stored value; the skin provider is watched only for the plugin that is drawn (the ★ plugin's only under a wave main), so a style change or removal releases the old images with the old key. A wave main passes its skin to `KWaveformSeekBar` (overlay over the ★); a ★ plugin (flat or squiggle base only, else Thanh phẳng) is its own `KSeekSkinLayer` around a `KSquiggleTrack` / `KFlatSeekTrack` inside the fallback slot (state already inset: `inset: 0`; a squiggle ★ drifts), with the ★ plugin's own options and colours. A pending ★ draws nothing. Mini player and player bar keep the flat bar and never read any of this. The Giao diện row shows the drawn style's title (`seekBarDrawnTitle`: the plugin's name, Vạch for a missing or unreadable one, empty while pending).

`seekColoursOf(paint, scheme)` (`playback/ui/seek_bar_look.dart`) turns it into `KSeekColors? {a, b}` in painter slots (`a` = the painters' `primary` slot, `b` = the `tertiary` slot), or null when every box in use is `app` (painters then read the scheme: the default output is unchanged; a hidden box B in solid mode does not count). The app colour of a box depends on the mode: Màu / Đầu = `primary`, Cuối = `tertiary`; in height mode Thấp (box A) = `tertiary` and Cao (box B) = `primary`. A custom colour is toned for the brightness of the bar's own `Theme` (`seekToneOf`: HCT hue and chroma kept, tone 40 on light and 80 on dark, memo of 32). Solid gives `a = b = box A`; gradient `a = box A, b = box B`; height swaps (`a` = Cao = box B, `b` = Thấp = box A) because the wave painter blends `b` (low bars) to `a` (tall bars). `waveLookOf` takes `played` from the mode; `squiggleLookOf` draws `gradient = mode != solid` and `flatLookOf` `played = solid ? single : gradient` (they have no height to follow, so height draws as a gradient). The mini player and the player bar keep the plain bar and never get colours.

**Màu section of the page** (`screens/settings/ui/appearance/seek_bar_colour_section.dart` + `seek_bar_colour_boxes.dart`, after the style cards). `SetupSection` "Màu" with ⓘ (note for the whole section) and, only while `!paint.isDefault` (a hidden box B counts), an icon `KIconButton` ↺ in the `action` slot; a 40 dp placeholder holds the title row height while it is hidden, and the section passes `inlineAction: true` so `SetupSection` keeps it beside the title at every text scale (the default still drops an action under the title from 1.5×). ↺ writes `SeekPaint.defaults` and shows a snack bar "Đã đặt lại màu." with Hoàn tác, which writes the previous paint back in one write, only while the paint is still the default ↺ wrote. Kiểu tô is a `KSegmentedRow` (solid / gradient / height); under height a line says low bars take the low colour, and names the **drawn** style when it has no height (Lượn / Thanh phẳng: the chosen one, or the ★ style while the playing track has no waveform for a wave style; the waveform status is watched while Kiểu tô is Theo độ cao and a wave style is chosen, which also runs the decoder for the playing track while the page is open; never in solid or gradient). Boxes are always visible `KColorField`s (one in solid; Đầu → Cuối or Thấp → Cao with an arrow, stacked from 200 % text); the dot is `seekBoxColourOf` (app role colour from `seekAppColourOf`, or the picked colour toned), the subtitle is "Màu app · Theo ảnh bìa" or `#RRGGBB`. Under the boxes, only when a visible box is a picked colour, one of three notes: lighter (dark theme and toning changed a colour), darker (light theme and changed), or the general one (unchanged). A tap opens `showKColorPicker` (through the `pickColour` seam of the section; title per box, `initial` = the app colour for an app box or the stored colour for a picked one, `appColor` = the box's app role colour, up to three distinct colours of the playing cover palette as suggestions, `toned` = `seekToneOf`); the choice writes one box (`SeekBoxApp` / `SeekBoxCustom`) from a fresh read of the paint, a cancelled dialog writes nothing. The page's cards, the Xem trước block and the sheet's preview bar read `seekPaintProvider` and pass `paint` + `seekColoursOf` colours to `buildSeekStyleBar`; the per-style sheet has no colour rows. The mini player and player bar draw their own thin line and read none of it.

**Style sheet** (`seek_bar_style_sheet.dart` + `seek_bar_style_rows.dart`, `KCustomiseSheetFrame`): "Customise · {style}", opened only for the style in use (the chosen card again, or the tonal "Customise" button of the Xem trước footer). Order: preview of that style, its description and the "Built-in style" subline, one `KSegmentedRow` per field, the "Fallback style ★" `KSwitchRow` (squiggle and flat only). Reset is one ↺ `KIconButton` in the frame header, left of ✕ (`KCustomiseSheetFrame.resetTooltip` + `onReset`; no `onReset` while the style is at its origin, so the icon dims), never a row or bottom button. Each style keeps its own tuning in `playback.seek_bar_tuning` (`SeekStyleTuning`: only values that differ from the style's origin; `seekStyleTuningProvider` with `update(fn)` reading the state at call time; readers `select` through `waveOptionsOf` / `squiggleOptionsOf` / `flatOptionsOf`, so another style's change never rebuilds Now Playing). Bars, dots, line and mirror have separate tunings over the same three rows (density, unplayed part, seek feedback); squiggle: wave height, wave length, motion, thumb (the note "a track with no waveform drifts steadily" shows only while motion is `music`); flat: thickness, stroke (Solid · Dots · Dashes), thumb, effect. A tap writes that style's key through `update` at once, and the sheet watches its style's options, so its own preview bar (`SeekDemoBar` on the same clock) follows. The ↺ is lit when `SeekStyleTuning.changedKeys` is not empty. It runs `resetSeekStyle` (`seek_bar_style_reset.dart`, shared with the plugin sheet): `withoutStyle` removes that style's entry only (other styles keep theirs; a plugin's Màu goes back to "Của plugin" with it), asks nothing and shows "Đã đặt {kiểu} về mặc định." (plugin: "… về gốc plugin.") with Hoàn tác, which `update`s `withEntry(id, previous)` (the exact values from `entryOf`) only while the style still has no stored entry, so a later edit is never overwritten. The ★ switch is on and locked for the style that holds ★ (exactly one always does); turning it on in the other style writes `seekBarFallbackProvider` (compared with the stored value), shows a toast and never changes the chosen style.

**Xem trước footer and notices** (`seek_bar_preview_card.dart`, `seek_bar_preview_draw.dart`): under the bar, "In use: {style}" and the tonal "Customise" button. `seekPreviewDrawProvider` follows the current track: nothing playing, or a waveform still being decided, draws the sample; a ready waveform draws that track's levels; a **settled** "no waveform" with a chosen style that needs one (`needsWaveform`) draws the ★ style and shows the no-waveform notice. Only a style that needs a waveform watches `waveformProvider`. Reduce motion shows its own notice. Notices are `KInlineNotice` strips under the card. Esc, Back, ✕ and the scrim close, and focus returns to what opened the sheet. A disposed clock ignores calls (a sheet may outlive the page for a frame).

**Plugin styles on the page** (`screens/settings/ui/appearance/`). The page reads `resolvedSeekStyleProvider`, never the built-in-only providers: selection comes from `shownMain` (an unreadable stored plugin shows Vạch chosen; a tap on that stand-in writes `bars`, a reselect opens a sheet only when shown == stored), the ★ mark from `shownFallback` (a plugin ★ marks its own card, not its base). Group "Có sẵn" (six cards) then `seek_bar_plugin_group.dart` "Từ plugin": at most 6 cards (`seekPluginCardsOf`: the stored plugin, even an unreadable one, is always among them, first when it would come after the cap), "Tất cả kiểu từ plugin (N)" row from 7 (`seek_bar_all_plugins_sheet.dart`, rows of two cards in a lazy list, tap uses the style and keeps the sheet open), the empty state with "Mở Kho plugin", nothing while the installed plugins load. An unreadable plugin keeps a card (`KSeekStyleCard(unreadable: true)`, caption "Không đọc được" / "· đang chờ"), whose tap opens its sheet and never chooses it. Plugin cards, the Xem trước bar and the sheet preview draw through `SeekStyleDraw` + `renderSeekStyle` + `seekSkinProvider` (`seek_bar_draw_views.dart`), the same path as Now Playing. `seek_bar_plugin_sheet.dart` is the plugin variant of the style sheet: Màu row (`KSegmentedRow` with the plugin's colour dots, only when `hasOwnColours`), rows over `pluginOrigin` (`SeekStyleRows.plugin`, values written through `PluginStyleOrigin.withValue/withoutKey`), rows the plugin fixes as `KLockedRow` with the reason, the ★ switch for a flat or squiggle base, the header ↺ (the whole plugin back to its values, Màu included, same `resetSeekStyle` with Hoàn tác) and 🗑 alone at the bottom (`removePluginFlow` on the page after the sheet closed); an unreadable plugin gets the reason (broken / package missing / reinstall from file), the held-choice sentence and 🗑 only. The Màu section has no per-plugin notice: a plugin's colour choice is made in its own sheet. The ★ picker lists eligible plugins after Lượn and Thanh phẳng and the stored unreadable ★ as a dimmed row; the ★ row reads "Dùng ★ Thanh phẳng ({X} không đọc được)" then.

**Preview clock** (`seek_bar_preview_clock.dart`): `SeekPreviewClock` is a `ChangeNotifier` owned by the page state (its `TickerProvider`; disposed with it). Fake length 225 s, starts at 32 %, loops at the end. It starts playing, except under reduced motion (`MediaQuery.disableAnimationsOf`, set by the page as `motionAllowed`), where it starts paused so the button never shows a frozen "playing"; pressing Play runs it and the position advances (effects stay off through the bars' own reduced-motion logic). Its single `Ticker` runs only while the clock is playing and the page is not covered by an opaque route (`TickerMode` mutes the ticker, so no frame is scheduled); a frame that arrives late moves it by at most 50 ms; a held bar (`onScrub`) pauses it. The preview bar and the sheet's bar listen to it; the card previews do not rebuild per frame: they only get the `playing` flag (`playingListenable`), and the squiggle drift and the flat effect run through those bars' own animation (still when covered; no effects under reduced motion). Wave cards never animate.

**Decode** (`rust/crates/hilody_media/src/waveform/`, no FFI). `compute(source, ext_hint, cancel) -> Waveform { levels, duration_ms }`
with symphonia 0.6 (`next_packet() -> Result<Option<Packet>>`), codecs of the Cargo features: MP3, FLAC, Ogg Vorbis, AAC and
ALAC in MP4, WAV/PCM.
- `decode.rs`: refuses APE, WavPack, DSD, AIFF and Opus before probing (extension, or the first four bytes: `MAC `, `wvpk`,
  `DSD `, `FRM8`, `FORM`); probes with the extension as a hint; first audio track that has a decoder; `Cancel::check()` before
  every packet; a truncated file gives the levels up to its end; `ResetRequired` re-opens the decoder.
- `limits.rs`: sample rate 8 kHz to 768 kHz, 1 to 32 channels, at most 24 h (`TooLarge`), shape fixed for the whole stream, at
  most 32 failed packets in a row and 1000 in total (`Corrupt`). The 60 s deadline of the bridge ends as `Timeout`.
- `levels.rs`: an 8192-slot accumulator, 10 ms per slot at the start; when the slots are full neighbours merge and the window
  doubles, so memory is constant for any length. `finish()`: at most 1000 buckets, RMS per bucket, normalised to the loudest,
  square-rooted, 0..=255 (`u8`); silence is all zeros; under 10 ms is empty.
- Measured: a 5-minute stereo 44.1 kHz FLAC decodes in about 0.28 s on the dev machine (`decode_time_of_a_real_file`, ignored
  test, `HILODY_WAVEFORM_FILE`).

**Bridge** (`hilody_bridge/src/api/waveform.rs`). `WaveformJob` is an opaque handle (`new()` and `cancel()`, both sync);
`waveform_levels(path, &job) -> WaveformDto { levels, duration_ms }` opens the path with `open_source`, then decodes on
`pools::waveform()` (one thread) inside `guarded`, with the job's flag plus a 60 s deadline. A job cancelled while it waits for
the pool ends before it opens the file. `Cancelled` and `Timeout` are transient; `Unsupported`, `Corrupt`, `TooLarge` and
`Panic` are permanent.

**Cache** (`playback/data/waveform_{codec,cache,repository}.dart`). Folder `<cache>/waveforms/v1/`, one `<sha1>.kwf` per file
version, key `sha1("$path\0$size\0$mtimeMs")` from a `stat`. Layout (little endian): `KWF1` | kind u8 (0 ready, 1 negative, 2 negative from timeouts) |
duration ms u32 | count u16 | levels, so about 1 KB. Written to a temporary name and renamed; a damaged file is a miss and is
rewritten; a hit touches the mtime ("last used"). Sweep once per run, at the first load: above 20 000 files delete the least
recently used down to 18 000. The sweep also deletes `.kwf.tmp*` files older than an hour (a write that never finished).
`WaveformRepository.load(path)` returns a `WaveformLoad { result, cancel() }`:
- `Ready(levels, durationMs)`: cached. A track under 10 ms (no levels) becomes `NoWaveform`.
- `NoWaveform`: a permanent kind (`Unsupported`, `Corrupt`, `TooLarge`, `Panic`), cached as a negative so the file is not decoded again.
- `RetryLater`: never cached. Cancelled, timed out, a transient error, a missing or unreadable file, a library that did not start.
- A Dart-side timeout (20 s plus the file size at 8 MiB/s, capped at 55 s, under the native 60 s deadline; the size stands for the duration) calls `job.cancel()` (frees the native thread at the next packet) and gives `RetryLater`. Two timeouts in a row for the same file version (a native `Timeout` counts like a Dart one) cache a negative of kind 2, which stores its write time (in the duration field) and is a miss after 7 days, so a later view tries again. Negatives from `Unsupported`, `Corrupt`, `TooLarge` and `Panic` never expire.
- One native job at a time: the next one starts only after the previous one ended (finished, or cancelled and returned). A job stuck in a kernel read (a dead mount) therefore holds one FRB worker and one waveform thread, never more; later loads wait up to their own timeout and give `RetryLater`.
- Only the error kind is logged; paths are personal data.

**Loader** (`playback/state/waveform_{loader,providers}.dart`). `waveformProvider` is an auto-dispose `StreamProvider<WaveformView>`
(`entryId`, `status`, `levels?`, `durationMs`) fed by the queue view: the current entry, then the next in play order (none under
repeat one; the first entry under repeat all). It runs jobs **only while a seek bar watches it**: with Now Playing closed nothing is
decoded. One native job at a time, current first, then next; a job for an entry that is neither is cancelled, and every job when
the last watcher goes (Riverpod disposes an unwatched provider after the frame, so a same-frame remount keeps the job). An 8-entry
memory LRU (by cache key, so a changed file misses) survives the views. `status` (`WaveformStatus`: `computing`, `ready`, `none`; `levels` non-null iff `ready`) is decided at the entry change: levels in the memory or on disk are `ready`; no entry, no local file (`pathOf` null), a cached negative or a failure earlier in this session are `none` (no job); nothing known is `computing`. A finished job emits `ready` or `none` for the current entry. A `RetryLater` that this session did not cause (timeout, busy disk) puts the entry in a session set of failed entries: it shows `none` (also when it was only the prefetched next entry and becomes current later) and is not started again until a new session (a new view). That set is the one for display and for "do not start again". A job cancelled because the queue moved on is no failure: nothing is emitted and the entry may be tried again.

**Display** (`packages/hilody_ui/lib/src/widgets/media/`). `KWaveformSeekBar` has the input of `KSeekBar` (`KSeekGestureArea`: tap,
drag, left/right 5 s, slider semantics; options `seekOnTap`, `anyDirection` (a pan with the device touch slop) and `horizontalInset` for the
mini player band, `KSeekState.dragging` / `focused` / `keyboardFocus`; a cancelled touch never seeks). It is a 72 dp band (`seekBandHeight`, `ClipRect` +
`RepaintBoundary`, effects never change layout); the shapes use the 42 dp wave zone (`waveformMaxExtent`, 15 dp above and below) in the middle (bars 3 to 42 dp tall; width / gap 4 / 3, 3 / 2 or 2 / 1 by density), with no thumb.
- **Time axis.** `seekInset` = 6 dp at each side. Bars are counted over the inner width and centred in it
  (`off = 6 + (iw - (n * pitch - gap)) / 2`). Input, bars and the fallback share one map: a tap at x seeks to `(x - 6) / (w - 12)`, bar j
  stands for the fractions `(off + j * pitch - 6) / (w - 12)` to `(off + (j + 1) * pitch - 6) / (w - 12)` (the last window ends at the
  duration), the played edge is at `6 + progress * (w - 12)`. No duration: not seekable, progress 0, the bars use `levelsDuration`.
- **Look.** Played bars `primary` at 85 % clipped to `[0, x)`, the rest at 35 % clipped to `[x, w)` (x on a device pixel). Keyboard focus
  only draws a 1.5 px `onSurface` 70 % line at the position (`KSeekState.keyboardFocus`: focused, `FocusManager.highlightMode ==
  traditional`, no drag, and no pointer on the bar since the keyboard last brought focus or pressed a key). A mouse click or a touch
  focuses the bar but draws none, also on desktop where a mouse leaves the highlight mode on keyboard, and also when focus comes back
  without a key (a menu, dialog or page opened and closed by mouse); Tab, Shift+Tab, Esc closing a dialog, or a key after a click, draws
  it. Focus state lives in `SeekFocusTracker` (`seek_focus_tracker.dart`). `waveform_bars.dart` (pure): bars map time, not index (mean of the levels inside the bar's window; a shorter waveform
  leaves minimal bars; a longer one is cut), after a contrast stretch (the quietest tenth to 0, the loudest percent to full; a steady tone
  stays at 60 % of the content height instead of a solid block; silence stays flat). Steady state draws two recorded pictures (a position tick only moves two clips, nothing is recorded);
  during a transition the rounded rectangles are drawn directly (about 70 per layer at 364 px).
- **Kinds and look** (`seek_look.dart`, `seek_colors.dart`, `wave_style_painter.dart`). Every look (`KWaveLook`, `KSquiggleLook`, `KFlatLook`) carries optional `colors` (`KSeekColors` a / b; null draws the theme's `primary` / `tertiary` through `resolveSeekColors`); `KSquiggleLook.gradient` blends the played line from `a` to `b` over the track (one shader per width and colours, kept in `SquigglePaintCache`); the recorded wave pictures are keyed by the palette, so a new colour records them again. `KWaveformSeekBar.kind` (`KSeekKind` bars, dots, line, mirror) and
  `look` (`KWaveLook`: density, played single / gradient / by height (from the shared fill mode), rest dim / outline / hidden, feedback jelly / lens / off). One painter
  (`paintWaveShapes`) draws every kind for the played and the rest layer (clipped at the exact position) and records them as pictures keyed
  by levels, size, dpr, kind, look (without the feedback) and the theme colours the pictures use, so a position tick still only moves two clips. Dots: Ø `max(w, 2.5)`,
  step `Ø + max(g, 1.5)`; line: one open, never mirrored soft envelope (quadratic through the bar tops) rising from a baseline at 88 % of the band (3 dp headroom), with a 22 % wash under it, a faint 1 dp rule below the baseline and a 2.2 dp stroke (rest outline: 1.2 dp stroke only); mirror: baseline at 66 % of the band, reflection at 40 %
  alpha. A hidden rest draws a thin `outlineVariant` line from the position on. `lib/src/playback/ui/seek_bar_look.dart` maps the domain
  style and `WaveSeekOptions` to them (exhaustive switches; `seekKindOf` is null for squiggle and flat, which have `squiggleLookOf` / `flatLookOf`).
- **Squiggle, flat look and the ★ fallback** (`k_squiggle_seek_bar.dart`, `k_flat_styled_seek_bar.dart`, `k_seek_band.dart`; looks `KSquiggleLook`, `KFlatLook`
  in `seek_look.dart`). Every style has a *track* (paints from `KSeekState`, look, `playing`; no input, no semantics, no `Focus`) and a *bar* (`KSeekBand`:
  72 dp band, 6 dp insets, `KSeekGestureArea` with hold, drag-up cancel and `KSeekTimeBubble`, so the bubble works the same in every style, plus the one
  slider semantics node). `KSquiggleTrack` / `KFlatSeekTrack` are what `KWaveformSeekBar.fallback` (`Widget Function(BuildContext, KSeekState)`) builds, so a
  fallback is never a second bar. The app builds the ★ track from `seekBarFallbackProvider` with that style's own options and the theme colours (never the
  wave look's); the app captures `playing` (`isPlayingProvider`) in the fallback builder so the ★ track animates with playback, and a squiggle with `music` motion drifts there.
  - *Squiggle* (`squiggle_painter.dart`): 4 dp round-cap stroke in `primary`; amplitude 2.5 / 4.5 / 7 thirty-seconds of the wave zone (3.3 / 5.9 / 9.2 dp), wavelength 18 / 28 / 44; the played part waves, the rest is a
    straight 4 dp line at 24 %, 6 dp gap to the thumb (none: no gap); the wave grows from 0.2 over a quarter wavelength and tapers to 0 over the last half
    wavelength (`squiggleTaper`, `squiggleWaveY`, pure). Motion: `drift` 0.9 cycle / s; `music` scales the height by `0.35 + 1.3 * loudness * (0.85 + 0.15 sin 9t)`
    with the loudness at the position (`squiggleLevelAt`: mean of the contrast-stretched level and the ones 3 steps either side, level index by time over
    `levelsDuration`; one sample per build, no allocation per frame); `still` stands full. Thumb bar 4 x 20, dot 16 with a `surface` ring, or none.
  - *Flat* (`flat_effects_painter.dart`): thickness 2 / 4 / 8 dp (+2 while hovered, focused or dragged, 120 ms), thumb bar 4 x 16 (taller on a thick track) / dot 16 / *Nét* (`KFlatStroke`, `flat_stroke_pattern.dart`): solid (one rounded bar) / dots (diameter = thickness, min 3 dp; gap 0.8 x d, min 3) / dashes (length 2.5 x thickness, min 8; gap 1.2 x thickness, min 4; height = thickness; last dash cut at the end). The pattern is laid out once from the bar start (cached per width / thickness / stroke / centre line in `FlatPaintCache`), so it does not move while playing; the played part is the pattern clipped at the position (an element can be half played), the rest the same pattern dimmed; gradient, comet, shine, sparks and thumb work on all three. The mini player and player bar build no stroke, so they stay solid.
    none, played single or a primary to tertiary gradient over the whole track, effect off / `shine` (a white band every 2.4 s) / `comet` (played part fades in
    from the start, glow at the head from one unit radial gradient, no blur) / `sparks` (`SparkPool`: a fixed pool of 60 particles, no allocation, no per-particle
    blur). Paints, shaders and the pool live in a `FlatPaintCache` owned by the widget state, so a position tick that rebuilds the painter keeps them.
  - *One flat renderer.* `KFlatSeekTrack(look: KFlatLook())` is also the plain bar of `KSeekBar` (mini player, player bar): the default look is 4 dp (6 active), thumb 4 x 16,
    120 ms, no effect and no clock (`FlatGeometry` and a pixel test pin it).
  - *Frames.* `SeekClock` (`seek_clock.dart`) holds `energy` (0..1, 300 ms fade) and `time`; its ticker runs only while the energy moves or it is above 0 and the look
    uses time, so a paused bar that has settled schedules no frame; the painters repaint on the clock without a widget rebuild; `TickerMode` off mutes it. Reduced
    motion: squiggle still and full (no drift, no flatten), flat effects off. A covered but mounted Now Playing keeps its drift running (`TickerMode` is the only
    guard); a follow-up if it measures as costly.
- **Touch feedback** (`seek_feedback.dart`, pure Dart). Jelly: `JellySprings`, a row of springs coupled to their neighbours at a fixed step of
  1/240 s (a frame covers at most 0.05 s, 12 steps), factor per bar clamped to 0.35..2.2; a press dents the bars under the finger, a seek (release, tap,
  keys at half strength) pokes a ripple. Lens: `LensEnvelope` eases 0..1 in about 120 ms and grows bars near the finger by up to x1.7.
  Bar height never exceeds the band less 2 dp. `KWaveformSeekBar` runs its one ticker for it only while a finger is down or a wobble
  settles, and only while the bars stand fully grown (not on the dotted row, a transition or the fallback); a finger resting on one bar after the dent settled needs no more frames. Frames draw the bars directly, scaled per bar, skipping those outside each layer; steady playback schedules no extra frames, and reduced motion or a muted
  `TickerMode` means none.
- **States** (`waveform_phase.dart`, pure `WaveformPhase`, one clock fed by one ticker that runs only while a gate or transition is pending;
  no wall clock; `TickerMode` off means no frames). `KWaveformStatus` (`unknown`, `computing`, `ready`, `none`) mirrors the app's status;
  `PlaybackWaveformSeekBar` passes `unknown` while the provider loads or its view belongs to another entry.
  Kinds: `unknown` and `dots` (the dotted row: bars at 3 dp, no animation), `growing` (600 ms `easeInOutQuart`, in place), `shown`,
  `collapsing`, `fallback` (200 ms cross-fade; every fallback, custom or the default `KFlatSeekTrack`, sits
  inside a 6 dp horizontal padding and gets the state of that inner width (`insetSeekState`), so its box is `state.width` wide; the flat track keeps its own
  4 x 16 dp thumb under the finger). The drawing of one frame (heights per kind, steady pictures, dotted row) is `WaveformBandFrames` (`waveform_band.dart`).
  - The first decision after mount is applied at once (ready: `shown`, none: `fallback`, computing: `dots`), even when it comes after an async
    gap: opening Now Playing on a cached track never animates. The first track after none is not a change.
  - A track change snapshots the drawn heights and collapses them to 3 dp over 600 ms (also when the duration goes to zero); the new bars grow
    once ready but no earlier than 800 ms after the change, cached or not. A change during a collapse restarts both.
  - computing to ready: grow in place (not before the gate). none: the dots fade into the fallback; from the fallback, computing fades back to
    dots and ready fades it out while growing. Reduced motion: every transition instant, no gate.
  - Table (state / event, covered cell by cell by `waveform_phase_test.dart`): `unknown` mount: computing dots, ready shown, none fallback, all instant;
    `unknown` after a change and `dots`: ready waits for the gate then grows, none fades to the fallback; `growing` / `shown`: ready keeps,
    none fades from the current height, change collapses from the current heights; `collapsing`: statuses are held, grows after the collapse
    and the gate, none fades during the rest of the collapse; `fallback`: computing fades back to dots, ready grows once the gate passed,
    change fades back to dots and restarts the gate.
- **Time bubble, hold, drag-up cancel** (opt-in; the mini band and the player bar use none of them). `KWaveformSeekBar(bubbleLabel:,
  cancelLabel:)` turns on `KSeekGestureArea(holdDelay: seekHoldDelay (150 ms), cancelUpDistance: seekCancelUpDistance (48))`.
  - Hold: `SeekHoldTracker` (`seek_hold_tracker.dart`), fed by the area's `Listener`, so it joins no gesture arena: a timer from pointer
    down (primary button or touch, first pointer only) marks `KSeekState.holding` when the pointer has not moved past the touch slop. A
    release is still the tap (one seek), a horizontal move still the drag (the hold turns into it), a vertical move still goes to an
    ancestor (lyrics footer pull, Now Playing scroll): the drag recognizer is then rejected and its `onCancel` ends the hold, nothing
    seeks. With no vertical ancestor the drag recognizer wins by default (the tap gives up past the slop), so a straight-up move scrubs,
    and more than 48 dp up shows the cancel text. A release that is a tap seeks only when the track is still the one under the pointer
    at its down. The hold ends on up, pointer cancel, track change, losing the duration and dispose.
  - Drag-up cancel: a drag whose pointer is more than 48 dp above its pointer-down y is `cancelling`: `progress` is the real position,
    a release does not seek (`onSeekEnd` still once); back below it seeks again. Android / iOS give one `HapticFeedback.selectionClick`
    per upward crossing. Only after the horizontal lock: before it, an up move belongs to the ancestor.
  - `KSeekState.pointerFraction` is the fraction under the finger while holding or dragging (also while cancelling).
  - `KSeekTimeBubble` (`k_seek_time_bubble.dart`): an `OverlayPortal` + `CompositedTransformFollower` above the band (outside its `ClipRect`
    and layout, 6 dp gap, `seekBubbleGap`), centred on the finger and kept at least half its width and 32 dp from the ends; a 24 dp box
    (padding 2 / 8, line 20) with radius 8 (`KRadius.xs`), `inverseSurface` with `bubbleLabel(time)` in 12 w700 tabular `onInverseSurface`
    (no letter spacing), or `errorContainer` with `cancelLabel` while
    cancelling. Excluded from semantics (the slider speaks the value).
  - `PlaybackWaveformSeekBar` passes `formatClock` (`foundation/format/duration_clock.dart`, floors; countdowns such as the sleep timer remaining time pass `roundUp: true`) and `playbackSeekCancel` ("Thả để huỷ" / "Release to cancel").
  - Scrub time: `KSeekGestureArea(onScrub:)` (passed through by `KWaveformSeekBar`; the logic is `SeekScrubReporter`,
    `seek_scrub_reporter.dart`) reports the time under the pointer while holding or dragging and not cancelling, null when that ends
    (cancel, release, pointer cancel, track change, unmount; the last two after the frame), only on change. `PlaybackWaveformSeekBar`
    writes it to `playbackScrubProvider` (`playback/state/playback_scrub_provider.dart`, tagged with the position's entry id; readers
    ignore another entry's) and speaks it as the slider value; `PlaybackTimeLabel(followScrub: true)` (elapsed on the mobile page,
    desktop track column and lyrics footer) shows it instead of the position. The player bar and mini player labels keep the default
    and never follow.
  - Settling: a seek from the waveform bar (release, tap, keys) keeps its target in `playbackScrubProvider` until the published
    position is within `seekLandedWindow` (1 s, the controller's landed window) of the target, the entry changes or
    `seekSettleTimeoutProvider` (1 s; tests override it) passes, so the label and spoken value go
    straight to it instead of showing the old position while the engine seeks. A new scrub replaces it; unmount clears it after the
    frame. Cancels never seek, so they return to the real position at once.
  - Recognizers are built by `seekRecognizers` (`seek_recognizers.dart`), `KSeekState` lives in `k_seek_state.dart` (exported with the
    area).

`PlaybackWaveformSeekBar` draws the levels of the playing entry only, never the previous track's, and reads `isPlayingProvider` only for the ★ fallback track
(captured in the fallback builder; the wave bars ignore it).

## Rules lane B keeps

- Validate before any state change.
- Restore the queue paused. Clamp the saved position against `tracks.duration_ms`.
  Do not rewrite the queue, the position, the current entry or the context until a track loads or the
  user acts.
- A dangling `playback.queue.current_entry` falls back to the first entry.
- A queued track that became `missing` or `hidden` is skipped, with a toast.
- The engine owns the advance after an error, one error per entry.
- Media controls: one coalesced `update` per change with the complete tag set;
  drop empty strings; `artUri` is `file://` only (the `full` cover file); never signal `Position`.
- Keep the Rescan, Keymap and AI buttons, the page-header search scope, the
  flush seam and the selection bar slot in the shell.

## Old app references

The old prototype (retired repo, code only) implemented the same pieces. Read
these before changing the design:

| Area | Old code |
|---|---|
| Player and queue | `lib/core/player/player_service.dart`, `play_queue.dart`, `player_queue_commands.dart`, `mpv_playlist_tracker.dart`, `gapless_sync.dart` |
| Media controls | `lib/core/media_controls/media_controls.dart`, `lib/core/media_controls/mpris/` (`mpris_media_controls.dart`, `mpris_properties.dart`, `mpris_bus_name.dart`) |
| Remote open | `lib/core/player/{remote_open_wait,mpv_remote_file_options,media_kit_backend,play_uri,mpv_startup_options}.dart` |
| Waveform | `rust/src/{waveform_levels,waveform_decode,waveform_decode_limits,waveform_job}.rs`, `lib/features/player/waveform/` |

Pitfalls the old app hit, and where the design answers them:

- First play stalled on a whole-tree rebuild. Answer: narrow `select` providers;
  no position in `NowPlaying`.
- Shuffle re-sent the whole list and cut the current track. Answer: the queue is
  owned in Dart; `shuffle_key` reorders only upcoming entries.
- The same file queued twice broke "current"; "play next" meant move in one menu
  and copy in another. Answer: entry identity; `playNext` always inserts.
- An engine error skipped two or more tracks. Answer: the engine owns the advance.
- Restore raced user commands; a saved position at or past the end hit EOF at
  once; a missing drive wiped the saved session. Answer: restore paused, clamp,
  never rewrite the queue before a load.
- Exit lost the position and the in-flight listen. Answer: the flush hook.
- Listen rows keyed by "current" got the wrong track in gapless playback. Answer:
  key by the entry at event time.
- MPRIS commands overlapped and D-Bus handlers threw. Answer: one serial queue.
- Metadata was sent twice per change, `xesam:album` was missing and empty
  strings were published. Answer: one snapshot call, a complete key test.
- `artUri` leaked a proxy URL and token. Answer: `file://` only.
- The bus name clashed between debug and release builds and hot restarts.
  Answer: `org.mpris.MediaPlayer2.hilody`, with the `.instance<pid>`
  fallback (see [ARCHITECTURE.md](../ARCHITECTURE.md#platform-identifiers)).

Remote playback, ported from the old app and what changed (the old app's `OpenCoordinator`, `HandedOutUrls`, hook and
failure handling):

| Old | Here |
|---|---|
| Wait for the stream format **outside** the command chain, 300 ms grace, a newer open or stop gives up at once, play / pause / seek taken by the waiting open | **Ported** (`remote_open_coordinator.dart`); it waits for the pinned options, not only the format |
| Resolve the next at hand-over so the hook finds it ready; media_kit awaits hooks before the next event (measured freeze) | **Ported**; the hook never waits |
| `HandedOutUrls` (32 URLs, exact match) | **Adapted**: per-load slots (current + next), consumed once |
| On a failure, open the file without options | **Not ported**: a failure refuses the entry, never unpinned |
| Per-file options for HLS only, progressive unpinned | **Not ported**: progressive is pinned too (`mp3`, `mov`, `matroska` + `[none]`) |
| `protocol_whitelist=[...]` with brackets; read-back of `demuxer` | **Ported**; the read-back compares mpv's bracket-free form |
| Format wait 30 s against a proxy 25 s | **Ported** as a margin: 46 s against 41 s |
| `redactProxyToken` | **Ported** into `scrubPaths` |
| `network-timeout` 30 | **Adapted**: 45, only the GET after the hook |
| The `hilody-source:` fallback URI | **Not ported**: the resolver returns `Unplayable`, nothing unplayable reaches the engine |
| Session codec dropped remote tracks on restore | **Not ported**: remote entries are `tracks` rows, restore keeps them unopened |
| Stop the player when a plugin is dropped | **Not ported**: the skip path |
| Every remote failure skips (25 failures in 12 s on SoundCloud) | **Replaced** by the failure classes, the pause rule and the three-in-a-row bound |
| A URL with the token in a temporary playlist for 5 s | **Ported as a rule**: raw `loadfile` for a remote current |

## Cover tint

`CoverTintBackground` (`hilody_ui`, `widgets/media/`) is the one tint widget of the app. It paints a full-bleed
diagonal gradient (top left to bottom right) of up to 4 stops, translucent over `base` (default: the theme
surface), with no fade at the bottom. `readableGradientStops` makes the stops: alpha starts at 0.45 (dark) or 0.35
(light) and drops in 0.05 steps until `onSurface` and `onSurfaceVariant` both keep 4.5:1 against the stop blended
over `base`; one colour gives itself and a shade (lightness 12 points toward the surface); empty gives two
transparent stops; at most `maxGradientStops` (4). The palette is not softened.

- Input: `palette` (null = none), `loading`, `strength` (multiplies the alpha every frame, outside the colour tween),
  `fadeIn`, `base`. No Riverpod in the package.
- Motion: colour changes tween over `coverTintTransition` (300 ms, `easeInOut`, zero with reduced motion). Losing the
  colours fades the alpha only (a transparent stop takes the other stop's hue). A brightness change jumps, so
  a light/dark switch starts at the new stops (the tween is an `AnimationController` owned by the widget state). The gradient sits in a `RepaintBoundary`; the child is outside the tween.
- Every `CoverTintBackground` provides a `KPageGround` (current base, stops and strength as a listenable). Only `KStickyBarSliver` reads it, to continue the tint under a pinned bar; its box registers with the ground and repaints when the ground lays out or the tint changes.
- `loading` true with a null `palette` keeps the last palette; only a settled null fades out. `fadeIn` draws nothing
  until the first palette, then fades it in once.
- Callers (Now Playing mobile and desktop, queue sheet) read `playingCoverColorsProvider`: `Found` gives `palette`,
  `None` gives null (fade out), `Pending` gives null with `loading: true` (keep the last palette, no fade). A cover
  without stored colours (gray, not scanned yet) has no tint.
- Detail pages: the mobile shell keeps its pages clear of the status bar and, in landscape, the cutout, and tells them the size of those strips with `KPageBleed`. Only grounds paint into them: the tint (`CoverTintBackground.bleed`, passed by `DetailFrame`) and the surface of `KDetailPage` (it slides with the page, one whole screen, and covers the strips). For this the branch navigators do not clip (`Clip.none` in `app_router.dart`); both shells clip around them instead.
- Desktop player bar: `PlayerBar` wraps its content in `CoverTintBackground` (inside a `RepaintBoundary`, base `surfaceContainerLow`)
  with `strength: playerBarTintStrength` = 0.5 (constant in `shell/ui/player_bar.dart`), fed by the same provider as Now Playing, so a
  later drag-to-expand can animate the strength. No colours: the flat surface. The mobile mini player is not tinted.

## ReplayGain

mpv reads the ReplayGain tags itself; the app only sets three global properties and, for Tự động, picks track or album per
track. Domain: `playback/domain/replay_gain.dart` (`ReplayGainMode`, `ReplayGainOptions`, `replayGainOptionsFor`, `isAlbumRun`).

- **Settings** (`playback_settings.dart`): `playback.replay_gain_mode` (off, track, album, auto; default off),
  `playback.replay_gain_preamp_db` (presets -6..+6 dB, default 0), `playback.replay_gain_prevent_clipping` (default on).
- **Properties and order:** `replaygain-preamp`, then `replaygain-clip`, then `replaygain` (`ReplayGainOptions.mpvPairs`), so the
  mode never meets the old preamp. Mode off is `ReplayGainOptions.engineDefault` (`no`, 0, `no`), what a fresh mpv has: default
  settings make no mpv call.
- **Engine** (`AudioEngine.setReplayGain`, `data/mpv_replay_gain.dart`): own small serial queue, **not** behind the engine's `_run`
  command chain, so a `setNext` after an advance never delays it. It waits for that engine's `_start()` (properties set before
  mpv starts are lost). It sends only when the triple differs from the last one set successfully. A set that throws is logged and never
  thrown; "last sent" stays, so the next change retries. media_kit ignores mpv error codes, so retry covers thrown errors only;
  the smoke test reads the values back from real libmpv.
- **`ReplayGainSync`** (`state/replay_gain_sync.dart`), built in `playerControllerProvider`. The controller makes its engine lazily,
  so the provider wraps the engine factory and calls `sync.attach(engine)` for every new engine: it gets the wanted triple at once.
  Inputs: `controller.queueView` and `SettingsStore.changes` for the three keys (plus an initial read). Disposed with the controller.
- **Turn:** the id of the current queue entry, with the sync's own serial. A new id (track starts, jump, advance, current removed)
  is a new turn. Queue edits, clear-others, shuffle and repeat changes that keep the entry keep the decision; repeat one is the
  same turn.
- **Tự động:** album gain when the current track's album key equals the key of the previous or next neighbour
  (`neighboursOf(items, current, repeat)`, `isAlbumRun`), else track gain. A neighbour that is the same entry or the same
  `TrackId` is dropped (a one-track queue on repeat all, a file queued twice in a row); `UnknownNeighbour` and `NoNeighbour` count
  as none. A key not known yet at turn start: track gain is sent now and the turn stays open; an answer decides again only while
  the turn is open, and once decided nothing in the turn changes it. A late answer can flip a track from track to album gain
  mid-song; prefetching the keys of previous, current, next and the one after next mostly avoids it. Mode changed to Tự động decides
  at once; a preamp or clipping change resends with the turn's kept decision.
- **Album keys:** `state/album_key_cache.dart` (`AlbumKeyCache`, shared design with the sleep timer's end-of-album policy; each
  user holds its own instance). ReplayGain resets its cache on `queueTracksChangedProvider`, so edited tags leave no stale keys.
- **Gapless window:** mpv starts the next file with the current global mode; the sync sends the new mode when `queueView` shows
  the new entry. Measured: see self-check.
- **Measurement:** the gapless window is read from two fine-level lines that share one clock (`DateTime.now().microsecondsSinceEpoch`):
  `Logger('MediaKitEngine')` logs `replaygain-window: advance at <µs>` when the engine reports the advance, and
  `Logger('MpvReplayGain')` logs `replaygain-window: set <mode> done at <µs>` when the options are set. Window = done − advance,
  taken from the log on Linux and from logcat on the phone. `Logger('ReplayGainSync')` logs
  `replaygain-sync: turn <n> sent <mode> in <ms> ms (sync-to-set time, not the gapless window)`, which starts only when the
  sync sees the new entry.

### Lottie thumb (`hilody_ui`)

`KLottieThumb implements KSkinThumb` (`widgets/media/lottie_skin_thumb.dart`, the only file that imports `lottie`). `decode(bytes)` wraps `LottieComposition.fromBytes` (null on error or timeout); `configured(...)` applies the plugin's size, anchor, recolor and paused frame and shares the parse and drawables with the original, so a skin rebuild builds nothing new. Frame: reduced motion (`motion` false) shows frame 0; while playing `floor(time * fr) mod (op - ip)`; paused shows the integer `paused` frame, or with `"freeze"` the frame of the clock time it stopped at (the `SeekClock` time only moves while energy > 0). Colours: `resolveSkinColours` returns `KResolvedSkinColours.recolor` (name to `Color`, by the colour source rule: own colours, Màu của tôi, or the page's); `SkinOverlayPainter.thumbRecolor` hands it to `paint(recolorColours:)`, which keeps one `LottieDrawable` per resolved colour set (at most 4, oldest dropped) with `ValueDelegate.color` and `strokeColor` on `['**', name, '**']`, so delegates are rebuilt only when the colours change (cover theme), and a settings card and Now Playing under different schemes never share a drawable. The drawable draws `BoxFit.contain` into the thumb rect the overlay already capped and anchored. `Lottie.network` / `Lottie.asset` are never used.

### Volume controls

Every volume control (the player bar's `VolumeControl`, the sound sheet and bar, the hover slider and the keys)
talks to one facade in `playback/state/`: `volumeViewProvider` (what to draw) and
`volumeControlsProvider.notifier` (`set`, `toggleMute`, `stepBy`). Widgets never call the controller or
`SystemAudio` for the level. Files: `volume_controls.dart` (providers, the notifier), `_core` (state shared by
both modes), `_system`, `_app` (parts of it), `_view` (`VolumeView`), `_writer` (`SystemVolumeWriter`).

- **Mode.** System mode is `SystemAudio.available` with the own-volume setting off (Android): level, range
  and mute are the phone's (`SystemAudioState`). App mode is everything else (Linux, iOS, own volume on): the
  0-100 `volumeSetting`, changed through the controller (`setVolume`, `toggleMute`, `changeVolumeBy`).
  `volumeIconFor` (`playback/ui`) picks the icon: off when muted or 0, low under 50 %, full from 50 %, the
  plain speaker while the level is unknown.
- **View.** `VolumeView` holds mode, value, min, max, divisions (system only; the app level is any whole
  number), muted, enabled, key / wheel step and the level a muted change counts from. System mode is locked
  for a fixed-volume output and until the first state is read. Reading it never creates the player.
- **Wanted value.** A command shows its target at once in both modes (the slider contract: the parent brings
  the value back in the next frame). It carries its mode, so one mode never clears or shows the other's, and a
  switch of the own-volume setting drops it with the queue. System: it stays until the last reply (an answer
  never replaces it while something newer waits); a failed call falls back to the last known state. App: it also
  carries the level before a mute (the setting is written later, inside the controller's chain) and stays while
  commands are pending and until the setting caught up.
- **System commands.** With a state known, `set` and `stepBy` are both "set level N", counted from the shown
  value and clamped (a muted step counts from the remembered level). The writer keeps one call in flight and at
  most one waiting level and one waiting mute, in that order: a level waiting when a mute comes is sent before
  it, a newer mute replaces the waiting mute, a newer level replaces both. Mute is `setMuted(true)` and
  remembers the level on screen, sent or not. Unmute is native first (`setMuted(false)`: the phone knows the
  level of its output); only if the answer is still at 0 or still muted, the remembered level (the last one asked
  for or seen above 0 on this output) is set, else a third of the range. A new output or range forgets the
  remembered level and drops the wanted level and the waiting level (Android keeps a level per output); a waiting
  mute is for the whole stream and is still sent. When the last watcher leaves and the last state is not muted,
  the remembered level is forgotten too (what the phone does after that is not seen, and a step from an old loud
  level would jump: the next one starts from a third of the range); a mute seen while watched keeps its level.
  Each system-mode command ends a running sleep fade, only if the player already exists; hardware keys and
  events do not. App-mode commands end it in the controller.
- **UI listening.** The UI listens to `SystemAudio.watch()` while a view watches in system mode (a feed provider
  that listens to the stream itself, so events arrive in order and a hidden page keeps only the newest state) or
  something watches `systemAudioStateProvider` (auto-dispose; the sound sheet reads it in app mode too for the
  system level and the output). When the last watcher leaves the state is dropped, so a new watcher's first frames are `VolumeView.unknown()` (locked) until the phone answers; the sound bar draws them quietly; a command with no state first
  reads one from the stream (0.5 s; commands that come together share the read, and its listener goes away when it ends, times out, the mode switches or the facade is disposed), and if none comes makes one bare native call (`step`, `setMuted`, `setVolume`).
- **Engine level.** `playerControllerProvider` passes `systemVolume: SystemAudio.available`: in system mode the
  engine plays at 100 and the stored app level stays untouched for when own volume is turned on.

#### Desktop sound controls

In the Now Playing header, `SoundButton` follows the sleep timer and the optional `SpeedPill`.
Hover reveals the compact 84 dp volume slider to the right of the speaker. `KInlineReveal`
uses the remaining space in the row, shrinks the slider to 48 dp if needed and leaves just
the button below that. The header stays pinned through a drag and for 300 ms after the
pointer leaves both controls. The wheel steps from the last audible level over either
control. Right-clicking the speaker toggles mute. The player bar keeps its click-to-mute
`VolumeControl`, with the same slider and wheel behaviour and no speed pill.

Click, Enter or Space opens Sound under the speaker or the speed pill. The pill appears
only at speeds other than 1×. The header pins itself with `chrome.whilePinned` and hides
the hover slider. `showSoundPanel` captures the anchor rect once and uses the stay-below
placement of `showKAnchoredPanel`. At 320 dp wide (360 dp from 200 % text), the shared
`SoundBody` uses dropdown sizes and scrolls below a fixed title. Output is currently
Android-only. Keyboard activation focuses the volume slider. A pointer opening has no
focus ring. Esc, clicking outside or clicking the anchor again returns focus to the
opener, falling back to the speaker if resetting the speed removed the pill.

Plain Up and Down step volume only in the Now Playing focus tree, after focused sliders
have had their turn. Each step reveals the same slider for a second. The desktop shell
handles M (mute once per press) and `[` and `]` (speed by −0.05× and +0.05× through
`changeSpeedBy`) even with an empty queue. Arrows and brackets repeat. Text fields,
menus, dialogs and sheets retain their keys. The volume step is five points in app mode
or the corresponding native step in system mode.

#### Pause at volume 0

`playback.pause_at_silence` defaults to on. While playing or waiting to resume, `SilencePause` watches
system volume independently of the UI. It waits 600 ms after the latest event so output and level settle
together. The first reading sets a baseline. The app's own level counts immediately in own-volume mode
and on platforms without system volume.

Zero or mute pauses without a fade. `PlayerController` holds the entry and pause time, exposed as
`TransportView.silenceHeld`. Raising the volume on the same output can resume within
`playback.resume_after_silence_min` (default 5, 0 never, −1 always). A change of output ends the wait.
Switching to a silent speaker pauses without a hold. The resume also runs while the app is hidden:
on Android the media service stays in the foreground during any pause (`androidStopForegroundOnPause:
false`), because Android 12+ refuses to start it again from the background (spike V0). An audible
first reading that arrives with a return to the screen clears the hold (raised while frozen).
