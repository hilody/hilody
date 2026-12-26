#!/usr/bin/env bash
# Rebuilds in assets/fonts/ the code fonts and their licences: JetBrains Mono
# without ligatures (NL) for the lyrics style "code", and the faces a lyrics
# skin can pick (code and dialog), all cut down to Latin and Vietnamese. The pinned nixpkgs and
# google/fonts commit give the same files on every run.
# "Plex" is a Reserved Font Name, so that cut is renamed; the others keep none.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
out=$root/assets/fonts
pkgs=github:NixOS/nixpkgs/fe13242281a67641c0102cdb1087f0ebe586c7df
google=https://raw.githubusercontent.com/google/fonts/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl
fonts=$(nix build "$pkgs#jetbrains-mono" --no-link --print-out-paths)
source=$(nix build "$pkgs#jetbrains-mono.src" --no-link --print-out-paths)
work=$(mktemp -d)
trap 'command rm -rf "$work"' EXIT
export SOURCE_DATE_EPOCH=0

tools() { nix shell "$pkgs#python3Packages.fonttools" -c "$@"; }
get() { curl -sSfL -o "$work/$1" "$google/$2"; }

# Basic Latin, Latin-1, Latin Extended-A, the Vietnamese letters and marks,
# punctuation, the dong and euro signs.
letters='U+0020-007E,U+00A0-017F,U+01A0-01B0,U+0300-036F,U+1E00-1EFF'
letters+=',U+2010-2027,U+2030-203A,U+20AB,U+20AC,U+2122'

cut() {
  tools pyftsubset "$1" --unicodes="$letters" \
    --layout-features='ccmp,locl,mark,mkmk,kern' --name-IDs='*' \
    --no-recalc-timestamp --output-file="$out/$2.ttf"
}

for weight in Regular Medium Bold; do
  cut "$fonts/share/fonts/truetype/JetBrainsMonoNL-$weight.ttf" "JetBrainsMono-$weight"
done
install -m 644 "$source/OFL.txt" "$out/JetBrainsMono-OFL.txt"

get vt323.ttf vt323/VT323-Regular.ttf
cut "$work/vt323.ttf" VT323-Regular
get xanh.ttf xanhmono/XanhMono-Regular.ttf
cut "$work/xanh.ttf" XanhMono-Regular

get mplus.ttf 'mplus1code/MPLUS1Code%5Bwght%5D.ttf'
for pair in Regular:400 Medium:500 Bold:700; do
  tools fonttools varLib.instancer "$work/mplus.ttf" "wght=${pair#*:}" \
    --no-recalc-timestamp -o "$work/mplus-${pair%:*}.ttf"
  cut "$work/mplus-${pair%:*}.ttf" "MPLUS1Code-${pair%:*}"
done

for weight in Regular Medium Bold; do
  get "plex-$weight.ttf" "ibmplexmono/IBMPlexMono-$weight.ttf"
  cut "$work/plex-$weight.ttf" "HilodySlabMono-$weight"
  tools ttx -q -o "$work/name.ttx" -t name "$out/HilodySlabMono-$weight.ttf"
  # Not the copyright and licence records (0, 13, 14): they stay as they were.
  sed -i -E '/nameID="(1|2|3|4|6|16|17)"/,/<\/namerecord>/ { s/IBM ?Plex ?Mono/Hilody Slab Mono/g; s/IBMPlexMono/HilodySlabMono/g }' "$work/name.ttx"
  sed -i -E '/nameID="6"/,/<\/namerecord>/ s/Hilody Slab Mono/HilodySlabMono/g' "$work/name.ttx"
  tools ttx -q --no-recalc-timestamp -m "$out/HilodySlabMono-$weight.ttf" \
    -o "$work/renamed.ttf" "$work/name.ttx"
  command cp "$work/renamed.ttf" "$out/HilodySlabMono-$weight.ttf"
  command rm "$work/renamed.ttf" "$work/name.ttx"
done

# The faces of the dialog style; neither reserves a name.
get alegreya.ttf 'alegreya/Alegreya%5Bwght%5D.ttf'
for pair in Regular:400 SemiBold:600; do
  tools fonttools varLib.instancer "$work/alegreya.ttf" "wght=${pair#*:}" \
    --no-recalc-timestamp -o "$work/alegreya-${pair%:*}.ttf"
  cut "$work/alegreya-${pair%:*}.ttf" "Alegreya-${pair%:*}"
done
get itim.ttf itim/Itim-Regular.ttf
cut "$work/itim.ttf" Itim-Regular

for pair in Alegreya:alegreya Itim:itim VT323:vt323 XanhMono:xanhmono MPLUS1Code:mplus1code HilodySlabMono:ibmplexmono; do
  get OFL.txt "${pair#*:}/OFL.txt"
  install -m 644 "$work/OFL.txt" "$out/${pair%:*}-OFL.txt"
done
