# Seekbar sample fixtures

`manifests/<slug>.json` are the `plugin.json` files of
`hilody-plugins/src/seekbar/<slug>/` (24 samples) and `catalog_seekbar.json`
holds the `metadata` and the seekbar entries of its `plugins.json`, both taken
at plugins commit `2f8f470` (the rename to Hilody). `zips/<slug>.zip` are the
built packages of the same samples from the older commit `57a270c`.
23 parse in strict mode and install; `vinyl` uses a Lottie thumb and is held
to `lottie_rules.dart` (its fixtures are in `../lottie/`).
Refresh by copying `plugin.json` and each built `plugin.zip` again and
updating the commit above.
