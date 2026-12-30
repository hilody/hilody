#!/usr/bin/env bash
# Runs the integration tests against the real app on Linux or the test phone.
#
# Usage: tool/integration_test.sh [--clear] [--keep-fixtures] <linux|android> [test file under integration_test/]
#   --clear          android only: `pm clear` the app first, if installed (dev
#                    data; for when the schema guard refuses an older database).
#   --keep-fixtures  android only: leave /sdcard/Music/hilody-it on the phone
#                    after the run (by default it is removed and MediaStore
#                    is rescanned).
#
# Run it through the machine build lock from the main checkout, e.g.
#   .claude/scripts/main-build.sh <branch> sh -c 'tool/integration_test.sh linux'
#
# linux:   XDG_CONFIG_HOME / XDG_DATA_HOME / XDG_CACHE_HOME under
#          /tmp/hilody-it/ (recreated for every test file), the fixtures copied
#          there and announced as XDG_MUSIC_DIR, so the app's own first-run
#          default picks them up (no folder picker). Waits (30 s) for a
#          previous `hilody` process to exit; it never kills one.
# android: $ANDROID_SERIAL (default 12f5c1bf0505). WARNING: `flutter test`
#          installs the debug app fresh for every file and UNINSTALLS it
#          afterwards, so the installed Hilody build and ALL its data on the
#          phone are removed (the user allows wiping Hilody dev data). Fixtures
#          are pushed to /sdcard/Music/hilody-it/ and indexed; a background
#          loop keeps granting the media permissions of the phone's SDK with
#          `pm grant` until the test ends (no system dialog). The Nix SDK
#          package is copied through a temporary pubspec_overrides.yaml; an
#          existing one is merged and restored (tool/android_writable_sdk.sh).
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
# shellcheck source=tool/android_writable_sdk.sh
. "$ROOT/tool/android_writable_sdk.sh"

CLEAR=0
KEEP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --clear) CLEAR=1 ;;
    --keep-fixtures) KEEP=1 ;;
    *) break ;;
  esac
  shift
done
PLATFORM=${1:-}
TEST=${2:-}
FIXTURES=$ROOT/integration_test/fixtures/music
APP_ID=io.github.hilody.hilody

# One `flutter test` per file: each launches the app once (one `runHilody`
# per process), and a second launch right after the first can fail while the
# previous window is still closing.
if [ -n "$TEST" ]; then
  FILES=("integration_test/${TEST#integration_test/}")
else
  FILES=(integration_test/*_test.dart)
fi

case "$PLATFORM" in
  linux)
    IT=/tmp/hilody-it
    failed=0
    for file in "${FILES[@]}"; do
      waited=0
      while pgrep -x hilody >/dev/null; do
        if [ "$waited" -ge 30 ]; then
          echo "integration_test: a hilody process is still running (pid $(pgrep -x hilody | tr '\n' ' ')); not started by this script, not killing it" >&2
          exit 1
        fi
        sleep 1
        waited=$((waited + 1))
      done
      command rm -rf "$IT"
      mkdir -p "$IT/config" "$IT/data" "$IT/cache" "$IT/music"
      cp -a "$FIXTURES/." "$IT/music/"
      printf 'XDG_MUSIC_DIR="%s"\n' "$IT/music" >"$IT/config/user-dirs.dirs"
      XDG_CONFIG_HOME=$IT/config XDG_DATA_HOME=$IT/data XDG_CACHE_HOME=$IT/cache \
        flutter test "$file" -d linux --dart-define-from-file=tool/build_config.json || failed=1
    done
    exit $failed
    ;;
  android)
    SERIAL=${ANDROID_SERIAL:-12f5c1bf0505}
    ADB=(adb -s "$SERIAL")
    "${ADB[@]}" get-state >/dev/null
    echo "integration_test: WARNING: the installed Hilody app and its data on $SERIAL will be removed" >&2

    DIR=/sdcard/Music/hilody-it
    scan_media() {
      # The shell may call MediaProvider; a broadcast per file is the fallback.
      "${ADB[@]}" shell content call --uri content://media/ \
        --method scan_volume --arg external_primary >/dev/null 2>&1 ||
        "${ADB[@]}" shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE \
          -d "file://$DIR" >/dev/null 2>&1 || true
    }
    granter=""
    created=0
    cleanup() {
      rc=$?
      trap - EXIT
      [ -n "$granter" ] && { kill "$granter" 2>/dev/null || true; }
      hilody_sdk_restore
      if [ "$created" = 1 ] && [ "$KEEP" = 0 ]; then
        "${ADB[@]}" shell "rm -rf $DIR" >/dev/null 2>&1 || true
        scan_media
      fi
      exit $rc
    }
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    # The Nix Flutter SDK is read-only and Gradle 9 refuses it: use a writable
    # copy of the integration_test package for this run (tool/android_writable_sdk.sh).
    hilody_sdk_setup

    # Only a folder a run of this script made (it holds the marker) is replaced.
    if "${ADB[@]}" shell "[ -d $DIR ] && [ ! -e $DIR/.hilody-it ]"; then
      echo "integration_test: $DIR on $SERIAL was not made by this script; if it is a fixture folder of an older run, remove it once: adb -s $SERIAL shell rm -rf $DIR" >&2
      exit 1
    fi
    created=1
    "${ADB[@]}" shell "rm -rf $DIR && mkdir -p $DIR && touch $DIR/.hilody-it"
    "${ADB[@]}" push "$FIXTURES/." "$DIR/" >/dev/null
    scan_media
    if [ "$CLEAR" = 1 ] && "${ADB[@]}" shell pm path "$APP_ID" | grep -q package; then
      "${ADB[@]}" shell pm clear "$APP_ID"
    fi
    # Up to API 32 the app asks for the one storage permission instead.
    sdk=$("${ADB[@]}" shell getprop ro.build.version.sdk | tr -d '\r')
    if [ "$sdk" -lt 33 ]; then
      PERMISSIONS=(READ_EXTERNAL_STORAGE)
    else
      PERMISSIONS=(READ_MEDIA_AUDIO READ_MEDIA_IMAGES)
    fi
    failed=0
    for file in "${FILES[@]}"; do
      # Permissions cannot be granted beforehand (the app is not installed
      # yet, and every file reinstalls it), so a loop grants them again and
      # again until the test ends; the harness re-reads the permission state.
      (
        refused=0
        while true; do
          for permission in "${PERMISSIONS[@]}"; do
            if ! error=$("${ADB[@]}" shell pm grant "$APP_ID" "android.permission.$permission" 2>&1) &&
              "${ADB[@]}" shell pm path "$APP_ID" 2>/dev/null | grep -q package; then
              # A failure or two can be the install still settling.
              refused=$((refused + 1))
              if [ "$refused" = 3 ]; then
                echo "integration_test: pm grant $permission keeps failing: $error" >&2
              fi
            fi
          done
          sleep 1
        done
      ) &
      granter=$!
      flutter test "$file" -d "$SERIAL" --dart-define-from-file=tool/build_config.json || failed=1
      kill "$granter" 2>/dev/null || true
      granter=""
    done
    exit $failed
    ;;
  *)
    echo "usage: $0 [--clear] [--keep-fixtures] <linux|android> [test file]" >&2
    exit 64
    ;;
esac
