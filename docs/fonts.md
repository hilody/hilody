# Fonts

Read when changing app font selection, catalog font downloads, custom font
imports, or startup font registration. Covers `lib/src/fonts/` and
`lib/src/screens/settings/ui/appearance/fonts/`. DAG edge (`architecture.yaml`):
`fonts -> plugins, platform, foundation` (reuses `HttpFetcher` and address rules
from `plugins/`; `screens/` imports `fonts/`). `lib/src/fonts/domain/` is pure
Dart.

## Fonts and setting

- **Setting `app.font`** (`lib/src/fonts/domain/font_setting.dart`): ID valid
  per `isValidFontId` (`lib/src/fonts/domain/app_font.dart`:
  `^[a-zA-Z0-9_-]{1,128}$`), default `'nunito'`.
- **Built-in (`lib/src/fonts/domain/builtin_fonts.dart`):** `system` (family
  `'sans-serif'`, so Linux follows fontconfig), `inter`, `nunito` (bundled
  assets, never on disk).
- **Catalog (`lib/src/fonts/domain/font_catalog.dart`):** const list in code
  with ID, label, family, zip filename, size, and lowercase SHA-256 of the zip.
- **Custom (`lib/src/fonts/domain/custom_font.dart`):** IDs
  `custom_<slug>_<8 hex of file SHA-256>`, so importing the same file twice
  yields one font.

## Disk layout

Under `dataDir/fonts/` (`lib/src/fonts/data/font_storage.dart`; path builders
reject invalid IDs):

```text
fonts/catalog/<id>/        .ttf / .otf files + licence (OFL.txt, LICENSE*)
fonts/catalog/<id>.tmp/    install staging dir
fonts/custom/<id>/         one imported .ttf / .otf
fonts/custom/<id>.tmp/     import staging dir
fonts/custom_fonts.json    id -> label map
```

Folders are the truth: a custom folder missing from `custom_fonts.json` derives
its label from its ID; an unreadable manifest moves aside (`.corrupt.<ms>`).
Installs and imports write to `<id>.tmp` then rename atomically to `<id>`.
`repairTmpLeftovers()` removes every `*.tmp` at startup. Custom store operations
serialize one at a time.

## Startup

`prepareStartupFont` (`lib/src/fonts/data/startup_font.dart`) runs in
`lib/hilody.dart` between `bootstrap` and `runApp`: repairs leftovers, reads
`app.font`, loads the font into `FontRegistrar`, and falls back to `'nunito'`
(rewriting `app.font`) on invalid/unknown ID, missing files, or load error.
Never throws. Its `FontRegistrar` overrides `fontLoaderProvider`; catalog
licences register post-frame via `registerInstalledCatalogLicenses`.

## Catalog download

`FontDownloader` (`lib/src/fonts/data/font_downloader.dart`) fetches from
release `fonts-v1` (`catalogReleaseBase`) via `HttpFetcher` (public addresses
only, response capped at 2x declared size), checks SHA-256 against
`catalogFonts` **before** unzipping or writing, unzips in an isolate
(`extractFontZipInIsolate` in `lib/src/fonts/data/zip_font_extractor.dart`,
rejecting `..`, absolute/drive paths, duplicate names, missing fonts, and
archives over `maxFontZipBytes` = 32 MiB), stages to `<id>.tmp`, renames,
registers, and cleans up on error. The row shows the percentage and a cancel
button (no cancel once installing); the download goes on when the page is
closed. The download times out after 30 seconds without a byte or 30 minutes
in total.

- **ZIP extraction note:** `extractFontZip` checks header `entry.size` against
  `maxFontZipBytes` before reading `entry.content` rather than stream-capping
  inflation (unlike `plugins/domain/package/zip_reader.dart`); `FontDownloader`
  verifies the hardcoded SHA-256 before `ZipDecoder` runs.

## Custom import

`CustomFontStore.import` (`lib/src/fonts/data/custom_font_store.dart`) enforces
`maxCustomFontBytes` (`20 MiB`) and validates via `parseFontHeader`
(`font_header_parser.dart`: magic `0x00010000` / `OTTO` / `true`, refusing
`ttcf`; valid table directory; `name`, `cmap`, and `glyf`+`loca` or
`CFF`/`CFF2`). Label comes from `name` table, else filename. Failures throw
`CustomFontException` with `CustomFontError.tooLarge`, `invalid`, or
`unwritable`.

## Known limits

- Flutter cannot unload a registered font: loaded fonts stay in memory until
  restart even after deletion (which removes files and choice only).
- Catalog family names shadow a system family with the same name inside the app.
