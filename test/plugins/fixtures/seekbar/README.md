# Seekbar sample fixtures

`manifests/<slug>.json` are the `plugin.json` files of
`hilody-plugins/src/seekbar/<slug>/` (28 samples), `catalog_seekbar.json`
holds the `metadata` and the seekbar entries of its `plugins.json`, and
`zips/<slug>.zip` are the built packages (`dist/<slug>/plugin.zip`) of the
same samples — all taken from plugins commit `b6a7ad98` (main; PR #2).
All 28 parse in strict mode and install; `vinyl` uses a Lottie thumb and is
held to `lottie_rules.dart` (its fixtures are in `../lottie/`).
Refresh by building in `hilody-plugins` (`python3 tools/build.py`), copying
`plugin.json` and each built `plugin.zip`, updating `catalog_seekbar.json`,
and updating the commit above.
