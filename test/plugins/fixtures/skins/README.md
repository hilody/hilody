# Skin sample fixtures

`skins.json` is the repository catalog of `hilody/hilody-skins` and
`zips/<id>.zip` are the 28 built seekbar skin packages
(`dist/<id>/skin.zip`) — all taken from `hilody-skins` commit `e87ff116`
(`e87ff1169b1ca5d2b5723c65daeef06d10d24454`, `main`).

All 28 zips must read via `readSkinPackage` with zero warnings, and
`skins.json` must parse via `parseCatalog` listing all 28 skins with
zero dropped entries.

Refresh by building in the `skins/` folder of `hilody-plugins`
(`python3 tools/build.py`), copying
`skins.json` and each `dist/<id>/skin.zip` to `zips/<id>.zip`, and updating
the commit above.

`scene.zip` is a small hand-made scene skin (`track.kind: "scene"`), kept
outside `zips/` because it is not from the skins repository yet.
