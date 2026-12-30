# Integration tests

Read this file when running or writing real-app tests in `integration_test/` or
building Android APKs with a read-only Nix Flutter SDK. Unlike widget tests,
these launch the real `runHilody` bootstrap, Rust FFI, libmpv, and on-disk
drift database inside an app window.

## Running

```bash
tool/integration_test.sh linux                         # all tests on Linux
tool/integration_test.sh linux app_smoke_test.dart     # one file
ANDROID_SERIAL=<serial> tool/integration_test.sh android
```

Usage: `tool/integration_test.sh [--clear] [--keep-fixtures] <linux|android> [file]`.
Each file launches the app once (`flutter test` per file).

- **Linux:** waits up to 30 s for any running `hilody` process (fails naming
  its pid; never kills it), recreates `/tmp/hilody-it/{config,data,cache,music}`
  per file, sets `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_CACHE_HOME`, and
  `XDG_MUSIC_DIR`, copies fixtures, and runs `flutter test <file> -d linux`.
- **Android:** targets `$ANDROID_SERIAL`.
  **Warning: `flutter test` installs a fresh debug build per file and
  uninstalls it afterwards, deleting any installed Hilody build and all its app
  data on the device.**
  Pushes fixtures to `/sdcard/Music/hilody-it/`, triggers a MediaStore scan,
  runs a background `pm grant` loop for `READ_MEDIA_AUDIO` and
  `READ_MEDIA_IMAGES` (re-granting across reinstalls), and removes fixtures on
  exit unless `--keep-fixtures` is set. `--clear` runs `pm clear` first if
  installed. MIUI needs "Install via USB" enabled to avoid
  `INSTALL_FAILED_USER_RESTRICTED`.

## Building APKs on NixOS

Gradle 9 fails configuring the SDK `:integration_test` dev dependency when the
Nix Flutter SDK is read-only. Build APKs with:

```bash
tool/build_apk.sh [--release|--profile|--debug] [extra flutter build args]
```

Both `tool/build_apk.sh` and `tool/integration_test.sh android` source
`tool/android_writable_sdk.sh`, which copies `integration_test` to
`${TMPDIR:-/tmp}/hilody-sdk-<uid>/<checkout hash>/`, writes a temporary
gitignored `pubspec_overrides.yaml`, builds, then removes the override and
restores `pubspec.lock`. A `pubspec_overrides.yaml` you already have (say, a
local package path) is kept in effect during the run and restored byte for byte.
It must start with `dependency_overrides:`, indent its entries by two spaces and
not name `integration_test`, else the script refuses to start. After a killed
run the refusal names the backup to copy back. Writable SDKs (including CI) are
left untouched.

## Harness and fixtures

`startHilody` (`integration_test/support/harness.dart`):

1. Sets `library.min_duration_ms = 0` in `settings.json` (preserving other
   values) so 3 s fixtures pass the 30 s default filter.
2. Calls `runHilody(extensions: bundledExtensions, overrides: overrides)` with
   no test-only seam in `lib/` (override inner providers only).
3. Completes first-run setup when `firstRunRequiredProvider` is true (waits for
   permissions and default fixture folder, taps `SetupNextButton`).
4. Opens `/library/songs` and waits until every track in `fixtureTracks` is
   scanned into the database.
5. Returns `RunningApp` (`WidgetTester`, `ProviderContainer`, real-time
   `pumpUntil`, `trackIdsByTitle`).

Fixtures under `integration_test/fixtures/music/` (18 committed files) come
from `tool/make_fixtures.sh` (ffmpeg + Python ID3 `SYLT` writer) and match
`integration_test/support/fixtures.dart`; update both together. Hermetic online
cut-rule tests (`integration_test/online_proxy_refresh_test.dart`,
`integration_test/online_cut_rule_test.dart`,
`integration_test/online_hls_test.dart`) exercise the real engine against local
HTTPS fixtures (`integration_test/support/online_refresh_*`).

### Skin selfcheck fixtures (`skinzips/`)

Skin selfchecks (`skin_store_selfcheck_test.dart`,
`seek_skin_random_selfcheck_test.dart`, `seek_lottie_selfcheck_test.dart`,
`seek_skin_settings_selfcheck_test.dart`) read fixture skin zips from
`test/plugins/fixtures/skins/zips/` (built in the `skins/` folder of
`hilody-plugins` with `python3 tools/build.py`):

- **Linux:** pass `SKIN_ZIPS=<path/to/test/plugins/fixtures/skins/zips>` in the
  environment (or run from repo root where that relative folder exists). Pass
  `SKIN_OFFLINE=1` (or place a file `skinzips/OFFLINE`) for
  `skin_store_selfcheck_test.dart` when running without external internet
  access.
- **Android phone:** run `pm clear` and push `skinzips/` **before** `it-run.sh`,
  and invoke `it-run.sh` **without** `--clear` (`--clear` runs `pm clear`,
  which wipes `/sdcard/Android/data/io.github.hilody.hilody/files/skinzips/`).
  Run from `hilody-community/` so both the fixture path and `../.claude/scripts/`
  resolve:

```bash
adb -s <serial> shell pm clear io.github.hilody.hilody
adb -s <serial> shell pm grant io.github.hilody.hilody android.permission.READ_MEDIA_AUDIO
adb -s <serial> shell pm grant io.github.hilody.hilody android.permission.READ_MEDIA_IMAGES
adb -s <serial> shell mkdir -p /sdcard/Android/data/io.github.hilody.hilody/files/skinzips
adb -s <serial> push test/plugins/fixtures/skins/zips/. /sdcard/Android/data/io.github.hilody.hilody/files/skinzips/
# seek_skin_settings_selfcheck_test.dart also needs the scene skin:
adb -s <serial> push test/plugins/fixtures/skins/scene.zip /sdcard/Android/data/io.github.hilody.hilody/files/skinzips/
# Optional: select offline mode for skin_store_selfcheck_test.dart on Android:
# adb -s <serial> shell touch /sdcard/Android/data/io.github.hilody.hilody/files/skinzips/OFFLINE
# Outside 20:00–24:00 (for selfchecks that start playback: random, Lottie):
# save current media volume, mute before running, restore afterwards:
# adb -s <serial> shell cmd media_session volume --stream 3 --get
# adb -s <serial> shell cmd media_session volume --stream 3 --set 0
ART=$(../.claude/scripts/it-prepare.sh <ref> android <test_file.dart>)
../.claude/scripts/it-run.sh "$ART"
# Restore saved media volume afterwards:
# adb -s <serial> shell cmd media_session volume --stream 3 --set <saved>
```

- **Online vs offline mode (`skin_store_selfcheck_test.dart`):** online mode
  requires an empty repository list (fails loudly with a setup message
  otherwise) so the empty Repositories suggestion row is always exercised.
  Offline mode is enabled by `SKIN_OFFLINE=1` (Linux) or the Android-readable
  `skinzips/OFFLINE` marker file, and skips the network add of
  the suggested skins repository while exercising pushed-zip installation and the local
  loopback update repository.
- **Phone sound rule (outside 20:00–24:00 local time):**
  `seek_skin_random_selfcheck_test.dart` and `seek_lottie_selfcheck_test.dart`
  call `playTracks`. Each selfcheck turns off the app setting "Tạm dừng khi âm
  lượng về 0" (`pauseAtSilenceProvider`) itself after the harness seeds settings
  and before any playback, and restores it in verified cleanup. Outside
  20:00–24:00, read and save the current media volume with
  `adb -s <serial> shell cmd media_session volume --stream 3 --get`, set media
  volume to 0 (`adb -s <serial> shell cmd media_session volume --stream 3 --set 0`)
  before running `it-run.sh`, and restore it afterwards (`--set <saved>`).

## Limits

- No native dialogs or pickers: setup uses the first-run default folder and
  `pm grant`, never system folder or permission dialogs.
- Linux input stays inside Flutter's test framework (never synthetic desktop
  input or full-screen captures).
- Not yet on CI (needs xvfb and libmpv).
- Window width selects the shell (`KBreakpoints.desktop`, 1200 dp); smoke tests
  handle both shells.
