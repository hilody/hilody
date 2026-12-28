#!/usr/bin/env bash
# Rebuilds the brand logo font of hilody_ui: the one glyph `telegram-logo` of
# Phosphor Icons (MIT, licence next to the font). The pinned archive and nixpkgs
# give the same file on every run.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
pkgs=github:NixOS/nixpkgs/fe13242281a67641c0102cdb1087f0ebe586c7df
work=$(mktemp -d)
trap 'command rm -rf "$work"' EXIT

curl -sSfL https://pub.dev/api/archives/phosphoricons_flutter-1.1.1.tar.gz |
  tar -xz -C "$work" lib/fonts/Phosphor.ttf
nix shell "$pkgs#python3Packages.fonttools" -c pyftsubset "$work/lib/fonts/Phosphor.ttf" \
  --unicodes=U+E5BC --layout-features= --name-IDs='*' --no-recalc-timestamp \
  --output-file="$root/packages/hilody_ui/fonts/PhosphorBrands.ttf"
