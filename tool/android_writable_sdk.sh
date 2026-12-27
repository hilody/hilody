#!/usr/bin/env bash
# Sourced helper (not run directly): lets Gradle build the Android app when the
# Flutter SDK is read-only (Nix).
#
# `integration_test` is a dev dependency from the Flutter SDK. Gradle 9 refuses
# to configure the plugin project ':integration_test' when its directory
# (<sdk>/packages/integration_test/android) cannot be written, which is the case
# in the Nix store: every `flutter build apk` and every Android integration run
# fails. The workaround is a writable copy of the SDK package, wired in through
# a temporary, gitignored pubspec_overrides.yaml. An override file you already
# have keeps its entries during the run and comes back byte for byte.
#
#   source tool/android_writable_sdk.sh
#   hilody_sdk_setup      # from the repo root; no-op when the SDK is writable
#   ...flutter build / flutter test...
#   hilody_sdk_restore    # puts the override file back (or removes it), `pub get`,
#                         # keeps pubspec.lock as it was
#
# Callers must trap hilody_sdk_restore on EXIT / INT / TERM. It is safe to call
# more than once and when setup did nothing. Needs `flutter` on PATH.

HILODY_SDK_OVERRIDE_MADE=0
HILODY_SDK_LOCK_BACKUP=""
HILODY_SDK_OVERRIDE_BACKUP=""

hilody_sdk_setup() {
  [ -f pubspec.yaml ] || { echo "android_writable_sdk: run from the repo root" >&2; return 1; }
  local sdk_pkg
  sdk_pkg=$(dirname "$(dirname "$(readlink -f "$(command -v flutter)")")")/packages/integration_test
  [ -d "$sdk_pkg" ] || { echo "android_writable_sdk: $sdk_pkg not found" >&2; return 1; }
  if [ -w "$sdk_pkg" ] && [ -w "$sdk_pkg/android" ]; then
    return 0 # normal writable SDK: nothing to do
  fi
  # One copy per checkout, so two checkouts never clobber each other.
  local key base copy
  key=$(pwd -P | cksum | cut -d' ' -f1)
  base=${TMPDIR:-/tmp}/hilody-sdk-$(id -u)/$key
  copy=$base/integration_test
  local backup=$base/pubspec_overrides.yaml.orig
  # integration_test is appended at two spaces, so only a file of that shape can
  # take it. Checked before the rm: $base may hold an interrupted run's backup.
  if [ -e pubspec_overrides.yaml ] && ! awk '
    NR == 1 { if ($0 != "dependency_overrides:") bad = 1; next }
    !NF || /^ *#/ { next }
    !seen { seen = 1; if ($0 !~ /^  [^ ]/) bad = 1 }
    !/^  / || /^  integration_test:/ { bad = 1 }
    END { exit bad || NR == 0 }' pubspec_overrides.yaml; then
    echo "android_writable_sdk: cannot add to pubspec_overrides.yaml (need dependency_overrides:, entries indented two spaces, no integration_test); fix or remove it" >&2
    [ ! -f "$backup" ] || echo "android_writable_sdk: the file from before an interrupted run is $backup" >&2
    return 1
  fi
  command rm -rf "$base"
  mkdir -p "$base"
  cp -rL "$sdk_pkg" "$copy" && chmod -R u+w "$copy" || return 1

  # Remember pubspec.lock: pub rewrites it with the override and again on restore.
  HILODY_SDK_LOCK_BACKUP=$base/pubspec.lock.orig
  if [ -f pubspec.lock ]; then cp pubspec.lock "$HILODY_SDK_LOCK_BACKUP"; else HILODY_SDK_LOCK_BACKUP=""; fi

  HILODY_SDK_OVERRIDE_BACKUP=""
  if [ -e pubspec_overrides.yaml ]; then
    cp pubspec_overrides.yaml "$backup" || return 1
    HILODY_SDK_OVERRIDE_BACKUP=$backup
  fi
  HILODY_SDK_OVERRIDE_MADE=1
  {
    if [ -n "$HILODY_SDK_OVERRIDE_BACKUP" ]; then
      awk 1 "$backup" # ends the last line if the file did not
    else
      echo 'dependency_overrides:'
    fi
    printf '  integration_test:\n    path: %s\n' "$copy"
  } >pubspec_overrides.yaml
  flutter pub get >/dev/null
}

hilody_sdk_restore() {
  [ "$HILODY_SDK_OVERRIDE_MADE" = 1 ] || return 0
  HILODY_SDK_OVERRIDE_MADE=0
  if [ -z "$HILODY_SDK_OVERRIDE_BACKUP" ]; then
    command rm -f pubspec_overrides.yaml
  elif cp "$HILODY_SDK_OVERRIDE_BACKUP" pubspec_overrides.yaml; then
    command rm -f "$HILODY_SDK_OVERRIDE_BACKUP"
  else
    echo "android_writable_sdk: restore failed; your file is $HILODY_SDK_OVERRIDE_BACKUP" >&2
  fi
  flutter pub get >/dev/null || echo "android_writable_sdk: pub get failed while restoring" >&2
  if [ -n "$HILODY_SDK_LOCK_BACKUP" ] && [ -f "$HILODY_SDK_LOCK_BACKUP" ] &&
    ! cmp -s "$HILODY_SDK_LOCK_BACKUP" pubspec.lock; then
    cp "$HILODY_SDK_LOCK_BACKUP" pubspec.lock
  fi
  return 0
}
