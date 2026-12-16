# System architecture

Short overview. The module rules, DAG, startup order, registry and database
rules are in [ARCHITECTURE.md](../ARCHITECTURE.md); this file shows how the
pieces fit at runtime.

```
main.dart
  runKanaru(extensions)
    bootstrap
      native library      (Rust via flutter_rust_bridge)
      AppPaths            (platform/)
      SettingsStore       (configDir/settings.json)
      device id           (dataDir/device_id)
      AppDatabase         (database/, dataDir/hilody.db, migrated)
      ExtensionRegistry   (extension/): built-in extensions, then bundled ones
      startup hooks       (receive the database connection, the app folders, the device id)
      startup font        (fonts/, loads app.font, falls back to Nunito)
    ProviderScope(overrides: paths, settings, device id, database, registry, native versions)
      KanaruApp           (router/)
        GoRouter built from the registry
          AppShell        (shell/): desktop sidebar + top bar, or mobile bottom bar
            pages         (screens/, library/, online/, extensions)
```

## Contents

- [ARCHITECTURE.md](../ARCHITECTURE.md): modules, frozen and seeded files, nav bands, settings keys, l10n parts.
- [system-architecture-database.md](./system-architecture-database.md): tables, keys and helpers of schema v1.
- [system-architecture-playback.md](./system-architecture-playback.md): playback commands, now playing, queue, media controls (contract stub until lane B lands).
- [system-architecture-library.md](./system-architecture-library.md): library keys, track info, lists, favorites, tabs, folders, exclusions (contract stub until lane C lands).
- [system-architecture-library-scan.md](./system-architecture-library-scan.md): scanner, pass versions, covers, first run, Rust pools, custom cover import (lane A, merged).
- [Cloud sources](./system-architecture-cloud-sources.md) covers accounts, library folders and WebDAV sync.
- [Cloud browse](./system-architecture-cloud-browse.md) covers live server browsing, viewed-account runner, search, caches and track writing.
- [system-architecture-lyrics.md](./system-architecture-lyrics.md): embedded lyrics reader and its bridge API.
- [system-architecture-lyrics-translation.md](./system-architecture-lyrics-translation.md): translation engine on the plugin runner: gate, chunk cache and resume, failures, providers.
- [system-architecture-plugin-runtime.md](./system-architecture-plugin-runtime.md): plugin runtime instance, threads and thread budget, `PluginHost`, park and waker, cancel, late drain, bindgen on Android.
- [system-architecture-plugins.md](./system-architecture-plugins.md): plugin package, catalog and install rules, network seams (address rules, pinned fetcher), backup rules.
- [system-architecture-fonts.md](./system-architecture-fonts.md): font setting, catalog and custom fonts, data layout `dataDir/fonts`, startup resolution.
- [system-architecture-online.md](./system-architecture-online.md): online sources: streaming plugin contract, run client, plugin source rows and online track writer.
- Seek bar plugins: `playback` imports `plugins` (`architecture.yaml`: `playback: [media, platform, database, plugins]`). `playback/state` reads the installed plugin list and its alerts from `plugins/state`, `playback/domain` reads the `seekbar` spec from `plugins/domain/package`. The reverse never happens: `plugins` knows nothing of playback; the `seekbar` spec is a plain value type. Details: [system-architecture-playback.md](./system-architecture-playback.md) section Seek bar plugin styles.
- AI chat (added by the AI chat engine, UI and settings work): `system-architecture-ai.md`, `system-architecture-ai-ui.md`, `system-architecture-ai-settings.md`. The `ai` module sits above `lyrics`, `library`, `playback` and `plugins` and below `screens` (`architecture.yaml`); tables are in the database document.
- [plugin-host-api.md](./plugin-host-api.md): what a plugin script sees (globals, errors, limits, streaming runs, what is absent).

## Runtime pieces

- **State**: Riverpod. Startup results are provider overrides, so tests can
  replace any of them.
- **Navigation**: go_router; one shell branch per tab nav item, other routes
  above the shell; child nav items nest under their tab's route. Every
  location redirects to `/welcome` while `firstRunRequiredProvider` is true.
  `/settings` (with its sub-pages) is a branch too: inside the shell on
  desktop, full screen without bottom bar or dock on mobile.
  Desktop keeps its own back/forward history, a sidebar grouped by order band
  (ARCHITECTURE.md), Rescan in the top bar, a page-header search icon and
  Ctrl+F / Ctrl+K. Both shells render the library selection bar slot.
- **Licensing**: `LicenseService` (`extension/domain/license.dart`) answers
  `statusOf(feature)` and emits on its broadcast `changes` stream after an
  answer may differ. UI and state code read a feature only through
  `proFeatureStatusProvider(feature)`, which re-asks on every event, so a
  purchase or an expiry applies while the app runs. Readers keep the last
  answer until `changes` emits, so a time-based answer (an expiry) must be
  emitted by the implementation itself when it comes (its own timer). The Free build
  (`FreeLicenseService`) is always `locked` and never emits.
- **Flush and exit**: `KanaruApp` owns one `AppLifecycleListener`. On hidden or
  paused it flushes the settings store, then the registry's flush hooks, then
  checkpoints the database log (`AppDatabase.checkpointWal`, see the database doc). On an
  exit request it first runs the registry's before-exit hooks (pause), then does
  the same, capped at 2 s in total. On Linux the window close goes
  through `WindowCloseGuard` (`window_manager` close callbacks), installed by
  `KanaruApp` after the first frame, because the plugin disconnects the
  engine's exit request.
- **Settings**: per-device JSON file `configDir/settings.json`, one
  `Setting<T>` per key (`<module>.<name>`). Sync reads from memory, writes are
  coalesced and atomic, and a file that is unusable is moved aside to
  `settings.json.bad-<epoch ms>` while the store starts from defaults.
  Details in ARCHITECTURE.md.
- **Device id**: a ULID in `dataDir/device_id`, outside the database,
  excluded from Android backup. Loaded at bootstrap and exposed as
  `deviceIdProvider`.
- **Persistence**: one SQLite file through drift, `hilody.db` in `AppPaths.dataDir`.
  On Linux `dataDir` is `$XDG_DATA_HOME/hilody` (default `~/.local/share/hilody`);
  the file is `~/.local/share/hilody/hilody.db`. Tables and rules:
  [system-architecture-database.md](./system-architecture-database.md).
- **Covers**: image files under `cacheDir/covers/` (Linux `cacheDir` is
  `$XDG_CACHE_HOME/hilody`), one size per file (`thumb` for tiles, `full` for
  Now Playing and the media session). The database keeps only the cover key.
- **Native**: Rust crates behind one FFI crate, built by cargokit for the
  Linux host and the Android ABIs. The bridge owns the media worker pools
  (background, interactive, waveform), the panic guard and the error DTO
  (`NativeError`), and holds the plugin runtime, which owns its JS threads;
  `kanaru_media` and `kanaru_plugin_runtime` stay plain Rust.
- **Extensions**: contribute through `ExtensionRegistry`; downstream builds
  can supply more through `packages/kanaru_extensions`.
- **System audio**: `SystemAudio` (`platform/domain/system_audio.dart`) is the phone's own
  media volume and output: `SystemAudioState` (index, min, max, muted, fixed, output kind and
  name), `watch()`, `setVolume`, `step`, `setMuted` (each answers with the state read back),
  `showVolumePanel`, `openOutputSwitcher`. Android only (`AndroidSystemAudio`, channels
  `kanaru/system_audio` and `kanaru/system_audio/events`, `SystemAudioChannel.kt`); the native
  side watches the system (volume, mute and device broadcasts, audio device callback, media
  router) only while Dart listens, and the output switcher tries the system dialog by Android
  version, then Bluetooth settings (`OutputSwitcher.kt`). Linux and iOS: `NoSystemAudio`
  (`available` false, no channel call). `systemAudioProvider` picks it by platform.

## Cross-module contracts

Modules talk through narrow Riverpod providers so a position tick or a ♥
never rebuilds a list:

- Playback: `playbackCommandsProvider` (`PlaybackCommands`: `playTracks`,
  `playNext`, `enqueue`; validated before any state change) and
  `nowPlayingProvider` (`NowPlaying`, identity is the queue entry). Tiles use
  `isCurrentTrackProvider(id)`, `hasCurrentTrackProvider`, `isPlayingProvider`.
  Details: [system-architecture-playback.md](./system-architecture-playback.md).
- Favorites: one `Set<TrackId>` stream (`favoriteTrackIdsProvider`); each tile
  selects from it (`isFavoriteProvider(id)`).
- Lists build `TrackInfo` from their own query (`trackInfoFromRow`); only
  single-item screens use `trackInfoProvider`.
- Covers: `TrackCover` reports a missing file to `coverMissesProvider`, and
  the scanner re-extracts it. Cover colours come from
  `coverColorsProvider` and tint pages and the Now Playing background. The
  seed of the playing cover also drives the app theme, through a stored seed
  (`appCoverSeedProvider`) that the shell keeps in step once the player exists.
- Scan: `scanStatusProvider` and `libraryScanCommandsProvider`. The scan
  request completes when it is accepted; failures arrive as `ScanFailed`.
  Details: [system-architecture-library-scan.md](./system-architecture-library-scan.md).
- Settings are read through one top-level provider per key: `libraryTabsProvider`
  (`library.tabs`), `themeChoiceProvider` (`app.theme`), `appLanguageProvider`
  (`app.language`). Theme and language apply at once; the theme colours follow the
  playing cover (`appCoverSeedProvider`).
- Seeds stand in until the real part exists: `UnavailablePlaybackCommands`
  (throws `StateError`; the playback lane replaces it). The scanner is real:
  `scanStatusProvider` and `libraryScanCommandsProvider` read the
  `ScanController` (`scanControllerProvider`), and the first-run gate reads the
  `library.setup_done` setting. A seed fails loudly or is a no-op by design,
  and its owner lane deletes it.

## User source network

Servers the user adds themselves (a Subsonic or WebDAV server at home) are reached
only through `storage/data/net/`; plugins and every other client keep their own rules.

- **Address**: `SourceAddress.parse` (`storage/domain/net/source_address.dart`) takes
  `http` or `https`, any host (names, `.local`, LAN, CGNAT, loopback, IPv6), an optional
  port and path, and refuses credentials, query, fragment and other schemes. It
  normalises (lower-case scheme and host, default port dropped, no trailing `/`), so one
  server has one text and one `hostKey` (`host:port`).
- **Client**: `SourceHttpClient` owns one `dart:io` `HttpClient` per account (connect 10 s,
  idle 30 s, per-request deadline) and accepts every TLS certificate on that client only:
  https still encrypts but does not prove who answers. A test keeps
  `badCertificateCallback` inside `storage/data/net/` and `HttpOverrides.global` out of
  `lib/`; `PluginHttp` still refuses a self-signed server. The caller adds auth headers.
  Redirects are followed by hand: same origin, or `http` to `https` on the same host,
  else `redirectRefused`; headers never go to another origin. `send` reads at most 32 MiB
  (JSON, XML; a call may name another limit); `openStream` and `openRange` stream without one (`openRange` asks for no compression). A connection that drops
  before any answer is retried once after 1 s (never a POST); an error status never is.
  429 and 503 become `rateLimited` with the parsed `Retry-After`.
- **Errors**: `SourceNetError` has a kind (`unreachable`, `timeout`, `offline`,
  `redirectRefused`, `rateLimited`, `protocol`, `cancelled`), an optional status and wait,
  and never a URL, host, path, query or header, in `toString` or in logs.
- **Host limits**: `HostLimiter` is shared by all sources on one `host:port`. Scans take
  4 slots (2 when `NetworkCost` is metered or unknown), playback has 2 slots of its own,
  interactive requests 2 more; none waits for the scan queue. A 429 or 503, or three
  timeouts in a row (a connect timeout counts), backs the host off (`Retry-After`, else 2 s
  doubling, capped at 5 min); scans and interactive requests wait for it, playback does
  not (its own failures still feed it); a good answer clears it. The request deadline
  includes the wait for a slot.
- **Network cost**: `NetworkCost` (`platform/domain/network_cost.dart`) is
  `unmetered | metered | offline | unknown` with a change stream. Android:
  `ConnectivityManager` (needs `ACCESS_NETWORK_STATE`), iOS: `NWPathMonitor`, both on
  the event channel `kanaru/network_cost`; Linux: NetworkManager `Metered` and `State`
  over D-Bus, `unmetered` when unreadable; other systems: `unknown`. `networkCostProvider`
  picks the implementation by platform. `unknown` counts as metered for scans.
- iOS asks for local network access with `NSLocalNetworkUsageDescription`; a refusal
  shows up as `unreachable`.

## Layout

Two shells, chosen only in `lib/src/shell/ui/app_shell.dart` by form factor
from `packages/kanaru_ui`. Pages are shell-agnostic and use `KPage` /
`PageHeader`.

**Leaving a tab.** The nav (sidebar, bottom bar, Search button) switches tabs through `leaveBranch` (`shell/ui/leave_branch.dart`): the Settings pages (footer nav items) another tab pushed into the current branch, and every page pushed above the lowest of them, are popped first, then the switch runs after the next frame (go_router saves a branch location from the widget on rebuild). Pages of the tab's own branch and pages of other regular tabs pushed into it (a library page opened from Home) stay. A page with an `onExit` (the prompt editor) answers first, a dialog included; when it stays ("Keep editing") the switch is cancelled. The newest nav tap wins over an older one still waiting. On desktop the drop counts as a pop in `NavHistory`, and the switch then cuts its forward entry, so Back from the new tab goes to the tab that was left, not to the dropped page.

## Toolchain and CI

`flake.nix` pins the toolchain. `.github/workflows/ci.yml` runs, on every push and
pull request, parallel jobs: `Static checks` (`tool/check static`), six `App tests`
shards (`tool/check app-tests I/6`, files split round-robin), `kanaru_ui tests`
(`tool/check ui-tests`) and `Rust`, plus a `Gate` job that is green only when all of
them succeeded. `tool/check` with no argument runs the Dart parts in one command.

