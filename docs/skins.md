# Skins

Read when working on declarative visual skins (`lib/src/plugins/{domain,data,state}/skins/`,
`lib/src/screens/skins/`, `lib/src/plugins/domain/package/seekbar_*.dart`,
`lottie_rules.dart`, `image_header.dart`). Skins live under the `plugins` module
so they reuse repository sync, SSRF-safe fetching, zip safety, and the shared
`StoreFrame` UI, while carrying no JavaScript. See [seek-bar.md](seek-bar.md)
for Now Playing rendering, random mode, and settings UI; [plugins.md](plugins.md)
for repository/fetch rules and `StoreFrame`; [database.md](database.md) for the
`skins` table; [design-system.md](design-system.md) for `KPreviewSplitLayout`
and `KStore*`.

## Package format (`skin.json`)

A skin package is a `.zip` archive with a top-level `skin.json` (one wrapper
folder allowed; `__MACOSX/` and `.DS_Store` ignored during extraction while
still counting toward entry/size caps). Any `.js` file anywhere in the archive
is refused with `CodeNotAllowed`.

### Caps and asset rules (`skin_limits.dart`, `package_limits.dart`, `seekbar_assets.dart`, `zip_reader.dart`)

- **Archive caps:** zip `<= 1 MiB` (`maxSkinPackageBytes`), total declared and
  inflated unpacked bytes `<= 1 MiB` (`maxSeekbarUnpackedBytes`), max 50 zip
  entries (`maxZipEntries`), `skin.json` `<= 256 KiB` (`maxSkinManifestBytes`).
  Same zip bomb, traversal, duplicate-name, and symlink defenses as plugin zips
  (`readSkinZip`, run in `Isolate.run`).
- **Lazy asset inflate:** `readSkinZip` inflates only `skin.json`; `assets/`
  and preview images stay as `ZipAssetEntry` headers until needed so unused
  files are never inflated and corrupt previews drop without blocking install.
- **Seekbar assets:** flat under `assets/<name>.(png|webp|json)` where `<name>`
  matches `[A-Za-z0-9_.-]{1,64}`. Referenced assets are required (`MissingAsset`)
  and verified before install (`checkSeekbarAssets`):
  - Images (`image_header.dart`): `<= 512 KiB`, `1..2048` px per side, header
    format must match extension, static PNG/WebP only (no APNG `acTL`, no
    animated WebP `VP8X` animation flag). Sprite strip width must be divisible
    by `frames` (`InvalidAsset(..., 'frames')`).
  - Lottie (`lottie_rules.dart`): `<= 256 KiB`, strict render-time whitelist
    checked at **both** install and load (`checkLottieFull`): max depth 32, max
    20 000 JSON nodes, `fr` `1..60`, `0 < op - ip <= 300`, `w`/`h` `1..1024`,
    `ddd` 0/absent, empty/absent `assets`/`fonts`/`chars`, 1–20 layers of type
    `3` (null) or `4` (shape) only, unique int `ind`, acyclic `parent`, no
    mattes (`tt`/`td`), no effects (`ef`), no expressions (`x`), no
    `slots`/`sid`, no dashed strokes (`d` on `st`/`gs`), allowed shapes `gr`,
    `sh`, `rc`, `el`, `sr` (<= 64 points), `fl`, `st`, `gf`/`gs` (1–16 stops),
    `tr`, `tm`, strict key whitelist, finite numbers `|n| <= 1e5`, easing
    handles `x` in `0..1` and `y` in `-1..2` (max 64 distinct curves), max 8
    `recolor` group names (`1..64` UTF-16 units existing as `gr` `nm`), and
    `paused` frame `< op - ip`. `checkLottieFull` returns canonical re-encoded
    JSON bytes that the renderer parses instead of raw file bytes.
- **Preview images (`preview.seekbar`):** single path or `{light, dark}` under
  `preview/` or archive root (`skinPreviewPathPattern`), `<= 100 KiB`
  (`maxSkinPreviewBytes`), `<= 2048` px/side (`maxSkinPreviewSide`), static
  PNG/WebP. Expected dimensions are `800 × 320` (5:2). Wrong dimensions warn and
  center-crop; missing/corrupt/oversized/animated previews warn and fall back to
  an empty tile without blocking the skin (`SkinWarning`, capped at
  `maxSkinWarnings`).

### `skin.json` fields (`skin_manifest_parser.dart`, `seekbar_spec_read.dart`)

| Field | Rule |
|---|---|
| `schema` | Required int `1` (`supportedSkinSchema`; `> 1` -> `NeedsNewerApp`) |
| `id` | Required slug matching `^[a-z0-9][a-z0-9_-]{0,63}$` |
| `version` | Required int `1..1000000` |
| `name` | Required cleaned string `1..40` Unicode code points |
| `author` | Optional cleaned string `<= 40` code points |
| `license` | Required cleaned string `1..64` code points |
| `description` | Optional cleaned string `<= 200` code points |
| `preview` | Optional `{<part>: "<path>" | {light, dark}}` |
| `seekbar` | Seekbar spec block |
| `lyrics` | Lyrics block (see [Parts](#parts-skin_partsdart)) |

A package needs at least one part the build can draw.

`seekbar` block keys: `track` (required), `colors` (`{primary?, secondary?}`,
theme role `primary`/`secondary`/`tertiary`/`onSurface`/`onSurfaceVariant` or
`#rrggbb`), `baseline` (`0.2..0.9`, default `0.5`), `glow` (`0..16`, default
`0`), `thumb`, `emitter`:

- `track.kind`:
  - `bars` | `dots` | `line` | `mirror`: `density` (`loose`|`mid`|`dense`),
    `color` (`solid`|`grad`|`height`), `rest` (`dim`|`outline`|`hide`).
  - `squig`: `amplitude` (`low`|`mid`|`high`), `wavelength`
    (`short`|`mid`|`long`), `motion` (`drift`|`music`|`still`), `thumb`
    (`bar`|`dot`|`none`).
  - `strands`: `count` (`2..4`), `amplitude`, `motion`, `thumb`, `pinch`
    (bool), `color` (`solid`|`grad`|`perStrand`).
  - `flat`: `thickness` (`thin`|`mid`|`thick`), `thumb`, `color`
    (`solid`|`grad`), `stroke` (`solid`|`dots`|`dashes`).
  - `scene`: two pictures of one tile, repeated across the bar. `rest` and
    `played` (required, `assets/<name>.png|webp`, the same pixel size),
    `tileWidth` (required, `24..144` dp, clamped with a warning) and `restTint`
    (optional colour of `rest`, default `onSurfaceVariant`; only the alpha of
    `rest` is used). A missing or wrong `rest`, `played` or `tileWidth` makes
    the whole `track` a flat bar with one warning; a missing, corrupt or
    differently sized file refuses the install.
- `thumb`: `size: [w, h]` (`4..32` dp), `anchor: [x, y]` (`0..1`), plus either
  sprite (`image`, `frames` `1..64`, `fps` `1..30`, `tint?`, `paused`, `loop?`) or Lottie
  (`lottie`, `recolor?`, `paused` int or `"freeze"`). `loop: [first, last]`
  (sprite only, `0 <= first <= last <= frames-1`) limits playing to those
  frames, so a resting `paused` pose outside them never shows during playback;
  a wrong value warns and every frame plays. Optional motion, each
  number clamped with a warning:
  - `bob: [dp 0..6, s 1..8]`: up and down, each way (across a bent track).
  - `sway: [deg 0..15, s 1..8]`: tilts about `anchor`.
  - `bounce: [dp 0..6, s 0.3..1]`: hops straight up at its own pace, as high
    as the music is loud.
  - `pulse: 0..0.4`: full size on the loudest beat, up to that share smaller
    when quiet.
  - `grow: [from, to]` (each `0.2..1`): the share of `size` at the start and
    at the end of the song, even between, scaled about `anchor`; it follows the
    position, so it also holds when paused and with reduced motion.
- `emitter`: `image`, `size` (`w` `4..64`, `h` `4..72` dp), `rate` (`> 0..20`
  /s), `life` (`[min, max]` in `(0, 3.0]` s), `velocity` (`x`/`y` in
  `-200..200` px/s), `tint?`, `spin` (`-720..720` deg/s), `fade` (bool),
  `follow?` (`"music"`: `rate` x `0.4` in the quietest part to x `2` in the
  loudest, still at most 20 /s and 60 alive).
  `area?` (`"bar"`: particles appear anywhere along the bar, at the top edge
  when they fly down and at the bottom edge when they fly up; the bent bar
  drops none of them).

All motion stands still when paused (easing back in about 0.3 s), with reduced
motion, on a bar that cannot seek and on a still preview card. Without a
waveform `bounce` and `pulse` stand still at full size and `follow` drops at
`rate`. A skin with none of these keys is drawn as before.

Install parsing of `skin.json` uses lenient warning collection for unknown
optional fields while strictly enforcing required structure, asset integrity,
and thumb/emitter caps. Stored `skin.json` text is preserved verbatim in `skins`.

### Parts (`skin_parts.dart`)

Each part is one `SkinPart` class (its block, the files it names, header checks
and the decode list); `appSkinParts` lists them. The manifest holds
`parts: {name: parsed block}`, and the `skins.parts` column names the parts
whose files were stored: that column, not `skin.json`, says what an installed
skin has.

| Package | Result |
|---|---|
| Only parts the build draws | installed with all of them |
| A lyrics `kind` the build cannot draw, lyrics only | `NeedsNewerApp` |
| Same, beside a seek bar | seek bar installed, one `droppedPart` warning |
| Broken lyrics block or picture, lyrics only | broken package |
| Same, beside a seek bar | seek bar installed, one `droppedPart` warning |
| A picture that fails to decode | not installed (`SkinDecodeFailed`) |
| No part, or only unknown keys | `InvalidManifest('seekbar')` |

A broken `seekbar` block is never dropped in favour of another part.

### `lyrics` block (`lyrics_spec_read.dart`)

This build draws `chat`, `route`, `list` and `dialog` (`appSkinParts`); any
other `kind` was made for another app and leaves the part out. A wrong optional
value gives its default with a warning; a missing or unreadable required one
breaks the block.

| Key | For | Value | Default |
|---|---|---|---|
| `kind` | required | `chat` \| `route` \| `list` \| `dialog` | |
| `font` | every kind | `sans` \| `serif` \| `mono` \| a face the app ships: `jetbrainsMono` \| `vt323` \| `xanhMono` \| `plexMono` \| `mplusCode` \| `alegreya` \| `itim` (cut to Latin and Vietnamese) | `sans` (the app's font) |
| `align` | `list`, `route` | `start` \| `center`; goes over the user's setting. Typed words only take `start` | the user's |
| `colors.primary` | `chat`, `route` | theme role or `#rrggbb` | the app's |
| `colors.secondary` | `chat` | theme role or `#rrggbb` | the app's |

`preview.lyrics` follows the rules of `preview.seekbar`.

#### `kind: "list"` (`lyrics_list_read.dart`)

`{ "kind": "list" }` alone is the plain list. A key that needs another one, or
does not go with one, is left out with a warning of its own; unknown keys are
ignored.

| Key | Value | Default |
|---|---|---|
| `reveal` | `sweep` (words filled as they are sung) \| `type` (a line is typed as code) \| `bounce` (a ball bounces from word to word, each word lighting whole as it is touched) | `sweep` |
| `ball` | `dot` \| `{ "image": "assets/…" }`; needs `bounce`. A picture that does not decode gives the dot | `dot` |
| `past`, `upcoming` | `dim` \| `hide`; a hidden line keeps its place, stays readable to a screen reader and shows while the user scrolls. On the deck a hidden side has no lines at all; nothing is hidden in lyrics without times | `dim`; `upcoming` is `hide` with `type` |
| `activeLine` | how the sung line is marked, on the lyrics screen only: `fill` (rounded, `colors.line`) \| `band` (across the list with a bar in the accent) \| `marker` (behind each row of the words) \| `fade` (a fill fading from the left, with the bar) \| `none`. Centred words get no bar, and `fade` fades to both sides | `fill` |
| `colors.primary` | theme role or `#rrggbb`: the accent (caret, bar, the sung words of a scene). May stand alone, the ground then follows the cover | the app's |
| `colors.background` | `#rrggbb`, or 1 to 3 of them, top to bottom; needed by every colour below and by nothing else | the app's colours |
| `colors.text` | `#rrggbb` | black or white |
| `colors.comment` | theme role or `#rrggbb` | the words' |
| `colors.line`, `pattern` | `#rrggbb`; fill of the sung line, colour of the texture | none |
| `dark.colors` | keys of `colors` laid over it in the dark theme | one set for both |
| `texture` | `halo` \| `scanlines` \| `dots`; `ruled` \| `guides` need `type` | none |
| `glow` | number 0 to 8 (clamped): the words of the sung line glow once sung (typed) to their end | 0 |
| `activeWord` | `{ "color", "mark", "markColor" }`, each optional: how the word being sung is told apart, in lyrics with word times only. `mark` is `none` \| `pill` (a rounded ground behind the word) \| `underline`; `color` and `markColor` are a theme role or `#rrggbb`; `markColor` is the accent without one and needs a `mark` | the word as the sung ones |
| `gap` | `notes` \| `dots` (three dots filling, with the seconds left; empty under 3 seconds and at the end of the song). Not with `type`, which keeps its own cells | `notes` |

On a ground of its own a list skin keeps its words readable: the sung line,
what of it is not sung yet, the translation and the reading read at least
4.5 : 1, the other lines 3 : 1, at any dim level. The translation and the
reading are in `colors.comment` and are not swept. On the deck the sung line is
of `colors.text`; with `colors.primary` alone it is of that colour, moved
towards the app's text until it reads.

The word being sung is the last one that has started, held over a rest until
the next; the last word of a line lets go at its end. The mark moves at once.
Emoji keep their colours, readings above a word take them with it. It is read
against `markColor` on a pill (without a `color` the letters are the line's, or
black or white), and against the grounds otherwise, with the fill of the sung
line among them, at 4.5 : 1, its unsung part too; a bar must read 3 : 1. A
colour that fails is dropped: `markColor` first,
then `color`. The reader warns of fixed colours, and the same rule is applied
where the words are drawn, for theme roles and the cover's ground. With
animations off each word lights at once; typed code is then whole at once, and
with `activeWord` the mark still moves from word to word. The `marker` of typed code runs as far as the words are typed, with or
without `activeWord`.

With `"reveal": "bounce"` (lyrics with word times only; elsewhere the lines are
as without it):

- The ball is of `colors.primary`, else of the accent; on a ground of its own
  `primary` is read against `colors.line` too. A picture is drawn about a third
  larger than the dot.
- Rows are 1.6 times the font size tall (the rows added under them stay 1.3),
  and a line with readings above its words has some room over them.
- The ball falls onto the first word of the song and of a line after a stretch
  without words or word times, and is gone as soon as such a stretch or line is
  the current one. It passes under the letters, except over an `activeLine:
  "marker"`, which is opaque and would hide it.
- On the Now Playing deck it stands on the sung line only: nothing falls, it
  comes in on the first word and fades out as the next line comes. A line too
  long for its two rows rolls the word landed on to the top. There is none with
  large text.
- There is none with animations off (the words still light), nor over a
  translation shown in place of the words. The still preview picture shows it.

Only with `"reveal": "type"`:

| Key | Value | Default |
|---|---|---|
| `statement` | at most 48 characters: `{text}` once, `{artist}` at most once, `{fn}` at most twice, no other braces, at most 32 before `{text}` | the words alone |
| `comment` | at most 16 characters with `{text}` once | the line alone |
| `functions` | 1 to 16 names of 1 to 12 letters or digits, left to right | the app's |
| `numbers` | boolean | `false` |
| `caret` | `bar` \| `block` \| `underline` \| `{ "image": "assets/…" }` | `bar` |
| `pictures` | at most 6 images, drawn 24 dp after the last row of about one line in three, once typed and only where there is room; none with large text, on right to left words or on the card's sung line; none either on words that take a row of their own (readings above them, long closing marks) with no closing row under them | none |
| `colors.artist`, `function`, `code` | theme role or `#rrggbb`: the singer's name, the call, the marks | the words' |

A quote mark against `{text}` is one of `"` `'` `“` before it and `"` `'` `”`
after it. With `ruled`, rows lose their vertical padding and every part of a row
is a whole number of lines tall; a line with readings above its words is not.

`scene` in place of all that is a scrolling scene: `{ "rest", "played",
"tileHeight", "restTint" }`, two `assets/<name>.png|webp` of the same pixel size
(caps as above), required with a `tileHeight` of `240..480` dp (clamped);
`restTint` (theme role or `#rrggbb`, default the app's) tints `rest`. Each
picture is complete on its own: `played` replaces `rest` above the lit edge, it
is not drawn over it. Only `align`, `font`, `reveal: "sweep"` and
`colors.primary` (also under `dark`) go with it.

Images (`caret`, `pictures`, `ball`) are at most 96 pixels a side. Control and direction characters are
removed from every string; right-to-left text and unpaired surrogates are
refused.

Contrast is held in the reader, so install, preview and load give the same
colours. The ground is measured at each background stop and seven points between
neighbours, bare and, except under `guides` (a rule beside the words), with
`pattern` at the density it is painted. Words and comments must read at least
4.5 : 1 and `artist`, `function` and `code` 3 : 1 on all of those and on `line`
(under a `marker` only the words stand on `line`). `primary` marks, it is not
read: 3 : 1 on the bare ground. A scene colours the sung words with it, held to
4.5 : 1 when drawn. Words that cannot reach their ratio keep only the first
background stop, then lose `line`, then `pattern`. A theme role cannot be
checked in the reader: it is measured on the same grounds when drawn, and the
words' colour takes its place where it does not read.

#### `kind: "dialog"` (`lyrics_dialog_read.dart`)

The lines in the box of a game, the built-in Game dialog with a skin's own
pieces. Every key is optional; what is left out or wrong is the built-in's, with
a warning. A skin brings no picture of a person: whose picture shows is the
app's choice.

| Key | Value | Default |
|---|---|---|
| `colors.background` | `#rrggbb`: the box, rows and log | the app's colours, and no other colour of the skin applies |
| `colors.text` | `#rrggbb` | black or white |
| `colors.primary`, `secondary` | theme role or `#rrggbb`: name box, picture ring, marks (`secondary` is read, not drawn yet) | the words' |
| `dark` | what changes in the dark theme: `colors` (laid over `colors`, or alone for a skin with colours in the dark only), `frame.image` (needs `frame`), `scene[].image` by position | one set for both |
| `frame` | `{image, slice 8..40 dp, edge stretch\|repeat, inset 0..16 dp}`: two pixels to the dp; the middle piece is never drawn. `inset`: how far in from the edge the ground starts to be filled, not the margin of the words | drawn lines; `slice` 18, `stretch`, `inset` 9 |
| `mark` | `{image, bob [dp 0..6, s 1..8] or spin true}`: the end of a line; `❚❚` stays while paused | ▼, blinking |
| `portrait` | `{place inside\|above\|stand, shape square\|round\|arch\|soft, cells 0 or 8..48, duotone [#rrggbb dark, light], hard bool}` | above, square, 16 cells |
| `corners` | `round` or `square`: the name box, a `square` portrait and the rows of lines beside the box | `round` |
| `scene` | 1 or 2 layers `{image, drift -8..8 dp/s, pixelated bool}`: a 480 x 520 dp tile repeated across, on the foot of the area, scaled up over a taller one; smooth unless `pixelated` keeps its dots sharp | the cover of the song |

A face of its own keeps rows of 29 dp at the phone's line size (`sans` and the
other code faces keep the app's). The words stand `max(18, slice x 0.75)` dp in from the sides of the box (at
least 20 above and below); the mark and the page number move in with them. No
part of the frame picture is drawn inside that room, so the words always stand
on `colors.background`. The name, the column, the log and the next line are set
in the skin's font at its size; translation and reading grow at most 1.2 times.

`place: stand` is for a picture of the artist the user chose. With only the
cover of the song (or the note tile) the picture stands above the frame in a
round ring instead, so a cover is never a blur behind the box. While the artist's picture is
still looked for, its place stays empty and nothing moves. A preview picture
draws a sample figure, so it stands, over one slice of the scene with the
sliding layers moved along.

Words must read 4.5 : 1 on the box and on the box at 86 % over black and over
white (a row over the scene); else they become black or white. On a middle grey
where neither black nor white can do that, they only have to read on the box,
and the column and next line are drawn solid, the oldest row unfaded. `primary` and `secondary` must
read 3 : 1 on the box, or are dropped. Faded text (translation, unsung part with
the hint, oldest row of the column) is made more solid where the skin's colours
need it. `duotone` colours the portrait by the tones of its own picture (the 4 %,
50 % and 96 % points): stretched between the two colours, or cut in two with
`hard`. The cut is the middle point; in a picture with a large flat area, or one
it would leave almost all of one colour, it goes between the dark and the light
part. A picture of one grey is all the light colour.

Pictures: frame at most 384 pixels a side and `slice` under a quarter of its
shorter side in pixels, mark 96, scene 1440 x 1560. A layer is decoded at the
size it is drawn over the display, never larger than its file (at most 9 MB a
layer). Its offset is the song's time times `drift`; it is redrawn only when it
moves a whole pixel, and stands still while paused, covered, with the log open
or with reduced motion. Only the pictures of the theme in use are decoded; one
that cannot be read leaves the built-in dialog, the choice kept. Large text
shows the small picture above the frame. The bottom card keeps the picture
inside the frame. Its ground reaches the edges of the screen with the scene
standing still; a code skin's ground does the same.

## Catalog `skins` array

Repositories share one catalog JSON (`plugin_repos.catalog_json`) that may carry
`data` (plugins) and/or `skins` (`catalog_skin_entry.dart`,
`catalog_skin_parser.dart`). Hilody's skins repository is the `skins/` folder of
`hilody-plugins` and comes from the suggested list (see [plugins](plugins.md)); a
skin of any address of Hilody
(`isHilodyRepoUrl`) shows no "From {repo}" line.

Each `skins[]` entry declares `id`, `version`, `schema`, `name`, `author`,
`description`, `parts` (1–8 names matching `skinPartNamePattern`; this build
draws `seekbar`), relative `path`, `size`, `sha256`, and
optional `preview`. Entries with an unsupported `schema` or no supported part
remain as `needsNewerApp` (counted in the store footer, not installable). On
download, `SkinHeldPackages` verifies `id`, `version`, `schema`, `parts` (those
the build draws must be the ones the package has blocks for),
`size`, and `sha256` against the catalog entry before preview or install
(`SkinCatalogDiffers`).

## Install IDs and settings refs

- **Install IDs (`skin_install_id.dart`):** always `skin-` + 32 lower-case hex
  chars (`isSkinInstallIdShape`):
  - From repository: `repoSkinInstallId(canonicalRepoUrl, skinId)`.
  - From local `.zip` file: `fileSkinInstallId(name, author)`.
- **Settings references (`seek_style_choice.dart`, `seek_style_tuning.dart`):**
  stored as `skin:<installId>` in `playback.seek_bar_style`,
  `playback.seek_bar_fallback`, `playback.seek_skin_before_random`, and as map
  keys in `playback.seek_bar_tuning`. Retired `plugin:<id>` values fail decode,
  fall back to defaults on read without mutating settings, and clear on first
  write.

## Storage, reading rules, and decode failures (`SKINDEC`)

Code: `lib/src/plugins/data/skins/` and
`lib/src/plugins/state/skins/installed_skin_seek_source.dart`.

- **Storage layout (`SkinFiles`):** packages live at
  `<dataDir>/skins/<installId>/v<version>-<epochMs>/` alongside the `skins`
  Drift table (`removed_at` tombstones, `updated_at` monotonic, serialized on
  `PluginWriteQueue`). `SkinSweeper` removes orphan folders under `skins/`.
  Android cloud backup excludes `data/skins`; device-to-device transfer includes
  it (see [ARCHITECTURE.md](../ARCHITECTURE.md#device-id-and-android-backup-exclusions)).
- **What an installed skin hands out (`InstalledSkinSeekStyle`):** the parsed
  `spec`, referenced assets (`readAsset`), preview images (`readPreview`) and
  the whole installed `skin.json` (`readManifest`, for an extension that draws
  the skin itself from the original `seekbar` block).
- **Safe reading invariants (`SkinFiles`, `InstalledSeekbarSkinsSourceNotifier`):**
  - Every `installId` and `packageDir` is shape-checked (`isSkinInstallIdShape`,
    `isPackageDirShape`) before touching the filesystem.
  - Asset and preview reads are confined to `assets/<name>` and valid preview
    relative paths (rejecting `..`, backslashes, absolute paths, and nested
    asset folders).
  - Every directory/file hop checks `FileSystemEntity.type(..., followLinks: false)`
    and refuses symlinks on `skins/`, `<installId>/`, `<packageDir>/`,
    `assets/`, preview folders, and target files.
  - Each file read enforces its byte cap (`assetByteCap` / `maxSkinPreviewBytes`)
    and a **single shared 2 s deadline** (`defaultSkinFileReadTimeout`) covering
    `length`, `open`, and `read`; handles whose open/read settles after timeout
    are closed once settled (never closed while I/O is pending) and logged.
  - `InstalledSeekbarSkinsSourceNotifier` retains its last good value on
    installed-skins stream errors and logs once per distinct error until recovery.
- **Install-time & runtime decode (`SKINDEC`, `SkinAssetDecoder`, `seek_skin_providers.dart`):**
  - Before a skin is held for install or updated, `SkinAssetDecoder` decodes
    every referenced sprite/Lottie asset so corrupt images or invalid Lottie
    files fail before install (`SkinDecodeFailed`).
  - At runtime, `seekSkinStyleProvider` decodes at most 2 skins concurrently
    (`SeekSkinQueue`), capped at `3x` display scale (`maxSkinDecodeScale`),
    with a 2 s `skinDecodeTimeBox` and one automatic timeout retry.
  - Failures remaining after retry are recorded in `skinDecodeFailuresProvider`
    keyed by `(installId, version, sha256, revision)`. Failed skins fall back to
    `bars` (or `flat` for ★) without rewriting stored settings.
  - Users can retry a failed skin via **Thử lại** (`seek_bar_skin_retry.dart`),
    which clears the failure stamp and re-decodes; unexpected decode exceptions
    are logged and re-recorded only if the skin stamp has not changed or been
    superseded.

## Store, Xem thử, updates, and removal

UI lives in `lib/src/screens/skins/` (`SkinPaths`: `/settings/skins`,
`/settings/skins/preview`, `/settings/skins/repositories`; `?kind=<part>` says
which part a page was opened for).

**One class per part** (`parts/`): `SkinPartScreen` answers what the screens ask
about a part (label, catalog picture, in use, use, install-and-use, removal
note and reset, and for a part drawn from `skin.json` alone a
`SkinPartPreview`). No screen branches on a part's name. A part with no
drawable kind in `appSkinParts` is hidden: no store button, filter chip or
card.

- **Store (`SkinStorePage`):** built on the shared `StoreFrame`
  (`lib/src/screens/store_frame/`) with responsive preview-card grids grouped
  into Updates, Installed, and Not Installed. Preview tiles render static
  preview images of the type being filtered; never live-render cards. The store
  opens filtered to the part it was opened from, and a skin of both parts says
  so on its card.
- **Xem thử (`SkinPreviewPage`):** split live preview (`KPreviewSplitLayout`)
  driven by an isolated `SeekPreviewClock` (never touches `PlayerController`),
  with light/dark and waveform/no-waveform toggles, warning sheet
  (`SkinWarningsSheet`), and actions:
  - **Cài và dùng** runs through app-lifetime `skinInstallAndUseProvider` so
    navigating Back is never blocked; on completion it chooses the skin for the
    part shown, unless the user chose something else in the meantime. The seek
    bar also turns random off; lyrics write `lyrics.style` only.
  - **Dùng** chooses an installed skin for the part shown.
  - **A package of both parts:** **Dùng cả bộ** (not installed: **Cài và dùng
    cả bộ**) takes both and one Hoàn tác gives both back; **Chỉ lời** or **Chỉ
    thanh tua** takes the part shown alone.
  - **Lyrics** (any package with lyrics, also opened from the seek bar side):
    `LyricsPreviewStage` runs a made-up song in `SyncedLyricsView` on a
    `LyricsSample` over the ground of a sample cover, with light/dark and
    original/translated toggles. Play, previous and next stand under it, and a
    package of both parts has its seek bar between them, on the same
    `SeekPreviewClock`. A scene whose pictures cannot be decoded shows as
    unreadable and cannot be installed or chosen; one that is only too slow to
    read (`lyricsSkinSlowProvider`) shows a loading spinner over the preview
    and is tried again. The part the page is about (what the "only" button
    takes) is the one it was opened for, else the one on the stage: the lyrics
    when the package has some, else the seek bar.
  - **Xuất ảnh xem trước** (`skin_preview_export_flow.dart`, hidden when
    `documentPickerSupported` is false) renders both Light and Dark canonical
    previews of every part of the package off-screen, wherever the page was
    opened from, and exports them in one deterministic `.zip`
    (`<skin-id>-preview.zip` containing `preview/<part>-light.png` and
    `preview/<part>-dark.png`) via `DocumentPicker` (iOS `exportDocument`,
    other platforms `createDocument` + Linux overwrite prompt + `discard` on
    write error). Refuses while decoding or when `DecodedSkin.problems` is
    non-empty.
  - Store and Xem thử share `skinInUseProvider` so "Đang dùng" always agrees
    (false for a seek bar while random mode is active).

## Canonical preview rendering and CLI tool (`SkinPreviewFrame`)

Code: `lib/src/screens/skins/preview/skin_preview_frame.dart`,
`skin_preview_capture.dart`, `skin_preview_export_flow.dart`,
`lib/src/plugins/domain/skins/skin_preview_archive.dart`, and
`tool/skin_preview/render.sh`.

- **Frame (`SkinPreviewFrame`):** `400 × 160` dp rasterised at `pixelRatio: 2.0`
  (`seekbarPreviewWidth × seekbarPreviewHeight` = `800 × 320` px),
  `buildHilodyTheme(brightness)` with `surface` background, `SeekPaint.defaults`
  and `SeekStyleTuning.empty` (never user custom colours), `sampleSeekLevels`
  (waveform always ready), 40 % playing state, `12` dp horizontal bleed inside
  the outer box, `KSeekFrozenTime(time: 3.0)` (warmed up in `0.05` s steps so
  particles/sparks reach steady state with 0 scheduled frames), and
  `MediaQuery(disableAnimations: false, devicePixelRatio: 2.0, textScaler: 1)`.
- **Off-screen capture (`captureWidgetPng`):** renders through an isolated
  `PipelineOwner` + `BuildOwner` + `RenderView` + `RenderRepaintBoundary`,
  disposes the `ui.Image` after `toByteData(png)` and disposes the freshly
  DPR-2-decoded `DecodedSkin`. Shared by the in-app export button and CLI tool.
- **CLI tool (`tool/skin_preview/render.sh <skin.zip>... --out <dir>`):** thin
  wrapper around headless `flutter test`
  (`test/screens/skins/preview/skin_preview_render_tool_test.dart`) writing
  `<out>/<id>/seekbar-light.png` and `seekbar-dark.png`. Exits non-zero without
  writing PNGs when a skin fails validation or decoding. WebP conversion belongs
  to the `skins/` folder of `hilody-plugins`.
- **Lyrics pictures (`LyricsPreviewFrame`):** the same size, a still line of the
  sample between its neighbours, no user settings; exported as
  `preview/lyrics-{light,dark}.png` by the button and written beside the seek
  bar ones by the CLI (only for a part the build can draw).
- **Updates (`SkinUpdater`, `SkinUpdateAll`):** re-download, validate against
  catalog, decode (`SKINDEC`), write new `v<version>-<ms>/`, switch row in DB,
  then delete old folder. Progress and cancel live in `UpdateDownloads` (not in
  `SkinActivity`), and a cancel is possible only before the write.
- **Removal (`removeSkinFlow`):** asks confirmation, naming what each part in
  use goes back to (and warning when random mode is on,
  `playback.seek_skin_random_builtins` is off, and removing this skin leaves
  `< 2` readable skins), removes row + folder via `SkinRemover`, then resets
  each part, reading its setting again first: `playback.seek_bar_style` /
  `playback.seek_bar_fallback` via `resetSeekBarAfterRemoval`, and
  `lyrics.style` to the built-in style the skin drew over (`chat`, `route`,
  `list`, `dialog`).
  `seekRandomStateProvider` automatically turns random off when
  `playback.seek_skin_random_builtins` is off and `< 2` readable skins remain.
