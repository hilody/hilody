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
| [docs/seek-bar.md](seek-bar.md) | Waveforms, built-in seek bar styles, random skins, and controls | done |
| [docs/stream-proxy.md](stream-proxy.md) | `playback/data/stream_proxy/` and `online/data/proxy/` | done |
| [docs/shell-and-navigation.md](shell-and-navigation.md) | `shell/`, `router/`, Now Playing, Home, First run, Search, Settings | done |
| [docs/library.md](library.md) | Library browse, keys, visibility, menus, history, Home reads | done |
| [docs/playlists.md](playlists.md) | Playlists, favorites, saved queues, M3U import/export | done |
| [docs/library-scan.md](library-scan.md) | Local scan, tag/cover passes, read rules, album grouping | done |
| [docs/online-sources.md](online-sources.md) | `lib/src/online/` streaming sources, run queues, remote covers | done |
| [docs/cloud.md](cloud.md) | User-source HTTP, Subsonic, WebDAV, cloud sync, cloud browse | done |
| [docs/plugins.md](plugins.md) | `lib/src/plugins/` package security, catalog, install, runner, store | done |
| [docs/skins.md](skins.md) | Declarative seek bar skins: `skin.json`, catalog, reading rules, store | done |
| [docs/plugin-runtime.md](plugin-runtime.md) | `rust/crates/hilody_plugin_runtime/` and plugin FFI | done |
| [docs/plugin-host-api.md](plugin-host-api.md) | Plugin author JS host API and per-kind script contracts | done |
| [docs/database.md](database.md) | Drift tables, triggers, FTS5, GC, schema rules | done |
| [docs/lyrics.md](lyrics.md) | Offline lyrics parsing, reading, loading, Now Playing UI | done |
| [docs/lyrics-online.md](lyrics-online.md) | Online lyrics lookup and `SourceLyricsPort` | done |
| [docs/lyrics-translation.md](lyrics-translation.md) | Lyrics translation chunking, caching, translation plugins | done |
| [docs/ai.md](ai.md) | AI chat engine (`lib/src/ai/` domain, data, state) | done |
| [docs/ai-ui.md](ai-ui.md) | AI chat UI surfaces, Ask AI entries, AI settings | done |
| [docs/backup.md](backup.md) | `backup/` file format, what goes in, writer, reader and its rules, fields an import matches on | done |
| [docs/fonts.md](fonts.md) | Font selection, catalog downloads, custom font imports | done |

## Old to new name map

| Previous | New | Status |
|---|---|---|
| `docs/codebase-summary.md` | Retired ([ARCHITECTURE.md](../ARCHITECTURE.md), [design-system.md](design-system.md)) | done |
| `docs/project-overview.md` | Retired ([README.md](../README.md)) | done |
| `docs/project-roadmap.md` | Retired (issues/plans) | done |
| `docs/system-architecture.md` | Retired ([ARCHITECTURE.md](../ARCHITECTURE.md), [platform.md](platform.md), [shell-and-navigation.md](shell-and-navigation.md), [cloud.md](cloud.md)) | done |
| `docs/system-architecture-playback.md` | [playback.md](playback.md), [seek-bar.md](seek-bar.md), [stream-proxy.md](stream-proxy.md), [shell-and-navigation.md](shell-and-navigation.md) | done |
| `docs/system-architecture-library.md` | [library.md](library.md), [playlists.md](playlists.md) | done |
| `docs/system-architecture-library-scan.md` | [library-scan.md](library-scan.md) | done |
| `docs/system-architecture-online.md` | [online-sources.md](online-sources.md), [stream-proxy.md](stream-proxy.md) | done |
| `docs/system-architecture-cloud-sources.md` | [cloud.md](cloud.md) | done |
| `docs/system-architecture-cloud-browse.md` | [cloud.md](cloud.md) | done |
| `docs/system-architecture-cloud-subsonic.md` | [cloud.md](cloud.md) | done |
| `docs/system-architecture-cloud-webdav.md` | [cloud.md](cloud.md) | done |
| `docs/system-architecture-plugins.md` | [plugins.md](plugins.md) | done |
| `docs/system-architecture-plugin-runtime.md` | [plugin-runtime.md](plugin-runtime.md) | done |
| `docs/system-architecture-database.md` | [database.md](database.md) | done |
| `docs/system-architecture-lyrics.md` | [lyrics.md](lyrics.md), [lyrics-online.md](lyrics-online.md) | done |
| `docs/system-architecture-lyrics-translation.md` | [lyrics-translation.md](lyrics-translation.md) | done |
| `docs/system-architecture-ai.md` | [ai.md](ai.md) | done |
| `docs/system-architecture-ai-ui.md` | [ai-ui.md](ai-ui.md) | done |
| `docs/system-architecture-ai-settings.md` | [ai-ui.md](ai-ui.md) | done |
| `docs/system-architecture-fonts.md` | [fonts.md](fonts.md) | done |
