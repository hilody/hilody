#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
Usage: tool/skin_preview/render.sh <skin.zip>... --out <dir>

Renders canonical 800x320 PNG seekbar previews (Light and Dark) using the app's
real SkinPreviewFrame renderer in headless flutter test.

Outputs:
  <dir>/<id>/seekbar-light.png
  <dir>/<id>/seekbar-dark.png
EOF
}

OUT_DIR=""
ZIPS=()

while (($# > 0)); do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    --out|-o)
      if (($# < 2)); then
        echo "error: --out requires a directory argument" >&2
        usage
        exit 2
      fi
      OUT_DIR="$2"
      shift 2
      ;;
    --out=*)
      OUT_DIR="${1#--out=}"
      shift
      ;;
    --)
      shift
      while (($# > 0)); do
        ZIPS+=("$1")
        shift
      done
      ;;
    -*)
      echo "error: unknown option: $1" >&2
      usage
      exit 2
      ;;
    *)
      ZIPS+=("$1")
      shift
      ;;
  esac
done

if [[ -z "$OUT_DIR" ]]; then
  echo "error: --out <dir> is required" >&2
  usage
  exit 2
fi

if ((${#ZIPS[@]} == 0)); then
  echo "error: at least one <skin.zip> is required" >&2
  usage
  exit 2
fi

abs_path() {
  if command -v realpath >/dev/null 2>&1; then
    realpath -m -- "$1"
  else
    python3 -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$1"
  fi
}

ABS_OUT="$(abs_path "$OUT_DIR")"
MANIFEST="$(mktemp "${TMPDIR:-/tmp}/skin-preview-manifest.XXXXXX")"
trap 'rm -f -- "$MANIFEST"' EXIT

for zip_path in "${ZIPS[@]}"; do
  if [[ ! -f "$zip_path" ]]; then
    echo "error: skin zip not found: $zip_path" >&2
    exit 1
  fi
  abs_path "$zip_path" >> "$MANIFEST"
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

cd "$REPO_ROOT"
flutter test --no-pub -r compact \
  --dart-define="SKIN_PREVIEW_MANIFEST=$MANIFEST" \
  --dart-define="SKIN_PREVIEW_OUT=$ABS_OUT" \
  test/screens/skins/preview/skin_preview_render_tool_test.dart
