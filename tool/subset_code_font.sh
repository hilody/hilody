#!/usr/bin/env bash
# Rebuilds the code font of the lyrics style "code" in assets/fonts/:
# JetBrains Mono without ligatures (NL), cut down to Latin and Vietnamese, and
# its licence. The pinned nixpkgs gives the same files on every run.
# JetBrains Mono keeps no Reserved Font Name, so the cut keeps its name.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
pkgs=github:NixOS/nixpkgs/fe13242281a67641c0102cdb1087f0ebe586c7df
fonts=$(nix build "$pkgs#jetbrains-mono" --no-link --print-out-paths)
source=$(nix build "$pkgs#jetbrains-mono.src" --no-link --print-out-paths)

# Basic Latin, Latin-1, Latin Extended-A, the Vietnamese letters and marks,
# punctuation, the dong and euro signs.
letters='U+0020-007E,U+00A0-017F,U+01A0-01B0,U+0300-036F,U+1E00-1EFF'
letters+=',U+2010-2027,U+2030-203A,U+20AB,U+20AC,U+2122'

for weight in Regular Medium Bold; do
  nix shell "$pkgs#python3Packages.fonttools" -c pyftsubset \
    "$fonts/share/fonts/truetype/JetBrainsMonoNL-$weight.ttf" \
    --unicodes="$letters" --layout-features='ccmp,locl,mark,mkmk,kern' \
    --name-IDs='*' \
    --output-file="$root/assets/fonts/JetBrainsMono-$weight.ttf"
done
install -m 644 "$source/OFL.txt" "$root/assets/fonts/JetBrainsMono-OFL.txt"
