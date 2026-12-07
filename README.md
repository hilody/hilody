# Hilody

A Material 3 music player built with Flutter. Local files come first; remote
sources and plugins follow. Targets Android (primary) and Linux desktop, each
with its own shell (bottom bar on mobile, sidebar and top bar on desktop). A
minimal iOS version exists for sideloading (see [iOS](#ios)).

This repository is the core app (source available) and the only Flutter runner.
Additional features can be added through extension packages (see
[ARCHITECTURE.md](ARCHITECTURE.md)).

License: Hilody EULA, source available for personal use (see [LICENSE](LICENSE)).
Versions published before 25 November 2026 were released under
GPL-3.0-or-later and stay under it for copies already received.

Status: wave-1 foundation (shared contracts, settings, device id, navigation,
design system, Rust base). The app starts on Android and Linux with an empty
library. Playback, library scanning and the library UI are built next in
parallel lanes, and lyrics after them; see
[docs/project-roadmap.md](docs/project-roadmap.md).

## Development setup

The toolchain (Flutter 3.47.4, Dart 3.13.3, Rust stable with the Android
targets, GTK and libmpv for Linux) comes from `flake.nix`:

```bash
nix develop            # or: direnv allow
flutter pub get        # resolves the pub workspace (app, packages/kanaru_ui, rust_builder)
```

Run every command below inside that shell, or prefix it with `nix develop -c`.
Android builds need `ANDROID_HOME` (the flake defaults it to `~/Android/Sdk`).

## Commands

```bash
flutter run -d linux                     # or: -d <adb serial>
flutter analyze                          # Dart lints only
dart analyze                             # lints plus the architecture analyzer plugin
dart run tool/check_architecture.dart    # architecture gate (rejects `// ignore:`)
dart run tool/merge_arb.dart             # merge lib/l10n/parts into app_*.arb (then: flutter gen-l10n)
flutter test                             # app tests
tool/integration_test.sh linux           # real-app integration tests (see docs/integration-tests.md)
tool/integration_test.sh android         # same on the test phone ($ANDROID_SERIAL)
tool/build_apk.sh [--release|--profile|--debug]   # APK with a writable integration_test copy (Nix SDK is read-only; docs/integration-tests.md)
(cd packages/kanaru_ui && flutter test)  # design system tests
(cd tool/architecture_lint && dart test) # gate tests
flutter pub run build_runner build --delete-conflicting-outputs   # drift codegen
RUSTC_BOOTSTRAP=1 flutter_rust_bridge_codegen generate             # after editing rust/crates/kanaru_bridge/src/api
cargo test --manifest-path rust/Cargo.toml
cargo clippy --manifest-path rust/Cargo.toml --all-targets
```

On NixOS, `dart run` fails for Flutter packages in this shell: use
`flutter pub run ...` (the gate script `tool/check_architecture.dart` is run
with plain `dart run`, which works because it spawns a pure Dart package).

## The gate

```bash
tool/check          # Dart checks
tool/check --rust   # plus cargo fmt --check, the `unsafe` grep, cargo test and clippy
```

CI runs the same script one part per job: `tool/check static`, `tool/check app-tests I/N`
(shard I of N, 1-based; the app tests are split by file), `tool/check ui-tests`.
`tool/check app-tests 2/6 -- -j 1` passes the args after `--` to `flutter test`.

It runs `dart run tool/merge_arb.dart --check`, `tool/check_reuse`, `tool/check_names`, `flutter gen-l10n`, `flutter analyze`, `dart analyze`, `dart run tool/check_architecture.dart`,
`flutter test` in the app, in `packages/kanaru_ui` and the gate's own tests in
`tool/architecture_lint`. Run it before opening a PR; CI runs the same checks, split into parallel jobs.

Why `dart analyze` and not only `flutter analyze`: the architecture rules
(module DAG, layer rules, layout API rules) are an analyzer plugin configured
in `analysis_options.yaml`. `flutter analyze` does not load analyzer plugins,
so it passes code that `dart analyze` rejects. The CLI
`tool/check_architecture.dart` checks the same rules without the analyzer and
also rejects `// ignore:` comments for them, so the gate cannot be silenced.

## Running isolated

Data lives in `<XDG data home>/hilody/` (database `hilody.db`),
config and cache likewise under `hilody`. To keep a dev run away from
real data, set all three XDG variables:

```bash
R=/tmp/hilody-dev
XDG_CONFIG_HOME=$R/config XDG_DATA_HOME=$R/data XDG_CACHE_HOME=$R/cache \
  flutter run -d linux
```

## iOS

Built on CI only, as an unsigned IPA (docs/code-standards.md, Rust section). It
uses the mobile shell.

- Music: copy it into the Hilody folder in the Files app (On My iPhone). Only
  that folder is scanned; sub-folders cannot be excluded.
- **Deleting the app deletes the music in that folder.**
- Before the first release a build may not be able to read the database of an
  older one. It then starts a new one and scans again. Playlists, history,
  plugins, AI chats and custom covers no longer show; their files are kept in
  an `old-<time>` folder of the app data.
- Not there yet: choosing other folders, importing fonts, plugins or playlists
  from a file.

## Repository layout

| Path | What |
|---|---|
| `lib/src/<module>/` | App modules by domain (see ARCHITECTURE.md) |
| `lib/kanaru.dart`, `lib/kanaru_bootstrap.dart`, `lib/kanaru_ios_start.dart`, `lib/main.dart` | Public API, startup, entry point |
| `lib/l10n/` | Strings: edit `parts/`, `tool/merge_arb.dart` merges them into `app_*.arb`, generated code in `lib/l10n/gen/` |
| `packages/kanaru_ui/` | Design system (tokens, theme, widgets), knows nothing about music |
| `packages/kanaru_extensions/` | Extension list of this build; empty in the public repo |
| `rust/` | Cargo workspace: `kanaru_media`, `kanaru_plugin_runtime`, `kanaru_bridge` |
| `rust_builder/` | cargokit glue that builds `kanaru_bridge` |
| `integration_test/` | Real-app tests and their generated fixtures (docs/integration-tests.md) |
| `tool/` | `check` (gate), `integration_test.sh`, `build_apk.sh`, `android_writable_sdk.sh`, `make_fixtures.sh`, `check_architecture.dart`, `merge_arb.dart` (l10n parts), `architecture_lint/` (analyzer plugin and CLI) |
| `architecture.yaml` | Module DAG used by the gate |
| `android/`, `linux/`, `ios/` | Platform runners |

Contributing: see [CONTRIBUTING.md](CONTRIBUTING.md).
