# Documentation index

Index of `hilody-community` docs and writing rules. Entries marked `pending`
are scheduled for later rewrite phases; their legacy files remain on disk (see
the map below).

## Writing rules

- **One file, one topic** within its byte budget. Open with 3-5 lines: when to
  read, scope, and related docs.
- **Truth from code:** every path, type, provider, route, and setting key must
  exist on the current branch.
- **Keep:** invariants, flows, decisions + why, entry points, failure modes,
  concurrency/transaction boundaries.
- **Omit:** signatures, column dumps (except table names in `docs/database.md`),
  UI copy, pixel values, widget trees, PR numbers, dates, plan names, review
  logs, old benchmarks, former app name.
- **Style:** repo-relative paths without line numbers, short English, no
  machine paths, device serials, hostnames, or emails.
- **Branches:** PRs target `dev`; `main` tracks releases.

## Documents

| Document | Read when | Status |
|---|---|---|
| [README.md](../README.md) | Setup, commands, iOS notes | done |
| [ARCHITECTURE.md](../ARCHITECTURE.md) | DAG, layers, startup, registry, settings infra, l10n, Rust pools | done |
| [docs/README.md](README.md) | Doc index and writing rules | done |
| [docs/code-standards.md](code-standards.md) | Dart/Rust rules, `tool/check_reuse`, DB and Rust invariants | done |
| [docs/ci-and-builds.md](ci-and-builds.md) | CI gate, flake repeats, release builds, signing, iOS CI | done |
| [docs/integration-tests.md](integration-tests.md) | Real-app tests in `integration_test/`, NixOS APK builds | done |
| [docs/design-system.md](design-system.md) | `packages/hilody_ui` tokens, widgets, selection rows, hints | done |
| [docs/platform.md](platform.md) | `lib/src/platform/` interfaces and Android/iOS/Linux bridges | done |
| [docs/playback.md](playback.md) | `playback/` engine, queue, media controls, fades, speed | done |
| [docs/seek-bar.md](seek-bar.md) | Waveform and plugin seek bar rendering and controls | done |
| [docs/stream-proxy.md](stream-proxy.md) | `playback/data/stream_proxy/` and `online/data/proxy/` | done |
| [docs/shell-and-navigation.md](shell-and-navigation.md) | `shell/`, `router/`, Now Playing, Home, First run, Search, Settings | done |
| `docs/library.md` | Library browse, keys, visibility, menus, history, Home reads | pending |
| `docs/playlists.md` | Playlists, favorites, saved queues, M3U import/export | pending |
| `docs/library-scan.md` | Local scan, tag/cover passes, read rules, album grouping | pending |
| `docs/online-sources.md` | `lib/src/online/` streaming sources, run queues, remote covers | pending |
| `docs/cloud.md` | User-source HTTP, Subsonic, WebDAV, cloud sync, cloud browse | pending |
| `docs/plugins.md` | `lib/src/plugins/` package security, catalog, install, runner, store | pending |
| `docs/plugin-runtime.md` | `rust/crates/hilody_plugin_runtime/` and plugin FFI | pending |
| [docs/plugin-host-api.md](plugin-host-api.md) | Plugin author JS host API and per-kind script contracts | pending |
| `docs/database.md` | Drift tables, triggers, FTS5, GC, schema rules | pending |
| `docs/lyrics.md` | Offline lyrics parsing, reading, loading, Now Playing UI | pending |
| `docs/lyrics-online.md` | Online lyrics lookup and `SourceLyricsPort` | pending |
| `docs/lyrics-translation.md` | Lyrics translation chunking, caching, translation plugins | pending |
| `docs/ai.md` | AI chat engine (`lib/src/ai/` domain, data, state) | pending |
| `docs/ai-ui.md` | AI chat UI surfaces, Ask AI entries, AI settings | pending |
| `docs/fonts.md` | Font selection, catalog downloads, custom font imports | pending |

## Old to new name map

| Previous | New | Status |
|---|---|---|
| `docs/codebase-summary.md` | Retired ([ARCHITECTURE.md](../ARCHITECTURE.md), [design-system.md](design-system.md)) | done |
| `docs/project-overview.md` | Retired ([README.md](../README.md)) | done |
| `docs/project-roadmap.md` | Retired (issues/plans) | done |
| `docs/system-architecture.md` | Retired ([ARCHITECTURE.md](../ARCHITECTURE.md), [platform.md](platform.md), [shell-and-navigation.md](shell-and-navigation.md), `docs/cloud.md`) | done |
| `docs/system-architecture-playback.md` | [playback.md](playback.md), [seek-bar.md](seek-bar.md), [stream-proxy.md](stream-proxy.md), [shell-and-navigation.md](shell-and-navigation.md) | done |
| [system-architecture-library.md](system-architecture-library.md) | `docs/library.md`, `docs/playlists.md` | pending |
| [system-architecture-library-scan.md](system-architecture-library-scan.md) | `docs/library-scan.md` | pending |
| [system-architecture-online.md](system-architecture-online.md) | `docs/online-sources.md`, [stream-proxy.md](stream-proxy.md) | pending |
| [system-architecture-cloud-sources.md](system-architecture-cloud-sources.md) | `docs/cloud.md` | pending |
| [system-architecture-cloud-browse.md](system-architecture-cloud-browse.md) | `docs/cloud.md` | pending |
| [system-architecture-cloud-subsonic.md](system-architecture-cloud-subsonic.md) | `docs/cloud.md` | pending |
| [system-architecture-cloud-webdav.md](system-architecture-cloud-webdav.md) | `docs/cloud.md` | pending |
| [system-architecture-plugins.md](system-architecture-plugins.md) | `docs/plugins.md` | pending |
| [system-architecture-plugin-runtime.md](system-architecture-plugin-runtime.md) | `docs/plugin-runtime.md` | pending |
| [system-architecture-database.md](system-architecture-database.md) | `docs/database.md` | pending |
| [system-architecture-lyrics.md](system-architecture-lyrics.md) | `docs/lyrics.md`, `docs/lyrics-online.md` | pending |
| [system-architecture-lyrics-translation.md](system-architecture-lyrics-translation.md) | `docs/lyrics-translation.md` | pending |
| [system-architecture-ai.md](system-architecture-ai.md) | `docs/ai.md` | pending |
| [system-architecture-ai-ui.md](system-architecture-ai-ui.md) | `docs/ai-ui.md` | pending |
| [system-architecture-ai-settings.md](system-architecture-ai-settings.md) | `docs/ai-ui.md` | pending |
| [system-architecture-fonts.md](system-architecture-fonts.md) | `docs/fonts.md` | pending |
