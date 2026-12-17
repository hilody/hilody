# System architecture: lyrics

## Embedded lyrics reader

Code: `rust/crates/hilody_media/src/tags/lyrics_reader.rs` (flow, types) and
`lyrics_sylt.rs` (ID3v2 `SYLT` frames). Plain Rust, no FFI, no threads. The
caller opens the file and passes it with an extension hint:

```rust
read_lyrics(file: File, ext_hint: Option<&str>) -> Result<Option<EmbeddedLyrics>, MediaError>
```

`EmbeddedLyrics { text: Option<String>, synced: Vec<SyncedLine> }`,
`SyncedLine { time_ms: u32, text: String }`. At least one part is present.
Per-word times are not kept.

### Flow

One lofty `Probe` per file: the extension hint picks the format to try first,
`guess_file_type` sniffs the content and decides. Options: no cover art, no
properties, `ParsingMode::BestAttempt`.

- MP3, WAV, AIFF: the probe is turned back into the reader, rewound and read
  as the concrete file type (`MpegFile`, `WavFile`, `AiffFile`). The concrete
  ID3v2 tag keeps what the generic tag drops: binary `SYLT` frames and `TXXX`
  user text.
- MP3, WAV, AIFF, FLAC: when that concrete read fails for a reason that is
  not a transient I/O error (a frame lofty refuses fails the whole tag; a
  damaged APE or ID3v1 trailer also fails the read, and then an intact ID3v2
  tag is recovered in full), the file's ID3v2 tags are read again with
  symphonia (`lyrics_reader/recover.rs` finds them, `lyrics_reader/id3_fallback.rs`
  takes the lyrics from the frames, over the shared `tags/id3_recovery/`; tag
  bounding in `id3_recovery/bound.rs`; see below). A file that reads never
  reaches it.
- FLAC, Ogg Vorbis, Opus: read the same way as `FlacFile`, `VorbisFile`,
  `OpusFile`, to reach the Vorbis comments the generic tag drops (keys lofty
  does not map). Their parse failures stay errors (see Error outcomes), except
  a FLAC behind a broken ID3v2 prefix.
- Every other format: `probe.read()`, generic tag only.

### Plain text

Keys `Lyrics` then `UnsyncLyrics`, in the primary tag first, then in the other
tags of the file (for example an APE tag on an MP3). The first value that is
not blank and at most 1 MiB (`MAX_LYRICS_TEXT_BYTES`) wins; blank or oversized
values are skipped and the search goes on.

Fallbacks from the concrete file, used only when the generic search found no
text (same blank and size rules, the first usable value wins):

- ID3v2 (MP3, WAV, AIFF): `TXXX:LYRICS` or `TXXX:UNSYNCEDLYRICS` (description
  matched ignoring ASCII case, LYRICS first).
- Vorbis comments (FLAC, Ogg Vorbis, Opus): foobar2000's `UNSYNCED LYRICS`
  (with a space; key matched ignoring ASCII case). `LYRICS` and
  `UNSYNCEDLYRICS` are mapped by lofty and found by the generic search. An
  ID3v2 tag in front of a FLAC stream is part of the generic tags, so its
  `USLT` wins over `UNSYNCED LYRICS`.

Formats read through the generic tag only: MP4/M4A, APE, WavPack, Speex, and
the non-ID3 tags of MP3/WAV/AIFF.

### Broken ID3v2 tag (MP3, WAV, AIFF, FLAC)

Where the tags are looked for (`lyrics_reader/recover.rs`), in file order; the
first tag with lyrics wins:

- MP3: the ID3v2 tags in a row from offset 0 (`id3_recovery/prefix.rs`, at
  most 4, each by its declared size plus the v2.4 footer).
- WAV and AIFF: the top-level `id3 `/`ID3 ` chunks (`id3_recovery/iff.rs`,
  at most 4 chunks among at most 1024 chunk headers, walked like lofty walks
  them; only headers are read, `data`/`SSND` is seeked over). A tag is never
  read past its chunk; a chunk cut short by the end of the file gives the
  bytes it holds.
- FLAC: the ID3v2 prefixes as for MP3. When `fLaC` and a STREAMINFO block
  header sit exactly where the last prefix ends (no scan for a mis-sized
  tag), the stream is read again with lofty through an offset view
  (`id3_recovery/views.rs`, no copy of the file) as if the prefixes were not
  there: its Vorbis lyrics (`LYRICS`, `UNSYNCED LYRICS`, same rules as a
  healthy FLAC) come first, then the prefixes' frames.

All tags of one file share one `MAX_ID3_FALLBACK_BYTES` budget.

symphonia's ID3v2 reader keeps the frames it read before a structural error
(a frame header or size that makes the rest of the tag unreadable) and skips
the remainder of the tag. A frame whose content cannot be parsed (for example
a text encoding byte it does not know) is skipped alone and later frames are
still read. From the kept frames the fallback takes: the first usable `USLT`
text, else `TXXX:LYRICS` / `TXXX:UNSYNCEDLYRICS` (description matched ignoring
ASCII case), same blank and size rules as above; and the best `SYLT` frame
through the same parser as the normal path.

ID3v2.2, 2.3 and 2.4 are read (symphonia keeps the three-letter ids of 2.2:
`ULT`, `TXX`, `SLT`).

The tag is read into memory at most `MAX_ID3_FALLBACK_BYTES` (16 MiB). The
copy handed to symphonia is bounded first, because symphonia logs a warning
for each frame it skips and a hostile tag can hold millions of them:

- the declared size is lowered to the bytes held (a hostile header, or a file
  cut short), so no size check inside the parser trusts the header;
- a tag-level unsynchronisation (ID3v2.3 and older) is undone in the copy;
- the frames are walked by their on-disk sizes, and the tag is cut before
  padding, after `MAX_ID3_FALLBACK_FRAMES` (1024) frames (empty frames count),
  or before a frame header that does not fit. Lyrics frames after that point
  are not recovered.

What it does not recover: frames after the first structural error; a FLAC
whose `fLaC` is not exactly at the end of its prefixes (only the prefixes'
frames, else an error). The library scan recovers the title and other tags
from the same broken tags (`tags/tags_fallback.rs`, see
[system-architecture-library-scan.md](./system-architecture-library-scan.md)
› Rust: tags).

### Synced lyrics (`SYLT`)

- Only binary `SYLT` frames with millisecond timestamps and non-empty content;
  frames timed in MPEG frames are ignored.
- A frame typed as lyrics wins; otherwise the first frame typed "other" is used;
  other types (chords, events, trivia) are ignored.
- A language code that is not three ASCII letters is replaced by `xxx` before
  parsing (lofty refuses it).
- Two layouts: one entry per line, or one entry per syllable (karaoke) where an
  entry starting with `\r` or `\n` opens a new line; syllables are joined and the
  line takes the time of its first syllable. The check ignores the first entry.
- Only `\r` and `\n` are trimmed from line ends.
- Caps, applied in frame order: 10 000 lines (`MAX_SYNCED_LINES`) and 1 MiB of
  text over all lines (`MAX_SYNCED_TEXT_BYTES`). Then a stable sort by time.

### Error outcomes

| Case | Result |
|---|---|
| No lyrics, blank or oversized lyrics, no tag | `Ok(None)` |
| MP3, WAV or AIFF whose concrete read fails (broken ID3 tag or file, including an empty or truncated file), not transient | The ID3v2 fallback's result: the lyrics kept before the first structural error of the first tag (MP3 prefix, WAV/AIFF chunk) that holds any (within the frame cap), else `Ok(None)`. Plain text stored elsewhere (an APE tag, RIFF INFO) is not read |
| FLAC whose concrete read fails behind ID3v2 prefixes, not transient | `fLaC` exactly after them and the stream reads: as a healthy FLAC (Vorbis lyrics, else the prefixes' lyrics, else `Ok(None)`). Otherwise the prefixes' lyrics, else the original `Err` |
| ID3v2 fallback: I/O error that is transient | `Err(MediaError::Io)` |
| Concrete read fails with a transient I/O error, or rewind fails | `Err(MediaError::Io)` |
| Sniffing the content fails | `Err`, via `errors::from_sniff_error` |
| FLAC without an ID3v2 prefix, Ogg Vorbis, Opus, other formats: parse fails (unknown format, corrupt, empty or truncated: `Io` `UnexpectedEof`, I/O) | `Err`, via `errors::from_parse_error` |

### Known gaps

- `SYLT` is read only from ID3v2 in MP3, WAV and AIFF; none in FLAC, MP4 or APE.
- A broken ID3 tag: only the frames before the first structural error are
  recovered (MP3, WAV, AIFF, FLAC prefix). A FLAC or MP3 whose declared tag
  size is wrong (`fLaC` or the audio not where the tag ends) recovers only
  the prefix frames: no forward scan. Plain text stored elsewhere in the same
  file (an APE tag, RIFF INFO, AIFF text chunks) is dropped. Covers from a
  broken ID3 tag are not read.
- A `SYLT` frame body over 4 MiB (`MAX_SYLT_FRAME_BYTES`) is skipped; below that lofty parses the whole frame before the line caps apply.

## Bridge API

Code: `rust/crates/hilody_bridge/src/api/lyrics.rs`; Dart binding
`lib/src/rust/api/lyrics.dart` (generated).

```rust
pub fn read_embedded_lyrics(path: String) -> Result<Option<EmbeddedLyricsDto>, NativeError>
```

Plain (async on the Dart side), not `#[frb(sync)]`. DTOs:
`EmbeddedLyricsDto { text: Option<String>, synced: Vec<SyncedLyricLineDto> }`,
`SyncedLyricLineDto { time_ms: i64, text: String }`.

The path is opened with `open_source` (regular files only), the extension
(lowercased) is the format hint. `Ok(None)` means the file has no lyrics.

| Error kind | Transient | When |
|---|---|---|
| `NotFound`, `PermissionDenied` | no | open failed |
| `Unsupported` | no | not a regular file (directory, FIFO, device) or unknown format |
| `Corrupt` | no | the content is corrupt (parse failed, or the sniff/rewind reported invalid data) |
| `Io` | by cause | read failed; for formats other than MP3/WAV/AIFF a truncated or empty file gives `UnexpectedEof` (permanent, not `Corrupt`; on MP3/WAV/AIFF it is `Ok(None)`); also: thread could not start, or ended without a result (both transient) |
| `Panic` | no | the parser panicked (caught by `guarded`) |
| `Timeout` | yes | no answer within 10 s, or refused at once while two earlier reads are still stuck |

Threading: each call spawns its own thread (`hilody-lyrics`, 8 MiB stack) and
waits at most 10 s (`READ_TIMEOUT`). No pool. A read blocked in the kernel
(dead network mount) cannot be cancelled; the caller gets `Timeout` and the
stuck thread is left behind, because a pool would let one dead mount block
every later read. The leak is bounded: at most `MAX_STUCK_THREADS` (2) threads
may be abandoned past their timeout at once. While that many are still
blocked, a new read returns a transient `Timeout` without spawning (retry
later). A thread that finally ends frees its slot, so a recovered mount
recovers the reader. The cap is checked when a read starts and only abandoned
threads count, so reads still within their timeout are never refused; reads
started at the same time can push the stuck count past the cap, up to the cap
plus the reads in flight. Callers should run one read at a time.

## Dart side: readers

Code: `lib/src/lyrics/` (`domain/`, `data/`, `state/`). Only `data/` imports
`lib/src/rust/` and `database/`; `domain/` is pure Dart.

- **Model** (`domain/lyrics.dart`): `Lyrics { lines, synced, origin }`,
  `LyricLine { time, text, words }`, `LyricWord { start, text }`. `origin` is
  `tag` or `lrc`. Enhanced-LRC word times (`<mm:ss.xx>`) fill `words`; views
  ignore them (karaoke later). `Lyrics.lineAt(position)` is a binary search
  (`-1` before the first line or when not synced).
- **Parser** (`lrc_parser.dart`): time tags are scanned with an index
  (`matchAsPrefix`), so a row costs linear time. Caps: at most 100 time tags
  per row (the rest stays text), 10 000 lines, 1 MiB of line text in total
  after tags repeat a line (the first line that would pass it, and every
  later one of that kind, is dropped; synced and plain lines are capped
  separately). Known meta keys only (`[Chorus: X]` stays text); `[offset:ms]`
  anywhere applies to lines and words. Plain text trims blank edges.
- **Decoder** (`lyrics_text_decoder.dart`): UTF-8 (BOM or not), UTF-16 LE/BE
  with BOM (unpaired surrogates become U+FFFD), else Latin-1; never throws.
- **Selection** (`local_lyrics_pick.dart`): synced in the preferred source,
  synced in the other, plain in the preferred, plain in the other. The
  preferred source is the `lyrics.local_first` setting (`tag` default).
- **Readers** (`data/local_lyrics_reader.dart`): `LocalLyricsReader` has
  `readTag`, `statLrc`, `readLrc`; failures are `LyricsReadFailure(kind,
  transient)`. The default `localLyricsReaderProvider` is the inert
  `NoLocalLyricsReader` (no I/O, so widget tests never touch files or FFI);
  `lib/hilody.dart` overrides it with `NativeLocalLyricsReader`: the tag
  through `readEmbeddedLyrics` (native `Timeout` is transient, every other
  kind permanent), the `.lrc` through `dart:io`.
- **`.lrc` file read** (`lrc_file_read.dart`): regular files only (a FIFO,
  device or folder is never opened), at most 1 MiB (also checked after the
  read), stat + read under a 5 s timeout (transient failure). Only
  ENOENT, EACCES and EPERM (errno 2, 13, 1) are permanent (absent); EIO and
  every other error are transient. The read reuses the stat taken for the
  cache key (no second stat). The `.lrc` path is the folder of the resolved audio path plus
  the file name of `track_details.lrc_locator`; without a locator
  `<stem>.lrc` then `<stem>.LRC` are probed. Logs carry the track id and an
  error kind, never a path or lyrics text.
- **Facts** (`lyrics_facts_query.dart`): `watchLyricsFacts` joins `tracks`,
  `sources`, `track_details` and `track_lyrics_choices` (track revision,
  `.lrc` locator and revision, off, and `sources.uid AS source_uid`). For live
  `subsonic` and `webdav` sources with `status IN ('present', 'remote')`, it
  populates `LyricsFacts.cloudItem` (WebDAV only when `track_details.lrc_locator`
  is non-empty so missing sidecars incur no network request). Playability and
  the audio path come only from `PlayableResolver`.
- **Choice store** (`lyrics_choice_store.dart`): `setLyricsOff` (upsert),
  `clearLyricsChoice`.

## Dart side: loading and state

- **`LyricsLoader`** (`data/lyrics_loader.dart`, app lifetime, shaped like the
  waveform loader). Per request it stats the `.lrc`, checks the cache, then
  reads tag and `.lrc` in parallel, each source independent: a failing source
  is absent and the other still shows. Tag reads go through `TagReadQueue`:
  one in flight (the bridge keeps at most two stuck threads), the newest
  waiting request next. A waiting read is dropped (`LyricsSuperseded`) only
  when its requester cancels it (`LoadCancel`, fired when the provider is
  disposed) and no other requester shares it; a newer request never drops an
  older one. A request whose requester left after its tag read started stays
  joinable. In-flight stats are shared per path and in-flight `.lrc` reads
  per path + mtime + size (the stat used for the cache key), so a dead mount
  holds at most one stuck call each and an edited file is never served an
  older read.
  Decode + parse run in `Isolate.run` above 16 KiB (tag text or `.lrc`
  bytes), inline below. Reads with a transiently failed source are returned
  but not cached; a parse failure is deterministic, so it counts as "no
  lyrics" and is cached.
- **Cache** (`lyrics_read_cache.dart`): LRU, at most 8 entries and 4 MiB of
  lyrics text. Key: track id, resolved audio path, `tracks.revision`, stat
  (path, mtime, size) of the `.lrc` actually read, so an edited or newly added
  `.lrc` is read again. `peek(trackId)` is the synchronous newest read of a
  track (for menus).
- **Providers** (`state/`): `lyricsFactsProvider(id)` (stream),
  `cloudLyricsProvider` (defaults to `NoCloudLyrics`; overridden in
  `lib/hilody.dart` with `CloudLyricsImpl`, which fetches via
  `StorageProvider.fetchLyrics`, keeps a per-session 512-entry LRU negative
  cache for confirmed misses without caching transient failures, cancels and
  drops stale in-flight results on account edits/drops via a per-account
  generation check, and reports auth failures to `CloudSyncController`),
  `localLyricsReadProvider(id)` (strictly local resolver + loader with zero
  network work; re-runs only when the file identity changes, so a choice write
  or a setting flip reads nothing; an unplayable track is
  `LocalLyricsRead.unavailable`, no I/O; any `RemoteStream` and a transient
  `remote` resolver failure read as "no local lyrics" (`LocalLyricsRead()`, no
  I/O); `unavailable` stays for tracks that cannot play — missing, hidden, CUE,
  no mount, removed source, uninstalled plugin (`sourceRemoved`), Pro-locked,
  unknown track; a cancelled request never completes, nobody consumes it),
  `cloudLyricsReadProvider(id)` (separate network-backed file-tier reader for a
  live cloud `RemoteStream(origin: CloudOrigin)` with `facts.cloudItem != null`;
  parses as `LyricsOrigin.lrc` for WebDAV sidecars or `LyricsOrigin.tag` for
  Subsonic so user pins win and online lookup acts as fallback; started only by
  lookup-enabled views when no existing pin already wins, while
  `storedTrackLyricsProvider` never starts it cold and reuses an already loaded
  value if active), `trackLyricsProvider(id)`
  (a refresh of the same track keeps what it shows; `TrackLyrics`: `LyricsLoading`, `LyricsShown`, `LyricsNone`, `LyricsOff`,
  `LyricsUnavailable`; applies the selection order and the choice),
  `playingLyricsProvider` (lyrics of the loaded entry with its entry id; loading
  right after an entry change, never the previous track's lines) and
  `playingLyricsLineProvider` (`Provider<int>`; watches the position only for
  shown synced lyrics, uses it only when its entry id matches, notifies only
  when the index changes), `lyricsChoiceCommandsProvider` (`setOff`, `clear`,
  `toggle`). Every family and both playing providers are `isAutoDispose: true` and every future / stream
  provider has `retry: null`. The views below are what watches them.
- **Settings** (`state/lyrics_settings.dart`): `lyrics.font_scale`
  (small 0.85 / medium 1.0 / large 1.2), `lyrics.align` (start / center),
  `lyrics.auto_return` (off / 3 / 5 / 10 s), `lyrics.dim` (light 0.36 /
  strong 0.20 / off 1.0, alpha of `onSurface`), `lyrics.local_first` (tag /
  lrc). Enum names; an unknown stored name falls back to the default.
- **Table:** `track_lyrics_choices` (see
  [system-architecture-database.md](./system-architecture-database.md)).

## Dart side: views (`lyrics/ui/`)

- **Sizes** (`hilody_ui` `KLyricsMetrics`, `KLyricsMetricsBuilder`): the only place a width becomes a lyrics size, so `lib/src/` has no
  `LayoutBuilder`. The builder also hands the viewport height (anchor room, resize re-reveal). Line size, side padding (the caller
  multiplies the size by the font scale setting):

  | Surface | Rule | Line | Side padding |
  |---|---|---|---|
  | `screen` (mobile lyrics screen) | width < 600 / >= 600 | 25 / 34 | 24 / 56 |
  | `tab` (desktop pane) | pane < 900 | 22 | 24 |
  | | pane >= 900, cover column shown | 28 | 40 |
  | | pane >= 900, cover column hidden (lyrics-only view) | 36 | 12 % of the pane |
  | `card` | any | 18 (plain 15) | none (card padding 16) |

  Plain lyrics are 0.7 of the line size (`KLyricsMetrics.plainScale`), line height 1.5.
- **`LyricsBody(surface, coverColumnShown, onOpenChoice)`**: watches `playingLyricsProvider` and the four display settings and picks
  `SyncedLyricsView`, `PlainLyricsView` or `LyricsStateView`. Loading is blank. The views are keyed by (entry id, lyrics): a new track
  builds a fresh view, equal lyrics keep their scroll. `onOpenChoice` is the off state's "Lời cho bài này" button (null hides it; the
  owner of the lyrics source wires it).
- **`SyncedLyricsView`**: a lazy `SuperListView.builder` (package `super_sliver_list`, MIT): only the lines near the viewport are
  built, whatever the length (up to the 10 000-line cap; a 10 000-line file froze the app when every line was built at once, including
  after a reopen, since the audio service keeps the engine and the open lyrics screen alive). Edge fade 12 % (`ShaderMask`), no
  scrollbar. One `ref.listen(playingLyricsLineProvider)` moves one shared `ValueNotifier<int>`; each built `LyricsLine` rebuilds only
  when it becomes or stops being the current line, so a line change rebuilds two lines and a position
  tick none. Lines are all the same size and w700; the current one is `onSurface`, scaled 1.02 and has a rounded `onSurface` 8 % fill (`KRadius.md`, padding on every line so its height never changes; always, every dim level, gaps too; animated with the text colour; hover/press ink shows through), the others `onSurface` at the `lyrics.dim`
  alpha; colour and scale animate over `KMotion.lyricStep`. A timed blank line is a gap: three music notes (`LyricsGapMark`, `KIcons.songs` at `KIconSize.sm`, text colour at half strength) that pulse (opacity + slight scale) only while it is
  current and animations are on (the ticker exists only then). Pressing a line (gaps too) seeks through `playerControllerProvider` and
  makes it current at once.
- **Scrolling** (`SyncedLyricsScroll` mixin, ported from the old app): the current line is kept at 40 % of the height with the view's own
  `ScrollController` only (`getOffsetToReveal`, never `ensureVisible`; an enclosing scrollable never moves), a generation counter so an
  overlapped glide cannot clear the "scrolling itself" flag of a newer one, glide `KMotion.lyricStep` (300 ms,
  `KMotion.lyricStepCurve`) for line changes, approach, auto-return and locate. The line style follows the same beat.
  Inside a `KPullScope`, the view uses a `KPullScrollController`. While `KPullScope.pulling` is true, automatic scrolling waits.
  When the pull ends, the view reveals the latest line once if still mounted and unpaused. An instant reposition takes priority over a glide.
  Font and translation sizes snap so a single layout can restore the anchor. A line that is built is revealed
  through its render object (found in a map of the built lines, no key per line); one that is not (a seek or a return from far away)
  is reached through the list's `ListController.jumpToItem`, which jumps on estimated heights and corrects them as lines lay out,
  without building the lines between: an animated move jumps three lines short of it and glides the rest. The pill's arrow side
  comes from the line's index against the list's visible range when the line is not built. A scroll the view did not start
  (drag, wheel, trackpad, keyboard) takes over: auto-scroll stops and the shared round `KLocateButton` (bottom right, arrow toward the line, tooltip "Về dòng đang hát") shows;
  the pill, or `lyrics.auto_return` (3 / 5 / 10 s, default off) after that long without input, glides back. A resize or a font-scale
  change puts the line back without a glide; with animations off every move is a jump.
- **`PlainLyricsView`**: the note "Lời thường, không có mốc thời gian: không tự cuộn." then a lazy `ListView.builder` (a blank line is
  a break); no highlight, no seek, no auto-scroll.
- **Intro gap**: `withIntroGap` (`domain/lyrics_intro_gap.dart`, applied once in `trackLyricsProvider`) adds a gap line at 0 s to synced lyrics whose first line is sung and starts at `introGapThreshold` (5 s) or later, so it is the current line during the intro (tap seeks to 0). Plain lyrics, a first line that is already a gap and mid-song silences are untouched. Line indexes always refer to this shown list. The gap exists only in the shown lyrics (`trackLyricsProvider`): saving or editing lyrics later must read the raw lyrics, not the shown list.
- **`LyricsStateView(lyrics, desktop, onOpenChoice, onFindOnline, onOpenSettings, onAddSource)`**: one `switch` over every `TrackLyrics` state, so a
  new state is a compile error. `KEmpty` (icon, title, sentence, tonal button; a button is drawn only when its callback is given).
  **Titles come from `lyricStateTitle` (`now_playing_lyric_state.dart`), the one source shared with Now Playing**, so a situation has the same name
  on every screen: "Chưa có lời trong máy" (none, automatic search off; button "Tìm thủ công…"), "Không có lời" (a song that cannot be searched,
  is not the playing one or has no local file: sentence only), "Đã tìm, không thấy lời" (not found; "Đã tìm ở N nguồn đang bật. M nguồn khác đang tắt." + "Tìm lời trực tuyến…";
  "Nguồn lời đang tắt" when every source is off), "Chưa cài nguồn lời trực tuyến" (no plugin; when the playing source answered "no lyrics" (`LyricsNoSource.missedAt`) the sentence names it:
  "<tên> (nguồn đang phát) không có lời cho bài này và chưa cài plugin lời nào." + "Cài plugin lời bài"), "Bài nhạc không lời" (instrumental; "Không phải? Tìm lời trực tuyến…"),
  "Lỗi mạng khi tìm lời" / "Nguồn lời không trả lời" / "Nguồn lời cần cấu hình" (lookup failed: `failedAreaMessage` keeps the network reason
  and retry time, shows only a scheduled retry time for unanswered requests, and keeps the configuration explanation.
  "Mở cài đặt" leaves Now Playing for Settings › Lyrics at the online sources when configuration is needed),
  "Nguồn lời đang bận" (paused: clock icon, until when), "Đã tắt lời cho bài này" (off; desktop or mobile sentence + "Lời cho bài này"). Searching is
  `LyricsSearchingView`: a `KEmpty` layout with a spinner in the icon slot (a still arc with animations off; `KEmpty` cannot hold a
  widget). `LyricsBody` wires `onFindOnline` to `openFindOnline` and `onAddSource` to `openLyricsPluginStore`.
- **`LyricsCard`** (mobile Now Playing): `surfaceContainerHigh`, radius 20, padding 16; title, short source label and an open icon;
  body = previous (dim) / current / next lines of synced lyrics at 18 (one line each, ellipsis, a gap line, or the time before the first line, is the same `LyricsGapMark` (pulsing only as the current row); the slot before the first and after the last line is empty), the plain lyrics status "Lời không chạy theo bài · Xem cả lời", or the row of a state without lyrics. The source is in the header only while lyrics show; online lyrics: the plugin icon (`PluginAvatar`, 16) before the plugin name. Primary button (semantics label "title · source", or "title · state"; when the state has an action it ends the label: "title · state. action", because iOS ignores the tap hint).
- **`NowPlayingLyricLine`** (the block under the cover of the mobile Now Playing page when the window is high enough; below that the `LyricsCard` takes its place, see the playback architecture): always centred, whatever the size and alignment settings say. Its height depends only on the text scale and the translation size (`heightFor`: 2 × (24 + 20) = 88 at 100 %), so no line, translation or state moves what is below it. `SungLine` (`now_playing_sung_line.dart`) watches the line index itself: the sung line 18 / w700 in the `KGroundAccent` colour (`primary`, stepped in HCT tone when needed to keep 4.5 : 1 on the cover tint, or `onSurface` if no step fits), each text up to two rows, "…" after that: the line, then its translation under it (or the small original above a replacing translation, or the waiting bar); notes in a gap; empty, still a button, before the first line. A new line fades in (`KMotion.lineFade`). Each text has its own direction. The sung text is not announced to a screen reader.
- **Hide lyrics on mobile**. Every non-empty status, including lyrics turned off for this song, has a separate Hide button beside the optional action below the sentence. Plain lyrics omit the preview. Loading, synced lyrics and an empty player have no Hide button.
  The app-scoped `lyricsHiddenProvider` stores one in-memory `(entryId, trackId)` pair. While hidden it follows `playingLyricsProvider`, adopting the real ID for a provisional entry of the same track. Replay keeps it hidden. A different entry, synced lyrics, the SnackBar action or Show lyrics in the mobile song menu clears the pair and releases the listener. Restarting the app also resets it.
- **States of Now Playing** (`NowPlayingLyricState.of(l10n, playing)`, `now_playing_lyric_state.dart`): one exhaustive `switch` gives the short sentence, icon, action word and `LyricTapTarget`; the line and the card draw it with the same `LyricStateRow` and run it with the same `LyricTap` (`now_playing_lyric_tap.dart`). No plugin is named. It takes `PlayingLyrics`: without a track id there is nothing to tap. A tap acts only when the song and the state it was shown for are still there, and once for a double tap. Targets: the lyrics screen; "Lời cho bài này" (not found, sources off, instrumental); a search of this song only (automatic search off); a retry (failed); Settings at the online sources (needs configuration); the plugin store (no source); lyrics on again (`LyricsChoiceCommands.clear` + toast).
- **Labels**: `lyricsSummaryLabel(l10n, summary, short:)` for local lyrics; `lyricsLabelOf(l10n, trackLyrics, short:)` for what a track
  shows (online: "NetEase · Đồng bộ", short = the plugin name, empty for every state without lyrics; lookup states: "Đang tìm…", "Chưa tìm được lời", "Nguồn lời tạm dừng").
  Strings are the `lyrics*` keys of `lib/l10n/parts/lyrics_*.arb`. `OnlineShown.fromPlaying` says the shown online lyrics are the track's own
  source's (`OnlineLyricsRef.fromPlaying`). The source button's tooltip and spoken label and the card stay "ZingMP3 · Đồng bộ" / "ZingMP3" for
  every online source; the song menu names the playing source's lyrics by the plugin alone (`onlineSourceLabel(..., nameOnly: true)`).
- **Credit line** (`LyricsCreditLine`, `lyrics_credit_line.dart`): the last list item of `SyncedLyricsView` and `PlainLyricsView`, one line of
  `bodySmall` text: "Lời: LRCLIB" for every online source (the plugin name kept with the copy), then " · Dịch bởi …" when a translation shows
  (`translationCreditText`). Local lyrics have no "Lời: …" part. The item exists when `hasCreditItem` (online lyrics or translation on);
  `index == lineCount` stays the credit. The source part is plain text: only the track with translation on watches
  `translationCreditProvider`, so lyrics with translation off start no translation work. Not on the card.

- **Translated lines**: with translation on, `SyncedLyricsView`, `PlainLyricsView`, the card's `CardSyncedLines` and `SungLine` take a `trackId` and
  show each line's translation (under it or replacing it), a bar while it is coming, a credit line after the lyrics and, on the card, a
  13 px line under the sung one; one arrival rebuilds only the lines it covers and the synced view re-anchors the sung line once. Details:
  [system-architecture-lyrics-translation.md](./system-architecture-lyrics-translation.md) § UI.

Where they are used: the card in `MobileNowPlaying`, the lyrics screen (`screens/now_playing/ui/mobile/lyrics_screen*.dart`, see
[shell-and-navigation.md](./shell-and-navigation.md#now-playing-miniplayer-and-queue-ui) Now Playing mobile) and the desktop `DesktopSidePane`.

## Dart side: "Lời cho bài này" and the source button (`lyrics/ui/`)

- **`showLyricsForTrack(context, id, {followsPlaying})`**: a bottom sheet (`showKSheet`, root navigator) on the mobile shell, a dialog
  of `KLayout.dialog` (`showKDialog`) on the desktop shell, chosen with `FormFactor`. With `followsPlaying` it closes once when the
  playing track changes or stops (Now Playing entry points); opened from a song menu it stays on its track. Every close goes through
  one guarded path (`KModalCloseOnce` in `hilody_ui`, shared with the sleep timer modal): it pops only while the modal is the current route (a later pop waits for that), and a second request (a double tap,
  a track change during the exit animation) does nothing; a waiting pop re-checks that the modal is still the current route.
- **Body** (`LyricsForTrackBody`, optional `onFindOnline`): header "Lời cho bài này" and a settings button (`KIcons.settings`, tooltip
  "Cài đặt lời bài") and a close button; a status line (`LyricsStatusLine.of`, `surfaceContainerHighest` r16: searching with a spinner,
  failed, paused, not found, no plugin, automatic search off, "Không có lời trên máy"; none for lyrics that show, off, instrumental);
  the choice rows; a divider; `LyricsFindRows`; and, outside the scroll, `LyricsOnlineBar`. Watches `trackLyricsProvider` and
  `lyricsPinProvider`; `onlineRowInfoOf(lyrics, pin)` decides the online row.
- **Playing source row** (`PlayingSourceRow`, first of the choice rows when `playingSourceInfoProvider(track)` is not null; none for a local
  track or a source without a `lyrics` script): `SelectionRow` with the plugin's `PluginAvatar` (24) and its name only. Subtitle by state:
  running (small `LyricsSpinner` + "Đang lấy lời từ ZingMP3…", dimmed, inert); found ("Đồng bộ · 3:20" / "Thường · 3:20", the length left
  out when unknown, "Nhạc không lời" for an instrumental result; a tap closes and calls `keepPlaying` in the same turn as the close, a
  failure says "Không lưu được lời", no success toast; the chosen row only closes); missed ("Không có lời cho bài này", dimmed, inert);
  failed ("Không lấy được lời · lỗi mạng / cần cấu hình / máy chủ báo quá nhiều yêu cầu / nguồn không trả lời" and a text action
  [Thử lại], `SelectionRowAction.text`, a separate target from the row; the row and the button both fetch); off ("Đang tắt · chỉ lấy khi
  bạn bấm") and notAsked ("Chưa lấy · bấm để lấy"): a tap fetches and the modal stays, the row becomes the chosen one when the lyrics
  arrive. A fetch is `playingSourceFetchProvider.fetch(track)`, which belongs to the app: closing the modal does not cancel it and nothing
  of the row is used after the await but the `LyricsNotices` taken before it ("Đã lấy lời từ ZingMP3" for `used` / `cached`, nothing for
  the other results). A double tap fetches once (the run's own guard). "Bản trực tuyến" is not drawn when its copy is the source's (two
  chosen rows otherwise) and is drawn when it is another plugin's; the bottom bar still offers keep / refuse for an automatic copy of the
  source ("Tự tìm thấy trên ZingMP3"). "Lời trong file" stays, dimmed, for online tracks.
- **Choice rows** (`LyricsChoiceRows`, single-choice icon `SelectionRow`s, marked by tint and bold title only): "Lời trong file"
  (subtitle names tag or `.lrc` and synced or plain; disabled with "Không có lời trong file" when the file has none or the read is
  loading), "Bản trực tuyến" (only when the track has an online copy: shown, what an off choice would show, or the kept copy; icon =
  `PluginAvatar` 24; subtitle `onlineRowSubtitle`: "NetEase · Đồng bộ · 4:12 · tự tìm" (a kept copy has no suffix), a removed plugin adds "plugin đã
  gỡ" after its name) and "Không hiện lời" (always enabled, even while loading). Choosing reads `LyricsChoiceCommands`, closes, then
  writes exactly once: file → `setFile` while a kept copy exists (the file wins, the kept copy and its row stay), else `clear`;
  online → `clear` (automatic selection shows the kept copy); off → `setOff`. The chosen row only closes. A failed write is logged.
- **Find rows** (`LyricsFindRows`): after the divider "Tìm lời trực tuyến…" (subtitle "N nguồn đang bật · M đang tắt", or "Mọi nguồn
  đang tắt (M) · chỉ tìm khi bạn bấm"; counts from `onlineSourceCountsProvider`) or, without a lyrics plugin, "Thêm nguồn lời trực
  tuyến" (closes the modal and opens the plugin store at `lyricsPluginStoreLocation`, `?kind=lyrics`); then "Tạo lời từ âm thanh…" and
  "Lưu lời…", dimmed, inert, "Sắp có". The search row opens the Chọn lời picker (see "UI › Chọn lời"); it is dimmed with "Sắp có" only while `onFindOnline` is null.
- **Online bar** (`LyricsOnlineBar`): only when the online copy is what shows. Found automatically: "Tự tìm thấy trên <plugin> · Giữ để
  lần sau không tìm lại" with "Không đúng bài" (`reject`) and "Giữ bản này" (`keepAuto`); kept: "Đang dùng bản đã giữ · Chỉ cho bài này"
  with "Không đúng bài". One `Wrap`: the buttons sit beside the words when both fit on a line, else under them; a label never wraps. After the write a snack bar says what happened (`LyricsNotices`: "Đã giữ bản … cho bài này", "Đã bỏ bản này, đang tìm lại…", "Đã bỏ bản đã giữ", and for the picker "Đã chọn lời từ … cho bài này"; a refused or failed write says "Không lưu được lời" instead). The right-click / L toggle shows no toast. The command is taken and called in the
  turn of the guarded close, while the modal still watches the track (the commands read what the track shows at that moment).
- **Song menu entry** (`song_lyrics_entry_impl.dart`, `LyricsSongEntry`, implements the library's `SongLyricsEntry`; the app overrides
  `songLyricsEntryProvider` in `lib/hilody.dart`): `label` makes the subtitle of "Nguồn lời bài" with one one-shot read of the
  song's choice (`watchLyricsFacts(...).first`): off → "Tắt lời"; a kept online copy (`PinStore.read`) unless the file was chosen →
  "NetEase · Đồng bộ"; the playing song showing online lyrics → the same (for the playing source's lyrics, a kept copy whose provider is
  `facts.item.installId` or an automatic one with `fromPlaying`: "ZingMP3" only; an instrumental result stays "Nhạc không lời"); else `LyricsLoader.peek` (memory cache) with `pickLocalLyrics`
  and the `lyrics.local_first` setting → the summary label; else null (never a file read, never a subscription). `open` calls
  `showLyricsForTrack(context, id, followsPlaying: false)`.
- **`LyricsSourceButton`**: watches only `playingLyricsProvider`. Icon: file lyrics = `KIcons.lyrics` in `primary`; none, loading,
  failed, paused, not found = the same at 38 %; off = `KIcons.lyricsOff`; online lyrics = the plugin's `PluginAvatar` at 22 (a grey
  initial when the plugin is removed; on the desktop shell the 40 dp target is a `surfaceContainerHigh` disc behind it); searching = the
  lyrics icon with a ring turning around it (a still arc with animations off). 48 dp wide on mobile, 40 on desktop. Semantics label = `lyricsLabelOf` (the modal
  title while loading). Disabled only without a track: a track whose file cannot be read keeps the dimmed look of "none" but still opens the modal (and the right-click toggle works), the same rule as every other entry, because the song menu cannot know a file is unreadable without file I/O; the modal then says the file has no lyrics and still offers "Không hiện lời". Desktop tooltip "<label> (L)" plus the
  right-click line when `onToggle` is given; right-click (`KContextRegion`, no long press) calls `onToggle`, built by
  `toggleLyricsOfPlaying(context, ref)` (off ↔ automatic through `LyricsChoiceCommands.toggle`); once the write succeeded it shows a snack bar "Đã tắt lời bài này" / "Đã bật lại lời bài này" (nothing after a refused write or a disposed context).

## Online lyrics (`lyrics/*/online/`)

Lyrics plugins (`metadata.type = lyrics`: `search` and `lyrics` scripts) add a source between the file and "no lyrics". This part is the model, the match gate, the stored data, the source settings, the lookup, the manual search and the commands; the pickers (UI) are separate.

### Model

- `LyricsOrigin.online`; `Lyrics.online: OnlineLyricsRef?` (set exactly for online lyrics): `providerId` (install id), `providerName` (a kept copy keeps the name it had), `remoteId`, `remoteDurationMs?`, `how` (`kept` = "Bản đã giữ", `auto` = found by the lookup). `fromPlaying` is set for lyrics of the track's own source (its streaming plugin, see "The track's own source") and for a kept copy whose provider is that source; it is part of `==`.
- `TrackLyrics` gains `LyricsSearching(sourceCount)`, `LyricsNotFound(asked, off)` (automatic search on, every enabled plugin has a fresh "not found"; `asked == 0` = no plugin is enabled), `LyricsNoSource` (no lyrics plugin installed), `LyricsInstrumental(ref)`, `LyricsLookupFailed(reason, asked, retryAt?)` and `LyricsLookupPaused(until)`. `LyricsNone` keeps its meaning: nothing local and no automatic search (off, or the song has no usable tags). `LookupFailReason` = `network` (network, timeout, server or rate-limit failures; a retry is scheduled), `needsConfig` (every asked plugin needs configuration), `noAnswer` (broken plugin, bad output); a mix takes the most frequent reason, a tie goes to `network`. `LyricsSummary` gains `onlineSynced`, `onlinePlain`, `instrumental`, `searching`.
- `track_lyrics_choices.mode` is `off` or `file` (see the database doc); no row = automatic.

### Reading plugin output (`domain/online/candidate_reader.dart`)

`readLyricsSearchOutput` takes the JSON of `search` (an array of `{id, title, artist, album?, durationMs?, lyrics?}`): at most 20 results are kept; an item that breaks the shape is dropped with a numbered reason (`result #4: "artist" must be a non-empty string`; ids of 1 to 256 characters, a duration of 0 or below is refused, 24 h or more is ignored, inline lyrics over 1 MiB drop the item); labels lose control and bidi characters; a repeated id keeps the first. A non-array, or a non-empty array with no valid item, throws `PluginOutputException` (an invalid response, not "no lyrics"); its `reason` and `dropped` (and `SearchRead.rejectionSummary`) are runtime-made text for `PluginRunner.reportRejectedOutput`. `readLyricsOutput` takes the JSON of `lyrics`: `null`, `{instrumental: true}` (wins) or `{data, type?}`; `lrc` and no type are synced only when the text parses as timed lyrics (through `parseLyricsText`, the one LRC parser), `txt` is plain.

### Match gate and rank (`domain/online/lyrics_match.dart`)

- Automatic search needs a title, a real artist (not "Unknown Artist", "Various Artists" and the like) and a duration above 0 (`isAutoSearchable`); other songs only get the manual search.
- A result matches when: duration within `maxDurationDelta` = 3 s (inclusive; also the picker's plain-vs-warning threshold for the length label; skipped for a query with no duration), title equal after `normalizeTitle` (brackets and ` - ` suffixes that are only noise such as remaster, feat., official video are dropped; live, remix, acoustic stay), joined-equal or at least 0.85 similar, any artist of the tag (or of the track's `artists` list) equal or at least 0.85 similar to any artist of the result (names of 2 characters or fewer must be equal); a body with lyrics or the instrumental flag is needed too (a result with no body is judged on its metadata and its body is fetched next). Both artist strings are cut by `matchArtistNames` with the user's `ArtistSplitRules` (`currentReadRulesProvider`, read at each lookup; kept-whole names masked first) plus matching-only separators `,`, ` & `, ` và ` and, after those, ` x ` (so `Lil Nas X & …` keeps `Lil Nas X`); the library's own split and the cache key (`primaryArtist`, default rules) are unchanged. A result with no duration is accepted only when its title is equal after normalisation and its artist is the whole tag or has every name of the tag (`artistMatchesExactly`; a record by one member of a band does not pass), and ranks after every result that has one. A rejected id, or a text whose content hash is rejected, never matches.
- Rank: good matches first, then a result with a duration before one without, and only then synced, plain, instrumental, no body; smaller difference; higher title similarity; source order (so a plain result with a duration beats a synced one without). The manual rank (no title) is body rank, then the difference to the song's duration when known, then source order.

### Stored data (`data/online/`)

`PinStore` (kept copy), `RejectStore` ("Không đúng bài") and `OnlineCacheStore` (lookup cache) write the tables described in the database doc. Pin and reject writes refuse a deleted track and return `StoreResult.notStored`; they never throw for it. The cache key is `onlineLyricsCacheKey` (sha256 over the folded artist, normalised title, folded album and rounded seconds). A `not_found` answer is trusted for 14 days. `online_row_mapper.dart` turns rows into the resolver's inputs (text parsed; text above 16 KiB goes through the parse jobs, off the UI isolate).

### Resolution (`domain/online/online_resolution.dart`)

`resolveTrackLyrics(...)` is pure and returns a `LyricsResolution(state, sourcesToAsk, wakeAt)`. The order is fixed: choice `off`; choice `file` (with local lyrics; the file wins over a kept copy); the kept copy; local lyrics; a cached result of a known source (`lyricsFromCache`: the first with synced text, else the first with any text, else the first instrumental, each in source order; "synced" is what the parsed text says; ignored when its declared duration is more than 3 s from the track's or the track refused it). That state is always the cached lyrics, never `LyricsSearching`; what is still asked comes from `openSources` with the cached result as `shown` (below); no source at all (`LyricsNoSource`); automatic search off (`LyricsNone`); nothing eligible (own source held back, only the own source, song not searchable); nothing open (every eligible source has a fresh miss: `LyricsNotFound`, or `LyricsNoSource(missedAt: name)` when the own source is the only one and answered "no lyrics"); an in-memory `LookupOutcome` of this track while it is live (`liveUntil`: the earlier of its `wakeAt` and `restEnd`), except one made over lyrics (`overLyrics`, below), which is ignored: the state stays `LyricsSearching` with every open source wanted; else the open sources that can be asked (not paused, not in backoff, not needing configuration, not broken) give `LyricsSearching`. With none left to ask and no run to make, `endOutcome` gives the end: with a lyrics plugin eligible it comes from the plugins alone (all closed: `LyricsNotFound`; some open: `LyricsLookupPaused` when all are paused, else `LyricsLookupFailed`; the own source's trouble shows only in its own row of the modal and as a retry time), with none eligible it comes from the own source. `wakeAt` is the earliest retry over every open source, the own one included (null: not before a reset, and null while something is being asked); an end is live until then.

`openSources(...)` (`domain/online/open_sources.dart`) is the one function that says what is left to ask, used by the resolution and by the job so they cannot disagree: what is on screen (`shown`, the result of `lyricsFromCache`) decides. Nothing shown: every enabled source (a lyrics plugin only when the tags are searchable); `resting` is ignored. Plain lyrics shown: the same sources minus `resting`, since a synced text may come from any of them. Synced lyrics or the instrumental flag shown: only the own source, only when it stands above the shown result, minus `resting`. Closed ones are dropped: a plugin by `isSourceClosed` (a fresh miss, or a found row; with nothing shown a found row the track refused does not close it, so "Không đúng bài" still reaches the next candidate, while lyrics show any found row closes it, so a refused text is not asked again at every play), the own source by `isPlayingSourceClosed` (the track refused `(installId, itemId)`, or any found row, or a fresh miss). The own source is held back (`held`, in no list, count or end) until playback of the track has started. `OpenSources.resting` lists the sources that would be open but rest. The resolution and the walk call it with the same kinds of input (rows, rejects, `resting` from the same `OnlineBackoff`).

### Sources and their settings

- `lyrics.auto_search` (bool, default on) and `lyrics.online_sources` (JSON `[{id, on}]`, device-local; the list order is the user's order) in `state/lyrics_settings.dart`. They live here, not in `plugins/`.
- `lyricsSourcesProvider` (`state/online/lyrics_sources_provider.dart`) merges the live lyrics plugins (`installedPluginsProvider`) with the saved list: saved ids first in saved order with the saved switch, plugins never saved follow in install order and start **on** when installed from a repository and **off** when installed from a file or a link; a removed plugin drops out. Each `LyricsSource` has id (also the icon id), name, version, origin, switch and `problem` (`broken` when `plugin.json` no longer parses, `needsConfig` when a required field has no value, `paused` while a rate-limit pause runs; most severe first) plus `pausedUntil`. The list is empty until `lyricsSourcesLoadedProvider` is true (the plugin stream has its first value; the settings are read synchronously): a lookup waits for it, because an empty list before it is not "no plugin". `prefsOf(sources)` builds the value to store after the user reorders or switches.
- **The whole list.** `lyrics.online_sources` also holds the row "Nguồn đang phát" as one more entry with the reserved id `playing-source` (`playingSourceId`; install ids are `plugin-` plus 32 hex, so it cannot collide). No entry in the saved list means first and on, computed on read (`withPlayingRow`); nothing is written at startup. `lyricsSourceListProvider` = `applySourcePrefs(withPlayingRow(saved), [playingSourceRow, ...lyricsSources])`; `lyricsSourcesProvider` stays plugins only for its plugin-only readers (manual search, pickers, counts). `LyricsSourceActions.setEnabled` / `reorder` work on the whole list and write nothing until `lyricsSourcesLoadedProvider` is true (with the plugin list unknown the list is just the row, and a write would wipe the saved order); a `reorder` of plugin ids only keeps the row at its present index. `sourcesForTrack(list, playing)` replaces the row with the track's own source (taking the row's switch) or drops it; the placeholder never reaches the resolution or the job.

### Lookup (`data/online/`, `state/online/`)

- **Who looks up.** Only the playing track: `trackLyricsProvider(id)` watches `lookupDriverProvider(target)` when the track is the one `nowPlayingProvider` publishes and `resolveTrackLyrics` says a lookup is needed. Any other track with a pending lookup shows `LyricsNone(reason: notPlaying)` and never reaches the runner; menus, the picker's preview and the song info only read the pin, the cache and the rejects. With the automatic search off the user can ask for one song: `lyricsSearchOnceProvider` (track ids, kept for this run of the app) counts as the setting for that track in `resolveLyricsState`, only with `lookup: true`; a miss the app still remembers shows at once without asking. An unavailable track (locked, removed) never watches the driver, also when cached lyrics show. `LyricsNone(notPlaying)` replaces the state only when it is `LyricsSearching`: lyrics on screen stay for every other track and the song info.
- **`OnlineLookups`** (`online_lookups.dart`) is an app-lifetime service that owns the jobs, their timers and the cache writes and never holds a provider `ref`, so a late answer cannot write through a disposed one. It splits in three files: `lookup_job.dart` (`LookupJob`, the state of one job), `lookup_walk.dart` (`LookupWalk`, one pass over the sources; it returns `WalkLeft` or `WalkEnded(outcome)` and records nothing) and `online_lookups.dart` (jobs, timers, the record and publish of ends). `watch(target)` returns a `LookupWatch`; the last `release()` cancels the running run (`RunCancel`, no further source is asked) one microtask later, so a provider rebuild that releases and watches again keeps the job. A watcher must still be there `debounce` (1 s) after it came before a first request goes out, so skipping through a queue sends nothing.
- **One lookup per job key.** `LookupTarget.jobKey` is `cacheKey@<exact length in ms>`, plus `|item.cacheKey` for a track with a source item (two items with the same tags are two jobs; the item is part of the target's `==`). The cache key rounds the length to a second and stays the key of the cache rows; the job key keeps the exact length, because a job judges every result by the length of its first track, so two files whose lengths round to the same second must not share one (a result that fits only one would leave the other wanting a source the job never asks). Watchers of the same key (two tracks of one song and one length) join one job and one cache row; the job applies the rejects of every watching track. The cache row of a source is never overwritten with a "not found" or a different result by a track it does not fit: a found row whose duration is more than 3 s from the track's counts as closed for that track (`isSourceClosed`), the track shows it as not found and nobody asks again, while a result the track rejected opens the source again. A miss of this track never replaces a found row either (it records a `LookupNotFound` end instead, which the resolution shows as not found until the sources, the settings or the reject set change; a lookup must end with a cache write or a recorded end whenever the resolution would still ask); the one overwrite is the reject path (the row is deleted first, then the lookup writes a new result).
- **Per source** (`runOnlineLookup`): `search` with `{title, artist (primary), artists, album, durationMs}` (a missing tag is `null`; only tags are ever sent), the match gate and rank, then the first good match that carries lyrics, else up to 3 `lyrics` calls for good matches without; the first usable, non-rejected one wins. A failure is returned, never turned into "not found". The `lyrics` script gets the bare id string (what `plugin-host-api.md` documents): `lyricsScriptInput` returns it and the runner JSON-encodes any input value.
- **Sources are asked one at a time in the user's order, the rule asked anew before every question** (`LookupWalk.walk`): read the rows, pick what shows, `openSources`, ask the first open source that can be asked, is not in backoff and was not tried in this walk, write its answer, go again. A plain result shows at once and the sources left are still asked for a synced one; a synced result (or the instrumental flag) ends the search and swaps in; a result is cached (`found` or the instrumental flag), a miss never replaces a found row of that source. A walk that finds no source left builds its end from the same `OpenSources`. A source answering with no match gets a `not_found` row. Skipped without a request: disabled, closed (a cache row), needs configuration, paused, in backoff.
- **Outcomes** (`source_run.dart`, `decideRun`, the lyrics column of the run contract, exhaustive over `RunOutcome`): `RunOk` is read; an empty or `null` result with a `fetchFailure` or `rateLimitSeen` inside the run is a failure (never cached), a non-empty one counts; the failure kinds come from the shared run rules (`classifyFault`, see the plugins run contract): `RunScriptError` `rateLimited` and `quota` are rate-limited failures; `network`, `server` and `invalidResponse` follow the fetch failure inside the run (a socket failure is a network failure, a blocked host a server failure; without one `network` and `server` are server failures and `invalidResponse` an invalid one); `auth`, `unavailable` and `unsupported` are server failures; `RunFailed` `timeout` is a network failure, `memory` / `stack` / `outputTooLarge` invalid, `internal` server; `RunCancelled(caller)` records nothing; `RunCancelled(pluginChanged)`, `RunBusy`, `RunUnavailable` skip the source with no backoff (the lookup is tried again after 30 s); `RunPaused` skips it until the pause end and `RunNeedsConfig` for 30 s (the sources list normally shows both before a run; this covers the moment they disagree, and a change of a source's problem, such as a setting filled in, resets sooner). Output the readers refuse is reported to `PluginRunner.reportRejectedOutput` with a runtime-made reason only.
- **Failure backoff** (`OnlineBackoff`, in memory): at least 60 s plus up to 30 % jitter, a service's own `Retry-After` clamped to 1 s .. 15 min, never shorter than a running one; per source; a manual retry (`retryAll`) or a new manual search lifts it (`clear()` lifts pauses, counts and rests, but not a recorded end: that stays until its time unless `retryAll` / `reset()` drops it). "Thử lại" of Now Playing is `lyricsRetryProvider`: `retryAll()`, then `invalidate(trackLyricsProvider(id))`, because a song that found every source already waiting has no job and no recorded end, and its state only reads the waits. Clock and randomness are injected.
- **Failures over shown lyrics rest** (`failedOver(song, id)`, `restingOf(song)`, per job key and source id: a failure count and `askableAt`, the end of the wait that failure caused, or now). Over plain lyrics every plugin is asked, so a source that keeps failing would be retried every minute for as long as the song stays loaded. Every failure, skip (all reasons), result that cannot be stored and error while a source's answer is handled counts, but only when lyrics were on screen at the ask (failures before any lyrics do not, so a song that starts offline still asks the others once lyrics arrive). The third failure rests the source for that song until 15 minutes after the time it could be asked again (a 20-minute pause or a long `Retry-After` must not let the count expire before the next try); counts older than that expire and are dropped on the next failure. Not counted: cancelled runs, a source left out by its backoff, a failed tap. `openSources` uses the rests only while lyrics show. No timer waits for the end of a rest: the next recompute after it (the song played again) may ask. `clear()` lifts rests and counts, not a recorded end.
- **Ends made over lyrics.** `LookupOutcome.overLyrics` (kept by every copy) says lyrics were on screen at the walk's last step; the walk sets it on every end it builds then. The end reaches the resolution before the cache stream delivers the row the walk wrote, and with nothing shown yet it would show a failure (`LyricsLookupFailed`, paused, not found) for the sources left over. The "nothing shown" branch of `resolveTrackLyrics` therefore ignores such an end: `LyricsSearching` with every open source in `sourcesToAsk` and no `wakeAt`, so an idle job restarts after `minWake`, sees the lyrics and ends quietly (no request); when the row arrives the cached-lyrics branch takes over. An end over lyrics that are gone (the row deleted) is replaced by the restarted walk's own end.
- **End without a result.** The end of a walk, from the last `OpenSources`: `left` = the open sources that did not answer in this walk. `left` not empty: `endOutcome(eligible, left, backoff + transient)`; `left` empty but a source that answered is still open (the track refuses its text): `LookupNotFound()` with no time; `left` empty and a source rests: `LookupNotFound` that lives until the rest ends (a third failure writes no row, so without this end nothing would recompute and the source would stay wanted with an idle job); otherwise no end (a row was written, and that recomputes). A stale or dirty walk records nothing. When no source gave a result and not every enabled source has a cache row, the end is recorded per job key as a `LookupOutcome` (`LookupFailed(reason, asked, retryAt)`, `LookupPaused(until)` or `LookupNotFound`, built by `endOutcome` from the sources, the backoff and the skipped ones; each carries `wakeAt`, the time that arms a timer, and `restEnd`, the earliest rest end; `liveUntil` is the earlier of the two and is what `_liveOutcome` and the pruning in `_publish` use, so an end with no wake time cannot hide a rested source for the whole session) in `lookupOutcomesProvider`, so the track stops showing `LyricsSearching`. The service keeps no retry clock: `trackLyricsProvider` of the playing track arms one wake timer at `LyricsResolution.wakeAt` (a past time waits 1 s, so it cannot spin; after the wake the source is either asked or has a new future time; it also runs while LRCLIB lyrics show, so a source that was busy swaps in when it answers) (cancelled when the state is recomputed or disposed), which recomputes the state; the expired end is then ignored and the lookup starts again. A rebuilt service starts with no recorded ends. A change of the sources by value (id, switch, order, problem, version, name, pause), of `lyrics.auto_search` or of the loaded flag (`reset()`; a recompute that changes no source does not) clears every outcome and restarts what runs. There is no loop on rebuilds: a recorded end is live until its time.
- **The per-source step** (`online_source_step.dart`): a lyrics plugin is searched by the tags (`runOnlineLookup`); the track's own source is asked for its item through `LyricsRunClient.fetchSourceLyrics` (its `lyrics` script, by id). Answers are written under the key of the source asked: a body is `putFound` under the item key (`provider_id` = install id, `remote_id` = item id, no stored duration, also when the text is one the track refused: the read side skips it and the found row closes the source, so nothing loops); `null` or not storable is `putNotFound` (14 days); a failure goes to the backoff; busy and the like are a skip with a 30 s retry. When a plugin below the own source finds lyrics, the own source's end (failed or paused, with its time) is recorded instead of a bare clear, because the resolution still has it open above the shown result.
- **Ends are never recorded already over.** `_record` raises a `wakeAt` that is past (the walk took longer than the retry it waits for) to now + `minWake` (1 s), also for the database-failure end; stored and pruned in one call it would leave the track searching with no job and no timer. `_armWake` never waits less than `minWake` either. `earliestWake` treats an open source that can be asked and has no running wait (its backoff ended during the walk) as "can be asked now" (`wakeAt = now`, then raised to +1 s), so such an end expires; the resolution never meets that case (it asks the source instead of ending). The walk's source list may be older than its last answer; that is safe because a change of the list calls `reset()`, which cancels the walk by epoch before it records anything.
- **The one rule.** When the resolution asks for a source, a job for that key is running or scheduled. `trackLyricsProvider` enforces it in one place: after watching `lookupDriverProvider` it calls `OnlineLookups.startIfIdle(jobKey)`, which schedules an idle, watched job after `minWake` (1 s). The delay lets a recompute that comes before the cache stream shows the row the walk just wrote let go of the driver first (which cancels the timer). A disagreement between resolution and job costs one walk per recompute, at most one a second. It only sets a timer, so it is safe inside a provider build. It covers a view that was covered while a lookup ended (Riverpod pauses the provider: no timer, same driver, no new `watch`), an end that ran out, and a walk that ended while nobody watched; nothing else starts an idle job (`recheck` does not). `watch` on an existing job with a track outside `LookupJob.read` (the tracks whose rejects the last walk read) does what `recheck(jobKey)` does for a running walk and drops the end, publishing after the build (`_publishSoon`): a provider build must not write another provider. A plain rebuild of the same track changes nothing.
- **Runs of the own source** (`PlayingSourceRuns`, `data/online/playing_source_runs.dart`, app lifetime like the backoff). Per item key: whether a run goes and how the last one failed (`network`, `needsConfig`, `rateLimited`, `noAnswer`; one mapping for the job and the tap), stored with the source value (with the row's switch) it was seen on: a failure of another value is ignored by `playingFailure` / `runFailureOf`, so a switched, configured or repaired source needs no event to forget it (nothing clears failures; `reset()` leaves them). One run per item at a time: before asking its own source the walk waits for a run that goes (`whenEnded`, which ends on every way a run can end; the wait also ends when the job is cancelled), reads the item's rows again and asks only if the source is still open by the same rule as `openSources`. A source the rows closed meanwhile sets `job.dirty` and leaves the walk, which then walks again from fresh rows (the closed source is not open there, so it ends); a tapped run that failed makes the source a transient skip of `skipRetry` with the tapped run's reason (network and rate limit: a network wait; needs configuration and no answer: not answered, the closest existing kind). The job begins a ticket directly before the `try` whose `finally` ends it (after a synchronous check that no tap began), for each ask: abandoned keeps the old failure, an answer (lyrics or none) drops it and is recorded before the stale check, a failure records it. The ticket of an answer ends after the row was written and read once more. `playingRunsProvider` mirrors the map for the UI.

  The run also carries the **retry intent** `PlayingRun.wanted` (part of `==`): a tap that meant "use these lyrics" failed and the source has not answered since. `failed(ticket, failure, source, wanted:)` sets it; the automatic walk passes nothing, but it never clears it: `begin`, an abandoned run, a later failed run (automatic ones too) and a change of the source value keep it, only an answer clears it. Besides the runs the object holds, apart from the published map, a plain `item key -> source value` of sources that were **passed over** (`passOver`, `wasPassedOver`, `forgetPassedOver`): noting it publishes nothing, so it is safe inside a provider build.
- **`ownAskedBefore`.** A retry of the own source alone does not turn the screen back to "searching": with a lyrics plugin eligible, every eligible plugin closed and the own source asked before, step 10 of the resolution gives `LyricsNotFound` with the same `sourcesToAsk`. "Asked before" is true when its last run failed on the source value it has now (`runFailureOf`) **or** "not found" was already shown for it while it was open on this value (`PlayingSourceRuns.wasPassedOver`). The second part covers the flip without any run: a song B after the source failed on song A has no failure of its own, and the plugins' misses, the source's backoff or a wait that ends while a plugin runs all lead to "not found" before the source is asked. `LyricsResolution.ownPassedOver` is true when the state is `LyricsNotFound` while the track's own source is in `openSources(...).open`, whether the state comes from a recorded end, a computed end or this ask without a spinner. For the playing track `trackLyricsProvider` notes it with `passOver(ownSource)` and forgets it when lyrics show (the source's answer reaches the cache after its run ended, so forgetting at the run's end would let a spinner through in between). A changed source value (version, switch, problem) is another value: "searching" shows once, as before; the first ask when "not found" was never shown still shows `LyricsSearching`. `trackLyricsProvider` reads both parts from `PlayingSourceRuns` (a read, never a watch, like the backoff snapshot).
- **Started gate** (`state/online/playback_started_provider.dart`): the own source is asked only once playback of the track has started in this session (the play intent of `nowPlayingProvider` seen true for that track; the track id is latched while it stays loaded, so a later pause does not close it; a track loaded while paused is held; the player is never created for it). The job reads it at run time; opening it calls `recheckOwnSources()`. Lyrics plugins are not gated. Opening it (`recheckOwnSources`) rechecks only the jobs and ends that have an item; a local track keeps its recorded end.
- **Large texts.** Plugin output and cached or kept text above 16 KiB is read and parsed through the parse jobs (`lyrics_parse_jobs.dart`); the cache and pin store writes still check the text on the calling isolate (`storableLyrics`, a one-time cost per write).

### The track's own source (`state/online/`, `domain/online/source_item.dart`)

A streaming plugin that declares a `lyrics` script is asked for the lyrics of its own tracks; it stands in the user's order in the row "Nguồn đang phát". `LyricsFacts.item` (`SourceItem(installId, account, itemId)`) comes from the facts query (live plugin source, remote track; part of `==`, not of `readKey`). `SourceItem.cacheKey` is sha256 of `jsonEncode(['src1', installId, account, itemId])`. `streamingLyricsSourcesProvider` maps install id to a `LyricsSource` for every live streaming install whose manifest declares `lyrics` (problem and pause by the helper shared with the lyrics plugins); `playingSourceProvider(track)` is that source with the track's item, or null (local track, no `lyrics` script, plugin removed); it ignores whether the track can play, so a locked track keeps showing cached source lyrics and only the runs are stopped. For a track with an item, `resolveLyricsState` also watches `onlineCacheEntriesProvider(item.cacheKey)` and the config status of that one install before it leaves the loading state, so a replay never shows another source first. `onlineSourceRemovedProvider` accepts streaming installs.

### Search title cleaning (`domain/online/lyrics_match_keys.dart`)

- `searchTitle(title, {artist, artists})` and `searchArtist(artist)` clean the tags of every automatic lookup, local tracks too: bracketed, ` - ` or ` | ` (also fullwidth) suffix noise (official video, lyrics, MV, HD, remaster, `ft.` credits; the same noise set as `normalizeTitle`) is removed, a trailing ` ft. X` / ` feat. X` / ` featuring X` is cut (never across a ` - `, and `Artist ft. X - Title` keeps its title; an `Artist ft. X` head is compared without its credit), an `Artist - ` head is removed only when it equals the track's artist (or one of its names), and a YouTube channel suffix (` - Topic`, `VEVO`) is dropped from the artist. A bracketed `(With …)` stays (unlike in ranking). Titles over 500 characters are not cleaned. For a streamed track only (`LookupTarget.videoTitle`, from `LyricsFacts.item`), `splitVideoTitle` (`lyrics_match_keys.dart`) turns the cleaned `Head - Rest` of the RAW title into artist = Head (minus `ft. X`) and title = Rest when Head is not the track's artist and the artist's name is nowhere in the raw title (so `Ed Sheeran - Shape of You - Acoustic` from the channel Ed Sheeran never splits; the channel stays in `artists`). The automatic lookup uses it only as a fallback: `runOnlineLookup` searches `LookupTarget.searchQuery` (unsplit) first and, only on a miss (not on a failure, skip or cancel), runs one more search and ranking with `fallbackQuery`, judged against that query; so at most 2 `search` and 2 × `maxLookupFetches` `lyrics` calls per source. The picker's default text uses the split directly; local files never split. Words that name another recording (live, remix, acoustic, instrumental, version, cover, demo, karaoke) are kept. Case and diacritics stay; an empty result gives the original title.
- `LookupTarget.searchQuery` carries the cleaned query. `runOnlineLookup` uses it for the `search` input and for ranking and the match gate; the picker's prefilled text uses the same functions. Text the user typed is never cleaned.
- **The cache key stays on the raw tags** (`onlineLyricsCacheKey(query)`), so no cache row is orphaned and nothing is migrated. Consequence, accepted: a YouTube upload "Ed Sheeran - Shape of You" and a local "Shape of You" keep two cache rows and two lookups.

### Manual search (`data/online/online_search.dart`, `state/online/online_search_provider.dart`)

`onlineSearchProvider(trackId)`: the input of every `search` is `{text}` only. Every enabled source runs at once, each through the runner (which admits four runs and queues the rest, so queue time never times a run out). The state has one `SourceSearch` per source (`loading`, `results`, `empty`, `failed(kind)`, `needsConfig`, `paused(until)`) with the results ranked by the manual rank, the difference to the track's duration and the "Không đúng bài" flag (rejected results stay, listed last). A newer search cancels the older one (generation counter and `RunCancel`) and drops its late answers; it also lifts the failure backoff. Disabled sources are asked only by `searchDisabled`, for the current search; settings stay. `fetchLyrics(candidate)` returns the result's own lyrics when it has them (lrclib, petitlyrics), else runs `lyrics` and shows `loading` / `failed` / `missing` in `bodyFetches`. Manual failures never feed the automatic backoff.

### Commands (`data/online/online_lyrics_commands.dart`)

`onlineLyricsCommandsProvider`: `keep(track, result)` pins the fetched result and drops a `file` choice; `keepAuto(track)` pins the cached copy the track shows; `reject(track)` records the reject (id and text hash) for the online copy shown, deletes its cache row (not the own source's: its row closes that source for the track and the modal can still offer it; the pin too when the kept copy was the one shown), then calls `onRejected(track)`, which rechecks that track's job (`lookupTargetOf(...).jobKey`), so the playing track looks the song up again and the gate skips the refused result. The cache key of a copy is `cacheKeyOf(track, providerId)`: the item key for the track's own source, the tag key otherwise; `useFile` / `useOnline` set and clear the `file` choice. Every write is database-only; the text was fetched before and no network call runs inside a transaction. `keepPlaying(track)` pins the cached lyrics of the track's own source (no run) and drops any choice (`off` and `file`) in one transaction; it reads the own source (`playingOf`) at the call, before any await, so a modal that closes in the same turn is harmless; a gone cache row with the pin already the source's copy only drops the choice. `storePlaying` writes the answer of a tapped fetch in one transaction: the cache row (found, or a miss by the job's rule) and, when asked to use it and the pin and the choice still are the snapshot taken before the run, and no refusal added since names this item or this text (hashed off the transaction; refusals from before the run do not count), the pin and the end of the choice.

### The tapped fetch (`data/online/playing_source_fetch.dart`, `state/online/playing_source_fetch_provider.dart`)

`fetch(track)` (app lifetime, never throws) runs the own source once for the row's tap: no gate on "Tự tìm lời", the row's switch, playback start or the backoff, and it never feeds the backoff. A run already going for the item (the job's or an earlier tap) makes it do nothing, checked and begun with no await between; the job in turn waits for a tapped run. The retry rule is one pure function (`playingFailure`, also the row's "failed" state): when the last run failed, or the source has a problem while its row is on, the tap is a retry and its result only fills the cache (as the automatic result arriving late, never replacing a kept copy); otherwise the result is kept for the track and any choice dropped. The exception is the retry intent: when an earlier tap that meant "use these lyrics" failed (`PlayingRun.wanted`, kept through automatic runs, cancelled runs and a changed source), the retry is that tap again and is used. So `use = playingFailure(source, run) == null || run.wanted`, decided before the run begins, and every failing exit passes `wanted: use`, the `catch` (a database error) included. A change of the track's pin or choice while it runs wins: only the cache row is written. Closing the modal does not cancel it; a change of the loaded track does when the track was the loaded one at the start (a real `ref.container.listen`, closed in `finally`; coming back does not revive it). A disposed container drops it with no write. Result: `used`, `cached`, `missed`, `failed`, `ignored`. The rows are read back through the same parse as their watchers before the run ends. The job and the resolution agree because the job waits for the run and reads the rows again (see runs).

`playingSourceInfoProvider(track)` gives the row's data (`PlayingSourceInfo`, pure `playingSourceInfo`): state `running`, `found`, `missed`, `failed`, `off`, `notAsked` (first match wins), whether the shown lyrics are the source's, the synced / instrumental flags of the copy a tap would give, and the track's duration; null without an own source, with an unavailable track, or before the source list loads.

### UI › Online (`lyrics/ui/online/`)

- `KSourceAvatar(imageBytes, label, size, removed)` (`hilody_ui`): the plugin's icon or its first letter on `secondaryContainer`; `removed` is
  always the letter on `outlineVariant`. Radius is a quarter of the size. `PluginAvatar(providerId, name, size)` feeds it from
  `pluginIconProvider` and `onlineSourceRemovedProvider` (no installed lyrics plugin with that id in `installedPluginsProvider`; decided from the list alone); the name comes from the lyrics reference, so a removed plugin keeps its name.
- `online_labels.dart`: `onlineRowSubtitle`, `onlineSourceLabel`, failure reasons (`failReasonLong` / `failReasonShort`), `failedAreaMessage`,
  (times of day come from `timeOfDayText` in foundation, always 24 h). `online_row_info.dart`: `OnlineRowInfo`, `onlineRowInfoOf`. `online_source_of.dart`:
  `onlineShownOf(trackLyrics)` (with `fromPlaying`). `online_source_providers.dart`: `onlineSourceRemovedProvider`, `onlineSourceCountsProvider`.
- `open_online_targets.dart` `openFindOnline(context, trackId)` is the single place that decides what "Tìm lời trực tuyến…" and "Tìm thủ
  công…" of the lyrics area open: the Chọn lời picker, with ← back to "Lời cho bài này"; with no lyrics plugin installed (counts loaded and 0) it
  opens "Lời cho bài này" instead, since the picker would have nothing to search (the automatic-search-off case and the failed case both reach
  it). `open_lyrics_plugin_store.dart`
  `openLyricsPluginStore` closes the desktop Now Playing panel and goes to `lyricsPluginStoreLocation`.

### UI › Chọn lời (`lyrics/ui/picker/`)

`showLyricsPicker(context, trackId, {onBack, use, followsPlaying})` (`lyrics_picker.dart`): a 780 dp dialog on the desktop shell, a full-height
sheet on the touch shells. "Lời cho bài này" closes and opens it when its "Tìm lời trực tuyến…" row is tapped; ← of the picker closes it and
`onBack` opens "Lời cho bài này" again (without `onBack` ← only closes). `LyricsPickerHost` closes the route once, follows the playing track
(`followsPlaying`) and passes `PickerActions` (`close`, `back`, `pick`) to the two layouts. `PickerUse` (`picker_actions.dart`) is what
"Dùng lời này" does with the chosen result and its plugin name: the default `keepForTrack` calls `onlineLyricsCommandsProvider.keep` (the
commands are taken while the picker is alive; a refused or failed write is logged), another screen (the tag editor, later) passes its own.

- **State** (`picker_controller.dart`, `picker_view.dart`): `pickerControllerProvider(trackId)` holds the source filter, the chosen result (desktop) and whether the
  first search started; `boot()` searches "title artist" of `lyricsFactsProvider` at once. `pickerViewProvider(trackId)` joins
  `onlineSearchProvider`, `lyricsSourcesProvider` and the song's duration into `PickerView`: groups (enabled sources first, then disabled ones
  asked on request; a removed plugin has no group), the disabled sources not asked yet (`pending`), `visible` (the filter) and `find(ref)`. A
  choice that no longer matches a result reads as none; stale results cannot show because `OnlineSearchNotifier` drops a cancelled search.
- **Layout.** `picker_desktop.dart`: header (← title ✕), `PickerSearchBar` (chip then field), the results left and the preview (330 dp) right,
  `PickerFooter` "Chỉ áp dụng cho bài này" [Huỷ] [Dùng lời này]; the first result starts chosen, the button is on only once the chosen result's
  lyrics are there. `picker_mobile.dart`: header, search bar (field, the chip on its own row), results as rows with `›`, no footer; a tap opens
  `PickerPreviewPage` (`picker_preview_page.dart`, a second full-height sheet: ← "Xem trước" ✕, plugin line, whole lyrics, footer with a
  full-width button) that completes with the picked result. Back: preview, then list, then "Lời cho bài này": the host's `PopScope` turns Back and Esc into ← (the way back), Huỷ does the same, ✕ closes for good.
- **Parts.** `picker_search_bar.dart` (`KFilterField` persistent with `onSubmitted`, `KChip` for the filter), `picker_results.dart` (groups,
  loading / failure lines, end card, empty state), `picker_result_row.dart` (`SelectionRow` on desktop, `KListRow` with `›` on touch;
  `KChip.tag` with `KTagTone` for "Đồng bộ" / "Thường" / "Nguồn đang tắt"; the length difference), `picker_source_notes.dart`,
  `picker_more_cards.dart`, `picker_preview.dart` (fetch of the lyrics when a result first shows; state in `bodyFetches`),
  `picker_lyrics_text.dart` (timestamps column when synced, ♪ for a gap, parsed once), `search_sources_sheet.dart` ("Nguồn tìm kiếm": all,
  enabled sources with counts, "ĐANG TẮT" with [Tìm] per source), `picker_format.dart`.
- **Length difference** (`resultDelta`): always the signed difference: "±0 s" when equal, "−2 s" / "+1 s" (rounded to the nearest second) in `onSurfaceVariant` up to `maxDurationDelta` (3 s), "+5 s" / "−5 s" (rounded up) in bold `error` beyond it; tabular figures; the tooltip names the direction, and beyond 3 s says it may be another version. No difference when either length is unknown. The sign
  comes from the candidate's duration against `LyricsFacts.duration` (the match's own `delta` is absolute).
- **Failure lines** per source: network, server, rate limited, unreadable answer, needs setup (opens the plugin page through
  `pluginPageLocation(id, section: pluginPageConfigSection)` and closes the picker), paused until a time. Sources that are off are asked only by [Tìm] (end card, empty
  state, or "Nguồn tìm kiếm"); `OnlineSearchNotifier.searchDisabled` keeps settings as they are.

## Song info: saved lyrics (04f) (`lyrics/ui/song_info/`)

The song info page (`library`) draws a "Lời bài hát" group right after Tags. `library` cannot import `lyrics`, so `LyricsExtension` (`lyrics/lyrics_extension.dart`, in `builtInExtensions`) registers a `SongDetailSection` (id `lyrics`) in the registry slot; the slot passes a plain `int trackId`.

- **Read-only state.** The section watches `storedTrackLyricsProvider(TrackId)` (`state/stored_track_lyrics_provider.dart`). It and `trackLyricsProvider` share one body, `resolveLyricsState(ref, id, lookup:)`: the same selection (choice, kept copy, local lyrics, cached online result) and the same file read (`localLyricsReadProvider`). With `lookup: false` it never watches `lookupDriverProvider`, never arms the retry timer and ignores which track is playing, so opening the info starts no plugin and no network request, even for the playing track with auto search on. A track that would need a lookup answers `LyricsNone(reason: notPlaying)`; a lookup still running for Now Playing reads the same until its result is cached, then the stored copy shows. **Removed own source:** when the track's streaming plugin was removed (its `plugins` row is a tombstone; the read says `sourceRemoved`), only the stored view treats the track as having no local file instead of `LyricsUnavailable`, and adds the tombstone (`removedPlayingSourceProvider`: name and item, never asked: switch off, `broken`) to the sources it reads the cache with, when its cache row holds a result: it takes the place of the "Nguồn đang phát" row in the user's order (`sourcesForTrack(removed:)`), so the copy shown is the same before and after the removal. A saved instrumental result keeps the lyrics area's wording ("ZingMP3 · Plugin đã gỡ · Không lời …"), not dimmed. So the lyrics the source cached stay visible; with nothing cached the group says "Chưa có lời". `trackLyricsProvider` (Now Playing, modal) is unchanged: such a track stays `LyricsUnavailable`, nothing is looked up.
- **State to group.** Shown: source row + preview block. Off: source "Lyrics off", preview of `available` when there is one. Instrumental: source row only. None, searching, not found, no source, failed, paused: "Chưa có lời" and the line "Thêm lời ở menu bài › Nguồn lời bài" (no search button). Loading: skeleton (still when animations are off). Unavailable: nothing, or one "Không đọc được lời" row when `songInfoShowEmptyProvider` (the info page's eye) is on (`lyrics` may import `library` state).
- **Source row.** `song_info_lyrics_labels.dart`: tag, `.lrc` file name (from `LyricsFacts.lrcLocator`, copyable), kept online copy ("Bản trực tuyến đã giữ · plugin"). The playing source's copy, automatic or kept (`fromPlaying`: the track's own source, `playingSourceProvider`, is the copy's provider, or the cached copy of a removed own plugin, which says `fromPlaying` itself) is the plugin name alone ("ZingMP3"), in the row and in the full-lyrics strip; opening it starts no run. When that plugin is removed (`onlineSourceRemovedProvider`) the name is dimmed (`onSurfaceVariant`, weight 400 instead of 500); a kept copy of another removed plugin keeps the "plugin đã gỡ" wording. An auto-found online copy and an instrumental result use the lyrics area's own `onlineRowSubtitle` / `onlineRowInfoOf` (`online/online_labels.dart`), so both screens word them the same.
- **Preview block.** One button (hover 8 %, `primary` focus border): kind pill, "N dòng", the first five lines without timestamps fading out, "Xem cả lời ›".
- **Full lyrics modal.** `showKOverlayPage(maxWidth: 560)` shows a page below 600 dp (⌄ or pull down on the header or past the top of the lyrics) and a box from 600 dp (✕ or tap outside). Back and Esc close only this layer. Header: title with the song name (page bar) or "name · artist" (box), the `KIcons.timestamps` `KInfoToggleButton` for timestamps, "Chép lời". Timestamps default off and are remembered in `lyrics.info_show_timestamps` (`song_info_lyrics_prefs.dart`); plain lyrics disable the toggle and say why. On: a 44 px `m:ss` column and the gap mark at instrumental gaps. Lines use the lyrics area's plain style; desktop makes the text selectable.

## Settings › Lyrics (`screens/settings/ui/lyrics/`)

Route `/settings/lyrics`: `lyricsSettingsLocation` (`lyrics/ui/lyrics_settings_link.dart`) is the single copy of the path;
`SettingsPaths.lyrics` points at it and `buildSettingsRoute` has one `GoRoute(path: 'lyrics')`. The root row "Lời bài" opens it.
The ⚙ of "Lời cho bài này" takes the router and the Now Playing panel notifier first, closes the modal through its guarded close
(nothing happens when it is already closing), closes the desktop Now Playing panel, then `go`es to `lyricsSettingsLocation` (the page top).
The lyrics row of a plugin page (`plugin_head_card.dart`) opens `lyricsSourcesSettingsLocation` (`?section=sources`). It works from
Now Playing (mobile route and desktop panel) and from a song menu.

**Deep link.** `LyricsSettingsPage` is a `SettingsScaffold(revealable: true, buildAll: true)` and reads `?section=sources` or
`?section=translation` (no route change: the query reaches the scaffold through `GoRouterState`). `translation` is
`lyricsTranslationSettingsLocation`, the ⚙ of the Dịch lời modal; the ⚙ of "Lời cho bài này" stays at the page top. The sections are
`KRevealTarget`s. The scaffold waits a first frame plus `KMotion.focusSettle` and for `lyricsSourcesLoadedProvider` (the sources rows
sit above the translation block and move it; at most `kRevealWait`, 2 s, when that never loads), then scrolls the section into view
and pulses it once (with animations off it only scrolls). On desktop the keyboard focus then moves to the block's first row. The
same location never reveals twice on one page instance; a location without `section` resets it. A reveal only runs while the page
is the top of the router.

`LyricsChoiceRow<T>` is one value row plus its picker (anchored on desktop, a caption as the picker header, "Mặc định" as the
subtitle of the default option); a choice is written at once through the setting's notifier.

| Section | Row | Kind | Setting |
|---|---|---|---|
| Hiển thị lời | Cỡ chữ lời, Căn lời, Tự về dòng đang hát, Làm mờ dòng không hát | picker | `lyrics.font_scale`, `lyrics.align`, `lyrics.auto_return`, `lyrics.dim` |
| | Phiên âm; Giữ màn hình sáng (mobile shell only) | coming soon | none |
| Tìm và lưu lời | Lời trong máy | picker | `lyrics.local_first` |
| | Tự tìm lời khi bài không có lời | switch (`KSwitchRow`); with no source on it adds the line "Chưa có nguồn lời nào đang bật · bật một nguồn ở dưới" | `lyrics.auto_search` |
| | Tự lưu lời tìm được thành .lrc | coming soon | none |
| Nguồn lời trực tuyến | one row per lyrics plugin (drag handle, plugin icon, name, "Plugin · bản n" / "Cài từ tệp" / "Cài từ đường dẫn" + " · chỉ tìm khi bạn bấm" when off, switch; red problem line that opens the plugin page); last row "Thêm nguồn lời trực tuyến" opens the store at `?kind=lyrics` | reorder + switch, applied at once | `lyrics.online_sources` |
| Dịch lời (`lyrics_translation_section.dart`, rows in `lyrics_translation_rows.dart`) | Dịch vụ dịch mặc định: value line = plugin icon 16 + name, "Chưa chọn" when none is chosen or the chosen plugin is gone (with no translate plugin installed the row is dimmed, `enabled: false`, and does not open); a problem of the chosen plugin is one red sentence under it (`pluginsPageBrokenTitle`, `lyricsSettingsTrServiceNeedsConfig` "Cần cấu hình: <ô>", `pluginsPausedTitle` with the minutes left); a read error of the list shows no value and does not open; the picker shows the caption "Lời, tên bài và nghệ sĩ được gửi tới plugin khi dịch.", icon rows, "AI" subtitle for `ai-translate`. Ngôn ngữ dịch mặc định: text rows, "Theo ngôn ngữ ứng dụng (<tên>)" first (stored as no value), then every `translationLanguageCodes` entry. Cỡ chữ bản dịch: `LyricsChoiceRow`, Nhỏ / Vừa (Mặc định) / Lớn | pickers, applied at once | `lyrics.translation.service`, `lyrics.translation.target`, `lyrics.translation.size` |
| | Dịch trước + `ProBadge` (`ProTitle`, a `Wrap`, shared with Lời nổi so 200 % text never overflows) | inert coming soon on every edition | none |
| | Thêm dịch vụ dịch → `/settings/plugins?kind=translate` | `SetupAddRow` | none |
| Nơi hiện lời | Lời nổi trên màn hình + Pro (desktop shell); Lời trên màn khoá và thông báo (mobile shell) | coming soon | none |
| Tạo lời từ âm thanh | Thêm plugin chuyển giọng nói (section ⓘ) | coming soon | none |

### Nguồn lời trực tuyến block (`lyrics_sources_section.dart`)

The block lists `lyricsSourceListProvider`: the row "Nguồn đang phát" (`playingSourceId`) and the lyrics plugins in the saved order. The row is an ordinary
`ReorderableToggleItem`: `KIcons.playCircle` (24, `onSurfaceVariant`), title "Nguồn đang phát", subtitle "Lời của plugin đang phát" when `streamingLyricsSourcesProvider` has an installed
music source with lyrics, no plugin name (none: "Chưa có nguồn nào đã cài cho lời"; no subtitle until every music source's manifest is read; off appends " · chỉ lấy khi bạn bấm"), never a problem line or a link to a plugin
page. It is always in the list (also with no lyrics plugin), counted in "n / N nguồn đang bật", draggable, and the toggle toast names it. "Chưa có nguồn lời nào đang bật"
shows on the auto-search row only when every row, this one included, is off. The plugin page's "Tự tìm lời" position counts the same list.
The block is a `ReorderableToggleList` (hilody_ui) with `keepOneOn: false` (every source may be off). `ReorderableToggleItem` carries
`leading` (the `PluginAvatar`, 24 dp), `subtitle`, `problem` and `onProblemTap` as intent; the first-run tabs list does not use them.
The section subtitle "n / N nguồn đang bật" shows when N > 0 (the row makes it always so once loaded), and rows show only once `lyricsSourcesLoadedProvider` is true
(no flash of the empty state). A switch or a drag calls `lyricsSourceActionsProvider` (`LyricsSourceActions.setEnabled` / `.reorder`),
which writes the full `[{id, on}]` list in the new order to `lyrics.online_sources`; `lyricsSourcesProvider` (what the automatic
lookup, the picker and the manual search read) reacts at once and the value survives a restart. A switch also shows a SnackBar
("<Tên>: bật cho tự tìm" / "<Tên>: tắt · chỉ tìm khi bạn bấm"); a reorder shows none. The only ⓘ is on the section title.

