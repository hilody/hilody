# Library scan

How music gets from folders on the device into the `tracks` table with covers and
colours, and the screens that start it (the first-run page and the Home scan card).
The consumer side (scan status as shown, folder exclusions, the lists) is in
[system-architecture-library.md](./system-architecture-library.md); the tables are in
[system-architecture-database.md](./system-architecture-database.md).

## Overview

- A **music folder** is a row of `sources` plus `source_mounts` (kind `local`). The user
  chooses folders and exclusions on the first-run page; the choices are written at
  once.
- A **scan** lists each enabled folder through `LocalAudioCatalog` (MediaStore on
  Android, a `dart:io` walk on Linux), diffs the listing against the stored rows, reads
  tags in Rust for what changed, writes rows through the database helpers, marks what
  vanished as `missing`, then makes covers and their colours in Rust.
- The **controller** (`ScanController`) runs one pass at a time, publishes
  `ScanStatus` and schedules the startup scan, the follow-up pass, cover re-extraction
  and garbage collection. Home shows the status as a card.
- Code map: `lib/src/storage/` (listing to locators), `lib/src/library/domain/scan/`
  (pure rules), `lib/src/library/data/scan/` (database writes and the two native
  calls), `lib/src/library/state/scan/` (controller, folder editor, providers),
  `lib/src/library/ui/scan/` (Home card), `lib/src/screens/first_run/`,
  `lib/src/platform/{domain,data}/` (catalog, permissions), `rust/crates/kanaru_media`
  and `kanaru_bridge`.

## Contents

- Audio sources, walk and diff, tag pass, artists, language
- Cover files, cover pass, colours, custom cover import
- Pass versions and errors, database helpers, track lifecycle rules
- Scheduling, scan status as produced
- Music folders, first run, Home scan card, settings keys
- Known couplings, Rust, old prototype references

## Audio sources

- Android: MediaStore, through `MediaStoreChannel.kt`. Linux: a `dart:io` walk.
- Both sit behind `LocalAudioCatalog` (`platform/domain/local_audio_catalog.dart`,
  pure Dart; the provider `localAudioCatalogProvider` picks the implementation
  by OS). One call per root: `listAudio(root, excludedKeys, skipShorterThanMs)`
  returns an `AudioListing` with `audio`, `.lrc` `lyrics`, and what could not be
  seen: `reachable`, `unreadableDirs`, `emptyDirs`, `unstattable`, counts
  (`excludedOut`, `skippedOut`, `shortOut`, `skippedLinks`, `undecodableNames`
  with up to 3 sample folders). `unreachableReason` says `missing`, `timedOut`
  or `busy`. `excludedOut` counts items (files on Android, whole folders on
  Linux, which does not enter them); `skippedOut` counts hidden audio and `.lrc`
  files only; `shortOut` counts files dropped by the Android duration
  pre-filter. `filteredOut = excludedOut + shortOut`: only the user's own
  filters may switch off the empty-root guard (never `skippedOut`, since
  `.stfolder`, `lost+found` or `@eaDir` sit in many roots). Failures are reported there, never thrown.
- The catalog also answers `audioFolders()` (an `AudioFoldersResult`: `AudioFoldersListed`
  with the MediaStore folders, empty when the index holds no usable audio, or
  `AudioFoldersFailed` with `permission` / `timedOut` / `failed`; Linux: always listed,
  empty), `refreshMediaIndex(volumeRoots, folders)` (Android: asks the system to
  index the top-level folders of each volume except `Android` (`Music` and `Download`
  first), plus chosen folders, and returns `done` / `timedOut` / `failed` /
  `unsupported`; Linux throws `UnsupportedError`), `suggestedMusicFolder()`, `canonicalize(path)`, `folderChoice`
  (`systemDialog` or `mediaStoreSheet`) and `pickFolder()` (Linux only).
- Android (`platform/data/media_store/`): `MediaStoreChannel.kt` (channel
  `kanaru/media_store`; queries on a small pool of background threads, replies on the
  main looper, every `Throwable` answered; `sdkInt`, `primaryRoot` and `scanFolders`
  are handled on the main looper, and the scan itself runs inside MediaProvider) answers `sdkInt`, `primaryRoot` (shared
  storage of the current user), `listAudio`, `listLyrics` (Files collection,
  `.lrc`) and `audioFolders` as parallel lists, and `scanFolders(paths)`:
  `MediaScannerConnection.scanFile` on directories (recursive since API 29, one
  callback per path), answered on the main looper with `{requested, nullUris}`.
  One scan runs at a time: a call made meanwhile waits for it and gets its reply;
  a 3 min watchdog answers the waiters with an `io` error if no callback ever completes it. A null cursor is an error, not
  an empty result. The `LIKE` pattern is built and escaped in Dart
  (`mediaStoreLikePattern`: `%`, `_`, `\`) and keeps the root's spelling for
  audio and lyrics alike (SQLite folds ASCII case only, so no lower-casing: a
  root such as `Nhạc Đỏ` must still match). Kotlin binds it and re-checks the
  prefix. `MediaStoreAudioCatalog` re-checks the prefix in Dart with the same
  ASCII-only case rule (rows outside the root, such as copies under
  `/sdcard/Library`, are dropped and logged with 3 samples), drops rows under
  skipped folders, the `<volume>/Android/` tree by absolute path (app data,
  messenger voice notes; a root the user picked inside it is listed as chosen)
  and hidden files (`skippedOut`), excluded keys (`excludedOut`) and short
  rows (`shortOut`, duration known and below `skipShorterThanMs`). Rows with an
  empty `_data` are counted in `skippedOut` and logged.
- The Android catalog never throws for a platform failure: a refused query, a
  failed query or one past the 120 s limit comes back as an unreachable listing
  with `unreachableReason` `permission`, `failed` or `timedOut` (no lyrics query
  starts after the audio query timed out); an absent root
  is `missing`. `audioFolders()` never throws either: a failure, or a query past
  10 s, is `AudioFoldersFailed`, so it is never mistaken for an empty index;
  `suggestedMusicFolder()` returns null on failure. `refreshMediaIndex` waits at most
  2 min (`timedOut`; the system keeps scanning), is `unsupported` below API 29 and
  `failed` when a channel error occurs or every path came back without a media uri. `canonicalize` only normalises paths that came from `audioFolders()`
  or the suggestion (already in `_data` form); other input has `/sdcard` and
  `/storage/self/primary` mapped to the primary root, then links resolved.
  `suggestedMusicFolder()` is `<primary>/Music` when any audio folder lies in its
  subtree. `audioFolders()` counts only the scanned audio extensions and rows of
  30 s or more, and skips junk, dot and `<volume>/Android/` folders, so the first-run
  estimate matches the scan.
- Rules on both shells: a scan never enters a dot-folder or a junk folder
  (`lost+found`, `@eaDir`, `.Trash*`, `$RECYCLE.BIN`, snapshot and old-version
  folders, `#recycle`, `@Recycle`, `.@__thumb`, `.AppleDouble`) below a root;
  the root itself may be a dot-folder. Hidden files are not listed.
  Extensions: mp3 flac m4a aac alac ogg oga opus wav aif aiff ape wv dsf dff.
- Linux walk (`platform/data/local_files/`): a synchronous walk on a worker
  isolate that is killed after 120 s per root (`WalkIsolateRunner`). The root
  counts as unreachable for that scan. A killed isolate stays in a "busy" set
  until its exit port fires; while a root is busy it is reported unreachable at
  once and no second isolate is spawned. Folder links are not followed but
  counted and logged; file links are followed with `stat`; FIFOs, sockets and
  devices are never listed; a broken file link goes to `unstattable`; a name
  that is not valid UTF-8 is counted, not listed. A listed-empty sub-folder is
  reported in `emptyDirs` only when it is a mount point (`/proc/self/mounts`) or
  lies under `/media`, `/run/media` or `/mnt` (an unplugged drive looks the
  same); otherwise it is an ordinary empty folder. An excluded key matches a
  folder when `relative == key || relative.startsWith('$key/')`; such folders
  are not entered and count once in `excludedOut`.
- Linux suggestion: `XDG_MUSIC_DIR` from `user-dirs.dirs` (absolute
  `XDG_CONFIG_HOME` only, else `~/.config`), falling back to `~/Music`. Values
  that are `$HOME`, `/`, a parent of home, relative, contain `..`, or do not
  exist are dropped.
- Rust reads regular files only. `source::open_source` opens the file with
  `O_NONBLOCK` and checks the type on the open handle, so a FIFO or a socket
  never blocks a scan.
- Network roots get a per-root timeout, and a failing root cannot stop the others.
- Scan rules (`ScanRules`, `library/domain/scan/scan_rules.dart`): minimum duration
  (default 30 s), minimum size, enabled format groups, `.nomedia` (Linux). Read once
  per pass by `scanControllerProvider.deps()` through `currentScanRulesProvider`, so a
  change applies from the next pass. See "Scan rules" below.
- A `.lrc` sidecar is stored as `track_details.lrc_locator`.

## Walk and diff

- `LocalFolderSource.list(({root}), excludedKeys, skipShorterThanMs, respectNomedia)` calls the
  catalog and returns a `SourceListing`: `files` (`ListedFile`: locator, size,
  mtime, duration), `.lrc` `lyrics` by folder key, `uncertainPrefixes`
  (unreadable and empty folders as locator prefixes with a trailing `/`; `''` is the
  whole root), `unstattable`, the counts, `droppedOutsideRoot`. `filteredOut =
  excludedOut + shortOut`, never `skippedOut`. A path outside the root, or with an
  empty, `.` or `..` segment, is dropped and counted, never thrown; a catalog that
  throws reads as unreachable (`failed`), never as empty. `storage` takes a plain
  `({String root})`, not `MusicFolder`, because it sits below `library`.
- A locator is the path below the root, `/` separators, no leading `/`, bytes as
  listed.
- `diffScan(listing, storedRows, tagsVersion, keysVersion, full)` is pure.
  `shortDropped`: an unchanged `present` row whose stored `duration_ms` is above 0
  and below the minimum duration (it is not re-read, so only the stored length can
  tell); the tag pass treats it as a short drop (missing candidate, `filteredOut`).
  `toRead`: new file; size or mtime differ; stored `tags_version` or
  `keys_version` below the current one (keys are recomputed by re-reading the file:
  raw sort tags are not stored); stored `status = missing` (a listed file revives
  only through the upsert, which is the one writer that sets `present`); `full`.
  `missingCandidates`: stored `present` rows not listed, not under an uncertain
  prefix, not unstattable. `rootSuspect`: reachable, 0 files, `filteredOut == 0`,
  stored `present` rows exist: no candidates. An unreachable listing gives an empty
  diff. `lrcUpdates`: an unchanged file whose sidecar was added, changed or removed.
- `.lrc` match: same folder, same stem, any case; revision `'<mtimeMs>:<size>'`.
- The caller runs the diff in `Isolate.run` when a source has more than 5 000
  stored rows. Stored rows (`present` and `missing`, with `track_details` sidecar
  columns) are read in pages of 1 000 ordered by locator, with a yield between pages.
- Root rules (`checkNewRoot`): `/` or empty is too broad; the same folder or a folder
  inside a root is `insideExisting`; a folder that contains a root is
  `containsExisting`; comparison is by whole path segments after dropping trailing
  slashes (`Live Albums` is not inside `Live`).
- Versions: `tagsPassVersion` is 4 and `coverPassVersion` is 1
  (`library/domain/scan/scan_versions.dart`). Bump the first when the tag mapping
  changes, the second when the cover rules change; present rows below it are visited
  again. Version 4 stores the codec inside MP4 files. Version 2 added `extra_tags`: the next scan re-reads the tags of every
  present row once; covers are not redone while the revision is unchanged and
  `added_at` stays. A permanent read error on such an unchanged row keeps the old tags
  (`permanentKept`), so `scan_error` does not grow from the bump.

## Tag pass

`runTagPass(folder, listing, deps, full)` per music folder:

1. Stored rows, diff, then `.lrc`-only updates through `upsertTrackDetails`.
2. Tag reads in batches of `ceil(n / 20)` files clamped to 32..256, one Rust call
   each with a 90 s timeout. A timeout stops the folder with `nativeStuck` and a
   `pendingNative` future that completes when the call returns; a throwing call ends
   it with `failureKind = native_unavailable`. Neither marks anything missing.
3. Each answer becomes a `TracksCompanion` (`track_row_builder.dart`) by the
   stored-column rule, using only the `library_keys.dart` functions. Identity and file
   columns: `uid = trackUid(source.uid, locator)`, `rel_path = locator`, `mtime_ms`,
   `size_bytes`, `revision = '<mtimeMs>:<size>'`, `added_at = updated_at = now`,
   `tags_version = tagsPassVersion`, `keys_version = libraryKeysVersion`,
   `scan_error = NULL` (a changed file also resets `cover_scan_version` and `cover_error`). `artist`, `album_artist` and `composer` are the raw values joined with `; `, `genre` is the split genre names joined with `; `; the child rows `track_artists`, `track_composers`, `track_album_artists` (album owners: the album-artist tag split with the artist rules, else the first track artist; only with an album), `track_genres` are written in the same batch; `language =
   languageKey(tag) ?? languageKey(detected)` and `language_detected = 1` only when
   the detection supplied it. A blank title falls back to the file stem. An empty
   album stores `album` and both album keys as NULL. `cover_scan_version` is set to 0
   for a new row and when the revision changed; a keys-only re-read keeps it.
   `track_details` gets `comment`, `extra_tags` (`encodeExtraTags(releaseDate,
   description)`) and the sidecar columns, written when there is a comment, extra tag
   or sidecar, or a details row already exists, so a removed sidecar or field is
   cleared (`extra_tags` is NULL when empty). `LrcWrite` leaves `extra_tags` and the
   comment absent. The reader returns the most precise raw date whose year equals
   `year` (dashed or compact; an invalid month or day counts only up to the valid
   part). The comment is the ID3 `COMM` with an empty descriptor, else the first one
   that is not `description` or `iTun*`; a `COMM` with descriptor `description` is the
   description (before tags version 2 it could be the comment).
4. Errors: `notFound` means the listing was stale: no insert, an existing present row
   becomes a missing candidate (`staleListing`). These rows are marked only after
   the required `TagPassDeps.rootStillThere()` confirms the folder, built by
   `LocalFolderSource.presenceCheck(root)` **before** the listing
   (`storage/data/root_presence.dart`). Linux: the folder exists, lists at least one
   entry (an unplugged drive leaves an empty mount-point folder, so `exists()` alone
   is fooled), and every mount it sat on or contained when the check was built is
   still in `/proc/self/mounts`; an unreadable mounts file changes nothing. A nested
   mount that vanished only protects the files under it (`keptUnderLostMount`).
   Android: the catalog still reaches the folder. If the folder is not present,
   nothing is marked, the report says `unreachable` and the result has
   `rootVanished`. A file whose ID3v2 tag lofty refuses is first recovered in Rust
   (see Rust: tags › Broken ID3v2 tags); only what is left fails. A new file with another error gets a
   filename-only row with `scan_error = kind`; permanent: `tags_version` current with
   mtime, size and revision; transient: `tags_version` 0 and mtime, size, revision
   NULL, so the next scan reads it again. An existing row with a transient error is
   not written at all (`transientSkipped`; its stored mtime and size stay old, so the
   next scan re-reads it, and a `missing` row stays `missing` until a clean read). An
   existing row with a permanent error gets a filename-only snapshot only when the
   file changed (its stored revision differs); on an unchanged file (a permission or
   parser change, a version bump) the row is kept as it is (`permanentKept`, one count in
   the folder summary). Its versions stay old, so it is read again on every scan and its
   keys are not recomputed until the file parses or changes.
5. Short files (minimum duration above 0): a file shorter than the minimum after
   the read is not stored; `ShortFileMemo` remembers `(mtime, size, duration)` per
   `source|locator` so it is not read again while the same minimum or a stricter one
   holds (`skips` is true only when the remembered duration is below the current
   minimum), and a stored present row becomes a missing candidate. A read file that
   is kept is forgotten. Both count in `filteredOut`. Relaxing the minimum in the same
   session reads the file again and revives it.
6. Local `buildTrackRow` supplies path, revision and file metadata to the shared pure
   `buildSnapshotRow` builder. Each transaction holds up to 64 items. `writeBatch`
   calls `upsertTrackSnapshots` once, matches returned ids to input positions including
   repeated locators, writes details in order and uses `writeTrackNamesBatch` for names.
   Optional `afterWrite` commits listing nodes and cursor with the rows. An exception
   rolls the whole batch back. Local scans use the default status policy, with
   the source checked live and its mount enabled inside the same transaction. If it
   is gone the folder stops with no more writes and no marks. A failing batch is
   retried one item at a time, so one bad row costs one row (`writeFailed`, logged).
   Three failures in a row (a lone bad row is just that row) mean the database itself is failing: the folder ends with
   `failureKind = io`, no marks and no `last_scan_at`. `ArgumentError` and `StateError`
   are rethrown. A stop requested during a native call is honoured before its results
   are written.
   A time budget of about 6 ms decides when to yield to the event loop between
   transactions.
7. `markTracksMissing` over the candidates in calls of 200 ids with a yield between,
   unless the folder was unreachable, suspect, stopped or stuck. Then
   `source_mounts.last_scan_at = now`.

`added` is the number of `present` rows of the source with an id greater than
`MAX(tracks.id)` read before the folder was processed (ids are `AUTOINCREMENT`), so a
row inserted `hidden` under an exclusion, or an old row hidden meanwhile, is not
counted. Exclusions are read when the listing starts: an
exclusion applied later hides rows through the helper (new rows under it are inserted
`hidden`); one removed later leaves its rows `missing` for the next scan, which
re-reads and revives them. `ScanReport` carries the counts of a folder.

## Artists

`splitArtists(values, {rules})` (`artist_split.dart`) works on the raw artist values
Rust returns, with an `ArtistSplitRules` (`artist_split_rules.dart`: the separators and
kept names compiled once per rules object, entries `RegExp.escape`d; the default object
is today's behaviour). An entry that starts with a letter is a **word** and splits only
between whitespace, any case (`feat.`, `feat`, `ft.`, `ft`, `featuring`, `with`); any
other entry is a **symbol** and splits wherever it appears (`;`, `/`, `,`, `&`), so
"Featherweight", "Soft.Cell" and "Defeat.X" stay whole. Not in the lists and never
changed: NUL and the bracketed `(feat. B)` part always split. Defaults: `;` `/` `feat.`
`feat` `ft.` `ft` `featuring`, keeping `AC/DC` whole; `,`, `&` and `with` are not in it
because many band names contain them.

Kept-whole names are matched case-insensitively (not touching a letter or digit) and
replaced by one private-use character each before any splitting, then put back, so no
active separator, symbol or word, can cut them. Names are trimmed, empty parts dropped,
repeats removed by `groupKey` keeping the first spelling. `artistsForRow` pairs each
name with its `groupKey` for `replaceTrackArtists`. `buildTrackRow` takes the rules from
the pass (`TagPassDeps.readRules`).

## Language

`tracks.language_detected` is a boolean, set when the scanner detected the
language from the title (`whatlang`, in Rust).

Rust sets `TagFieldsDto.detectedLanguage` only when the file has no language tag
and `whatlang` calls the detection reliable (short titles usually are not: null,
shown as unknown). The tag, when present, is `languageTag` as written. The code is
ISO 639-3. whatlang's individual-language codes are mapped to the macrolanguage
code `languageKey` gives the same 639-1 tag (`cmn` to `zho`, `pes` to `fas`; the
others are identical; an `arb` to `ara` entry is a guard whatlang 0.18 never emits). `rust/crates/kanaru_media/tests/tags_fixtures/whatlang_codes.json`
lists every whatlang code with its mapped value, generated by a Rust test (a stale
file fails it; `UPDATE_FIXTURES=1 cargo test` rewrites it); a Dart test compares it with `languageCodeTable`.

Which of the two a row keeps is `library.language_source` (`LanguageSource`):
`tagThenDetected` (default: the tag, else the detected one), `tagOnly`, `detectedOnly`.
`language_detected` is 1 exactly when the stored language came from detection.
`detectedOnly` cannot work yet (Rust detects only untagged files): the picker shows it
dimmed with "Coming soon", a stored value decodes to the default and `buildTrackRow`
never applies it. The enum value stays for the Rust change that enables it.

## Cover files

| Item | Value |
|---|---|
| Key | `<2 hex>/<32 hex>`: blake3 of the original image bytes, computed in Rust only (`isCoverKey`) |
| Path | `cacheDir/covers/{thumb,full}/<key>.jpg` (`coverRelativePath(key, size)`; throws `ArgumentError` for a bad key) |
| Sizes | `thumb` 256 px, `full` 1024 px on the longest side, both JPEG |
| Temp files | prefix `.kanaru-tmp-` (`coverTempPrefix`), synced to disk, then renamed when complete |
| Layout marker | `cacheDir/covers/.layout-v1` (`coverLayoutMarker`) |

Rust writes these files (`kanaru_media::covers`, called by `extract_covers_batch`):

- Sources, first usable wins: embedded pictures (front cover first, then the
  others, primary tag first), then `<stem>.jpg|jpeg|png`, then
  `cover|folder|front` with the same extensions. Names match in any case. A
  source that fails a check (not JPEG/PNG/WebP, over `MAX_COVER_BYTES`, header over
  `MAX_COVER_PIXELS`, over the decode memory cap, damaged) falls through to the
  next. `sidecars: false` (no images permission) skips the image files.
- Key: the first 16 bytes of blake3 over the original bytes, as 32 hex digits;
  the shard is its first two digits. Files already on disk (both sizes, not
  empty) are not made again: `made: false`, no colours.
- One decode gives both sizes: the picture is fitted to 1024, then 256 is cut
  from that buffer. Never enlarged; alpha is blended on black; JPEG and WebP
  EXIF orientation is applied; JPEG q85, 4:4:4. A large JPEG (over 1024 px) is
  decoded at 1/2, 1/4 or 1/8 scale. An original JPEG is its own `full` only when
  it is an upright baseline 3-component file, at most 1024 px and 200 KiB, whose
  single scan ends at the final EOI (metadata segments are stripped); otherwise
  it is re-encoded. Only bytes Rust decoded and encoded leave Rust, except that
  validated passthrough.
- PNG and WebP covers over about 16 MP (RGBA; about 22 MP RGB) are "no cover": the
  64 MiB decode cap rejects them before any allocation, as in the old app. JPEG is
  decoded scaled, up to `MAX_COVER_PIXELS`.
- A decode of an image over 8 MP waits for a process-wide gate (one at a time).
- Writes go to `.kanaru-tmp-<hex>` in the destination folder, are synced (`sync_data`) and then renamed.
  The shard folders are created on demand. `full` is written before `thumb`.
  `.layout-v1` is Dart's.
- Files are opened through the bridge's `open_source` (regular files only, no
  blocking on a FIFO named `cover.jpg`).

`extract_covers_batch(cacheDir, items, sidecars)` returns one `CoverResultDto` per
item in order. `status` is `found` (`key`, `thumbRel`, `fullRel`, `made`, `colors`
when this call made the files), `noCover` (every source checked) or `failed`
(`error`). Failure rules: an error writing under `cacheDir` is transient whatever
its kind, and the batch stops: items not started come back `failed` and transient.
The audio file itself unreadable (corrupt, unsupported) is permanent, but the
sidecars are still tried first. A file whose tag alone lofty refuses (same
`is_tag_failure` as the tag read) has no embedded picture and is no error: sidecars,
else `noCover`; pictures of a broken tag are not recovered. A transient read error on the audio file or a
sidecar is transient. A sidecar that opens but cannot be read, or a folder
that cannot be listed (EIO on a dropped mount; anything but missing, refused or
not-a-folder), is a transient failure of that item (`CoverError::Retry`), never a
stored "no cover": a sidecar has no change trigger of its own. A parser panic
on the audio file falls through to the sidecars like any damaged file. A panic
in one item is that item's permanent `panic` error.
Items are grouped by folder and cut into chunks of at most 8 tracks; a chunk is one task
with one folder memo (listing, sidecar result), so an album shares one decode of
its `cover.jpg` without any lock between workers.

- Missing marker (the cache was cleared by Android or a cleaner app): reset
  `cover_scan_version` to 0 for every row, then rewrite the covers and the marker.
- Evicted file: `TrackCover` reports the key to `coverMissesProvider`. Listen
  on `coverMissesProvider.misses` and re-extract that cover. The sink dedupes
  within 60 s and keeps the newest 256 keys until the first listener.

### Cover colours (write side)

- Computed in the cover pass with the `material-colors` crate (0.4.2), in Rust,
  from the encoded `thumb` (decoded again, shrunk to 112 px): Wu quantizer, 128
  clusters scored like Flutter's `ColorScheme.fromImageProvider` for the seed,
  5 clusters for the palette, most common first (1 to 5 entries; a flat
  image has one). When no cluster scores the seed is the first palette colour.
  If the seed's HCT chroma is below 5 (gray, black and white covers) the cover
  has no colours: `colors` is null (no `cover_colors` row), and consumers use
  the app theme.
- `CoverColorsDto { seed: i64, palette: List<i64> }` carries ARGB as `i64`
  (frb maps `u64` to `BigInt`; no `u32`/`u64` in DTOs).
- `extract_covers_batch` returns colours for covers it made. `cover_colors_for(cacheDir,
  keys)` decodes the cached `thumb` of keys whose colours are missing (a malformed
  key is rejected before any path is built; a missing or damaged file is an
  `error` on that entry; a gray cover has both null). `cacheDir` must be absolute,
  else every entry fails (`Unsupported`, permanent). Both give the same colours for the same thumb.
- Stored with `upsertCoverColors`: `seed` (ARGB) and `colors` (JSON array of ARGB
  ints, most dominant first), `version` = `coverColorsVersion` (1).
- A write with an older `version` than the stored row is ignored.
- Read side: [system-architecture-playback.md](./system-architecture-playback.md#cover-colours-read-side).

## Cover pass

`runCoverPass(deps, sourceIds, onlyKeys)`:

1. `ensureCoverLayout`: if `<cache>/covers/.layout-v1` is missing, every row with a
   non-zero `cover_scan_version` goes back to 0 in statements of at most 200 rows with
   a yield between, then `covers/thumb`, `covers/full` and the marker are created
   (marker last, so a cut-short reset runs again). A cache folder that cannot be
   written is logged and the pass still runs.
2. Work set: ids of present rows of enabled mounts with `cover_scan_version <
   coverPassVersion`, ordered by source and locator, minus the session skip set.
   Batches of 32 tracks, one Rust call each with a 60 s timeout (own `stuck` flag with
   `pendingNative`). Progress `(done, total)` after each batch.
3. Per result: `Found` stores `cover_key` and the version and clears `cover_error`;
   the reported `thumb_rel`/`full_rel` must equal `coverRelativePath(key, ...)`, else
   the result is a transient failure (`cover_error = coverLayout`). `NoCover` clears
   `cover_key` and bumps the version, except without sidecars (Android without the
   images permission), where key and version stay so a sidecar cover arrives later.
   A transient failure records `cover_error` and keeps key and version. A permanent
   failure (the audio file itself is unreadable) clears the key and bumps the
   version. An error writing under the cache folder (`detail` starts with `cover
   cache`; the literal is `CACHE_DETAIL_PREFIX` in `kanaru_bridge/src/api/covers.rs`,
   guarded by a Rust test) ends the pass after that batch's writes. A `panic` keeps the
   stored `cover_key` and only moves the version. Failed ids join the skip set.
4. Updates run in transactions of at most 64 rows, one `tracks` notification each.
5. `reExtractCovers(deps, keys)` (for `coverMissesProvider`): malformed keys are
   ignored, the layout is ensured, `cover_scan_version` of the present rows holding
   those keys goes to 0 (statements of at most 200 keys), then a pass runs over just
   those rows (its work set is read in key chunks of 200). Run it one at a time with the
   main cover pass.

### Cover colours in the pass

A found cover with colours stores them with `upsertCoverColors` (version
`coverColorsVersion`). A found cover whose files already existed carries no colours:
at the end of the pass its key is checked and, when no row of the current version
exists (one query per 200 keys), `cover_colors_for` fills it. Keys answered "no
colours" are remembered for the session; a colours call past its timeout sets `stuck`. A near-gray cover has no
colours by design: it gets a `cover_key` and no `cover_colors` row.

## Custom cover import

One call makes a cover from a user-chosen image (playlist, album or artist
covers), exactly like the song-cover pass, under a caller-given folder:

```dart
// lib/src/rust/api/covers.dart (generated)
Future<CoverImportDto> importCoverFile({required String path, required String outDir, CoverCropDto? crop});
// CoverImportDto { String? key, CoverColorsDto? colors, NativeError? error }
// CoverCropDto { int left, top, side }  // u32, upright pixels of the original
Future<CoverPreviewDto> prepareCoverPreview({required String path, required String outDir});
// CoverPreviewDto { String? previewPath, int width, height, NativeError? error }
```

Dart wrapper: `lib/src/library/data/scan/native_cover_import.dart`
(`CoverImporter.import(path:, outDir:, crop:) -> CoverImportResult`,
`RustCoverImporter`; `CoverPreviewer.prepare(path:, outDir:) -> CoverPreview`,
`RustCoverPreviewer`, `coverPreviewerProvider`). `CoverCrop` lives in
`library/domain/covers/cover_choice.dart`, `CoverPreview` in
`library/domain/covers/cover_preview.dart`.

- `path`: any JPEG, PNG or WebP; the format is sniffed from the content, so the
  name may have any extension or none. Opened through `open_source` (regular files
  only; a FIFO is `unsupported`). The size is checked from the open handle before
  reading (`MAX_COVER_BYTES`), then the header (`MAX_COVER_PIXELS`, 64 MiB decode
  cap, the decode gate, `guarded`, background pool): the same limits as the pass.
- `outDir`: an absolute folder that holds `covers/` (the app data folder for custom
  covers; the cache folder is not assumed). Relative: `unsupported`, permanent.
- Output: `outDir/covers/{thumb,full}/<key>.jpg` as in Cover files, the key from the
  image bytes (the same key an embedded picture with those bytes gets). Both files
  are always written again, so importing the same image repairs a damaged file.
  `outDir` is never the data root and never the cache folder.
- Status: `CustomCoverStore` is the caller. It passes `outDir = <data>/custom_covers`,
  writes the colours into `cover_colors` and the row in `custom_covers` in the same
  serial step as the import, and its cleanup walks `covers/{thumb,full}/<shard>/` of
  that folder (see the database doc, `custom_covers`). Failures map to Dart
  exceptions: permanent = `FormatException`, transient, `permissionDenied` and a 60 s
  timeout = `FileSystemException`. The scan controller waits at most 30 s for the
  store's GC (`coverGcTimeout`), so a stuck import never holds the scan loop.
- Changes and undo: `CustomCoverController.changeCover(kind, itemKey, CoverChoice)`
  (`CoverChoice.automatic()` or `.file(image, crop:)`) runs in the store's serial
  queue and returns a `CoverChange { previousKey, currentKey, undo(), release() }`.
  While a change is unreleased its `previousKey` is pinned (a count per key in the
  store); every delete path (replace, remove, a late timed-out import, the GC)
  skips a pinned key, so the old files survive for the undo. `undo()` is a
  compare-and-set: the item must still hold `currentKey`, else it returns false.
  It restores `previousKey` (or clears the row), then deletes `currentKey`'s files
  if nothing references or pins them. A database error (a playlist deleted
  meanwhile: the trigger aborts the write) returns false, never throws. `undo()`
  and `release()` both end the pin; `release()` is idempotent and deletes the old
  files when nothing references or pins them. `importCover` / `removeCover` are
  `changeCover` plus an immediate `release()`. A change never released (process
  killed) leaves files the GC removes after its age window. `previewCover(File)`
  delegates to `prepare_cover_preview` with the preview folder `<cache>/cover-preview` (`coverPreviewDirProvider`; a required constructor argument of `CustomCoverStore`, no fallback folder; the startup sweep below removes its leftovers).
- Crop: `crop` is a square (`left`, `top`, `side`) in pixels of the **upright**
  original (after the EXIF turn; what `prepare_cover_preview` shows). `null` keeps
  the whole image with its aspect ratio: the output is byte-identical to a call
  without a crop. With a crop the square is cut from the decoded picture before
  the shrink: `thumb` at most 256 px, `full` at most `min(1024, side)`, always square.
  The crop is mapped back to the stored orientation (EXIF 1 to 8, `covers/crop.rs`)
  and, for a large JPEG, to the scaled decode, whose scale is chosen from the crop
  side (the crop stays at least 1024 px across, or the whole of it when smaller),
  not from the longest side. A crop never takes the passthrough shortcut.
- Key rule: a crop that covers the whole of a square image (`left = top = 0`,
  `side = width = height`) is normalised to no crop and keeps the key of the bytes,
  so existing keys stay valid. Any other crop has the key
  `blake3(bytes || "crop:" || left || top || side)` (the three as little-endian
  `u32`), first 16 bytes as hex like any key. The same image with the same crop is
  always the same key. A crop with side 0 or outside the upright image is
  `unsupported` (permanent) and writes nothing.
- Preview: `prepare_cover_preview` reads the whole file with the same limits as the
  import (full read up to 32 MiB, content sniffed, decode cap, gate; not a
  header-only probe), decodes once (scaled for a large JPEG), turns it upright, fits
  the long side to 1024 px and writes a JPEG q85 to
  `<outDir>/.kanaru-tmp-preview-<unique>.jpg` (`outDir` absolute, created when
  missing). `width` and `height` are the upright size of the original, the space of
  `CoverCropDto`; the file is only the picture to show. The caller deletes the file;
  names with the prefix `.kanaru-tmp-preview-` (Dart: `coverPreviewPrefix`) in that
  folder are leftovers once no dialog is open and are safe to sweep. Errors and
  mapping to Dart exceptions are those of the import. Both calls run on the
  background pool, not the two-thread interactive pool, so a stalled read cannot
  starve imports; Dart wraps them in the 60 s limit.
- `colors`: seed and palette as in Cover colours, taken from the stored `thumb`
  (so of the crop when there is one); null (with `key` set) for a near-gray image
  (chroma below 5).
- Errors: transient for I/O (`io`) and for failing to write under `outDir`
  (detail starts with `cover cache`); permanent for `corrupt` (does not decode),
  `unsupported` (another format, a special file, a relative `outDir`, a bad crop),
  `tooLarge` and `notFound`.

### Cover dialog state

State of the cover dialog lives in `library/state/covers/` (no widgets):

- Strings: `lib/l10n/parts/covers_{en,vi}.arb` (prefix `cover`, part `covers` in
  `tool/merge_arb.dart`). `CoverTexts.of(l10n)` copies the words the save job needs, so
  the job holds no `BuildContext`.
- Options: `coverDialogOptionsProvider((kind, itemKey))` reads once what the rows show:
  the automatic cover keys, the item's current custom cover (thumb + full files) and the
  suggestions. Artist: own albums, then albums it appears in, only with a cover, at most 4.
  Playlist: `albumCoverCandidates` (distinct albums in track order, skipping tracks without
  an album or cover), every album (no cap; the reads of the albums' own covers run in
  parallel). Album: none. A suggestion's file is the album's shown cover
  (its custom cover first, else the song cover), so a pick copies what the user sees.
- UI: `CoverDialog` is a `CustomScrollView`; `CoverOptionRows` is one sliver group whose
  album suggestions are a lazy `SliverList` (rows and thumbs are built near the viewport),
  4 rows until "Xem thêm N album" expands them. The footer is the shared `PickerFooter`
  (scope note left, buttons right). The desktop dialog is `KLayout.dialogWide` (620) wide.
- Controller: `coverDialogControllerProvider((kind, itemKey, draft))` is auto-disposed
  with the dialog. It holds the chosen row, the picked image (reading, then ready with
  its upright size), the pan offset (`cropFor`: centred by default, clamped, `null` for a
  square image), `saving`, a one-shot `error`, and `changed` (false while reading or
  saving). A newer pick or drop replaces it once the new image is read; on failure the earlier
  pick is back; a result that arrives after the dialog closed is deleted. Dispose deletes only
  files the controller still owns: a file the user picked in place (`temporary: false`)
  is never deleted, a save or a draft takes ownership away.
- Save mode: `save()` starts a `CoverSaveJob`, which holds the root messenger, the texts
  and the temp files, so closing the dialog does not stop it. Success: SnackBar with Undo
  (undo returning false or throwing shows "can't undo"; closing without Undo releases the
  change). Failure: SnackBar with the error text; the temp files are kept only while the
  dialog is still open, for a retry.
- Form mode (Edit playlist): `toDraft()` returns a `CoverDraft` (choice, row, display
  file, picked image, offset) with nothing written; the form owns the draft's temp files
  and calls `discard()`. Reopening the dialog with the draft restores its row and pan.
- Entry points: the header button of the album menu ("Sửa ảnh bìa album", also on the
  album page's own menu), of the artist menu ("Đặt ảnh nghệ sĩ") and of a playlist menu
  (Favorites has none) opens the dialog over the menu (`MenuAction.runOver` returning
  `pickCustomCover`'s saved flag): Cancel / Esc / outside tap return to the menu, a saved cover closes both. Edit playlist's
  "Đổi ảnh bìa…" calls `pickCoverForForm`: the form keeps one `coverEdit` (keep,
  automatic or a `CoverDraft`), Save sends a draft as `PlaylistCoverEdit.choice`
  (applied even when the name is unchanged), and Cancel or close deletes the draft's
  temp files. A staged draft wins over a cover that changed meanwhile. No other entry:
  the detail hero, songs, genres, languages, folders and the selection menu have none.
- Startup sweep: `coverLeftoversSweepProvider`, started in the background from
  `scanStartupWorkProvider` (after the first frame), runs the image picker's
  `cleanImagePickerLeftovers()` and deletes `.kanaru-tmp-preview-*` files older than
  one hour in the preview folder. Failures are logged, never thrown.

## Pass versions and errors

Scan state lives on `tracks` (`database/tables/library_track_tables.dart`), next
to the snapshot columns:

| Column | Meaning |
|---|---|
| `tags_version` | Tag pass that produced the snapshot |
| `keys_version` | Version of the key, sort and search derivation (`libraryKeysVersion`) |
| `cover_scan_version` | Cover pass version |
| `lyrics_version` | Reserved for the lyrics module; 0 means no lyrics tokens |
| `scan_error` | Error kind of the last failed tag pass; NULL means ok |
| `cover_error` | Error kind of the last failed cover pass; NULL means ok |

Index: `tracks_cover_version`. Version checks for tags and keys run in Dart from `storedRowsOf`, so those versions have no index.

**Rule.** A pass writes its version only on success or on a permanent error.
On a transient error it writes its error column (`scan_error` for tags, `cover_error` for covers) and leaves the version alone, so the
file is tried again on the next scan.

Errors from Rust (`rust/crates/`):

| Type | Shape |
|---|---|
| `MediaError` (`kanaru_media`) | `Io(ErrorKind)`, `Unsupported`, `Corrupt(String)`, `TooLarge`, `Cancelled`, `Timeout`; `is_transient()` |
| `NativeError` (`kanaru_bridge/src/api/error.rs`) | `{kind: NativeErrorKind, detail: String, transient: bool}` |
| `NativeErrorKind` | `Io`, `NotFound`, `PermissionDenied`, `Unsupported`, `Corrupt`, `TooLarge`, `Cancelled`, `Timeout`, `Panic` |

`is_transient()` is true for `Timeout`, `Cancelled`, and for these `Io` kinds
only: `TimedOut`, `Interrupted`, `WouldBlock`, `ResourceBusy`,
`StaleNetworkFileHandle`, `ConnectionRefused`, `ConnectionReset`,
`ConnectionAborted`, `NotConnected`, `NetworkDown`, `NetworkUnreachable`,
`HostUnreachable`, `BrokenPipe`. Everything else is permanent, including
`Other`, because parsers wrap their failures as `Other`. `Panic` is permanent.

Rule: map a parser or decoder failure to `Corrupt` or `Unsupported`, never
to an `Io` error of kind `Other`.

## Database helpers

`lib/src/database/`. Helper code runs on the calling isolate (the SQL itself runs on the database isolate) and takes the database
(or its table instance) explicitly.

| Helper | Purpose |
|---|---|
| `upsertTrackSnapshot(db, tracksTable, TracksCompanion row) → Future<int>` | Insert or refresh one track; returns `tracks.id` |
| `replaceTrackArtists(db, int trackId, List<({String key, String name})> artists)` | Rewrites the artists of a track (deduplicated by key) |
| `upsertTrackDetails(db, TrackDetailsCompanion row)` | Comment, extra tags, `lrc_locator` (the `.lrc` sidecar), cover source |
| `upsertCoverColors(db, {required coverKey, required seed, required colors, required version, required now})` | Stores the colours of one cover |
| `coverColorsFor(db, coverKey)` | `({int seed, List<int> colors, int version})?`, null when missing or malformed |
| `markTracksMissing(db, Iterable<int> trackIds, int now) → Future<int>` | `present` to `missing` for explicit ids only |
| `applyFolderExclusion(db, {required sourceId, required folderKey, required displayPath, required now}) → Future<int>` | Excludes a folder and hides its rows |
| `removeFolderExclusion(db, {required sourceId, required folderKey, required now})` | Undo; rows come back on the next scan |
| `excludedFolderKeys(db, int sourceId) → Future<List<String>>` | Live exclusions of a source |
| `folderLocatorRange(String folderKey)` | `({String from, String to})?`: `[key/, key0)`; null for the root `''` |
| `insertOrRevive(db, table, row, {required now, reviveColumns})` | Insert, or revive a tombstoned row |
| `removeSource`, `reviveSource`, `setMountEnabled`, `unhideTracks` | Source and mount lifecycle, one transaction each |
| `collectOrphanTracks(db, {required now}) → Future<int>` | Track GC |
| `trackUid(sourceUid, locator)`, `sourceUidForRemote(kind, account, root)`, `excludedFolderUid(...)` | Stable uids (`row_uids.dart`) |

### Upsert rules

- The conflict target is `(source_id, locator)`. Identity (`id`, `uid`,
  `source_id`, `locator`), user columns and `added_at` are never rewritten.
- Only the snapshot and scan fields present in the companion are rewritten. An
  absent field keeps the stored value; an explicit null writes null.
- Local scans use the default derived status. A new row inside a live folder
  exclusion is inserted `hidden`. WebDAV scans use `scanInScope` only within
  live library folders and preserve `excluded_at`. Subsonic uses `remoteRef`.
  The optional batch callback writes scan nodes and cursor in the same
  transaction. Folder selection changes invalidate affected nodes while
  retaining the cursor for other roots.
- `title` and `title_search`, `album` and its keys go
  together, else `ArgumentError` (see [system-architecture-library.md](./system-architecture-library.md#stored-column-rule)).

## Track lifecycle rules

- Write at most 64 rows per transaction (`writeBatchRows`) and yield between batches
  (a time budget of about 6 ms). Bulk statements (marking missing, resetting the cover
  marker, key lists) run in chunks of at most 200 with a yield. The database runs on
  its own isolate, so other queries can interleave between batches.
- Notify the UI at most about every 300 ms during a scan.
- Only `present` rows become `missing`, and only explicit ids.
- Never mark a row missing when its root is unreachable, or when the root lists
  zero files while the database has tracks for it.
- Canonicalize roots. Skip MediaStore entries outside the chosen roots (copies
  under `/sdcard/Library` were seen on the phone).
- A name that is not valid UTF-8 gets no row: it is counted and logged with sample
  folders, and rows already stored under it are kept.
- `collectOrphanTracks` deletes owned child rows (`track_details`, `track_artists`,
  `play_stats`) before a track. It refuses to run when a foreign key into
  `tracks` is not `RESTRICT`. Grace periods: `missing` 7 days, `hidden` 7 days,
  `remote` 24 hours. It finds the referencing tables at run time, so
  `queue_entries` and `playlist_entries` protect their tracks.
- Scheduling: once at startup (debounced) and after each completed scan (see
  "Scheduling").

### GC

`runTrackGc(db, now)` wraps `collectOrphanTracks`: it returns the number deleted, or
null when the helper refused (`StateError` from its fail-closed checks) or the
database failed; it never throws. The controller calls it once after startup and
after each completed scan.

Right after it the controller removes custom cover files
(`customCoverControllerProvider.collectUnreferencedFiles()`): files in
`<data>/custom_covers/covers/{thumb,full}/` that no `custom_covers` row refers to, and
leftover native temp files older than one hour. A failure there is logged and never fails the scan.

## Scheduling

- The controller is `scanControllerProvider`. It watches only
  `appDatabaseProvider` and `appPathsProvider`; settings, permissions, the
  catalog and the Rust ports are read when a pass starts, so a settings
  change (for example `completeSetup`) never rebuilds it mid-scan. Creating it
  starts no timer and does no I/O.
- `ScanController.ensureStartupWork()` (the `ScanStartupWork` capability) is called once per
  launch by Home after its first frame, through `scanStartupWorkProvider`. With
  setup done and no scan requested in this session it scans 2 s later and
  collects orphan tracks at 12 s (or right after the scan, when that is still
  running). With setup not done it starts nothing. Known coupling: the trigger
  depends on Home being built; a future "restore last tab" must call
  `scanStartupWorkProvider` too (never the controller directly).
- One pass at a time. After each completed scan the controller publishes
  `ScanFinished` and then runs `runTrackGc` (which never throws) and, right
  after it, `customCoverControllerProvider.collectUnreferencedFiles()` (custom
  cover files no row refers to; see "Custom cover import" for where they live). The startup timer runs both through the same
  loop. Each is injected (`collectGarbage`, `collectCoverFiles`) and each
  failure is caught and logged, so neither can break a scan. A pass that
  fails or is stopped publishes `ScanFailed` or nothing and collects nothing.
- Stuck native calls: a tag call past 90 s marks that music folder stuck
  (`ScanSession.stuck`): it is skipped, with no reads and no missing marks,
  until the pending call returns; other folders keep scanning. A cover call
  past 60 s marks the cover pass (`ScanSession.coversKey`). When the pending
  call returns, the mark clears and one automatic scan runs, once per folder
  or kind per session (an automatic scan arms nothing further).
- Dispose sets a flag checked before every batch; a running pass ends without
  further writes and publishes nothing.
- Session memory (`ScanSession`): short files already seen, track ids whose
  cover failed, cover keys with no colours, stuck marks. The pass is
  `runScanPass` in `library/data/scan/scan_pipeline.dart`: permission check
  (Android: audio must be granted; images only decide `sidecars`), per folder
  exclusions, listing, tag pass (folders whose pass finished are collected),
  then one cover pass over those folders, then the counts. Database errors of
  a folder end that folder with `io`.

## Scan status as produced

`lib/src/library/domain/scan_status.dart` declares the values (frozen).
`scanStatusProvider` is the controller's `status` stream and
`libraryScanCommandsProvider` is the controller itself
(`lib/src/library/state/scan/scan_controller.dart`).

- `ScanRunning(phase, done, total)`: `listing` (0 of 0) when a scan starts,
  then `tags` (files to read) and `covers` (tracks that need a cover). Counts
  are per phase and sum over the music folders; `done` is counted after each
  batch. A reader maps `tags` to the first half of a bar and `covers` to the
  second, so the bar never goes back. Published at most once per 300 ms; the
  newest progress is always delivered (a timer at the end of the interval),
  and a final state goes out at once. A new listener first gets the latest
  value.
- `ScanFinished(tracks, albums, artists, added, at)`: counts of the visible
  library (present tracks, distinct albums with both keys, distinct artists of
  those tracks). `added` is summed over a scan and the follow-up pass that
  absorbed requests made while it ran.
- `ScanFailed(kind)`, `kind` one of `permission` (Android without audio
  access), `native_timeout` (a native call is stuck, or a stuck folder was
  skipped), `native_unavailable` (the Rust library did not answer), `io`
  (database or file trouble). Failures never throw out of `rescan`. A folder
  whose pass fails does not stop the other folders; the first failure kind of
  the scan is the one published.
- `rescan({full})` is ignored (logged) while `library.setup_done` is false,
  otherwise it completes at once. While a scan runs, any number of requests
  become one follow-up pass (`full` is or-ed). Cover re-extraction for keys
  that `coverMissesProvider` reports runs as a quiet job through the same
  queue (no status): keys are collected, debounced 2 s, then `reExtractCovers`.
- A scan is quiet unless it has work: readers should show progress only for
  `ScanRunning` in `tags` or `covers` with `total > 0`, and a summary only when
  `added > 0` and `at` is under 10 s old (the Home card does exactly that, see
  "Home scan card").

## Music folders

`MusicFolderEditor` (`library/state/scan/music_folder_editor.dart`, provider
`musicFolderEditorProvider`) is the write side of music folders and their
exclusions. Every call returns a value and never throws; the screen resets its
buttons in `finally`.

- `addFolder(path, {fromCatalog})`: the path is canonicalised through the
  catalog (not for a path the catalog itself listed, such as a MediaStore
  folder, which is only normalised), must be a folder, and is checked against
  the live roots with `checkNewRoot`. Results: `FolderAdded(revived)`,
  `FolderAlreadyChosen`, `FolderTooBroad`, `FolderInsideExisting(root)`,
  `FolderContainsExisting(root)`, `FolderNotADirectory`, `FolderWriteFailed`.
  The write (`addLocalSource`) is one transaction: a plain insert of `sources`
  (kind `local`, ULID uid, name = folder name) and `source_mounts`; a root that
  was chosen before keeps its source id and returns through `reviveSource`
  (its tracks come back `missing` for the next scan; removed exclusions stay
  removed).
- `removeFolder(folder)`: one transaction, `removeFolderExclusion` for every
  live exclusion of the source, then `removeSource`.
- `excludeFolder(folder, path)` / `excludeInAnyFolder(folders, path)`: the
  parent of the path is canonicalised and the last part joined back (the leaf
  link is not followed). The path must be strictly inside a chosen folder;
  the folder key is the relative path and `display_path` stores the absolute
  path (the screen shortens it with `folderDisplayPathOf`). Results:
  `excluded`, `outsideFolder`, `alreadyExcluded`, `writeFailed`.
  `includeFolder` undoes it (and asks for a scan, ignored before setup).
- `applyFirstRunDefaults()`: once, only when audio may be read and no folder
  is chosen. The flag is set before anything is written. Linux adds the XDG
  music folder (shown with a "Suggested" badge while a root equals it).
  Android adds `<internal>/Music` when MediaStore has audio in it and
  excludes its direct `Ringtones`, `Notifications` and `Alarms` folders that
  have audio (any letter case).
- Android lists (they take the listed folders `raw`, required: a failed read has
  no list): `folderCandidates()` (MediaStore folders not chosen, not
  inside or containing a chosen one; the first-run card reads it),
  `estimatedTrackCount()` and `subtreeCounts()`
  (counts from the catalog's pre-filtered numbers minus excluded subtrees;
  null on Linux, and null when the index is empty or the read failed, never "0").
  `folderCandidatesProvider` yields a `FolderListState` (`FolderListLoadFailed`,
  `FolderListNoIndexedMusic`, `FolderListReady(candidates)`);
  `folderPickerTreeProvider.family(FolderPickerMode)` yields a
  `FolderPickerResult` (`FolderPickerFailed`, `FolderPickerNoMusic` (add only),
  `FolderPickerLoaded(tree)`) for the step pickers. Providers in
  `folder_candidates_provider.dart`
  refresh after each edit (`folderEditsProvider`) and when `musicFoldersProvider` changes.
  `mediaIndexRefreshProvider` (`media_index_refresh.dart`, not autoDispose) runs one
  index refresh at a time for the sheet and the first-run card (`idle` / `running` /
  `finished` with a `runId`); on `done` or `timedOut` it re-reads the folders,
  invalidates `audioFoldersProvider` and the suggestion, and asks for a library
  rescan (a no-op before setup).

## First run

`lib/src/screens/first_run/state/first_run_gate.dart`:

- `firstRunRequiredProvider` (`Provider<bool>`): `!setupDoneProvider`, true
  until the setting `library.setup_done` is written.
- `firstRunPath` is `/welcome`. While the gate is true, the router redirects
  every location there. The route is registered from
  `screens/first_run/first_run_registration.dart`. If the gate is true and no
  route serves `/welcome`, the router throws `StateError` when it builds. The
  route is top level (outside the shell) and serves `FirstRunPage`.
- Media permissions state: `MediaPermissions` (`platform/domain/media_permissions.dart`,
  provider `mediaPermissionsProvider`) reports `audio` and `images` as
  `granted`, `denied`, `permanentlyDenied`, `limited` or `notApplicable`.
  `allGranted` is false for `limited` (Android 14 partial photo access). The
  screen asks for audio first and for images only after audio is granted.
  Linux uses `NoMediaPermissions` (everything `notApplicable`). Android uses
  `permission_handler` (`Permission.storage` for both rows up to SDK 32,
  `Permission.audio` and `Permission.photos` from SDK 33). The plugin reports a
  permanent denial as `denied` from a status read, so the Android class keeps
  the last `request()` result per row and never downgrades `permanentlyDenied`
  to `denied` until a read returns anything but `denied` (`mergeStatus`); requests are
  serialized and a repeated request shares the one in flight.
- Media permissions (manifest): `READ_MEDIA_AUDIO`, `READ_MEDIA_IMAGES` and
  `READ_MEDIA_VISUAL_USER_SELECTED` (Android 14 partial access counts as not
  granted), `READ_EXTERNAL_STORAGE` up to SDK 32. Never
  `MANAGE_EXTERNAL_STORAGE`. `POST_NOTIFICATIONS` is not declared.

### The screen

`FirstRunPage` (`screens/first_run/ui/`), one scrolling column (at most 640
wide): header, permissions (only where `MediaPermissionState.applies`),
appearance, library tabs, music folders, exclusions, and the floating arrow
(`SetupNextButton`). Shell differences come from the platform, not from the
width: the permission group from `MediaPermissionState.applies`, the folder
dialog or MediaStore sheet from `LocalAudioCatalog.folderChoice`.

- Every choice is written at once (folders, exclusions, theme, language,
  tabs), so reopening the page mid-setup shows the earlier choices.
- Permissions: `mediaPermissionStateProvider` (`AsyncNotifier`) holds the
  state; `request()` asks for audio and, once audio is granted, for images.
  The page re-reads the state when the app returns to the foreground
  (page-local `AppLifecycleListener`). A permanent denial is kept by the
  Android class until a read shows anything but `denied`, so "Open app
  settings" survives that read. Photos "limited" is not granted and explains
  why in a snackbar.
- The arrow: Android shows it (scale-in) only with both permissions and at
  least one folder; Linux always shows it, dimmed with a tooltip until a folder
  exists. `completeSetup` reads its dependencies before any await (setting
  `library.setup_done` re-runs the router redirect and disposes the page),
  sets the flag, requests the scan, awaits the write and flushes the settings.
  Home's `ensureStartupWork` then sees the requested scan and schedules no
  second one.
- Each list switches on `AsyncValue`: a short spinner, an error line with
  "Try again", the empty note, or the rows.
- Android folder lists (`FolderListState`: `loadFailed`, `noIndexedMusic`,
  `ready(candidates)`) drive the "Thư mục nhạc" card; the two folder pickers
  read `FolderPickerResult` (below). Linux never watches them. A failed read is
  "Không tải được" + Thử lại (`ref.invalidate(audioFoldersProvider)`), never the
  empty note; an index with no music is "Android chưa thấy bài nhạc nào" + Quét
  lại.
- Quét lại is one shared run, `mediaIndexRefreshProvider` (`idle`,
  `running(runId)`, `finished(runId, outcome, found)`): the add picker's button
  and trailing row and the card's button all start or join it, so the card
  shows the progress of a run the picker started. A surface shows a result only
  for a run that started or ended while it was shown (it remembers the run id
  at mount); an older `finished` is never news. The exclusion picker has no
  Quét lại.
- **Step folder pickers** (Android, both `SetupMode`s; Linux keeps the system
  dialog, iOS the one fixed folder): `showFolderPickerSheet`
  (`folder_picker_sheet.dart`) shows `KFolderPickerBody` (`kanaru_ui`) in the
  sheet frame of `showKFolderPickerFrame` (the frame `showKFolderPicker` uses
  too), because the notice, banner, rescan row and open-at change while the
  sheet is open. One pick per opening, applied before the sheet closes: a write
  failure is a snack bar in the sheet's own messenger and the sheet stays. A
  tap outside the sheet closes it at any level (Back goes up one level); a
  write still running then is awaited, so the settings rescan and its snack bar
  still happen (on the page's messenger). The pure
  `FolderPickerTree` (`library/domain/scan/folder_picker_tree.dart`) is built
  once per input change by `folderPickerTreeProvider` from one MediaStore read
  (`audioFoldersProvider`, read once), the volumes, the music folders and the
  exclusions; `MediaStoreFolderPickerSource` turns it into synchronous levels
  (ids are absolute paths; the volume list / music-folder list is id `top`;
  an unknown id opens the nearest existing ancestor). The tree never hides a
  folder the old flat lists offered (reachability rule): each listed folder
  gets its ancestors up to its anchor with deep counts summed.
  - Add: anchor = the root of its known volume. A folder on no known volume
    (a failed volume list, an unknown mount) is an orphan: a top entry titled
    by its full path, after the volumes. One volume and no orphan opens
    straight into the volume; otherwise the first level is the volume list
    ("Bộ nhớ"). Live music folders stay enterable ("Đã là thư mục nhạc · N bài ·
    M thư mục"). The primary button (`AddVerdict`) is "Dùng thư mục này", or
    disabled "Đã là thư mục nhạc" / "Đã có trong thư mục nhạc" / "Chứa thư mục
    nhạc “X”" (first inside one by name); plain disabled at a volume and at the
    list. A rescan notice, the scanning state, the failed / still-empty states
    and the rescan row at the end of every level are the old sheet's states on
    the new slots (`notice`, `listEnd`, banner); the scanning state replaces the
    list. After a rescan this picker saw found music and nothing is chosen, the
    picker moves once to `Music` (no pick, no write).
  - Exclude: anchor = the deepest music folder that strictly contains the
    folder; folders outside every one are dropped. Music folders are always top
    entries (an empty level when MediaStore lists nothing under one); one music
    folder opens straight in it, several give "Tất cả thư mục" (same-named ones
    say where they are). Excluded folders are blocked rows ("Đã loại trừ") and
    their contents count nowhere. The primary button is "Loại trừ “X”", disabled
    "Loại trừ thư mục này" at a music folder and at the list. In settings the
    snack bar says "Đã loại trừ “X” · đang quét lại" with Hoàn tác
    (`includeFolder`, which asks for a scan); first run shows none.
- Once per app launch, when the card shows "no music" and the audio permission
  is granted, a post-frame callback calls `autoRunOnce()` (never from build).
  "Thêm thư mục" is off while a run is in flight; "Tiếp tục" is unaffected.
  On Android < 10 the first run reports `unsupported` and every Quét lại entry
  disappears.

## Home scan card

`ScanProgressCard` (`lib/src/library/ui/scan/scan_progress_card.dart`) sits in the
status slot of Home's page, above the shelves (`HomeStatusSlot`, see "Home status slot"
below; `HomePage`, `lib/src/screens/ui/home_page.dart`). It watches only `scanStatusProvider`; the
mapping from status to card is the pure function `scanCardStateOf`
(`scan_card_state.dart`). It uses `ProgressNoticeCard` from `kanaru_ui`.

| Status | Card |
|---|---|
| `ScanRunning` in `tags` or `covers` with `total > 0` | Sync icon, "Scanning the library", "Reading tags and covers · done / total songs", progress bar |
| `ScanRunning` in `listing`, or any phase with `total == 0` | none |
| `ScanFinished`, `at` under 10 s old, `tracks == 0`, scan was requested | Folder-off icon, "No songs found", "Add another folder or remove some exclusions", [Change folders] (opens Settings, Library, folders), no bar |
| `ScanFinished`, `tracks == 0`, startup scan | none |
| `ScanFinished`, `at` under 10 s old, `added > 0` | Check icon, "Added N songs", "A albums · B artists", no bar |
| `ScanFinished` with `added == 0`, or older than 10 s | none |
| `ScanFailed` | `ProgressNoticeCard` error tone (error-coloured icon), "Could not scan the library", "Could not read the music folders. Check access and try again.", [Try again] (`rescan()`). No freshness limit and no hide timer: it stays until a later status replaces it |
| `ScanIdle`, stream loading or error | none |

- The bar follows the two phases as one: `tags` fills 0 to 1/2 and `covers` 1/2 to 1,
  so it never goes back. Totals grow as each folder adds its own, so with several
  folders the bar can still step back once.
- A scan that has nothing to read (the usual startup scan of an unchanged library)
  never shows a card: it is quiet because the card needs a non-zero total.
- A finished card hides itself after 4 s, or when its 10 s of freshness run out
  if that comes first. A card built later (Home rebuilt in another branch) shows a
  summary only while it is under 10 s old, for what is left of those 10 s and at most
  4 s; an older one is never replayed. The hide timer starts once per `ScanFinished`
  value.
- The empty-library card appears only when the scan that finished was asked for by a
  caller of `rescan` (the first-run arrow, a user rescan; `ScanOrigin`). The automatic
  startup scan of a library with no songs stays quiet, so it is not repeated at every
  launch.
- Counts use the locale's grouping (`2,418` in English, `2.418` in Vietnamese).
- The icon does not spin: `ProgressNoticeCard` takes a plain icon.

`HomePage` also starts the scanner's startup work: after its first frame it calls
`ref.read(scanStartupWorkProvider)()` once
(`lib/src/library/state/scan/scan_startup.dart`; see "Scheduling"). That provider reads
`libraryScanCommandsProvider` and calls `ensureStartupWork()` only on a scanner that
implements `ScanStartupWork`, so a scripted implementation of the commands starts
nothing (no timers in widget tests). On the mobile shell Settings is the
last row of the sidebar and, below 600 dp wide, the last button of the bottom bar.

## Home status slot and shelves

The page (`HomePage`) is a fixed `PageHeader` over one scrolling column at the full
width of the content area, like the library lists (no `KPage` 720 cap). Mobile shelves
bleed to the screen edges with the gutter inside the row; the page ends in
`SelectionInsetSliver` so it scrolls clear of the floating dock.

- **Status slot** (`screens/home/ui/home_status_slot.dart`): one card, either the
  missing-permission card or `ScanProgressCard`. The permission card
  (`home_permission_card.dart`, `ProgressNoticeCard` in the `alert` tone: `errorContainer`,
  actions under the text) shows on Android while `MediaPermissionState.audioBlocked` and
  the user has not pressed "Not now" this session (`homePermissionLaterProvider`, never
  saved). [Allow] runs `mediaPermissionStateProvider.request()`; when audio is
  `permanentlyDenied` the button is [Open app settings]. The slot re-reads the permission
  on every app resume (`AppLifecycleListener`, disposed with the slot); a change from
  blocked to granted runs `rescan()` once. Shelves are not hidden by the card.
- **Body** (`home_body.dart`), by what the reads say: nothing while the library check or
  the Nghe gần đây read is pending (or the library check failed with no value); no library
  song and nothing played: the empty state; songs but nothing played: Mới thêm and a
  `KHintCard`; otherwise the five shelves in fixed order (a listener who only streams gets
  all five). A failed Nghe gần đây read with no earlier value counts as "played".
- **Shelves** (`home_shelves.dart` over `home_shelf.dart` and `KShelf`): card width
  `KLayout.shelfCard` (128 mobile, 150 desktop), row height = width + the card's
  `KGridCard.footerExtent`. First read: six placeholder tiles (round for artists); empty:
  one line; a failed re-read keeps the old rows; a failed first read leaves a blank row of
  the same height. Song cards are `SongGridCard(selectable: false)` and a tap plays the
  shelf's ids from that card with `PlayContext(PlayContextKind.home, ref: shelfId)`.
  Titles and `›` push `HistoryLocations.history` (Nghe gần đây) or the `HomeLocations`
  pages (Mới thêm opens on the chip in force).
- `HomePage` calls `homeRefreshProvider.notifier.checkDay()` after its first frame and on
  every resume.

## Settings keys

Declared in `lib/src/library/state/scan/scan_settings.dart`.

| Key | Default | Meaning |
|---|---|---|
| `library.setup_done` | false | First run finished. While false the router sends every location to `/welcome` and `rescan` is ignored. |
| `library.min_duration_ms` | 30000 | Files shorter than this are not stored (0 = off). Non-int: default; int clamped to 0..180000 and snapped to 5 s. While absent it follows `library.skip_short_tracks` (false: 0, otherwise 30 s). Writing it also writes `skip_short_tracks = value > 0`. Provider `minDurationMsProvider`. |
| `library.skip_short_tracks` | true | Compatibility mirror of `min_duration_ms` (`value > 0`), never deleted; `skipShortTracksProvider` stays for the playlist importer. |
| `library.min_size_bytes` | 0 | Files smaller than this are not stored. Stops: 0, 100 KB to 1 MB by 100 KB, 1.5 to 10 MB by 0.5 MB (decimal: 1 KB = 1000 B, as Android and Linux file managers show sizes); any int snaps to the nearest stop, non-int: 0. |
| `library.format_groups` | all | List of format group ids that are scanned. Unknown ids dropped; missing, damaged or empty: all groups. |
| `library.respect_nomedia` | false | Linux only: skip folders holding a `.nomedia` file. |
| `library.dedup_by_file_name` | false | Tracks with the same file name (no extension, `groupKey`, accents kept) in different folders show as one, the best copy (see "Duplicate hiding"). Display only; applies at once. `dedupByFileNameProvider`. |
| `library.artist_separators` | `;` `/` `feat.` `feat` `ft.` `ft` `featuring` | Artist separators, in stored order (`artistSeparatorsProvider`, `read_rules_settings.dart`). Entries go through `cleanSeparator`: no control characters, trimmed, 1 to 64 characters, no repeat (any case), at most 64. A damaged list (not strings, or an entry the check refuses): the default list as a whole; an empty list is valid (no splitting). |
| `library.artist_keep_whole` | `AC/DC` | Names that stay one artist (`cleanKeepWhole`, same rules and fallback). |
| `library.language_source` | `tagThenDetected` | `tagThenDetected` / `tagOnly` / `detectedOnly` (`enumByName`; unknown: default; `detectedOnly` decodes to the default until Rust can detect on request). |
| `library.read_rules_applied` | `{}` | Written by the scanner only: source uid to the fingerprint its rows were last read with (see "Read rules"). A missing entry or a non-string value counts as the default fingerprint. |
| `library.setup_defaults_applied` | false | The first-run defaults were added once, so removing `Music` later does not bring it back. |

## Scan rules

Settings (`scan_settings.dart`) become one `ScanRules` per pass:

- `minDurationMs`: Android pre-filters by MediaStore duration in the listing; both
  platforms drop short files in the tag pass; an unchanged Linux row is judged by its
  stored length in `diffScan` (`shortDropped`).
- `minSizeBytes` and `allowedExtensions`: `ScanRules.applyTo(listing)` runs in
  `_scanFolder` right after `LocalFolderSource.list`, in one place for both
  platforms (it lives in `library` because `storage` sits below it and must not
  know `library` types). A listed size of 0 or less is unknown and never filtered.
  Dropped files are counted in `SourceListing.ruleOut`.
- `respectNomedia`: forwarded to `listAudio`; the Linux walk skips a folder holding a
  file named `.nomedia` with everything below it and counts it in
  `AudioListing.nomediaOut` (folders, not files), which `LocalFolderSource` adds to
  `ruleOut`. Android ignores it (MediaStore already honours the file).
- `ruleOut` is not part of `filteredOut` on purpose: a listing emptied only by
  format, size or `.nomedia` rules still trips the empty-root guard (`rootSuspect`,
  rows kept, warning logged). A bad value can therefore never empty the library; a
  root that really only holds disabled formats keeps its old rows (accepted, safe
  side). Rule-dropped files in a root that still lists other files become missing
  candidates as usual, and come back when the rule is relaxed.
- A row dropped by any rule is only `missing` (7-day GC grace; a playlist entry keeps
  it for good), never deleted by the scan.
- Android first-run estimate: `audioFolders(minDurationMs)`; `audioFoldersProvider`
  passes `minDurationMsProvider`. Size is not part of the estimate.
- Format groups (`format_groups.dart`): mp3 · flac · m4a (m4a, aac, alac) · ogg (ogg,
  oga, opus) · wav · aiff · ape · wavpack · dsd; a test checks their union equals
  `audioExtensions`. `losslessExtensions` is the extension set for lossless features;
  `.m4a` is not in it (AAC or ALAC: the codec decides where known).

## Duplicate hiding

`database/track_duplicates.dart` `applyDuplicateHiding` sets `tracks.dup_hidden`
(ranking in `docs/system-architecture-database.md`, "Library reads and search").
`library/state/scan/duplicate_hiding.dart` wraps it in `DuplicateHiding`, which
runs one call at a time and reads the setting when each call starts, so the last
call always applies the newest value. Callers:

- `scanControllerProvider` registers `listenDuplicateHiding`: a change of
  `library.dedup_by_file_name` recomputes at once, no scan.
- `runScanPass` calls `ScanPipelineDeps.applyDuplicateHiding` after each folder
  whose tag pass added, updated or marked rows, and once after the folder loop,
  before the cover phase and the library counts, so new, missing and revived
  copies are reflected and the counts follow. Skipped when the app is closing.
  A failure is logged and does not fail the pass. A toggle during a pass is not
  lost: the next call reads the setting then.
- `MusicFolderEditor` (`removeFolder`, `excludeFolder`, `includeFolder`) calls it
  right after the write, so the other copy of a song whose shown copy just
  left appears without a scan.

The key (`tracks.name_key = groupKey(stem of locator)`) is written by
`buildTrackRow` with every read. Known gap: Favorites lists still show hidden
copies (playlist code owns it).

Lossless = `codec` in `losslessCodecs` (`FLAC`, `ALAC`, `WAV`, `AIFF`, `APE`,
`WavPack`; `MP4`, an `.m4a` whose codec is not known, counts as lossy) or, when the codec is NULL,
the extension in `losslessExtensions`. Known limit: only the file name is
compared, so unrelated songs both called `01.mp3` merge while the setting is on.

## Read rules

`LibraryReadRules {separators, keepWhole, languageSource}` (`domain/scan/read_rules.dart`;
settings in `state/scan/read_rules_settings.dart`) say how tags become rows. Defaults are
what the scanner did before the settings existed. Its `fingerprint` is the lower-hex SHA-1
of the canonical JSON `{"v":1,"sep":[...],"keep":[...],"lang":"..."}` of the cleaned lists
in stored order (a test pins the default's value; never `hashCode`).

A change reaches rows already in the library by a **full re-read per music folder**, with
no watcher and no schema change:

- A pass reads the rules and `library.read_rules_applied` once, when it starts
  (`ScanPipelineDeps.readRules`, `readRulesApplied`), like the scan rules.
- `_scanFolder` runs a folder as full when a full pass was asked **or** its applied
  fingerprint differs from the pass's (no entry: the default fingerprint, so a first run
  or an upgrade re-reads nothing).
- After a folder's tag pass the pipeline calls `onReadRulesApplied(sourceUid, fingerprint
  of this pass)` **only when every row of the folder was read with the pass's rules**
  (`FolderTagResult.readEveryRow`): the pass finished with no failure and no stuck native
  call, and its report shows no row kept unread: not a suspect root (reachable but empty
  listing over rows), no `uncertainKept` rows (subfolders that could not be listed or
  stat'ed), no `keptUnderLostMount`, no `transientSkipped`, no `writeFailed`. Permanent
  errors on unchanged files do not count (those files cannot be read anyway). The
  controller provider merges the entry into the map (read and write with no await between,
  so folders finishing together keep each other's entries). An unreachable folder (SD
  card out), a stopped, failed or partly kept pass writes nothing, so the folder is full
  again on the next pass, the startup scan included. A change made mid-pass leaves the old
  fingerprint written, so the next pass re-reads.
- The settings page calls a plain `rescan()` after each change (a running pass queues
  it): the pipeline reads in full every folder whose applied fingerprint differs, and
  only those. `ScanFinished` and `scan_status.dart` are unchanged.

Known effect: for an album with no album artist the album key falls back to the first
split artist, so a separator change can move such albums' keys (a custom album cover keyed
to the old one stops matching; restoring the separators restores it).

## Known couplings

- **The startup scan depends on Home being built.** `HomePage` calls
  `scanStartupWorkProvider`. A feature that opens another page first (restoring the last
  tab, a deep link) must call that provider too, or the library is not scanned at launch.
  Do not call the controller directly: the real controller would start timers in tests
  that script the scan commands.
- **No automatic rescans.** Scans run at startup, after the first-run arrow, after an
  exclusion is undone and on any `rescan()` call. There is no folder watcher and no
  MediaStore observer. On Android a file copied in just now may be missing until
  MediaStore has indexed it. Two paths ask Android to index the top-level folders
  (`MediaScannerConnection`) and reread the list: "Quét lại" in the first-run folder
  sheet and card (user), and one run per app launch on the first-run card when Android
  shows no music (automatic). Neither adds a Home action or a startup scan; a run that
  ends after setup asks for a library rescan (`mediaIndexRefreshProvider`).
- **A failed scan shows on Home only.** `ScanFailed` is drawn by the Home scan card
  (with Try again); the library pages draw nothing for it. A user who revokes the audio
  permission on Android also gets the permission card, which takes the card's place.
- **Two error columns**: `scan_error` is the tag pass only, `cover_error` the cover
  pass only, so neither overwrites or clears the other's error.
- **Startup work shares the controller's loop.** Garbage collection and the custom
  cover cleanup run inside it, so they never overlap a scan, and neither can fail one.

## Rust

`rust/crates/kanaru_media`:

| Module | Contents |
|---|---|
| `error` | `MediaError` (above) |
| `cancel` | `Cancel::new()`, `with_timeout(Duration)`, `cancel()`, `check() -> Result<(), MediaError>` |
| `limits` | `MAX_FILE_BYTES_UNSEEKABLE` 256 MiB, `MAX_COVER_BYTES` 32 MiB, `MAX_COVER_PIXELS` 40 000 000, `MAX_TAG_FILE_SECONDS` 30 |
| `tags/` | `read_tags(path, open, cancel) -> Result<TrackTags, MediaError>`; `mapping`, `language`, `errors`, `tags_fallback` (broken ID3v2), `id3_recovery` (bounded symphonia read, chunk and prefix locators, views, `to_lofty`) |
| `covers/` | `make_cover(audio, open, sidecars, cache_dir, memo, cancel)`; `sources`, `decode_limits`, `thumbnail`, `gate`, `jpeg_header`, `webp_exif`, `key`, `colors`, `cache` |

`rust/crates/kanaru_bridge`:

| Module | Contents |
|---|---|
| `pools` | `background()`, `interactive()`, `waveform()`. 8 MiB thread stacks, a panic handler on each pool. Background size from `background_threads(cores, android)`: Android uses half the cores, at most 4; desktop uses all but one |
| `guard` | `guarded(f)`: a panic becomes `NativeError` with kind `Panic`, not transient. Works with `panic = "unwind"`; never set `abort` |
| `source` | `Source::Path(String)`, `open_source(&Source)` |
| `os` | `lower_current_thread_priority()`: the only `unsafe` in the workspace |
| `api/error.rs` | `NativeError` DTO |
| `api/tags.rs` | `read_tags_batch(paths) -> List<TagReadDto>`, `detect_title_languages(titles) -> List<String?>` (same codes as the tag reader, `None` when unsure) |
| `api/covers.rs` | `extract_covers_batch(cacheDir, items, sidecars)`, `cover_colors_for(cacheDir, keys)`, `import_cover_file(path, outDir)` |

Every file is parsed under `guarded`, on a pool, so one bad file cannot take the
scan down.

### Rust: tags

`read_tags_batch(paths)` returns one `TagReadDto { path, fields?, error? }` per
path, in order, on the background pool, each file under `guarded`. `kanaru_media`
never opens a file itself: `read_tags` takes an `open` callback and the bridge
passes `open_source`, so the regular-file rule holds. The extension is a hint;
lofty sniffs the content (`ParsingMode::BestAttempt`, no pictures, a 30 s
deadline checked before open and before parsing; a parse that finished is kept).
The deadline does not bound a blocked read: that bound is the Dart-side call timeout
that marks a root stuck (a hung read keeps its pool thread until it returns). `.dsf`/`.dff` give an empty result without an
error (filename-only), `.wma` is `Unsupported`.

`TagFieldsDto` (numbers are `i32`/`i64`; zero audio properties and a zero duration
are null): `title`, `artists` (every `TrackArtists`/`TrackArtist` value: repeated
Vorbis `ARTIST`, ID3v2.4 NUL lists; else the plain artist), `album`, `albumArtists`,
`genres`, `composers` (every `Composer` value, as artists), `year` (first four digits of RecordingDate, Year,
ReleaseDate, OriginalReleaseDate: the first one that parses), `trackNo`,
`trackTotal`, `discNo`, `discTotal`, `titleSort`, `artistSort`, `albumSort`,
`languageTag`, `detectedLanguage`, `comment`, `durationMs`, `bitrate`, `sampleRate`,
`bitDepth`, `channels`, `codec` (`FLAC`, `MP3`, `MP4`, `WAV`, `Opus`, `Vorbis`, ...:
the format lofty recognised; an MP4 file gives the codec
inside it: `AAC`, `ALAC`, `MP3`, `FLAC`, or `MP4` when lofty does not name it. Known
limit: lofty misses ALAC in files of ffmpeg's `mp4` and `mov` muxers; its `.m4a` muxer is fine).

Caps (on character boundaries): 1 KiB per text value, 4 KiB comment, 32 values per
multi-value field, a raw date over 64 bytes is skipped.

Errors: a lofty failure is `Corrupt` or `Unsupported` (an unknown format), never an
`Io` of kind `Other`; I/O errors keep their kind (so `TimedOut` is transient). A
truncated or inconsistent file is `Corrupt`, a permanent result.

**Broken ID3v2 tags** (`tags/tags_fallback.rs`). lofty fails the whole file at the
first ID3v2 frame it rejects. When the read fails for a reason that is not
transient, the file is read again from the same open reader, for MP3, WAV, AIFF
and FLAC only (by the sniffed type); a healthy file never takes this path. The
deadline is checked before each step of that read; once it has passed, lofty's
error stands (never `Timeout`), and other types keep lofty's error untouched:

| Type | Where the ID3v2 tag is | Read again with lofty | Tag used |
|---|---|---|---|
| MP3 | up to 4 tags in a row at the start | from after them (ID3v1, APE, properties) | recovered ID3v2, else ID3v1/APE |
| WAV, AIFF | up to 4 top-level `id3 `/`ID3 ` chunks | whole file with those chunk ids read as `JUNK`; if that fails, once more without any tag (properties only) | recovered ID3v2, else RIFF INFO / AIFF text |
| FLAC | up to 4 tags in front of `fLaC` (`fLaC` + STREAMINFO exactly where they end) | from `fLaC` (Vorbis comments, properties) | Vorbis comments, else recovered ID3v2 |

The frames come from symphonia, which keeps the frames before the damage and skips a
frame with bad content; they are rebuilt as a lofty ID3v2 tag (`to_lofty`: text
frames, `TXXX`, `COMM`, ID3v2.2/2.3 ids upgraded, a 2.3 `TYER` joined with
`TDAT`/`TIME`) and go through the same mapping as a healthy tag, so the same frames
give the same fields. Only one difference: a recovered MP3's `bitrate` does not count
the tag's bytes (lofty's MP3 overall bitrate is file bytes over duration). Bounds:
16 MiB of ID3 bytes per file, 1024 frames per tag, 1024 chunk headers walked;
pictures are not recovered (folder covers still apply). No forward scan for a
mis-sized tag: a FLAC whose `fLaC` is not exactly where its prefixes end keeps only
the prefixes' fields (no properties), and an MP3 whose audio is not near the declared
end of its tags may lose its properties. Outcomes:

- Some fields or the audio properties recovered: a normal result. Fields written
  after the damage are missing (a title without its artist is shown as such).
  Fields without properties count only when lofty failed on a tag (a
  `TagParseError`, or an ID3v2 frame, header or timestamp error, in its cause
  chain, and no I/O error outside a frame: `tags::errors::is_tag_failure`). An
  I/O error under an ID3v2 frame error is that frame ending early (a `COMM` frame
  too short for its language field), so it counts as a broken tag; an I/O error
  outside a frame means the file ended or could not be read.
- A healthy tag in front of broken or missing audio (garbage after the tag, a tag
  with nothing after it, a cut FLAC stream, a FLAC file that ends inside its ID3v2
  prefix, a WAV without `fmt `, an AIFC whose compression name is not UTF-8):
  lofty's original error, still a scan error.
- A tag that cannot be recovered at all but audio that reads: a result with the
  properties and no tag fields (filename-only title), **no longer a scan error**.
- Nothing recovered (no ID3v2 tag where the type keeps one, no frame and no readable
  audio): lofty's original error, same `MediaError` class as before.
- A transient I/O error during the second read: that error (the row is retried).
- Known gap: an MP3 with a healthy ID3v2 tag and a broken APE trailer. lofty counts
  the APE failure as a tag failure and the read from after the ID3v2 tag fails on
  the same trailer, so the row has the ID3v2 fields but no duration or audio details.
- Known gap: an MP3 cut exactly inside the fixed fields of an ID3v2 frame (the end
  of file falls in a frame's language or similar field) whose audio cannot be read
  again from after the tag. The end-of-file sits under the frame error, so it counts
  as a broken tag: the row has the fields before that frame but no duration instead
  of a scan error.

Rows already in the library were not re-read for this when it was added; the
next scan with `tagsPassVersion` 4 reads them again.

## Old prototype references

The old prototype (retired repo, code only):

| Area | Old code |
|---|---|
| Indexer | `lib/core/indexer/library_indexer.dart`, `walk_audio_files.dart`, `scan_diff.dart`, `scan_rules.dart`, `cover_pass.dart`, `folder_watcher.dart`, `cover_paths.dart` |
| Paths | `lib/core/paths/app_directories.dart` |
| Rust | `rust/src/tag_reader.rs`, `tag_batch.rs`, `cover_batch.rs`, `cover_thumbnail.rs`, `cover_decode_limits.rs`, `webp_exif.rs` |

Pitfalls the old app hit, and where the design answers them:

- A transient I/O error became "no cover" for good. Answer: versions move only on
  a permanent result.
- An empty mount point deleted the whole library. Answer: explicit ids only; no
  missing marks on an unreachable or empty root; the GC keeps its grace period.
- An upsert on the wrong target reset `added_at` and ids. Answer: conflict target
  `(source_id, locator)`; identity never rewritten.
- FIFOs hung `open()`, and network roots hung whole scans. Answer: regular files
  only; per-root timeout.
- Decoder memory blew up, and a 2 MiB thread stack was too small for the tag
  library. Answer: `limits`, 8 MiB pool stacks, `guarded` per file.
- A malformed cover key escaped the cache folder. Answer: `isCoverKey` and
  `coverRelativePath`, which throws.
- Empty or relative XDG variables broke the paths. Answer: `LinuxAppPaths`
  ignores non-absolute values (`platform/data/linux_app_paths.dart`).
- A prefix match hid `Live Albums` when `Live` was excluded. Answer:
  `folderLocatorRange`.
