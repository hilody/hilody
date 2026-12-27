# Seek bar and waveforms

Read this when working on Now Playing / lyrics seek bars, waveform decoding and
caching, built-in seek styles, seek bar skins, or random-per-song skin mode.
Scope: waveform/seek files in `lib/src/playback/`,
`packages/hilody_ui/lib/src/widgets/media/`,
`rust/crates/hilody_media/src/waveform/`,
`rust/crates/hilody_bridge/src/api/waveform.rs`, and
`lib/src/screens/settings/ui/appearance/seek_bar_*.dart`. Skin format, storage,
and store screens: [skins.md](skins.md). Core playback: [playback.md](playback.md).

## Built-in styles and fallback

`PlaybackWaveformSeekBar` (`lib/src/playback/ui/playback_waveform_seek_bar.dart`)
serves Now Playing (mobile/desktop) and the lyrics footer. Mini player and
player bar always draw plain `KSeekBar` and never read seek styles or waveforms.

- **Seven built-in styles (`seek_bar_style.dart`):** `SeekBarStyle` has four
  wave kinds (`bars` default, `dots`, `line`, `mirror` -> `KWaveformSeekBar`),
  `squiggle` (`KSquiggleSeekBar`), `strands` (`KStrandsSeekBar`, 2–4 interwoven
  sine strands), and `flat` (`KFlatStyledSeekBar`).
- **Waveform demand (`needsWaveform` / `drawnNeedsWaveform`):** true for wave
  kinds, for `squiggle`/`strands` with `motion == music` (skins included) and
  for a skin on any base with `bounce`, `pulse` or `follow` (flat, scene and
  the bent bar included).
  `PlaybackWaveformSeekBar` watches `waveformProvider` only when
  `SeekStyleDraw.needsWaveform` is true; fallback `squiggle`/`strands` never
  decode (`music` acts as `drift`).
- **★ Fallback (`SeekBarFallback`):** `squiggle`, `strands`, or `flat`
  (default), or an eligible installed skin (`flat`/`squiggle`/`strands` base,
  scene skins included),
  drawn when a wave style has no levels (remote track, unsupported/corrupt, or
  < 10 ms). Fallback widgets (`KSquiggleTrack`, `KStrandsTrack`,
  `KFlatSeekTrack`) have no gesture area or semantics and sit inside
  `KWaveformSeekBar`'s `KSeekGestureArea`.
- **Options (`seek_bar_options.dart`, re-exporting `seekbar_spec.dart`):**
  `WaveSeekOptions` (`density`, `rest`, `feedback`), `SquiggleSeekOptions`
  (`amplitude`, `wavelength`, `motion`, `thumb`), `StrandsSeekOptions` (`count`
  `two`/`three`/`four` default `four`, `amplitude`, `motion` default `music`,
  `thumb`), `FlatSeekOptions` (`thickness`, `stroke` `solid`/`dots`/`dashes`,
  `thumb`, `effect` `off`/`shine`/`comet`/`sparks`).

## The bar bent along a round cover

`PlaybackWaveformSeekBar(arc: ArcGeometry(...))` draws `KArcSeekBar`; the
phone Now Playing page passes it for the round cover kind (see
`shell-and-navigation.md`). Only flat styles bend (`seekArcDrawProvider`): the main style
(random pick included, the pick itself unchanged) when it is flat, else the ★
when that one is, else the built-in flat bar with the user's options. Nothing is
said about the change. A waveform is decoded only for a main skin that follows
the music; the ★ never reads it, so its thumb stands at full size and its
particles drop at their rate.

- **Geometry (`arc_geometry.dart`):** the cover's lower edge is a circle from
  97 % of the width at the left to 77 % at the right, centre x at 0.13 W, plus
  the spare height. The track is concentric: radius − 15 and ends 26 from the
  sides at rest, radius + 22 and ends 72 / 64 when out.
- **Drawing:** thickness, stroke, thumb, colours and glow of the flat look; a
  skin keeps its colours and particles, a sprite thumb turns with the slope and
  any other thumb stays upright. Flat effects (shine, comet, sparks) and the
  skin's baseline shift are not drawn.
- **Rest and out:** at rest a faint white line on the cover, the played part
  at 85 % white so it stays apart from the rest (1.5 : 1) on a white cover
  under the rim. A touch, a new song
  or play brings it out with the two times (3 s, 1.4 s after the last finger
  lifts, never under one or under keyboard focus). `onArcOut` tells the page how
  far out it is (0 … 1). Reduced motion cross fades, and reports only 0 and 1.
- **Times:** long or large text is scaled down to stay off the track and the
  sides of the screen. The start time shows a seek's target while it settles;
  the end time shows the track's known length while the file opens
  (`watchPlayingLength`), with the bar not yet seekable.
- **Gestures:** only the 48 dp band around the drawn track, and pointers pass
  through to what lies under. A tap does not seek. Along or across is decided
  from the slope at the touch point once the finger is past the touch slop: along
  seeks on release, across is left to the page; a finger that trembles inside the
  slop never drags. Only a finger that finds the band free can drag; further ones
  just keep the bar out. The whole drag is measured against the track as it stood
  at the press, so a finger held still keeps its time while the bar travels, and
  the head and bubble move with the bar. A drag cancels once the finger is 48 dp
  nearer the circle's centre and 48 dp higher on the screen than at the press, so
  a level drag or one following the track never cancels. Left/Right seek 5 s; the
  semantics are a slider.

## The turntable's tonearm

The phone's turntable cover draws no seek band: `PlaybackTonearm` binds
`KTonearm` to the player through the same path as the bar (`SeekSettling`: the
scrub provider, the settling target). The stylus stands by the rim at the start
and by the label at the end. A finger moved across the arm, or at
least as much sideways as up or down, turns it and seeks on release (the elapsed
time follows), so a drag that starts on the arm never swipes the songs; one
steeply up or down along the arm is left to the page, Left/Right and the screen reader seek 5 s, and an unknown length is
drawn but not seekable. No waveform is decoded.

## Waveform decode, cache, and loader

- **Rust decode (`rust/crates/hilody_media/src/waveform/`):** symphonia decodes
  MP3, FLAC, Ogg Vorbis, AAC/ALAC in MP4, WAV/PCM; refuses APE, WavPack, DSD,
  AIFF, Opus before probing. Limits (`limits.rs`): 8–768 kHz, 1–32 channels,
  <= 24 h (`TooLarge`), <= 32 consecutive / 1000 total packet errors (`Corrupt`).
  Constant-memory 8192-slot accumulator (`levels.rs`) doubles window on
  overflow, outputting <= 1000 RMS buckets (`0..255`, normalized, square-rooted;
  < 10 ms -> empty).
- **Bridge (`rust/crates/hilody_bridge/src/api/waveform.rs`):** `WaveformJob`
  checks sync `cancel()` before every packet on single-thread `pools::waveform()`
  (60 s native deadline). `Cancelled`/`Timeout` are transient; `Unsupported`,
  `Corrupt`, `TooLarge`, `Panic` are permanent.
- **Disk cache (`waveform_cache.dart`, `waveform_codec.dart`):** `<sha1>.kwf`
  under `<cache>/waveforms/v1/`, key `sha1("$path\0$size\0$mtimeMs")`, binary
  `KWF1` + kind (`0` ready, `1` permanent negative, `2` timeout negative),
  atomic temp+rename write. Hits touch mtime; first load sweeps > 20 000 files
  to 18 000 LRU and deletes `.kwf.tmp*` > 1 h old.
- **Repository (`waveform_repository.dart`):** strictly **one native job at a
  time** so a dead mount stalls at most one worker. Dart timeout is
  `20 s + size / 8 MiB/s` capped at 55 s (< 60 s native) and cancels the job.
  Two consecutive timeouts write a kind-2 negative with 7-day TTL
  (`timeoutNegativeLife`); permanent negatives never expire; `RetryLater` is
  never cached. Logs error kinds only (never paths).
- **Loader (`waveform_loader.dart`, `waveform_providers.dart`):**
  `waveformProvider` (`autoDispose`) decodes only while watched (current then
  next) with an 8-entry memory LRU. Remote tracks (`pathOf == null`) return
  `WaveformStatus.none`. Uncaused `RetryLater` entries join a session failed
  set (no retry until next session); queue-change cancels do not.

## Seek bar skins, random mode, and `SKINDEC`

Seek bar skins replace legacy seekbar plugins (see [skins.md](skins.md) for the
`skin.json` format, catalog, and safe storage rules). Skins store
`skin:<installId>` in `playback.seek_bar_style` or `playback.seek_bar_fallback`;
retired `plugin:<id>` values fail decode, fall back to defaults on read without
mutating settings, and clear on first write.

- **Installed skins seam:** `installedSkinSeekStylesProvider`
  (`installed_skin_seek_styles_provider.dart`) is overridden at the composition
  root (`lib/hilody.dart`, `installedSkinSeekStylesOverride`) to read from
  `installedSeekbarSkinsSourceProvider` (`plugins/state/skins/`).
- **Resolution (`seek_style_resolver.dart`, `seek_skin_random_provider.dart`):**
  `resolveSeekStyle` never rewrites stored choices: a missing or unreadable main
  skin draws `bars` (`unreadableMain` set when the row exists or decode failed);
  a missing, unreadable, or wave-base ★ skin draws `flat`. Eligible ★ bases
  (`canBeFallback`, `skin_seek_style.dart`): `FlatTrack`, `SceneTrack`,
  `SquigTrack`, `StrandsTrack`. While installed skins load on cold start, a `skin:` main
  resolves to `shownMain == null` (`mainPending`), holding the band empty
  (`SizedBox.shrink()`) with no Bars flash and no decode; `fallbackPending`
  never holds the band.
- **Random per track (`seek_skin_random.dart`, `seek_skin_random_provider.dart`):**
  when `playback.seek_skin_random_builtins` is off (default), requires at least
  2 installed readable skins (`minReadableSkinsForRandom`) and picks only among
  installed readable skins. When `playback.seek_skin_random_builtins` ("Gồm cả
  kiểu có sẵn") is on, the pool includes every readable installed skin plus all
  built-in styles in the grid (`randomBuiltinSeekBarStyles = SeekBarStyle.values`),
  each drawn with its own `seekStyleTuningProvider` tuning, and the `< 2`
  readable skins rule does not apply (random can be turned on with 0–1 skins).
  `lib/hilody.dart` listens to `seekRandomStateProvider` from startup; when
  `playback.seek_skin_random` is false, it attaches zero store or queue
  subscriptions. When enabled:
  - Stores the previous manual choice in `playback.seek_skin_before_random`
    (restored when random turns off, falling back to `bars` if removed).
  - Picks one style (`DrawnSeekStyle`: `DrawnBuiltin` or `DrawnSkin`) per queue
    entry in memory (never writes `playback.seek_bar_style` per track), avoiding
    back-to-back repeats, and pre-picks/preloads the next entry's skin
    (`seekRandomSkinPreloadProvider`, skipping skin decode for built-ins).
  - Turning random off or selecting any style/skin manually updates
    `changeVersion` and clears random cleanly.
  - Turning `playback.seek_skin_random_builtins` off while random is on with
    `< 2` readable skins, or removing a skin down to `< 2` readable skins while
    built-ins are excluded, turns random off automatically and restores
    `before_random`.
- **Origin and locks (`skin_style_origin.dart`):** all skin tuning goes through
  `SkinStyleOrigin` so defaults and locks travel together. Wave `feedback` and
  flat `effect` are locked off (`LockReason.skinEffects`);
  `squiggle`/`strands`/`flat` `thumb` is forced to `none` and locked
  (`imageThumb`/`lottieThumb`) when the spec ships a sprite or Lottie thumb.
- **Scene skins (`track.kind: scene`, `scene_painter.dart`):** drawn on the
  flat base and named "Cảnh". `KSeekSkinLayer` draws the pictures in place of
  the straight track, over the whole band (the baseline moves only the thumb
  and particles): whole tiles stretched to the width, `rest` tinted, `played`
  up to the position with a 16 dp soft edge. The pictures need no waveform
  (a thumb or particles that follow the music still do). The band
  stays empty while the pictures decode. The plain flat line, in the skin's
  colours, is drawn instead on the bent bar (pictures do not bend) and when
  the decode gives no pair of pictures. A recorded decode failure makes the
  skin unreadable like any other. Every tuning key and Màu are locked, and the
  Tuỳ chỉnh block cannot be opened: thickness, stroke and colour would only
  change that fallback line, so a change would show nothing.
- **Decode (`SKINDEC`) and render (`seek_skin_providers.dart`):**
  install-time decode (`SkinAssetDecoder`) catches corrupt assets before
  install; runtime `seekSkinStyleProvider` + `SeekSkinLoader` decode <= 2 skins
  concurrently (`SeekSkinQueue`), capping at `3x` box (`maxSkinDecodeScale`),
  re-checking headers/Lottie rules, with a 2 s `skinDecodeTimeBox` and one
  timeout retry (disposing late images; used only when `hasValue && !isLoading`).
  Persistent failures record in `skinDecodeFailuresProvider` keyed by skin stamp
  `(installId, version, sha256, revision)`, falling back to `bars`/`flat`
  without a rebuild loop; users can retry via **Thử lại**
  (`seek_bar_skin_retry.dart`).
- **Rendering, frozen clock, & Lottie (`KSeekSkinLayer`, `KSeekFrozenTime`,
  `KLottieThumb`):** `KSeekSkinLayer` wraps tracks with `IgnorePointer` +
  `ExcludeSemantics`, shifts by `baseline`, draws glow via track `saveLayer`,
  and isolates particles (60-slot pool) + thumb in a `RepaintBoundary`.
  `KLottieThumb` (`lottie_skin_thumb.dart`) is the sole `lottie` importer (never
  `Lottie.network`/`Lottie.asset`), shares compositions via `configured`, and
  caches <= 4 recoloured `LottieDrawable`s. Reduced motion freezes frame 0 and
  disables particles/effects. The ticker runs only for what moves with time: an
  animated thumb, particles, `bob`, `sway`, and `bounce` / `pulse` once there
  is a waveform, never on a bar that cannot seek. A one-frame thumb that only
  bobs or sways (no particles, `bounce` or `pulse`) is too slow for every frame:
  `SeekClock` stops its ticker between frames and a `Timer` of the time the
  thumb takes to move one pixel starts it again; fades and drags run every
  frame. When wrapped in `KSeekFrozenTime(time: t)`
  (used only for off-screen preview capture, never on Now Playing), every seek
  clock/ticker owner (`KSeekSkinLayer`, `KSquiggleTrack`, `KStrandsTrack`,
  `KFlatSeekTrack`, `KWaveformSeekBar`) switches to `SeekClock.frozen(t)`
  (`energy = 1`, zero scheduled frames, warming up particles and flat sparks in
  `0.05` s steps from `0` to `t`).
- **Loudness (`skin_loudness.dart`):** hosts pass `KSeekSkinLayer` the level
  at the position, or at the finger while it drags (`skinLoudnessAt`: the
  stretched levels of the bars, stretched once per set), only to a skin that
  follows the music. `SkinLoudness` eases it on the layer's clock, up in about
  0.1 s and down in 0.4 s, and eases a waveform that arrives late in. Previews
  and the export use the sample levels.
- **Growth (`thumb.grow`):** the overlay scales the thumb about its anchor by
  the position (the finger while it drags), times `pulse`. It is not motion, so
  it needs no clock and no waveform.
- **Particles along the bar (`emitter.area: "bar"`):** born at a random x
  between the insets, on the band edge they fly in from (the baseline shift
  taken off). The bent bar drops none of them, and they start no clock there.
- **Squiggle dot:** with the dot thumb, `motion == music` and a waveform it
  beats like the strands dot (`strandsDotBeat`): up to 1.6 dp larger with a
  soft halo. Drift, still, pause and reduced motion leave it at rest.
- **Skin-layer bleed (`skinBleed` / `KSeekBleedFrame`):** only the skin layer
  (`KSeekSkinLayer`, thumb + particles) may bleed horizontally past the inner
  band so thumbs up to 32 × 32 dp do not clip at 0 % or 100 %. Built-in
  tracks/waves, `KSeekGestureArea`, the time axis, scrub bubble, and focus ring
  stay clipped to the inner band, and hosts widen above every narrow
  `RepaintBoundary` / `OpacityLayer` (`KSeekBleedFrame`). Per-host values:
  `24` dp (`seekSkinBleedPage` / `splitColumnPadding.left`) on phone Now
  Playing, phone lyrics screen, and desktop track column; `8` dp
  (`KStripPlan.timeGap`) on the desktop lyrics strip; `12` dp
  (`seekSkinBleedCard`) on the settings preview card and the
  Xem thử preview stage; `0` dp on style cards and the ★ picker.

## Colour and height rules

- **Shared colour (`seek_paint.dart`, `seek_bar_look.dart`):**
  `SeekPaint(mode, a, b)` holds `SeekPaintMode` (`solid`/`gradient`/`height`)
  and two `SeekBoxColour` slots (`SeekBoxApp` or opaque `SeekBoxCustom`; `b` is
  kept while hidden in `solid`). In `solid`/`gradient`, A = `primary`, B =
  `tertiary`; in `height`, A (low) = `tertiary`, B (high) = `primary`, swapped
  in `seekColoursOf` so painters blend low (`b`) to high (`a`). Custom colours
  tone via `seekToneOf` (HCT hue/chroma kept, brightness-adapted).
- **Mode by style:** wave kinds blend by bar height; `strands` maps `height` to
  `KStrandsFill.perStrand` (`SeekBarColourSection` has a strands caption);
  `squiggle` and `flat` draw `height` as `gradient`.
- **Skin precedence (`renderSeekStyle`):** `hasOwnColours(spec)` is true only
  when `primary`/`secondary` is `#hex` (`SkinRgbColor`); role-only specs follow
  `page`. Under `SeekColourSource.plugin` (wire value `'plugin'`, kept aligned
  with `KSkinColourSource.plugin`), fill comes from `ownFillModeOf(spec)`
  (`WaveColor`, `FlatColor`, `StrandsColor.perStrand -> height`,
  `SquigTrack -> solid`). Under `mine`, `page`, or built-in styles, fill comes
  only from `SeekPaint.mode`.

## Interaction, phase machine, and settings UI

- **`WaveformPhase` (`packages/hilody_ui/lib/src/widgets/media/waveform_phase.dart`):**
  pure state machine (`unknown`, `dots`, `growing`, `shown`, `collapsing`,
  `fallback`) on one ticker (stops at rest). First status after mount applies
  at once; track changes collapse over `KMotion.waveformGrow` (600 ms) and gate
  growth at `KMotion.waveformGrowGate` (800 ms); `none` fades to fallback over
  `KMotion.waveformFallbackFade` (200 ms). Reduced motion is instant.
- **Gestures and settling:** `KSeekGestureArea` supports tap, drag, ±5 s keys,
  hold (`SeekHoldTracker`), drag-up cancel, and `KSeekTimeBubble`.
  `PlaybackWaveformSeekBar` writes active scrubs/seek targets to
  `playbackScrubProvider` (entry-tagged) until position lands within
  `seekLandedWindow` (1 s), entry changes, or `seekSettleTimeoutProvider` (1 s)
  expires. It never draws the previous track's levels. Moving styles/skins pause
  while `isWaitingForSoundProvider` is true.
- **Repaint rate:** the bar (and the line on the lyrics screen) rebuilds only
  when the head has moved a physical pixel of the window, or a whole second has
  passed (`watchBarPosition`, `playback_time_label.dart`). A look that follows
  the music (squiggle or strands reading levels, a skin with `bounce`, `pulse` or
  particles that follow the music) gets every position report.
- **Settings UI (`seek_bar_skins_page.dart`, `/settings/appearance/seek-bar`):**
  `SeekPreviewCard` (a sliver) runs on an isolated `SeekPreviewClock` (never
  reads `PlayerController`). Its bar stays at the top while the rest of the
  card scrolls; under it are the play button, the notices and the Tuỳ chỉnh
  block (`SeekTuneSection`). Then one `KPreviewStrip` of all 7 built-in styles
  and all installed skins (static preview images, no cap) with "see all" and
  Cửa hàng (`/settings/skins`) on its heading and the description of the active
  style, the random-per-song switches, the ★ fallback row
  (`showSeekBarSkinFallbackPicker`) and `SeekBarColourSection`.
  `/settings/appearance/seek-bar/all` is the grid of every style; a choice
  there applies and goes back.
- **Tuỳ chỉnh:** closed at first; `seekTuneProvider` keeps it open over "see
  all" and the store and forgets it when the page is left. A long press on any
  card, or a tap on the one in use, uses that style (with Hoàn tác), opens the
  block, scrolls to the top and focuses the head. When the style changes, the
  page scrolls by the change of the card's height so the row of styles stays
  under the finger (it slides where there is no scroll left). Open on a track
  with no waveform, the preview draws the chosen style over the sample and says
  which ★ style will play. The rows are compact `KSegmentedRow`s, all on one
  line with their names or all under them (`fitsInline`); a value a skin fixes
  is one line with a lock. ↺ in the head shows while open and changed. A skin
  ends with its base, author and remove (which asks first); a scene skin has
  no block, only a sentence and remove. An unreadable skin's card opens a
  dialog (reason, remove, close, Try again after a failed decode); the notice
  of a chosen one has Try again too.

## Settings keys

| Key | Settings / Providers | Rules |
|---|---|---|
| `playback.seek_bar_style` | `seekStyleChoiceSetting` / `seekStyleChoiceProvider` (`seekBarStyleSetting` built-in) | `bars` (default; `waveform` -> `bars`), `dots`, `line`, `mirror`, `squiggle`, `strands`, `flat`, or `skin:<installId>` (`isSkinInstallIdShape`); retired `plugin:<id>` ignored |
| `playback.seek_bar_fallback` | `seekFallbackChoiceSetting` / `seekFallbackChoiceProvider` (`seekBarFallbackSetting` built-in) | `squiggle`, `strands`, `flat` (default), or `skin:<installId>`; retired `plugin:<id>` ignored |
| `playback.seek_skin_random` | `seekSkinRandomSetting` / `seekSkinRandomProvider` | `bool` (default `false`); requires >= 2 readable installed skins unless `playback.seek_skin_random_builtins` is `true` |
| `playback.seek_skin_random_builtins` | `seekSkinRandomBuiltinsSetting` / `seekSkinRandomBuiltinsProvider` | `bool` (default `false`); includes all built-in `SeekBarStyle.values` in the random pool and relaxes the `< 2` readable skins rule |
| `playback.seek_skin_before_random` | `seekSkinBeforeRandomSetting` / `seekSkinBeforeRandomProvider` | Saved `SeekStyleChoice` restored when random turns off (`null` when unset) |
| `playback.seek_bar_tuning` | `seekStyleTuningSetting` / `seekStyleTuningProvider` | Sparse `{styleId: {key: value}}`; wave (`density`/`rest`/`feedback`), squiggle (`amplitude`/`wavelength`/`motion`/`thumb`), strands (`count`/`amplitude`/`motion`/`thumb`), flat (`thickness`/`stroke`/`thumb`/`effect`), skin (`skin:<installId>`) `colour` (`plugin` \| `mine`); retired `plugin:<id>` entries dropped |
| `playback.seek_bar_paint` | `seekPaintSetting` / `seekPaintProvider` | `{mode: solid\|gradient\|height, a: app\|#RRGGBB, b: app\|#RRGGBB}` |

When adding styles/options in `seekbar_spec.dart` / `seek_bar_options.dart`,
update switches in `skin_style_origin.dart`, `seek_style_tuning.dart`,
`seek_bar_look.dart`, and `seek_style_render.dart`.
