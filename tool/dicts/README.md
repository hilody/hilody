# On-device dictionary packs

`build.py` turns pinned, SHA-256 checked sources (cached in
`~/.cache/hilody-dict-sources`, never in the repository) into the packs the app
downloads. Run inside the dev shell; it compiles the tables with
`rust/crates/hilody_text/examples/mkdict.rs`.

```sh
nix develop -c tool/dicts/build.py ja --out "$OUT"
nix develop -c tool/dicts/build.py zh --out "$OUT"
tool/dicts/build.py catalog --out "$OUT" --sequence 1   # higher at every release
tool/dicts/sign.sh <private key file> "$OUT/dicts.json"  # the key holder only
```

`catalog` needs both packs, with zips that match their entries. `sign.sh`
refuses a key other than the one the app pins.

Upload the two zips, `dicts.json` and `dicts.json.sig` to the `dicts-v1`
release of `hilody/hilody`. Zip names carry their hash: keep old ones for apps
that still hold an older catalog. The same sources, tool and zlib give the same
bytes.

After a lindera upgrade that changes `DICTIONARY_FORMAT_VERSION`, rebuild both
packs and publish a new catalog.

`build.py fixture` regenerates the small Chinese test dictionary in
`rust/crates/hilody_text/tests/jieba/` (entries of the MIT sources above and
OpenCC, Apache-2.0) after the sentences in `tests/fixtures/` change.

Tests: `python3 tool/dicts/test_build.py`.
