#!/usr/bin/env bash
# Signs the catalog's raw bytes with pure Ed25519: writes <dicts.json>.sig (64 bytes).
#   sign.sh <private key file> <dicts.json> [expected public key, base64]
# Without the third argument the expected key is the app's, from the Rust source.
set -euo pipefail
[[ $# -eq 2 || $# -eq 3 ]] || { echo "usage: sign.sh <private key file> <dicts.json> [public key]" >&2; exit 2; }
if [[ $# -eq 3 ]]; then
  expected=$3
else
  # WANT_B64 is asserted equal to CATALOG_PUBLIC_KEY by a test in the same file.
  expected=$(sed -n 's/.*const WANT_B64: &str = "\(.*\)";.*/\1/p' \
    "$(dirname "$0")/../../rust/crates/hilody_bridge/src/api/text.rs")
fi
[[ -n $expected ]] || { echo "sign.sh: no expected public key" >&2; exit 1; }
public=$(openssl pkey -in "$1" -pubout -outform DER | tail -c 32 | base64)
[[ $public == "$expected" ]] || { echo "sign.sh: key is $public, the app expects $expected" >&2; exit 1; }
tmp="$2.sig.tmp"
trap 'command rm -f "$tmp"' EXIT
openssl pkeyutl -sign -rawin -inkey "$1" -in "$2" -out "$tmp"
[[ $(wc -c <"$tmp") -eq 64 ]] || { echo "sign.sh: not an Ed25519 key" >&2; exit 1; }
mv "$tmp" "$2.sig"
echo "signed with public key $public"
