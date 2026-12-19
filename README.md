# Hilody

A Material 3 music player for Android and Linux. Local files come first;
cloud sources, plugins, lyrics, and skins are built on the same core.

> **Status: pre-release.** There is no published release yet, and the
> database schema is edited in place until the first one.

## Features

- **Local library:** scans your music folders; albums, artists,
  playlists, favorites, saved queues, and M3U import / export.
- **Cloud sources:** Subsonic and WebDAV servers, browsed and played like
  local music.
- **Plugins:** sandboxed JavaScript plugins (QuickJS) for music sources,
  lyrics, translation, and AI chat, installed from plugin repositories.
- **Lyrics:** embedded and online lyrics, synced line by line, with optional
  translation.
- **Seek bar skins:** waveform seek bar with built-in styles and data-only
  skins from a skin store.
- **AI chat:** "Ask AI" shortcuts from the library and Now Playing.
- **Personal touches:** custom fonts, light and dark themes, detail pages
  tinted from the cover.

## Platforms

| Platform | Shell | How to get it |
|---|---|---|
| Android (primary) | Bottom bar | Build from source |
| Linux desktop | Sidebar and top bar | Build from source |
| iOS (sideload) | Mobile shell | Unsigned IPA from CI ([docs/ci-and-builds.md](docs/ci-and-builds.md)) |

iOS notes:

- Music lives in the Hilody folder of the Files app (On My iPhone), or in
  external folders picked through the Files dialog.
- **Deleting the app deletes the music stored inside its Hilody folder.**
- When a newer pre-release build cannot open an older database, the old
  database is moved aside to an `old-<time>` folder and the music is
  rescanned, so your audio files are kept.

## Related repositories

| Repository | What |
|---|---|
| [hilody/hilody-plugins](https://github.com/hilody/hilody-plugins) | Official plugin repository |
| [hilody/hilody-skins](https://github.com/hilody/hilody-skins) | Official skin repository with a preview gallery |

## Build from source

The pinned toolchain (Flutter, Dart `^3.13.3`, Rust stable with Android
targets, GTK 3, and libmpv for Linux) comes from `flake.nix`:

```bash
nix develop            # or: direnv allow
flutter pub get        # resolves app, packages/hilody_ui, rust_builder
flutter run -d linux   # or: -d <adb serial>
tool/build_apk.sh --release
```

Run commands inside that shell (or prefix them with `nix develop -c`). Android
builds need `ANDROID_HOME` (the flake defaults it to `~/Android/Sdk`).

To keep a Linux dev run away from your real data (normally under
`<XDG data/config/cache home>/hilody/`), override all three XDG variables:

```bash
R=/tmp/hilody-dev
XDG_CONFIG_HOME=$R/config XDG_DATA_HOME=$R/data XDG_CACHE_HOME=$R/cache \
  flutter run -d linux
```

## Development

Built with Flutter, Riverpod, go_router, drift (SQLite), `media_kit` (libmpv),
and Rust (tags, covers, waveforms, and the plugin runtime via
`flutter_rust_bridge`).

```bash
tool/check                                     # static checks + app tests + hilody_ui tests
tool/check --rust                              # adds Rust fmt, unsafe grep, audit, deny, test, clippy
flutter test test/path/to/file_test.dart       # targeted unit / widget tests
(cd packages/hilody_ui && flutter test)        # design system tests
(cd tool/architecture_lint && dart test)       # architecture gate tests
dart run tool/merge_arb.dart && flutter gen-l10n
flutter pub run build_runner build --delete-conflicting-outputs
RUSTC_BOOTSTRAP=1 flutter_rust_bridge_codegen generate
tool/integration_test.sh linux                 # real-app tests (docs/integration-tests.md)
```

- Run `tool/check` (or `tool/check --rust` when touching `rust/` or
  `rust_builder/`) before opening a PR. CI jobs and release builds:
  [docs/ci-and-builds.md](docs/ci-and-builds.md).
- `tool/check static` runs `merge_arb --check`, `tool/check_reuse`,
  `tool/check_names`, `flutter gen-l10n`, `flutter analyze`, `dart analyze`
  (with the architecture analyzer plugin), `tool/check_architecture.dart`
  (rejects `// ignore:` on architecture rules), and the gate tests.
- On NixOS, use `flutter pub run` for Flutter packages
  (`tool/check_architecture.dart` and `tool/merge_arb.dart` are pure Dart and
  run with plain `dart run`).

### Repository layout

| Path | Role |
|---|---|
| `lib/src/<module>/` | App modules organized by domain DAG ([ARCHITECTURE.md](ARCHITECTURE.md)) |
| `lib/*.dart` | Entry point, bootstrap, iOS recovery, error app, public extension API |
| `lib/l10n/` | Localization parts (`lib/l10n/parts/`), merged ARB files, generated `AppLocalizations` |
| `packages/hilody_ui/` | Design system (tokens, theme, widgets); imports nothing from the app |
| `packages/hilody_extensions/` | Bundled extension list (empty in the public repository) |
| `rust/` | Cargo workspace: `hilody_media`, `hilody_plugin_runtime`, `hilody_bridge` |
| `rust_builder/` | Vendored cargokit glue building `hilody_bridge` ([rust_builder/README.md](rust_builder/README.md)) |
| `integration_test/` | Real-app tests and fixtures ([docs/integration-tests.md](docs/integration-tests.md)) |
| `tool/` | Gate scripts, architecture linter, ARB merger, APK and integration-test wrappers |
| `architecture.yaml` | Module DAG and `domain_forbidden` list enforced by the gate |
| `android/`, `ios/`, `linux/` | Platform runners and native channels ([docs/platform.md](docs/platform.md)) |

This repository is the core app and the only Flutter runner. Downstream builds
can add features through extension packages ([ARCHITECTURE.md](ARCHITECTURE.md)).

## Contributing

- Open pull requests against `dev`; `main` tracks releases.
- Guidelines: [CONTRIBUTING.md](CONTRIBUTING.md). Documentation map and
  writing rules: [docs/README.md](docs/README.md).

## License

Hilody EULA: source available for personal use (see [LICENSE](LICENSE)).
Copies already received under earlier GPL-3.0-or-later releases keep that
license.
