# CI and builds

Read this file when working with GitHub Actions workflows, sharded tests,
flake repeats, CI release artifacts, Android signing, or iOS builds. Coding and
test rules live in [docs/code-standards.md](code-standards.md); real-app tests
live in [docs/integration-tests.md](integration-tests.md).

## Local and CI gate

`tool/check` drives both local checks (`tool/check`, `tool/check --rust`) and
`.github/workflows/ci.yml` on every PR and push to `main`:

| Job | Command | What it runs |
|---|---|---|
| `Static checks` | `tool/check static` | `merge_arb --check`, `check_reuse`, `check_names`, `flutter gen-l10n`, `flutter analyze`, `dart analyze` (architecture plugin), `check_architecture.dart`, `tool/architecture_lint` tests; then `pubspec.lock` must be unchanged |
| `App tests (I/6)` | `tool/check app-tests I/6` | Deterministic round-robin sharding (`find test -name '*_test.dart' \| LC_ALL=C sort`); shard 1 saves the `sqlite3` hook cache |
| `UI package tests` | `tool/check ui-tests` | the tests of `packages/hilody_ui` |
| `Rust` | `tool/check_rust` | Cargokit patch check, `unsafe` grep, `cargo fmt`, `audit`, `deny`, `test`, `clippy -D warnings` (`HILODY_PLUGIN_REPO` unset so compat test skips) |
| `Source pin` | (inline in `ci.yml`) | The `&cloud-ref` of `pubspec.yaml` is a commit on `main` of `hilody-cloud` ([cloud.md](cloud.md)) |
| `Gate` | Checks all five jobs | Required check; uses `if: always()` (never `!cancelled()`) so cancelled or skipped upstream jobs turn Gate red |

`.github/workflows/warm-cache.yml` runs on pushes to `dev` (and
`workflow_dispatch`) to populate `sqlite3` and Rust caches for PRs. Keep the
pinned Rust toolchain version identical across `flake.nix`, `ci.yml`,
`warm-cache.yml`, `build.yml`, and `ios.yml`.

## Flake checks (repeat-tests)

Add the `repeat-tests` label to a PR to trigger
`.github/workflows/repeat-tests.yml` (`tool/repeat_tests.sh`):

- Repeats every added, modified, or renamed `test/**/*_test.dart` file in the PR
  (`packages/hilody_ui` tests are excluded).
- If the PR modifies `.github/repeat-tests.txt`, the test files listed there are added and an
  optional `runs: <1..50>` overrides the 20-run default.
- Splits runs across 4-10 runners (at most 5 runs per runner, 10 min per-run
  timeout) and merges results into a summary.

## Release builds on CI (`ci-build/*`)

Force-push a commit to one of four platform branches to trigger
`.github/workflows/build.yml` (reused per platform for caching; no concurrency
cancellation):

```bash
git push --force origin <commit>:refs/heads/ci-build/android   # android-all, linux, ios
```

| Branch | Artifact (3 days) | Output |
|---|---|---|
| `ci-build/android` | `hilody-android-<sha>` | `app-release.apk` (arm64-v8a split, normal version code), `build-info.txt` |
| `ci-build/android-all` | `hilody-android-all-<sha>` | `app-release.apk` (all release ABIs, no Rust cache), `build-info.txt` |
| `ci-build/android`, debug | `hilody-android-debug-<sha>` | `app-debug.apk` of one integration test (arm64-v8a), `build-info.txt` |
| `ci-build/linux` | `hilody-linux-<sha>` | `bundle.tar.gz` (`bundle/hilody`), `build-info.txt` |
| `ci-build/ios` | `hilody-ios-<sha>` | `hilody-unsigned.ipa`, `build-info.txt` (calls `ios.yml`) |

- **Android:** sets `BINDGEN_EXTRA_CLANG_ARGS=--sysroot=<NDK sysroot>`, signs
  with `ANDROID_DEBUG_KEYSTORE_B64`, and verifies the SHA-256 certificate via
  `apksigner` so `adb install -r` updates existing test installs.
- **Android integration tests:** a commit message that starts with
  `ci: debug APK of an integration test` builds the debug APK instead. It must
  hold a line `Integration-Test: <file>_test.dart`, and may hold `Dart-Define: NAME=value`
  lines (letters, digits, `_ , . -`). The commit is public: put no address,
  path or key in it.
- **Linux:** builds on Ubuntu 24.04 (GTK 3, `libsecret`; `libmpv` loads at
  runtime) and checks via `ldd` / `readelf` for missing libs or `/nix/store`
  references.
- **Cache quota:** after a Flutter bump, each `ci-build/*` branch caches its
  own ~1.6 GB SDK copy until the base branch has one; watch the 10 GB repo
  cache limit.

Every app build passes `--dart-define-from-file=tool/build_config.json` (the
address of the suggested repositories); a build without it suggests nothing.

## Android release signing

In `android/app/build.gradle.kts`, release builds use the debug key unless
`HILODY_KEY_PROPERTIES` points to an absolute properties file with `storeFile`
(absolute existing file), `storePassword`, `keyAlias`, and `keyPassword`. A
malformed or missing path fails the build instead of falling back. Keep the
properties file and keystore outside the repo and pass `HILODY_KEY_PROPERTIES`
only for the distributed build command (never in shell profiles or CI).
Debug-signed and release-signed APKs cannot install over each other without
uninstalling (which wipes app data).

## iOS builds and patches

`.github/workflows/ios.yml` runs on `macos-26` for `ci-build/ios` and on pushes
to `dev` touching `ios/`, `rust/`, `rust_builder/`, `lib/src/platform/`,
`pubspec.*`, or the iOS/Flutter setup workflows.

- Flutter plugins use Swift Package Manager; only `rust_lib_hilody` and libmpv
  use CocoaPods.
- Verifies `CFBundleIdentifier` (`io.github.hilody.hilody`), `UIBackgroundModes`
  (`audio`), bundled `rust_lib_hilody`/`Mpv`/`sqlite3` frameworks, and `_frb`
  exports before packing `hilody-unsigned.ipa`.
- If Flutter or CocoaPods modifies `ios/` (ignoring `COCOAPODS:` version drift
  in `ios/Podfile.lock`), the job fails and uploads `ios-patch`; run
  `git apply` and commit.
