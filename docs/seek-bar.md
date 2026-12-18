# Seek bar and waveforms

Read this when working on Now Playing / lyrics seek bars, waveform decoding and
caching, built-in seek styles, or seekbar plugin skins. Scope: waveform/seek
files in `lib/src/playback/`, `packages/hilody_ui/lib/src/widgets/media/`,
`rust/crates/hilody_media/src/waveform/`, `rust/crates/hilody_bridge/src/api/waveform.rs`,
and `lib/src/screens/settings/ui/appearance/seek_bar_*.dart`. Plugin-author
manifest spec: [plugin-host-api.md](plugin-host-api.md). Core playback:
[playback.md](playback.md).

## Built-in styles and fallback

`PlaybackWaveformSeekBar` (`lib/src/playback/ui/playback_waveform_seek_bar.dart`)
serves Now Playing (mobile/desktop) and the lyrics footer. Mini player and
player bar always draw plain `KSeekBar` and never read seek styles or waveforms.

- **Seven styles (`seek_bar_style.dart`):** `SeekBarStyle` has four wave kinds
  (`bars` default, `dots`, `line`, `mirror` -> `KWaveformSeekBar`), `squiggle`
  (`KSquiggleSeekBar`), `strands` (`KStrandsSeekBar`, 2-4 interwoven sine
  strands), and `flat` (`KFlatStyledSeekBar`).
- **Waveform demand (`needsWaveform`/`drawnNeedsWaveform`):** true for wave
  kinds and for `squiggle`/`strands` with `motion == music` (plugins included).
  `PlaybackWaveformSeekBar` watches `waveformProvider` only when
  `SeekStyleDraw.needsWaveform` is true; fallback `squiggle`/`strands` never
  decode (`music` acts as `drift`).
- **★ Fallback (`SeekBarFallback`):** `squiggle`, `strands`, or `flat`
  (default) when a wave style has no levels (remote track, unsupported/corrupt,
  or < 10 ms). Fallback widgets (`KSquiggleTrack`, `KStrandsTrack`,
  `KFlatSeekTrack`) have no gesture area or semantics and sit inside
  `KWaveformSeekBar`'s `KSeekGestureArea`.
- **Options (`seek_bar_options.dart`):** `WaveSeekOptions` (`density`, `rest`,
  `feedback`), `SquiggleSeekOptions` (`amplitude`, `wavelength`, `motion`,
  `thumb`), `StrandsSeekOptions` (`count` `two`/`three`/`four` default `four`,
  `amplitude`, `motion` default `music`, `thumb`), `FlatSeekOptions`
  (`thickness`, `stroke` `solid`/`dots`/`dashes`, `thumb`, `effect`
  `off`/`shine`/`comet`/`sparks`).

## Waveform decode, cache, and loader

- **Rust decode (`rust/crates/hilody_media/src/waveform/`):** symphonia decodes
  MP3, FLAC, Ogg Vorbis, AAC/ALAC in MP4, WAV/PCM; refuses APE, WavPack, DSD,
  AIFF, Opus before probing. Limits (`limits.rs`): 8-768 kHz, 1-32 channels,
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

## Plugin skins and Lottie thumb

Seekbar plugins (kind `seekbar`, declarative, no JS) store `plugin:<installId>`
in `playback.seek_bar_style` or `playback.seek_bar_fallback`.

- **Resolution:** `installedSeekStylesProvider` parses stored manifests with
  `lenientSeekbar: true` (install stays strict) and flags broken packages via
  `pluginAlertsProvider` (`UnreadableReason`: `broken`, `packageMissing`,
  `reinstallFromFile`). `resolvedSeekStyleProvider` (`seek_style_resolver.dart`)
  never rewrites stored choices: missing/unreadable main draws `bars`
  (`unreadableMain` set if row exists); missing, unreadable, or wave-base ★
  draws `flat`. Eligible ★ bases (`canBeFallback`, `plugin_seek_style.dart`):
  `FlatTrack`, `SquigTrack`, `StrandsTrack`. While plugins load, a `plugin:`
  main resolves to `shownMain == null` (`mainPending`), holding the band empty
  (`SizedBox.shrink()`) with no decode; `fallbackPending` never holds the band.
  `seekPluginUseProvider` watches raw keys to report if an `installId` is
  chosen or fallback.
- **Origin and locks (`plugin_style_origin.dart`):** all plugin tuning goes
  through `PluginStyleOrigin` so defaults and locks travel together. Wave
  `feedback` and flat `effect` are locked off (`LockReason.pluginEffects`);
  `squiggle`/`strands`/`flat` `thumb` is forced to `none` and locked
  (`imageThumb`/`lottieThumb`) when the spec ships a sprite or Lottie thumb.
- **Decode and render:** `seekSkinProvider` + `SeekSkinLoader` decode <= 2
  skins concurrently (`SeekSkinQueue`), capping at `3x` box (`maxSkinDecodeScale`),
  rejecting multi-frame sprites, re-checking headers/Lottie rules, with a 2 s
  `skinDecodeTimeBox` (disposing late images; use only when `hasValue && !isLoading`).
  `KSeekSkinLayer` (`k_seek_skin_layer.dart`) wraps tracks with `IgnorePointer`
  + `ExcludeSemantics`, shifts by `baseline`, draws glow via track `saveLayer`,
  and isolates particles (60-slot pool) + thumb in a `RepaintBoundary`.
  `KLottieThumb` (`lottie_skin_thumb.dart`) is the sole `lottie` importer
  (never `Lottie.network`/`Lottie.asset`), shares compositions via `configured`,
  and caches <= 4 recoloured `LottieDrawable`s. Reduced motion freezes frame 0
  and disables particles/effects.
- **Skin-layer bleed (`skinBleed` / `KSeekBleedFrame`):** only the plugin skin
  layer (`KSeekSkinLayer`, thumb + particles) may bleed horizontally past the
  inner band so thumbs up to 32 × 32 dp do not clip at 0 % or 100 %. Built-in
  tracks/waves, `KSeekGestureArea`, the time axis, scrub bubble, and focus ring
  stay clipped/confined to the inner band, and hosts widen above every narrow
  `RepaintBoundary` / `OpacityLayer` (`KSeekBleedFrame`). Per-host values:
  `24` dp (`seekSkinBleedPage` / `splitColumnPadding.left`) on phone Now
  Playing, phone lyrics screen, and desktop track column; `8` dp
  (`KStripPlan.timeGap`) on the desktop lyrics strip; `12` dp
  (`seekSkinBleedCard`) on the settings preview card, plugin customise sheet,
  and store/install preview card; `0` dp on style cards and the ★ picker.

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
- **Plugin precedence (`renderSeekStyle`):** `hasOwnColours(spec)` is true only
  when `primary`/`secondary` is `#hex` (`SkinRgbColor`); role-only specs follow
  `page`. Under `SeekColourSource.plugin`, fill comes from `ownFillModeOf(spec)`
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
  expires. It never draws the previous track's levels. Moving styles/skins pause while `isWaitingForSoundProvider` is true.
- **Settings UI (`seek_bar_style_page.dart`):** `SeekPreviewCard` runs on an
  isolated `SeekPreviewClock` (never reads `PlayerController`), followed by all
  7 built-in cards (writing `seekStyleChoiceProvider`), `SeekBarPluginGroup`
  (cap 6 + `seek_bar_all_plugins_sheet.dart`), ★ picker (`showSeekBarFallbackPicker`),
  `SeekBarColourSection`, and customise sheets (`showSeekBarStyleSheet`,
  `showSeekBarPluginSheet`) with reset + undo.

## Settings keys

| Key | Settings / Providers | Rules |
|---|---|---|
| `playback.seek_bar_style` | `seekStyleChoiceSetting` / `seekStyleChoiceProvider` (`seekBarStyleSetting` built-in) | `bars` (default; `waveform` -> `bars`), `dots`, `line`, `mirror`, `squiggle`, `strands`, `flat`, or `plugin:<installId>` (`isInstallIdShape`) |
| `playback.seek_bar_fallback` | `seekFallbackChoiceSetting` / `seekFallbackChoiceProvider` (`seekBarFallbackSetting` built-in) | `squiggle`, `strands`, `flat` (default), or `plugin:<installId>` |
| `playback.seek_bar_tuning` | `seekStyleTuningSetting` / `seekStyleTuningProvider` | Sparse `{styleId: {key: value}}`; wave (`density`/`rest`/`feedback`), squiggle (`amplitude`/`wavelength`/`motion`/`thumb`), strands (`count`/`amplitude`/`motion`/`thumb`), flat (`thickness`/`stroke`/`thumb`/`effect`), plugin `colour` (`plugin` \| `mine`) |
| `playback.seek_bar_paint` | `seekPaintSetting` / `seekPaintProvider` | `{mode: solid\|gradient\|height, a: app\|#RRGGBB, b: app\|#RRGGBB}` |

When adding styles/options in `seek_bar_options.dart`, update switches in
`plugin_style_origin.dart`, `seek_style_tuning.dart`, `seek_bar_look.dart`,
`seek_style_render.dart`, and `lib/src/plugins/domain/package/seekbar_spec.dart`.
