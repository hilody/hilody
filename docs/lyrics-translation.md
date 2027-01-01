# Lyrics translation

Read when modifying lyrics translation chunking, caching, job serialization,
plugin runner integration, translated-line rendering, entry points, or the
Translate modal. Covers both the engine
(`lib/src/lyrics/{domain,data,state}/translation/`) and its live UI
(`lib/src/lyrics/ui/translation/`), plus Settings › Lyrics › Translation
(`lib/src/screens/settings/ui/lyrics/lyrics_translation_*.dart`). See also
[lyrics.md](lyrics.md), [database.md](database.md), [plugins.md](plugins.md),
and [plugin-host-api.md](plugin-host-api.md).

## Flow, ownership, and settings

```text
  Lyrics views (SyncedLyricsView, PlainLyricsView, SungLine)
        │  watch per-line .select / TranslationPresence (ref.listen)
        ▼
  trackTranslationProvider(id) [autoDispose, 1 s debounce]
        │  request / release
        ▼
  TranslationJobsNotifier / TranslationJobs [keep-alive]
        │  TranslationGate (app-wide FIFO, 1 chunk in flight)
        ▼
  TranslateRunner ──► PluginRunner ('translate', logInput: false)
        │
        ▼
  TranslationCacheStore (lyrics_translations) + TranslationPrefsStore
```

- **Subscriber vs owner split:** `trackTranslationProvider(id)` is `autoDispose`
  and debounces new requests by `translationDebounceProvider` (`1 s`) so
  skipping tracks bills nothing. `TranslationJobsNotifier`
  (`translationJobsProvider`, keep-alive) owns `TranslationJobs` and reads (never
  watches) its dependencies so rebuilds never drop running jobs.
- **Default target language:** `translationAppLanguageProvider` defaults to
  `'en'` and is overridden in `lib/hilody.dart`
  (`translationAppLanguageOverride`) from `appLanguageProvider` because `lyrics/`
  cannot import `screens/`.
- **Service validity:** `effectiveTranslationServiceProvider` checks
  `lyrics.translation.service` against live `translate` / `ai-translate`
  installs (surviving updates between the two kinds). While `installedByKindProvider`
  is loading or errored it returns loading/error — never `AsyncData(null)` — so
  an unread plugin table never looks like "no service chosen".
- **Sources kept from the AI:** for a song of such a source an `ai-translate`
  plugin never runs (`translationAiBlockedProvider`, and the AI reading plan):
  the plan has no service and the view shows `TranslationFailure.notForAi`. A
  `translate` plugin runs as usual ([ai.md](ai.md#sources-kept-from-the-ai)).

### Translation settings (`lib/src/lyrics/state/translation/translation_settings.dart`)

| Key | Default | Values / role |
|---|---|---|
| `lyrics.translation.on` | `false` | Global toggle; when `false`, `translationLayoutProvider` is `null` and no lyrics view requests translations |
| `lyrics.translation.service` | `null` | Chosen `translate` / `ai-translate` plugin `installId` |
| `lyrics.translation.target` | `null` | ISO code in `translationLanguageCodes`, or `null` to follow app language (unknown stored codes read as `null`) |
| `lyrics.translation.display` | `under` | `under` (below original) or `replace` (translation primary, original small above) (`TranslationDisplay`) |
| `lyrics.translation.size` | `medium` | Global translated-line scale (`TranslationSize`) |

Per-track target overrides live in `track_translation_prefs` via
`TranslationPrefsStore` (unknown codes rejected with `ArgumentError`; `null`
deletes the row).

## Cache, chunking, and forced re-runs

- **Cache identity:** `lyrics_translations` keys on
  `(content_hash, install_id, target_lang)` where `content_hash` is
  `lyricsContentHash` over the displayed source lines (not `track_id`, so
  identical lyrics share cache and survive track GC or plugin removal).
- **Deduplication & caps (`translation_lines.dart`):** `uniqueLineTexts`
  deduplicates trimmed non-blank lines in first-seen order (a repeated chorus is
  sent once). `chunkLines` splits into batches obeying the plugin manifest's
  `TranslateSpec.maxLines` and `maxChars` (a single line longer than `maxChars`
  goes alone). Before sending anything, `exceedsTranslationCaps` fails with
  `tooLong` if:
  - unique lines > `maxTranslatedLines` (`1000`),
  - total unique characters > `maxTranslatedChars` (`20 000`), or
  - chunks > `maxChunksPerSong` (`20`).
  DB rows also enforce `lines_json <= 2 097 152` chars (`TranslationLimits`).
- **Incremental merge & resume:** Each finished chunk merges immediately into
  `lyrics_translations` with `complete = 0` (`mergeChunk` in one transaction).
  Only a `complete = 1` row is reused as finished; an interrupted job resumes by
  sending only missing lines. When the active service has no complete row,
  `TranslationCacheStore.newestOther` can display the newest complete row from
  another **currently installed** `translate` / `ai-translate` plugin
  (`plugins.removed_at IS NULL`).
- **`settings_json` diffing:** Each row stores
  `{pluginVersion, model, style, instructionHash}`. Changing plugin settings
  never auto-retranslates an existing complete cache row (avoiding surprise
  billing); the UI surfaces a mismatch hint so the user can trigger re-translate.
- **Forced re-run (`retranslate`):** Keeps the existing cached row untouched on
  screen while collecting new chunks in memory (`ForcedPartial`, capped at 20
  keys, oldest-ended first, in `TranslationJobs`). Only when every line finishes
  does `replace`
  atomically swap the DB row. In-memory partials drop if the plugin version or
  `settings_json` changes between runs (or on app kill).

## Gate, cancellation, and config-save retries

- **`TranslationGate` (`translation_gate.dart`):** App-wide FIFO queue
  allowing at most one translate chunk in flight at a time (no priority). When a
  waiter reaches the front, it checks `stillWanted()`; if unwatched, translation
  is off, or the chosen service changed (`_mayRun`), it throws
  `TranslationSuperseded` without billing a run. The reading engine has its own
  gate with two slots ([AI plugin readings](lyrics.md#ai-plugin-readings)).
- **In-flight completion invariant:** A chunk already sent to `TranslateRunner`
  is never cancelled when views unmount: it finishes and writes to cache unless
  the whole engine is disposed (`!alive()`). Unsent chunks drop immediately when
  the last watcher leaves.
- **Retry & plugin-switch limits (`translation_job_work.dart`):**
  - A failed job stays failed (no automatic retry loop) until explicit `retry` /
    `retranslate`, a newer plugin version, or a plugin config save.
  - `ChunkRequeue(pluginChanged)` retries at most `_maxPluginSwitches = 3` times
    in a row per chunk (each lost chunk may have been billed), then fails.
  - `ChunkRequeue(busy)` retries once per chunk.
- **Config-save retry (`plugin_config_epochs.dart`):** While jobs exist for an
  `installId`, `PluginConfigEpochs` watches its config stream (ignoring the
  initial baseline emission) and increments an epoch on every save. Failed jobs
  started in an older epoch retry once automatically when the user saves updated
  settings (e.g., fixing an API key).

## Runner interface and failure mapping

`TranslateRunner` (`lib/src/lyrics/data/translation/translate_runner.dart`) is
the **only** caller of `PluginRunner` for translation (`PluginKind.translate`
and `PluginKind.aiTranslate`).

- **Privacy & config rule:** Sets `logInput: false` (lyric text is never logged
  anywhere in `translation/`), sends `timeout` from the plugin's `timeoutSec`,
  and **never** passes `configAppend` (model, style, and custom instruction are
  stored in plugin config and read by the plugin itself).
- **Sticky fault rule:** Uses shared `classifyFault` ([plugins.md](plugins.md)).
  A valid translated chunk is kept even if a fetch error occurred, but a
  rejected output or a pure echo (`chunk.isEcho`) paired with a sticky fault
  maps to that fault rather than `invalidResponse` / echo.

| `RunOutcome` / `RunFaultKind` | `ChunkResult` / `TranslationFailure` |
|---|---|
| `RunOk` (valid, non-echo or no sticky fault) | `ChunkDone(chunk)` |
| `RunOk` (rejected) | `reportRejectedOutput` -> sticky fault or `invalidResponse` |
| `RunOk` (`isEcho` + sticky fault) | `ChunkFailed(sticky)` |
| `RunCancelled(caller)` | `ChunkCancelled` |
| `RunCancelled(pluginChanged)` / `RunBusy` | `ChunkRequeue` (`pluginChanged` / `busy`) |
| `RunPaused` / `rateLimited` | `TranslationFailure.rateLimited(until)` |
| `RunNeedsConfig` | `TranslationFailure.needsConfig(fieldTitles)` |
| `RunUnavailable(notInstalled)` | `TranslationFailure.pluginGone()` |
| `quota` / `auth` | `quota` / `badKey` |
| `network`, `timeout` | `network` |
| `invalidOutput` | `invalidResponse` |
| `server`, `blockedHost`, `notConsented`, `invalidRequest`, `gone`, `unsupported`, `restricted`, `live`, `internal`, `packageUnreadable`, `noScript` | `server` |

### Other chunk scripts (`ChunkScript`)

`TranslateRunner` takes a `ChunkScript` (script name, plugin kinds, input,
output reader); the default is `TranslateScript`. `RomanizeScript`
([plugin-host-api.md](plugin-host-api.md#romanize-scripts)) runs on the same
jobs, chunking, retries and cancellation: its `texts` hold one JSON reading per
line (`''` for an unusable one), and `PluginTranslationServices(reading: true)`
reads the `romanize` block and compares only model and plugin version. Its cache,
state and rules for when lyrics are sent are in
[lyrics.md](lyrics.md#ai-plugin-readings); it has no settings UI yet.

Behaviour of the engine, for both scripts:

- A run waiting for the plugin gate or a runtime slot keeps its place in the
  queue. Once it has both, just before the engine starts, it is dropped unsent if
  nobody wants the job any more (`PluginRunRequest.stillWanted`; a view that came
  back in time keeps it), or ends as `pluginChanged` if the installed version is
  no longer the planned one (`expectedVersion`) and the job re-reads the plugin.
  A sent run finishes and is cached. Closing the engine cancels forced runs.
- At most 20 failed jobs nobody watches keep their lyrics; older ones keep only
  the failure, so showing the song again does not run it. "Thử lại" rebuilds the
  job from the current lines; a settings save clears the mark.
- A cache row with a damaged `lines_json` (not a map of strings, or an empty
  one) is never complete, `newestOther` skips it, and the next write inherits
  nothing from it.

## UI contracts, entry points, and Free vs Pro

- **Per-line slicing (`line_translation.dart`):** `TranslatedLineScope` watches
  `trackTranslationProvider(trackId).select((v) => lineTranslationOf(line, v))`
  so an arriving chunk rebuilds only the lines it populates (and skips blank
  gaps, echoed lines, and `StatusSame` / `StatusIdle`). `TranslationPlaceholder`
  renders pending shimmer bars while `!status.background`. `SungLine`
  (`now_playing_sung_line.dart`) applies the same slice to the line of the phone's
  Now Playing, under the cover or the title. The card's lyrics page shows it
  only while the card's row is tall and that page is the one shown; in the
  compact row it shows none and asks for none.
- **Re-anchoring (`synced_lyrics_translation.dart`):** `watchTranslationHeights`
  listens for changes to `(map, foregroundLoading, installId, settingsJson)` and
  re-anchors `SyncedLyricsView` so taller translated lines do not drift off
  `lyricsAnchor`.
- **Credit line (`lyrics_credit_line.dart`):** `LyricsCreditLine` (mounted at
  the end of both `SyncedLyricsView` and `PlainLyricsView`) formats
  `translationCreditText` (`lib/src/lyrics/ui/translation/translation_credit.dart`)
  only when `translatedTrack != null` (when translation is off it watches
  nothing).
- **Translate again in the modal (`translate_service_row.dart`):** the preview
  holds lyrics only. ↻ sits on the service row while a whole translation of
  the chosen service is shown (not for another service's copy or a half-done
  run), and is a spinner while that runs in the background.
- **Passive entry-point invariant (`shown_translation.dart`, `translate_entry_state.dart`):**
  `TranslateButton`, `TranslatePill`, and `MenuItemId.translate` watch
  `translateEntryProvider`, which reads the passive board
  `shownTranslationProvider` and **never** watches `trackTranslationProvider`
  (so entry points alone never start or bill a translation). Only mounted lyrics
  views wrapped in `TranslationPresence` watch `trackTranslationProvider` and
  publish to `shownTranslationProvider`.
- **Modal & background re-translate (`translate_frame.dart`, `translate_retranslate.dart`):**
  `TranslateModalControl` tracks the modal route and pushed sub-pages (service,
  target language, AI tune) so `closeAll()` dismisses the entire stack cleanly.
  `retranslateInBackground` keeps `trackTranslationProvider(id)` listened via
  the container (with a `retranslateStartWait = 5 s` guard) so closing the modal
  mid-run does not drop the forced re-translation, and shows a snackbar on
  `StatusReady` only when the shown row was written since the tap (`madeAt`).
- **Commands (`translation_commands.dart`):** `TranslationCommands` exposes 10
  methods (`toggle`, `setService`, `setDisplay`, `setTarget`, `retranslate`,
  `retry`, `cancelRetranslate`, plus `setModel`, `setStyle`, `setNote` writing
  the plugin's `model`, `style`, and `customInstruction` config keys).
- **Free vs Pro:** Per-track target language (`track_translation_prefs`) and
  global AI model/style/note tuning are public. Per-song translation note and
  per-song service override remain in `hilody-pro`.

### Transliteration in the Translate lyrics modal

The Transliteration block (`translate_phonetic_row.dart`, sub-pages in
`translate_phonetic_pages.dart`) is shown for lyrics detected as Japanese,
Chinese or Korean, whether or not they were ever translated. It has this song's
switch and style, then the source row while the switch is on. The preview shows
the reading of its line in that style; the song's script locale is set on the
lyric text only. With transliteration off globally, one row links to Settings ›
Lyrics › Transliteration.

Per-song choices are written through `ReadingCommands`, which changes only the
part the user touched, inside one transaction. Turning the switch on while the
style of every song is "off" also stores the language's default style.
Option names live in `ui/reading/reading_names.dart`, shared with the settings
page.

With the AI plugin as source:

- The source row (`translate_reading_row.dart`) shows the chosen plugin and
  what it is doing: not chosen (also a removed plugin), running, or ↻ (retry
  after a failure, else a background re-run). Nothing to run shows no ↻; a
  `yue` song says the AI cannot read Cantonese yet. A failure adds the strip
  under the row (`readingFailureText`).
- The source page stays open on "AI plugin" and lists the plugins that can
  read. Tapping one writes this song's source and plugin together.
- A background re-run is reported done only when a new row was written
  (`TranslationView.madeAt`), so "Cancel" says nothing.
- The bottom bar offers to transliterate again when the model or plugin version
  differs, also with translation off; the translation's bar comes first.
