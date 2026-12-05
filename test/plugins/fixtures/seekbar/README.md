# Seekbar sample fixtures

`manifests/<slug>.json` are the `plugin.json` files of
`kanaru-plugins/src/seekbar/<slug>/`, and `zips/<slug>.zip` are the built
packages of the same samples, both taken (manifests only, 24 samples) at `kanaru-plugins` commit `80abd92`
(`feat(seekbar): accept track.stroke, band 72 limits and document colour roles`);
the zips are from the older commit `57a270c`.
23 parse in strict mode and install; `vinyl` uses a Lottie thumb and is held
to `lottie_rules.dart` (its fixtures are in `../lottie/`).
Refresh by copying `plugin.json` and each built `plugin.zip` again and
updating the commit above.
