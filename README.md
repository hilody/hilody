# Hilody

A Material 3 music player built with Flutter, Riverpod, go_router, drift
(SQLite), `media_kit` (libmpv), and Rust (tags, covers, waveforms, and QuickJS
plugin runtime via `flutter_rust_bridge`). Local files come first; cloud
sources (Subsonic and WebDAV), plugins, lyrics, translation, custom fonts, and
AI chat are built on the same core.

Targets Android (primary) and Linux desktop, each with its own shell (bottom
bar on mobile, sidebar and top bar on desktop). A sideloadable iOS build uses
the mobile shell (see [iOS](#ios)).

Status: pre-release. No published release yet; the database schema is edited
in place until the first release.

This repository is the core app and the only Flutter runner. Downstream builds
can add features through extension packages (see
[ARCHITECTURE.md](ARCHITECTURE.md)). Open pull requests against `dev`; `main`
tracks releases.

License: Hilody EULA, source available for personal use (see
[LICENSE](LICENSE)). Copies already received under earlier GPL-3.0-or-later
releases keep that license.

## Development setup

The pinned toolchain (Flutter, Dart `^3.13.3`, Rust stable with Android
targets, GTK 3, and libmpv for Linux) comes from `flake.nix`:

```bash
nix develop            # or: direnv allow
flutter pub get        # resolves app, packages/hilody_ui, rust_builder; fetches the source packages and hilody_server_ui from hilody-cloud
```

Run commands inside that shell (or prefix with `nix develop -c`). Android
builds require `ANDROID_HOME` (the flake defaults it to `~/Android/Sdk`).

## Commands

```bash
flutter run -d linux --dart-define-from-file=tool/build_config.json   # or: -d <adb serial>
tool/check                                     # static checks + app tests + package tests
tool/check --rust                              # adds Rust fmt, unsafe grep, audit, deny, test, clippy
flutter test test/path/to/file_test.dart       # targeted unit/widget tests
(cd packages/hilody_ui && flutter test)        # design system tests
(cd tool/architecture_lint && dart test)       # architecture gate tests
dart run tool/merge_arb.dart && flutter gen-l10n
flutter pub run build_runner build --delete-conflicting-outputs
RUSTC_BOOTSTRAP=1 flutter_rust_bridge_codegen generate
tool/integration_test.sh linux                 # real-app tests (docs/integration-tests.md)
tool/build_apk.sh [--release|--profile|--debug]
```

On NixOS, use `flutter pub run` for Flutter packages (`tool/check_architecture.dart`
and `tool/merge_arb.dart` are pure Dart and run with plain `dart run`).

Run `tool/check` (or `tool/check --rust` when touching `rust/` or
`rust_builder/`) before opening a PR. `tool/check static` runs `merge_arb --check`,
`tool/check_reuse`, `tool/check_names`, `flutter gen-l10n`, `flutter analyze`,
`dart analyze` (which loads the architecture analyzer plugin),
`tool/check_architecture.dart` (rejects `// ignore:` on architecture rules),
and the gate tests. See [docs/ci-and-builds.md](docs/ci-and-builds.md) for CI
jobs and release builds.

`tool/build_config.json` holds the build-time values (the address of the
suggested repositories). `tool/build_apk.sh`, `tool/integration_test.sh` and CI
pass it; a build without it suggests nothing.

## Running isolated (Linux)

App files live under `<XDG data/config/cache home>/hilody/` (database
`hilody.db`). To keep a dev run away from real data, override all three XDG
variables:

```bash
R=/tmp/hilody-dev
XDG_CONFIG_HOME=$R/config XDG_DATA_HOME=$R/data XDG_CACHE_HOME=$R/cache \
  flutter run -d linux --dart-define-from-file=tool/build_config.json
```

## iOS

Built on CI only as an unsigned IPA for sideloading
([docs/ci-and-builds.md](docs/ci-and-builds.md)). Uses the mobile shell.

- Music: place files in the Hilody folder in the Files app (On My iPhone), or
  pick external folders via the Files dialog (security-scoped bookmarks via
  `hilody/documents`). Document picking for importing fonts, plugins, and
  playlists is supported on iOS.
- **Deleting the app deletes music stored inside the Hilody folder in Files.**
- Pre-release schema changes: when a newer build cannot open an older database,
  `lib/hilody_ios_start.dart` moves the old database and its companion folders
  aside into an `old-<time>` directory and rescans music so user audio in Files
  is not lost.

## Repository layout

| Path | Role |
|---|---|
| `lib/src/<module>/` | App modules organized by domain DAG ([ARCHITECTURE.md](ARCHITECTURE.md)) |
| `lib/*.dart` | Entry point, bootstrap, iOS recovery, error app, public extension API |
| `lib/l10n/` | Localization parts (`lib/l10n/parts/`), merged ARB files, generated `AppLocalizations` |
| `packages/hilody_ui/` | Design system (tokens, theme, widgets); imports nothing from the app |
| `packages/hilody_extensions/` | Bundled extension list (empty in the public repository) |
| [hilody-cloud](https://github.com/hilody/hilody-cloud) (other repository) | `hilody_source_api`, `hilody_subsonic`, `hilody_webdav`, `hilody_server_ui`: the source contracts, the sources and their sign-in form ([docs/cloud.md](docs/cloud.md)) |
| `rust/` | Cargo workspace: `hilody_media`, `hilody_plugin_runtime`, `hilody_text`, `hilody_bridge` |
| `rust_builder/` | Vendored cargokit glue building `hilody_bridge` ([rust_builder/README.md](rust_builder/README.md)) |
| `integration_test/` | Real-app tests and fixtures ([docs/integration-tests.md](docs/integration-tests.md)) |
| `tool/` | Gate scripts, architecture linter, ARB merger, APK and integration-test wrappers |
| `architecture.yaml` | Module DAG and `domain_forbidden` list enforced by the gate |
| `android/`, `ios/`, `linux/` | Platform runners and native channels ([docs/platform.md](docs/platform.md)) |

## Documentation and contributing

- Documentation map and rules: [docs/README.md](docs/README.md)
- Contributing guidelines: [CONTRIBUTING.md](CONTRIBUTING.md)
