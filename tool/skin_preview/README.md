# Skin Preview Renderer (`tool/skin_preview`)

Renders canonical `800×320` PNG preview images (`seekbar-light.png` and
`seekbar-dark.png`) for seek bar skin `.zip` packages using the app's own
`SkinPreviewFrame` widget and off-screen capture pipeline (`KSeekFrozenTime` at
`t = 3 s`, DPR 2, 40 % progress, playing, `SeekPaint.defaults`,
`sampleSeekLevels`).

## Usage

```sh
nix develop -c nice -n 19 tool/skin_preview/render.sh <skin.zip>... --out <dir>
```

Example with test fixtures:

```sh
nix develop -c nice -n 19 tool/skin_preview/render.sh \
  test/plugins/fixtures/skins/zips/firefly.zip \
  test/plugins/fixtures/skins/zips/vinyl.zip \
  test/plugins/fixtures/skins/zips/firefly-strands.zip \
  --out /tmp/skin-preview
```

## Output and errors

- A package with a lyrics part the build can draw also gets `lyrics-light.png`
  and `lyrics-dark.png`; a package without a seek bar gets no seek bar pictures.
- Writes `<dir>/<id>/seekbar-light.png` and `<dir>/<id>/seekbar-dark.png` where
  `<id>` comes from `skin.json`.
- Exits with a non-zero status and writes **no PNG** for a skin whose `.zip`,
  `skin.json`, or referenced assets fail validation or decoding.
- Outputs PNG only; WebP conversion and size checks (`<= 100 KiB`) belong to
  the `skins/` folder of `hilody-plugins`.
