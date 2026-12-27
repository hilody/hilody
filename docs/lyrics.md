# Lyrics (offline, loading, and views)

Read when modifying embedded-lyrics extraction, LRC decoding/parsing, local
lyrics loading/caching, unified `TrackLyrics` state, Now Playing lyrics views,
Song Info lyrics, or Settings › Lyrics. Covers `rust/crates/hilody_media/src/tags/`,
`rust/crates/hilody_bridge/src/api/lyrics.rs`, `lib/src/lyrics/` (offline core
and UI), and `lib/src/screens/settings/ui/lyrics/`. See also
[lyrics-online.md](lyrics-online.md),
[lyrics-translation.md](lyrics-translation.md), [database.md](database.md),
[playback.md](playback.md), and [ARCHITECTURE.md](../ARCHITECTURE.md).

## Overview, composition-root seams, and layer boundaries

```text
Audio file / .lrc ──► Rust read_embedded_lyrics / lrc_file_read
                             │
                             ▼
     LyricsLoader (TagReadQueue + PathFlights + LyricsReadCache)
                             │   CloudLyrics (Subsonic / WebDAV .lrc)
                             ▼     │ (cloud + lookup:true + no pin)
  DB (watchLyricsFacts, pins, cache, rejects) ──► resolveLyricsState(lookup:)
                             │                       ▲
                             ▼                       │ (playing + lookup:true)
       TrackLyrics (11 states, + introGap)   OnlineLookups / SourceLyricsPort
                             │
              ┌──────────────┴──────────────┐
              ▼                             ▼
  Now Playing / Lyrics views        Song Info / Song menu
  (trackLyricsProvider,             (storedTrackLyricsProvider,
   SyncedLyricsView, SungLine)       LyricsSongEntry)
```

- **Composition-root wiring (`lib/hilody.dart`):**
  1. `LyricsExtension` (`lib/src/lyrics/lyrics_extension.dart`) registers
     `SongDetailSection(id: 'lyrics')` (`SongInfoLyricsSection`).
  2. `localLyricsReaderProvider` overridden with `NativeLocalLyricsReader()`.
  3. `songLyricsEntryProvider` overridden with `const LyricsSongEntry()`
     (provides the song menu's "Lyrics source" subtitle and opens per-song
     lyrics without `library/` importing `lyrics/`).
  4. `translationAppLanguageOverride` bridges `appLanguageProvider` to
     `translationAppLanguageProvider` (see
     [lyrics-translation.md](lyrics-translation.md)).
  5. `sourceLyricsOverride` binds `sourceLyricsPortProvider` to
     `onlineSourceLyricsProvider` (see [lyrics-online.md](lyrics-online.md)).
  6. `cloudLyricsOverride` (in `cloudAppOverrides`) binds `cloudLyricsProvider`
     (default `NoCloudLyrics`) to `cloudLyricsServiceProvider` (`CloudLyricsImpl`,
     see [cloud.md](cloud.md)).
- **Layer import contract:**
  - Only `lib/src/lyrics/data/native_local_lyrics_reader.dart` imports
    `lib/src/rust/`.
  - `lib/src/lyrics/state/` legitimately imports `lib/src/database/`
    (`database_providers.dart`, `app_database.dart`, `tables.dart`) to wire
    DB-backed stores and queries into Riverpod providers (7 files).
  - Known boundary leak: `lib/src/lyrics/ui/song_lyrics_entry_impl.dart`
    imports `lib/src/database/app_database.dart` directly because
    `SongLyricsEntry.label` receives `AppDatabase`.

## Embedded lyrics reader and bridge (Rust)

- **Format routing (`rust/crates/hilody_media/src/tags/lyrics_reader.rs`):**
  Probes content first (extension hint as fallback) using lofty with
  `ParsingMode::BestAttempt`, `read_cover_art(false)`, `read_properties(false)`.
  Formats carrying lyrics data that lofty's generic `TaggedFile` drops are read
  as concrete types (`lyrics_reader/extract.rs`):
  - **ID3v2 formats (`Mpeg`, `Wav`, `Aiff`):** extracts binary `SYLT` frames
    and case-insensitive `TXXX:LYRICS` / `TXXX:UNSYNCEDLYRICS` fallback text.
  - **Vorbis formats (`Flac`, `Vorbis`, `Opus`):** extracts case-insensitive
    `UNSYNCED LYRICS` (with space, written by foobar2000) as fallback text.
  - **All other formats:** generic `Probe::read()`.
  Assembly prefers generic `ItemKey::Lyrics` then `ItemKey::UnsyncLyrics`
  (primary tag first, then other tags) over concrete fallback text; `SYLT`
  lines accompany text when present. Blank text or text exceeding
  `MAX_LYRICS_TEXT_BYTES` (`1 MiB`) is dropped.
- **ID3v2 `SYLT` parsing (`rust/crates/hilody_media/src/tags/lyrics_sylt.rs`):**
  Skips frames > `MAX_SYLT_FRAME_BYTES` (`4 MiB`), normalizes non-ASCII-letter
  language codes (e.g., `\0\0\0`) to `xxx`, ignores non-millisecond timestamps
  (MPEG-frame timestamps are unsupported), prefers `SyncTextContentType::Lyrics`
  over `Other` (ignoring chords/events/trivia), joins karaoke syllable entries
  into lines, trims line breaks, caps at `MAX_SYNCED_LINES` (`10 000`) and
  `MAX_SYNCED_TEXT_BYTES` (`1 MiB`), and stably sorts by `time_ms`.
- **Broken ID3v2 recovery (`rust/crates/hilody_media/src/tags/id3_recovery/`):**
  Shared with the scanner (see [library-scan.md](library-scan.md)). When a
  concrete read of MP3, WAV, AIFF, or ID3v2-prefixed FLAC fails with a
  non-transient error, `recover` loads tags within `MAX_ID3_FALLBACK_BYTES`
  (`16 MiB`, at most `MAX_ID3_PREFIXES = 4` prefixes or `MAX_ID3_CHUNKS = 4`
  chunks scanning at most `MAX_IFF_CHUNKS = 1024` IFF chunks), bounds frame
  walks with `bound_tag` to `MAX_ID3_FALLBACK_FRAMES` (`1024`) before handing
  bytes to symphonia's `Id3v2Reader`. Non-transient failures on MP3/WAV/AIFF
  (including empty/truncated files) return recovered lyrics or `Ok(None)`;
  Vorbis/Opus/unprefixed FLAC parse failures return `Err`. Transient I/O errors
  always propagate as `Err` for retry.
- **Bridge contract (`rust/crates/hilody_bridge/src/api/lyrics.rs`):**
  `read_embedded_lyrics(path)` opens via `open_source` (rejecting FIFOs/devices
  with `Unsupported`) and spawns one dedicated named thread (`hilody-lyrics`)
  under `guarded` (never a thread pool, so a dead network mount stuck in the
  kernel cannot starve other reads). Caller waits `READ_TIMEOUT` (`10 s`). On
  timeout, the thread is marked `ABANDONED` and counted against
  `MAX_STUCK_THREADS` (`2`); while `stuck >= 2`, new reads fail immediately
  with transient `Timeout` without spawning. When an abandoned thread later
  unblocks, `EndGuard` frees its slot. Because the cap is checked at start and
  running reads are not counted, Dart callers must serialize tag reads one at a
  time (`TagReadQueue`).

## Local loading, cache, and unified state

- **Decoding & LRC parsing (`lib/src/lyrics/domain/`):**
  - `decodeLyricsBytes` (`lyrics_text_decoder.dart`): UTF-8 BOM, UTF-16 LE/BE
    BOM (unpaired surrogates -> U+FFFD), strict UTF-8, then Latin-1 fallback.
    Never throws.
  - `parseLyricsText` (`lrc_parser.dart`): caps at `maxLyricLines = 10 000`,
    `maxTimeTagsPerRow = 100`, `maxLyricsTextChars = 1 << 20` (synced and plain
    capped separately). Recognizes standard meta tags (`[offset:ms]` shifts all
    times, clamping below zero to zero). Stacked time tags duplicate the line;
    enhanced-LRC word tags (`<mm:ss.xx>`) are stripped from display text and
    populate `LyricLine.words` on the first tag copy only. Returns synced
    lyrics (stably sorted) iff at least one timed line has non-empty text;
    otherwise returns trimmed plain lines or `null`.
  - `lyricWordsOf` (`lyric_words.dart`): builds `LyricWord {start, end, from,
    to}` after `[offset:]` and sorting; `from`/`to` are UTF-16 offsets into the
    line text, without the blanks around the word. A blank piece between two
    tags only ends the word before it. A last word with no closing tag ends at
    the next later line, at most 1 s after it starts. The line has no words
    (followed line by line) when a tag goes back in time, the first word starts
    at or after the next line, every tag is before the line time, there is one
    word with no closing tag, or more than 200 words.
- **Sidecar `.lrc` reading (`lib/src/lyrics/data/lrc_file_read.dart`):**
  Stats regular files only (never opens FIFOs/dirs), enforces `lrcMaxBytes = 1 MiB`
  on stat and read (`read(maxBytes + 1)`), bounds both by `lrcReadTimeout = 5 s`.
  Permission denied and not-found are permanent (`null`); all other I/O errors
  and timeouts are transient `LyricsReadFailure`. `PathFlights` coalesces
  in-flight stats/reads per key so a stalled mount holds at most one pending
  call per path. Logs carry track ID and error kind only, never paths or lyric
  text.
- **Loader, queue & cache (`lyrics_loader.dart`, `tag_read_queue.dart`, `lyrics_read_cache.dart`):**
  - `LyricsLoader` reads embedded tags and `.lrc` (scanned locator or probed
    `<stem>.lrc` / `<stem>.LRC`) in parallel; one failing source never blocks
    the other.
  - `TagReadQueue` keeps at most 1 native tag read in flight, LIFO (newest
    waiting request next). Cancelling drops only queued requests (failing with
    `LyricsSuperseded`); running reads stay joinable.
  - `lyrics_parse_jobs.dart` offloads decode/parse to a worker isolate via
    `Isolate.run` only when input exceeds `lyricsIsolateThreshold` (`16 KiB`).
  - `LyricsReadCache` is an in-memory LRU bounded by `maxEntries = 8` and
    `maxTextChars = 4 << 20` (UTF-16 code units, not bytes), keyed by
    `(trackId, audioPath, trackRevision, lrcStat)`. Incomplete (transiently
    failed) reads are returned but never cached. `peek(trackId)` returns the
    newest cached read synchronously without touching recency (for menus).
- **Facts & user choices:**
  - `watchLyricsFacts` (`lyrics_facts_query.dart`) joins `tracks`, `sources`,
    `track_details`, `track_lyrics_choices`, and a `track_artists` subquery
    (watching all five tables), selecting `sources.uid AS source_uid` and
    producing `LyricsFacts` (including `SourceItem` for live `plugin` +
    `remote` tracks, and `CloudLyricsItem` in `cloudItem` for tracks with
    `status` `present` or `remote` of a registered cloud source, decided by its
    `CloudSourceTraits`: a recorded `track_details.lrc_locator` is asked for;
    without one, a source without file names is asked by the song's locator,
    and a source with file names only for a `remote` (unscanned, browsed) row,
    by the sibling `<stem>.lrc` path, so a scanned `present` row without a
    sidecar incurs no network request. Known-absent sidecars from Depth-1
    browse and 404 misses are cached per song for the session in
    `CloudLyricsImpl`). Audio path and playability come exclusively from
    `PlayableResolver`.
  - `lyrics_choice_store.dart` / `lyricsChoiceCommandsProvider` expose
    `setOff`, `setFile`, `clear`, and `toggle` on `track_lyrics_choices`.
    Writing a choice or flipping `lyrics.local_first` never re-reads files.
- **Selection, state machine & providers (`track_lyrics_providers.dart`, `stored_track_lyrics_provider.dart`):**
  - `pickLocalLyrics` (`local_lyrics_pick.dart`) orders: synced in preferred
    local source (`lyrics.local_first`: `tag` or `lrc`), synced in other, plain
    in preferred, plain in other.
  - `LyricsOrigin` has three values: `tag`, `lrc`, `online`.
  - `TrackLyrics` (`lyrics_status.dart`) has 11 states: `LyricsLoading`,
    `LyricsShown`, `LyricsNone` (`autoOff` | `notSearchable` | `notPlaying`),
    `LyricsOff`, `LyricsUnavailable`, `LyricsSearching`, `LyricsNotFound`,
    `LyricsNoSource`, `LyricsInstrumental`, `LyricsLookupFailed`,
    `LyricsLookupPaused`.
  - `localLyricsReadProvider(id)` (`autoDispose`, `_noRetry`) is strictly local
    (zero network work) and re-runs only when `LyricsFacts.readKey` changes.
    Any `RemoteStream`, transient `UnplayableReason.remote` or blocked cloud source
    (`sourceNotRegistered`/`sourceLocked`) returns an empty
    `LocalLyricsRead()` so cloud file lyrics, online cache, and lookup proceed;
    truly unplayable tracks return `LocalLyricsRead.unavailable(reason)`.
  - `cloudLyricsReadProvider(id)` (`autoDispose`, `_noRetry`) is a separate
    network-backed file-tier reader for `facts.cloudItem != null` on a
    `RemoteStream` with `CloudOrigin` or a `LocalCopy`. For a copy: lyrics
    embedded in it show without waiting; offline, nothing is asked until the
    network comes back; a server silent for 3 s
    (`cloudLyricsCopyWaitProvider`) counts as failed. When the embedded and the
    server tag both exist, the embedded one stays unless only the server's is
    synced. It calls `cloudLyricsProvider.fetch`
    (`CloudLyricsImpl`: `StorageProvider.fetchLyrics`, 512-entry per-session
    LRU miss cache skipping transient errors and `LyricsCertainty.lyricsUncertain`
    (Subsonic `extensionsPending`),
    per-account drop cancellation, auth failure reporting), parses via
    `parseLyricsText` (offloaded > `16 KiB`) as `LyricsOrigin.lrc` (sidecars of a
    source that `hasFileNames`) or `LyricsOrigin.tag` (others), and publishes hits to
    `_publishedCloudLyricsProvider` (128-entry LRU).
  - `resolveLyricsState(ref, id, lookup:)` backs both `trackLyricsProvider(id)`
    (`lookup: true`, starts cloud lyrics fetch when `!f.off` and no pin wins or
    `f.file` is set, waiting on `lyricsPinProvider` first so pins skip network
    work; starts online lookup only for the playing track) and
    `storedTrackLyricsProvider(id)` (`lookup: false`, never starts cloud
    fetches, online lookups, or wake timers, reusing `_publishedCloudLyricsProvider`
    if already loaded; used by Song Info and AI tools). Cloud hits merge into
    `pickLocalLyrics` so user pins win and online lookup acts as fallback.
  - `withIntroGap` (`lyrics_intro_gap.dart`) prepends a synthetic gap line at
    `Duration.zero` when synced lyrics start at or after `introGapThreshold`
    (`5 s`). Applied only on display, never stored or hashed.

### Offline lyrics settings (`lib/src/lyrics/state/lyrics_settings.dart`)

| Key | Default | Values / role |
|---|---|---|
| `lyrics.font_scale` | `medium` | `small`, `medium`, `large` (`LyricsFontScale`) |
| `lyrics.align` | `style` | `style` (left, or two sides in the chat style), `start`, `center` (`LyricsAlign`); a stored `start` or `center` is kept |
| `lyrics.style` | `list` | `list`, `chat`, `route`, `dialog` (`LyricsStyle`) or `skin:<installId>` (`LyricsStyleChoice`); picked on `/settings/appearance/lyrics-style`. A stored value this enum no longer has (`code`) reads as `list` and is kept |
| `lyrics.hint` | `false` | Typed skins and the game dialog: what is not sung yet of the sung line shows faintly. The switch shows where the drawn look takes it |
| `lyrics.chat_reply` | `false` | Chat: the translation as a reply bubble |
| `lyrics.auto_return` | `off` | `off`, `s3`, `s5`, `s10` (`LyricsAutoReturn`) |
| `lyrics.dim` | `light` | `light`, `strong`, `off` (`LyricsDim`) |
| `lyrics.local_first` | `tag` | `tag`, `lrc` (`LocalFirst`) |

Online keys (`lyrics.auto_search`, `lyrics.online_sources`) live in
[lyrics-online.md](lyrics-online.md); translation keys live in
[lyrics-translation.md](lyrics-translation.md).

## Readings (furigana, pinyin, romanization)

`lyricsReadingProvider` (`lib/src/lyrics/state/reading/`) gives the reading of
some lyrics under the effective preferences. `lyrics/` sees only the
`Romanizer` interface (text and language in, readings out, not tied to a song);
`romanizerProvider` is `RomanizerNative` over `hilody_text`.

- The words are split by language (T7) and read per language. Han-only lines
  follow the track's `language` tag (not an app guess) when it is `jpn`, `zho`,
  `cmn`, `kor` or `yue`, else the language the plugin declares, else Chinese.
  `yue` is not read on the device and asks for no dictionary: the plugin's
  reading shows as sent, under the Chinese switches and fonts. Without its
  dictionary a Japanese line holding Han has no reading; kana lines keep theirs.
- An engine error leaves the lyrics without that reading; only the error type is logged and the
  batch is not retried. Leaving the song cancels the batch. While a song is
  read again, the reading already shown stays.
- A plugin's reading (cached or kept copy) wins part by part, ruby and
  romanized line separately, and the engine fills the rest
  (`mergeLyricsReadings`, compared by primary language subtag). The "on-device
  only" source drops the plugin part.
- At the "AI plugin" source the order is bracketed readings in the words, then
  the AI plugin, then the engine, part by part. What came with the lyrics from
  a lyrics plugin is not used. A Cantonese song keeps the rule above.
- `CachedRomanizer` keeps engine batches in `lyrics_readings`, keyed by the
  hash of the texts, `engine` and the language, with the reading version
  (`hilody_text::READING_VERSION`) and the dictionary version and install. A row
  of other versions is read again only when its dictionary is still usable and the read succeeds. Japanese or Chinese
  read without a dictionary, cancelled and failed batches are not stored;
  Korean is. A damaged row is read again. **Changing what the engine produces
  requires raising `READING_VERSION`** (`tests/reading_version.rs` fails
  otherwise).

`DictEngine` (`lib/src/text/data/`) loads an installed dictionary before the
first read of its language; reads waiting together share the load. It unloads
after 60 idle seconds or on memory pressure, never during a read.
`DictStorage.release` waits for running reads and the unload, and holds later
reads until the files are settled. A dictionary that does not load, or has a
leftover load marker, is not loaded again and shows `DictError(loadFailed)`.
Installing or removing one recomputes the open song (`installedDictProvider`).

### AI plugin readings

`trackAiReadingProvider` (`state/reading/ai_reading_providers.dart`) is a
`TrackTranslation` over a second job engine (its own gate), the `romanize`
script and `AiReadingStore`.

- **Consent.** Lyrics are sent only when the source is the AI one and the user
  chose a plugin with a `romanize` script (`lyrics.reading.ai_plugin`, or the
  song's `track_reading_prefs.ai_plugin`). The choice is the pair `install_id`
  + `installed_at`: an update in place keeps it, another package under the same
  id does not. It is checked again before every chunk. A song whose own choice
  went stale does not fall back to the global one. Inputs still loading send
  nothing.
- **When.** Only while the lyrics are open: `LyricsBody` (mobile lyrics screen,
  desktop lyrics column) and the translate modal mark the track
  (`watchLyricsOpen`; a hidden subtree marks nothing, a popped route lets go at
  the pop). The sung line, the card's lyrics page and Song info only read what is
  saved. An app that is `hidden`, `paused` or `detached` has nothing open
  (`inactive`, such as a window without focus, still counts); coming back sends
  only the missing lines. Limit: on Wayland a minimised window may not be
  reported to the app, so it then still counts as shown. A re-run or retry the
  user pressed runs to its end; once it ends it gives no further right. A
  failure does not retry by itself (a saved plugin config does, while open).
- **One gate.** `ReadingJobsNotifier` answers from the state of the moment, at
  the start of a job, before each chunk, once a slot is held and on an automatic
  retry: the open lyrics of a track ask for exactly this job, with every input
  loaded (not loading again, no error), or the user pressed it, it still runs
  and its plugin is still the chosen install. The runner also refuses another
  install than the planned one (`expectedInstalledAt`). Reinstalling a plugin
  drops the old install's job and failure.
- **Two at a time.** A run sends two chunks together (`parallel: 2`), keeps each
  answer as it arrives, shows it at once, and judges the round when both are in. Music does
  not wait for them: `RunAdmission` keeps a slot for the link about to play. A chunk the
  service answers with a server error is sent again by itself, without waiting
  for the other one, after 2 s and then after 5 s: at most two resends per line
  in a run. A failure of the other chunk that the user must act on ends the
  wait (translation reports a server error at once).
- **What.** The unique lines of the song's own language, bracketed readings
  taken out; lines holding both kana and Hangul are left to the engine; no
  title or artist. Nothing for reading off, the style "off", or a `yue` tag of
  the track or the lyrics.
- **Cache.** `lyrics_readings` with `source` = `install_id`, `language` = the
  lyrics' language and `content_hash` = SHA-256 of the sent lines. A value `''`
  is a line answered unusably and is not asked again; a value that does not
  decode is dropped and asked again. A saved reading made with another model or
  plugin version reads as differing (style and note are translation's).
  Clearing the reading cache leaves the open lyrics as shown: a run keeps the
  lines it already has, and a complete reading only reads as differing after a
  model change or update until the lyrics are closed.

## Offline reading dictionaries

Opening lyrics or settings reads local state only. A download action calls
`DictDownloader.download` in `lib/src/text/data/`. Before the first verified
catalog the Japanese and Chinese estimates are 10 MB and 5 MB. Later estimates
come from the cached catalog. Korean needs no package. The lyrics prompt asks
once per language (`dictionariesPublished`); it stays through a download,
showing its progress, and returns after a failed one.
A download goes through waiting, downloading and installing; it can be
cancelled from Settings or the prompt until installing starts, and a cancelled
one reports no error.

The catalog lives at
`https://github.com/hilody/hilody/releases/download/dicts-v1/dicts.json`.
Its sibling `dicts.json.sig` is a raw 64-byte Ed25519 signature over the exact
JSON bytes. Rust verifies those bytes with the embedded public key before Dart
decodes them. An invalid signature leaves the previous cache intact. Only a
freshly verified response supplies download URLs.

Illustrative schema with a placeholder digest and example sizes (no live asset)

```json
{
  "version": 1,
  "sequence": 1,
  "dicts": [{
    "id": "ja-ipadic",
    "language": "ja",
    "format_version": 3,
    "url": "https://github.com/hilody/hilody/releases/download/dicts-v1/ja-ipadic.zip",
    "sizeBytes": 10000000,
    "unpackedBytes": 40000000,
    "sha256": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    "licence": "IPADIC"
  }]
}
```

`sequence` is a required positive integer that grows with every published
catalog. A verified catalog with a lower `sequence` than the cached one is a
replay: it is refused with the signature error and the cache stays.

Languages are `ja` and `zh`. The engine supplies the supported format version
(`dictionary_format_version()`), asked only while a catalog is read. Extra fields are ignored. Malformed entries,
incompatible formats and URLs outside the above repository's
`releases/download/dicts-` prefix are skipped. `sizeBytes` bounds the ZIP and
`unpackedBytes` bounds the total extracted data. The network layer applies
public address checks at each hop, a 64 MiB cap, a 30-second idle deadline and
a 30-minute total deadline.
Rust hashes the ZIP in chunks, then extracts up to 64 regular files with a
combined ceiling of 256 MiB. Unsafe paths and names that repeat (ignoring case) fail the install.

Under `AppPaths.dataDir/dicts/` the layout is

```text
dicts.json                 last verified catalog for size estimates
ja.json, zh.json           current {id, version, size, installed} by language
download-<lang>-<n>.tmp    in-flight ZIP of one attempt
<id>/<sha8>.tmp/           Rust extraction in progress
<id>/<sha8>.new/           verified and synced files awaiting publication
<id>/<sha8>/               immutable files, potentially memory mapped
<id>/<sha8>.loading        engine load in progress or prior load crash
<id>/<sha8>.old/           rollback copy during same-hash repair
```

The version is the first eight lowercase SHA-256 hex digits. A missing version
directory means the dictionary is unavailable. Installation renames the staged
directory before replacing the pointer via a flushed temporary file. Opening
the catalog and every download sweep abandoned staging files and unreferenced
versions, waiting for the engine release callback before deletion. Removal
deletes the pointer first. ZIP transfers run in parallel; catalog refresh,
installation and removal run one at a time. A leftover load marker reports a
load failure. Retry downloads and extracts a fresh copy even for the same hash.
Repair and removal clear the marker. Cancellation before publication restores
the previous availability. Errors are reported through `DictStatus`.

## Views, Song Info, and Settings

- **Sizing & layout:** `KLyricsMetrics` / `KLyricsMetricsBuilder`
  (`packages/hilody_ui/lib/src/widgets/media/k_lyrics_metrics.dart`) compute
  responsive line size and padding; `lib/src/lyrics/` uses no `LayoutBuilder`
  (shell widgets outside `lyrics/` do).
- **Kind label (`LyricsKind`, `lyrics/domain/lyrics.dart`):** every place that
  names the kind of a text says one of "Karaoke" (synced, at least one line with
  word times after parsing), "Đồng bộ" or "Thường" (`onlineKindLabel`). A
  search result learns it when the plugin's answer is read
  (`LyricsBody.wordTimed`). It is a label only: scrolling and seeking follow
  `synced`.
- **Synced scrolling (`synced_lyrics_view.dart`, `synced_lyrics_scroll.dart`):**
  - `super_sliver_list` (`SuperListView` + `ListController`) is confined to
    synced lyrics so thousand-line files jump to unbuilt lines without building
    intermediate widgets.
  - Current line anchors at `lyricsAnchor = 0.4`. `playingLyricsLineProvider`
    updates a shared `ValueNotifier<int>` so playback position ticks rebuild at
    most two lines.
  - User drag/wheel/trackpad pauses auto-scroll (`takeOver`), updates
    `locateSide` (`KLocateSide`), and starts the `lyrics.auto_return` timer if
    configured. Coordinates with `KPullScope` so pull-to-dismiss gestures defer
    reveals until release. A glide that reaches its end is checked once and the
    line put right: rows laid out on the way may not be the estimated height.
  - Plain lyrics render in `PlainLyricsView`. Both views mount
    `LyricsCreditLine` at the end when showing online lyrics or a translation.
- **The synced view low on the deck (`deck_scrolling.dart`,
  `SyncedLyricsView.deck`, `lyrics_low_anchor.dart`):** a style that
  `scrollsOnDeck` (chat, train line, scene, typed lines) is shown by the view of the lyrics screen, running on
  to the edge of the screen. The sung line stands as low as its words still end
  14 above the foot (6 for a view that does not fade), with as many lines before
  it as fit whole; what stands over the words of a line too tall alone (a time,
  a wider gap) leaves at the top. Words are at 22, translations at the style's
  `deckTranslationSize`, and every line keeps within the room there is: its
  rows roll (`LineRoll`), a line not sung yet on its first rows, a sung one on
  its last. The clock runs for a line without word times only while rows of it
  are out of sight. A long wait before the first line is a line of its own.
  Under 120 (times the text scale) a row drops ruby beside a translation and
  chat its time, repeat note and rule. It takes no touch, shows no notice,
  credit or button, and is built only while its page is shown or coming in.
  `DeckTranslation` asks the first time the page is shown and holds the request
  while the song stays.
- **The ground of a skin on the deck (`deck_ground.dart`,
  `LyricsStyleLook.deckGround`):** a typed list or dialog skin paints its ground from
  under the name of the page to the edges of the screen, the system bar
  included, with the two top corners round; a dialog skin's scene stands still.
  Lyrics without times, large text and the one-line row stand on it too; there
  is none while lyrics are looked for or without any. Nothing fades on it, and
  the accent is picked against it (`KPageGround.covered`). Words that take the
  whole page (lyrics without times, large text, a list skin) start a little
  under the top of the ground (`LyricsStyleLook.wordsTop`).
- **The deck's lyrics page as words (`now_playing_deck_lyrics.dart`,
  `deck_words.dart`; the list style):** the line being sung at 23 in the
  accent colour (only one that still reads 4.5 : 1 where it is dimmed until
  sung), with its reading and translation, then up to three next lines (with
  "replace line" they show their translations too, once there); the
  first that does not fit fades out towards the edge of the screen. At the end
  of the song the lines before fill the room, a long stretch without words
  counts in the place of the line, and right to left text stands on the right.
  - **A line that does not fit rolls** (`TranslatedLineText.roll`,
    `KRollRows`): words, translation, reading and original share the height a
    whole row at a time, and each rolls inside its own rows, so the
    translation stays beside the words. Words with times go by the row the
    voice is on; any other text by the share of the line's time that has passed
    (`lyricRollRange`). Only such a line runs the clock without word times.
    With animations off rows jump and nothing is swept, unless a list skin
    marks the word being sung (`activeWord`): the clock then runs, on the deck
    and on the lyrics screen, and each word lights at once.
  - **Lyrics without times (`deck_plain.dart`):** the first five lines stand
    still under the name "Lyrics without times", each with its translation
    (the translation instead of it with "replace line"), two lines and no
    translation with large text.
  - **The low row (`DeckLyricLine`):** one row of the line and one of its
    translation, or of its reading without one, inside the height the page
    has: the rows close up first, then the second one is left out; large text
    has the words alone. A longer text rolls its row. Without times it holds
    the first line and the action, as the name already says the state.
  - A translation is asked for and kept by `DeckTranslation`: only while the
    lyrics page shows.
  - **Large text (from 160 %)** draws every style this way, with no label of
    its own and no next lines: one large row of the words and one of the
    translation or reading, or two of the words. The row of the deck wants
    `55 × scale − 21` for it and may take the room over a square cover down to
    8 (`KBottomDeck.tallRowHeights`, `tallGap`).
  - Every row has one height (a forced strut, `kRollRowHeight`), ruby and
    fallback fonts included. A rolling window is exactly the rows in sight; the
    text is drawn a little under each row's top (`KRollRows`) so the accents
    of a capital stay in it. A face taller than its row (Inter; any at 34 in
    39, text ×1.5) still loses a few pixels at the edges. The edge of a deck
    page is a little higher, for first lines that do not roll. A line with a translation on a row under 120 dp
    at 100 % text drops its ruby (`deckReading`).
- **Lyrics styles:** `LyricsBody` reads the chosen style (`lyrics.style`);
  the lyrics on the cover stay the list. The tall bottom card
  follows the style (`DeckLyrics`), the one-line card does not.
  A style changes the shell of a row and where the sung line stands; seeking,
  manual scrolling, readings and translation are shared. The view is keyed by
  the style (and, but for the list, the alignment), so a change rebuilds it at
  the sung line.
  - **What differs** is in one `LyricsStyleLook` per style (`ui/style/`):
    where the sung line stands, paddings and estimated heights, the row, the
    clock's range, a layer over the list, the layout of the whole area
    (`frame`), auto return and the bottom card. The view, the
    line and the card ask the look and never name a style. A view makes a look
    for its song and disposes it, so what is worked out about the whole song
    (stanzas, line ends) is kept there.
  - **Adding a style:** a value in `LyricsStyle`; a class in its own file under
    `ui/style/` with `row` and `deckBody`, overriding only what differs from
    the list; its case in `lyricsStyleLook` (no `default`, so it does not
    compile without one); its name, sample picture and description on the
    style page in Settings.
  - **Lyrics skins:** `resolvedLyricsStyleProvider` turns the choice into a
    built-in style plus the skin's `LyricsSpec` (none for a built-in). A skin
    still being listed draws nothing; one that cannot be read, or is gone,
    shows the list and the stored choice stays. The look of the built-in style
    takes the skin: chat colours the two sung bubbles (a sung-before bubble
    keeps 24 % of the colour), the train line its track, moved towards
    `onSurface` until it reads at 3 : 1 on the page ground. A skin never sets
    the text colour: black or white is picked (`lyrics_skin_paint.dart`). Its
    font (`serif`, `mono`) goes on the lines and the tall card, the app's font
    filling in; the one-line card and the lyrics on or under the cover have no
    style. A synced view can follow a `LyricsSample` instead of the player,
    which is how the skin preview runs.
    A skin font the app ships in one weight (VT323, Xanh Mono, Itim) is never
    emboldened (`lyricsFaceWeight`, `code_font.dart`). Chat, Train line and the
    words of the deck set a face as large as it looks next to the app's (VT323
    1.28, Alegreya 1.1, Itim 1.06, JetBrains Mono 0.88) on rows of the same
    height; a line with letters the face lacks keeps the app's size
    (`lyricsFace`). Typed lines and the game dialog scale their faces
    themselves.
  - **A `list` skin** is drawn by one of three looks (`lyricsStyleLook`): a
    `scene` by the scrolling scene, `reveal: "type"` by the code rows, any other
    by `ListSkinLook` (`list_skin_look.dart`), the list with what the skin
    declares: the ground and colours a typed skin is read for (`CodeDrawing`,
    `CodeGround`), the mark of the sung line, hidden lines, dots over a stretch
    without words and a glow. `{ "kind": "list" }` alone paints what the list
    paints. What a style paints with the words of a line goes down in
    `LyricsWordPaint`; its floors and the colour of the added rows go down in
    `LyricsDimFloor`. A skin's `align` goes over the setting
    (`LyricsStyleLook.aligned`), except low on the deck, and the alignment row
    in Settings is then off.
  - **Bouncing ball** (`reveal: "bounce"`): `lyric_hops.dart` (pure) holds the
    touches of the song and gives where the ball is at a time; `BounceBall`
    (`bounce_ball.dart`) draws it on a layer of its own in the row that holds
    it (`ballLine`: the sung line, else the next timed one it falls onto) and
    asks the rows built where their words stand (`KTextSweep.placeOf`). The
    words are swept as spans of no length, so they are painted only on a touch.
    While the clock runs, the ball in the air is drawn on every frame between
    its ticks (`LyricClock.now`); at rest or paused it asks for no frame, and
    looks once more 400 ms after the last tick, when rows that roll have
    stopped. The clock runs on to the next line (`clockRange`, `introRange`,
    and `deckSpan` on the deck).
    It also looks again when any row is built, which may move or replace the
    words it stands on while the song is paused, and it waits on its word while
    the next is not yet rolled into sight (`KRollRows.shows`).
  - **Scrolling scene** (`scene_look.dart`, `scene_layer.dart`): a `list` skin
    with a `scene` is the list without its fills, over two tiled pictures 168 dp
    wide along the right edge. `rest` (tinted) lies below the lit edge and
    `played` above it, crossing over 48 dp; each picture must be complete on
    its own. The pictures follow a row on the screen, not the scroll offset,
    which the list corrects while nothing moves. A wordless stretch of 3 s or
    more is three filling dots and the seconds left, on the page and on the deck
    (no music notes; a shorter one stays empty, and takes no room on the deck). The edge is as far down
    the sung line as it has been sung (the last line ends with its words, else
    with the song, else 5 s after it starts), comes down to the first line
    before it, and with animations off stands at the line's end. A frame costs
    the whole screen, so the edge is redrawn once it has moved 2 dp, and where
    it stops 100 ms after the clock's last move; `rest` is tinted once for each
    picture and colour, not while it is painted. Under the
    words the picture
    is baked to 10 % once after decoding (again for another width mode or pixel
    ratio; `lyrics_scene_provider.dart`), and the words stop 96 dp from the
    edge (the baked strip is a little wider); with text from 1.6× or a column under 200 dp they take
    the width and the whole strip is 10 %. Other lines and the rows added under
    every line are 70 % (68 % strong dim), the unsung part 80 %, the sung line
    in the accent (the skin's `colors.primary` or the theme's) held to 4.5 : 1
    over the veil, else `onSurface`. Lines
    without times: the pictures stand still, lit to the song's progress, on the
    deck too. On the deck synced lines are this same view, low (below), its foot
    fade over the words only. A picture
    that fails to decode shows the list and keeps the choice, and the style page
    says the skin cannot be read. A read or a decode that times out (a busy
    machine) marks nothing: the lines stand without the pictures and the
    provider tries again after 10 s, doubling up to 320 s, while some lyrics
    show the skin, and at once when they are opened anew (`lyricsSkinRetry`;
    the pictures of typed `list` and `dialog` skins too).
  - A new version of the chosen skin without lyrics stores the built-in style
    the old one stood on (`lyrics_style_follows_skins_provider.dart`).
  - **Typed lines** (`ui/style/code_*.dart`, a `list` skin with
    `reveal: "type"`; no built-in style): a line is the statement the skin
    gives, such as `name.call("words");`, typed with a caret as it is sung
    (`lyricTypedSpans`). The name is the only artist, else the title
    (`lyric_speaker.dart`, `code_name.dart`); the call comes from a fixed hash
    of the words. Always starts at the left. The first row stands at 46 %; a
    line timed word by word is followed row by row, the caret's row off the
    outer 12 %, any other line that does not fit stands as high as it has to,
    its top no higher than 12 %. A line not sung is laid out and not shown (it
    takes no press unless the user is scrolling). Translation and reading are
    comments under the line, 0.56 of the line size (14 at least) at the medium
    of their size settings. The quieter colours of a row are lifted until they
    read 3 to 1 on the page ground it is drawn on (`code_colors.dart`). Words
    that are right to left or have readings above them take a row of their own,
    closed by `);` under them. On the deck it is the same view, low, at 23 with
    no fade: the words and each comment (one row) are rolling rows under the
    name of the call, the words following a timed caret, and a sung line fades
    no further than 72 %. Lyrics without times are the same rows with no caret,
    on the deck too. The code font is JetBrains Mono cut to Latin
    and Vietnamese (`tool/subset_code_font.sh`); a text with letters of another
    script is written in the app font, as the list does (`code_font.dart`). The
    rows are drawn from a `CodeDrawing` (`code_skin.dart`: face, templates,
    colours, marks, caret, pictures). A skin's ground is painted once behind the lines
    (`code_ground.dart`), with the theme's text colours turned into the skin's;
    `ruled` and `guides` are drawn by the rows. Removing the skin goes back to
    the list.
  - **Game dialog** (`ui/style/dialog_*.dart`, `deck_dialog.dart`): the sung
    line typed in a box at the foot, with the singer's name
    (`lyric_speaker.dart`) and picture (`lyric_portrait_provider.dart`: the one
    the user chose for the artist, else the song's cover, in big cells). The
    view's list is the log: always laid out as a log and shown only while the
    user has the scroll, so opening it moves no row. Above the box stand the
    lines just sung; under it the next one. The box keeps one height for the
    song (the longest lines are measured, three rows of words at most); a line
    timed word by word that is longer turns pages with the voice
    (`lyric_pages.dart`), any other makes the box taller for that line and
    scrolls inside when still too tall. On the deck it is the box alone, 12 over the system bar (16 from the
    edge without one) and 12 from the sides (14 with a skin's frame), two rows
    of words and one of the translation, which rolls with the time of its line;
    a low row has no picture or name and one row of each, the words only under
    88 (times the text scale). Over a
    break too short to show, the line just sung stays. The log closes by itself
    (after 5 s when auto return is off), never under a screen reader; Back and
    Esc close it before the screen. Alignment and the dim level do not apply.
    The scene is the cover in big cells, blurred on a desktop tab from 900 dp.
    A skin of kind `dialog` is the same style drawn from a `DialogDrawing`
    (`dialog_skin.dart`): colours laid over the theme, frame, mark, portrait and
    a scene that slides with the song (`dialog_skin_art.dart`; its clock then
    runs over the whole song). The built-in style is the drawing that changes
    nothing. See `skins.md`.
  - **Chat** (`ui/style/`): one bubble per line. `lyricStanzas`
    (`domain/lyric_stanzas.dart`) ends a stanza at a timed empty line and cuts
    a run of more than six lines at its longest wait; stanzas take sides. A
    music-only stretch of 3 s or more has a bubble that counts down. The foot
    of the sung bubble stands at 72 % of the height (a row too tall for that:
    its top at 12 %). A bubble only changes `onSurface` and `LyricsDimFloor`
    for the words inside it. With `lyrics.chat_reply` on and a translation shown
    under the lines (not replacing them), the translation is a second bubble,
    every line is on the first side and the foot stands at 84 %; the two bubbles
    are one button for a screen reader. On the deck it is the same view, low
    (below); the translation stays in the bubble whatever the setting says.
  - **Train line** (`route_row.dart`, `route_train.dart`): each line is a
    station with its time, and a note train runs down the track, reaching the
    next station as the next line starts (a stretch without words under three
    seconds belongs to the line before it). A row's track is only passed or not;
    the part being run and the train are one layer over the list
    (`SyncedLyricsList.over`), which measures the rows while it paints
    (`lyrics_row_geometry.dart`). The layer is drawn again after a scroll, a
    change of line or of row heights, and for `LyricClock` only when the train
    has moved by a screen pixel; the clock runs for every line, word times or
    not. A stanza sung again starts at a double ring with its count, a
    music-only stretch is dashed and counts its seconds, the last line has no
    track on. The sung station stands 34 % down; its name is in
    `KGroundAccent` and the others are drawn at 0.8 (their boxes keep the full
    size). The translation and readings under the sung name keep the surface
    ink, and a mouse over another name brings it to full. Centred, the track stops at the names and the train passes behind
    them; from 160 % text on the times go. With reduced motion the train waits
    at the station of the sung line. The name keeps 4.5 : 1 also where it is
    not sung yet (80 %). On the deck it is the same view, low: rows 14 apart
    (10 when low), a stretch 56 high, right to left names by the track; nothing
    there says that a stanza is sung again (chat too).
- **Word by word (`lyric_clock.dart`, `lyric_sweep.dart`,
  `sung_clock.dart`):** a synced view
  whose lines have word times sweeps its current line (`KTextSweep` around the
  text it already draws), on the lyrics screen, the desktop tab and the cover.
  Lines without word times are built as before; reduced motion sweeps nothing.
  - The line under the cover or the title (`SungLine`) and both deck cards
    (`DeckLyrics`, `DeckLyricLine`) sweep the sung line too, and its reading
    where they show one; their clock (`SungClock`) runs only while their deck
    page is shown. In the accent colour the unsung part is at 80 %, in the text
    colour at 65 %; in a chat bubble, on the screen and the card, at 80 %. A
    translation, a reply and the next lines are never swept.
  - `LyricClock` runs the reported position on by the playback speed, at most
    1 s past a report. While playing, what is shown never goes back for a
    difference within 300 ms, also after a press of play, a wait for sound or
    the last word; paused or loading, it takes the reported position. After a
    larger jump, a press of play or a wait for sound it stands until a later
    report. A timer moves it about 30 times a second, only while the watched
    range is being played, the app is shown and the place's tickers are on.
  - **A line changes at its time**, not at the next position report
    (`playingLyricsLineProvider`): between two reports one timer is set for the
    next line, `(line time − position) / speed`, at most 1 s past the last
    report. None while paused, loading or standing after a jump or a press of
    play, or with nobody watching. A report that does not yet reach the shown
    line (at most 300 ms short of it) but is not behind the report before keeps
    the line, while the next one is timed from the report; a report behind the
    report before is a seek back: it takes its line and stands until a later
    report. `lyrics/domain/position_report.dart` holds the rules it shares with
    `LyricClock`, which starts a range watched late where the song is by then.
  - **A pressed line** holds the view's `LyricClock` at the line's time until
    the seek is done, so the clock's old place never shows it as sung. Reports
    are only remembered meanwhile; after the seek the clock stands until the
    song is seen moving. A seek that fails, or finds the file being opened,
    gives the line and the clock back to the last report. Only the end of the
    last press counts.
  - **Typed lines** (`lyric_typing.dart`, `lyricTypedSpans`; typed skins): the spans of a `KTextSweep` at `unsung: 0`, one character as
    displayed at a time, the characters of a word sharing its time evenly.
    A word of a joining script (Hebrew, Arabic, Indic, Mongolian) and a
    furigana cell light whole; text added before the first word shows from the
    start and text after the last one when that word ends. Without word times
    everything shows at once: no time is guessed.
  - Unsung text is at 65 % (80 % over the cover, in the accent colour and in a
    chat bubble). Furigana is swept with its
    base text; the reading line under it follows `readingSweep` (segment
    alignment), so a reading without segments is not swept. Both are at full
    `onSurface` once sung. With "replace line" the small original and reading
    are swept, the translation is not.
  - A right to left line is laid out right to left and keeps its side.
- **Phone lyrics screen held sideways (`isLowLandscape`):** a one-line 48 dp
  header (title · artist, no cover), lyrics of 22 dp with the system text size
  capped at 150 % (lyrics only), `Previous · Play/Pause · Next` in a column on
  the right, and a 3 dp read-only progress line instead of the footer. Turning
  the phone keeps the synced view's state: while the user scrolls, the line
  they were reading stays at the anchor (`keepPlaceAfterLayout`); plain lyrics
  keep the share scrolled.
- **Phone Now Playing lyrics (`now_playing_lyric_line.dart`,
  `now_playing_deck_line.dart`, `lyrics_hidden_provider.dart`):** the setting
  `lyrics.now_playing_place` (`under` by default, `cover`, `title`, `card`)
  chooses where the phone puts them: the other side of the cover
  (`LyricsBody` with `KLyricsSurface.cover`, which always returns to the sung
  line after 5 s, or the state with its sentence and action; the menu's Show /
  Hide turns the cover), `NowPlayingLyricLine` under the cover, its
  `underTitle` form (one start aligned line per part beside a bar, translation
  13 at most) under the title, or `DeckLyricLine` as a page of the bottom card.
  The lyrics side shows the saved AI readings and never asks for a new one;
  translation works there as on the other places.
  A low screen draws the card whatever is chosen
  ([shell-and-navigation.md](shell-and-navigation.md)). States and their
  actions come from `NowPlayingLyricState`. Hiding the block
  (`lyricsHiddenProvider` / `lyricsBlockHiddenProvider`) tracks the current
  `(entryId, trackId)` (adopting the durable DB entry ID once when an ephemeral
  negative ID settles) and ends when another queue entry plays; a Hide made on a
  status row also ends when synced lyrics arrive, "Hide lyrics" of the ⋮ menu
  (`untilNextEntry`) does not.
- **Song Info & Song Menu:**
  - `SongInfoLyricsSection` (`lib/src/lyrics/ui/song_info/song_info_lyrics_section.dart`)
    watches `storedTrackLyricsProvider(id)` (zero network/plugin runs) and opens
    `showFullLyrics` or the per-track lyrics modal.
  - `LyricsSongEntry` (`song_lyrics_entry_impl.dart`) reads DB choice/pin plus
    `lyricsLoaderProvider.peek(id)` (never reads audio or `.lrc` files for a
    menu) and opens `showLyricsForTrack(context, id, followsPlaying: false)`.
- **Settings › Lyrics (`lib/src/screens/settings/ui/lyrics/`):**
  - Deep-link locations declared in `lib/src/lyrics/ui/lyrics_settings_link.dart`
    so `lyrics/` never imports `screens/`: `/settings/lyrics`,
    `?section=sources`, `?section=translation`, `/settings/lyrics/reading`
    and `/settings/plugins?kind=lyrics`.
    `LyricsSettingsPage` waits for `lyricsSourcesLoadedProvider` (`revealReady`)
    before scrolling to a deep-linked section.
  - Sections in order: `LyricsReadingSection` (the link to transliteration
    settings), `LyricsFindSection` (`lyrics.auto_search`
    switch, `lyrics.local_first` picker, `SoonRow` auto-save),
    `LyricsSourcesSection` (reorderable toggle list with pinned `playing-source`
    row + lyrics plugins, and add-source link), `lyricsWhereSection` (`SoonRow`
    desktop floating / mobile lock screen), `LyricsTranslationSection` (see
    [lyrics-translation.md](lyrics-translation.md)), `lyricsSpeechSection`
    (`SoonRow` speech-to-lyrics).
  - `LyricsStylePage` (Settings › Appearance › Lyrics style,
    `/settings/appearance/lyrics-style`): the styles in one `KPreviewStrip`,
    applied at once with Undo, with what the chosen one does and its own
    switches in the same frame; under it `LyricsDisplaySection`, the rows every
    style shares (alignment, text size, dimming, auto return, the mobile
    keep-awake `SoonRow`). `/settings/appearance/lyrics-style/all` is the grid
    of every style; a choice there applies and goes back.
  - `NowPlayingSettingsPage` (Settings › Appearance › Now Playing, phone,
    `/settings/appearance/now-playing`): the cover kind and where the lyrics
    go, one row of cards each. The Now Playing ⋮ menu opens it on the root
    navigator at the lyrics row (`?section=lyrics` does the same by location).
  - The old locations `/settings/lyrics/style`, `/settings/lyrics/now-playing`
    and `/settings/appearance/now-playing-cover` redirect to the new pages.
  - `ReadingSettingsPage` at `/settings/lyrics/reading` controls transliteration
    by language, text size, source and on-device dictionaries. With the AI
    plugin as source, `ReadingPluginRow` chooses the plugin of every song;
    choosing only stores it. Off there is off
    for every song; one song's own choice (style, source, switched off) is made
    in the Translate lyrics modal (see
    [lyrics-translation.md](lyrics-translation.md)). Its data row
    uses the `StoredData` interface to measure and clear `ReadingCache`.
    Clearing removes generated readings and plugin readings from cached online
    lyrics in one transaction. Kept lyrics retain their own copies. On-device
    readings regenerate on opening lyrics. Plugin readings require a new search. AI
    plugin readings need the plugin to be asked again.
