#!/usr/bin/env bash
# Signs the catalog's raw bytes with pure Ed25519: writes <dicts.json>.sig (64 bytes).
#   sign.sh <private key file> <dicts.json>
set -euo pipefail
[[ $# -eq 2 ]] || { echo "usage: sign.sh <private key file> <dicts.json>" >&2; exit 2; }
tmp="$2.sig.tmp"
trap 'command rm -f "$tmp"' EXIT
openssl pkeyutl -sign -rawin -inkey "$1" -in "$2" -out "$tmp"
[[ $(wc -c <"$tmp") -eq 64 ]] || { echo "sign.sh: not an Ed25519 key" >&2; exit 1; }
mv "$tmp" "$2.sig"
# Compare with CATALOG_PUBLIC_KEY in rust/crates/hilody_bridge/src/api/text.rs.
echo "signed with public key $(openssl pkey -in "$1" -pubout -outform DER | tail -c 32 | base64)"
