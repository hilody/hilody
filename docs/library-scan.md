# Library scan

Read this for local discovery, Rust tag/cover pipelines, scan/read/album rules,
custom covers, iOS bookmarks, or first-run folder data. Scope:
`lib/src/library/{domain,data,state}/scan/`, `custom_cover_store.dart`,
`lib/src/platform/data/local_files/`, `rust/crates/hilody_media/`,
`rust/crates/hilody_bridge/src/api/{tags,covers}.rs`. Related:
[library.md](library.md), `docs/database.md`, [platform.md](platform.md),
[shell-and-navigation.md](shell-and-navigation.md),
[code-standards.md](code-standards.md), [ARCHITECTURE.md](../ARCHITECTURE.md),
`docs/cloud.md`.

## Edited tracks and identity

The tag pass buffers raw reads. Inside each write transaction, including
each retry after a rollback, the writer looks up the live UID by source and
locator, loads `track_edits` in batches, and applies overrides before deriving
the snapshot, search keys, credits and details. Only a successful tag read
refreshes `track_edits.source`. A source over 16 KiB becomes SQL NULL in that
same transaction, with a warning. Saving a description checks its encoded
size with existing extra tags and room for a later date and ReplayGain.

A moved row keeps its UID. Garbage collection can leave edits behind. New
local files and missing M3U placeholders use the first derived UID free in
both `tracks` and `track_edits`, adding salt as needed. Returning cloud and
plugin identities recover their edits on the first write.

### Saving edits

`TrackEditsService.save` (`lib/src/library/data/edits/track_edits_service.dart`,
`trackEditsServiceProvider`) is the only way to save. One transaction writes
`track_edits` and rebuilds the rows through a `TrackRebuilder`; a refused
description or a database error undoes every song. Missing, excluded and
non-Library songs are skipped with a reason.

- The first save has no `source` yet, so it records the row's own columns,
  which hold no edits then. A row never read, or an original over 16 KiB,
  records nothing: unlocking such a field empties it, and a file is read again
  (`tags_version` 0), a song of a source that `refreshesSongs` at its next
  server read (`revision` null). A song of a source this build does not have is
  marked like a file.
- A rebuild touches tag columns, name lists, comment and `extra_tags` only.
  Scan versions and errors, status, membership, audio, covers, lyrics links
  and ReplayGain stay.
- The same transaction regroups the old and new base titles, so no commit
  leaves a row on its base album keys (a later scan does not regroup unchanged
  files). `AlbumGroupingRunner` runs the pass once more after the commit, over
  a pass that was already running with the old rows.
- **Renaming into an existing album** (`data/edits/edited_albums.dart`).
  `edits` may hold `albumId`, an override of the tag's album id that the app
  chooses: absent = the tag's own id, `""` = no id. It is not an edited field;
  older app versions ignore the key. `applyTrackEdits` and the plugin card
  edits put it in `tracks.mb_album_id`, so rescans, server reads and card
  refreshes group the song as the save did.
  - A song **moves** when its target changes: final artist key, base title and
    (by year) year. The id part of a key does not count. Songs that do not move
    keep their override and id, and are ordinary members of their album, saved
    or not. Only a save can tell, so `albumResolvePass` runs first; there is no
    second copy of its rules.
  - The override goes when no field that decides the album is edited any more
    (album, album artist, artist; by year also release date), or the song
    moves back to the album of its original. Without a recorded original the
    column is left empty and the song is read again, like other lost originals.
  - Otherwise the candidates are the shown albums of the target, without the
    moving songs. They differ by album id only. One: the song takes its id, or
    `""` when it has none. None: the id stays; several ids among the moving
    songs give `""`. Where that leaves no id and the other albums of the name
    (any year) are split by theirs, the songs share a `hilody:` id instead, so
    they do not pull those albums together.
  - Several: `save` writes nothing and throws `TrackEditNeedsAlbum`. Save again
    with `albums[question.target]` = a candidate's key, or null for an album of
    its own (an id starting with `hilody:`, never to be written into a file).
    A candidate is named by the key its album had, which finds its custom
    cover; albums this save splits shared one, so the others get their new key.
  - To find the candidates, the moving songs briefly get an id of their own and
    `albumResolvePass` runs again.
  - Other writes that rebuild or show a song run the pass over its title: a
    plugin write of a song with an override (after the song is in the Library),
    adding a song with an album id to the Library, and a cloud listing that
    renames a file of an edited song.
- `EditedCoverKeys` (also inside the transaction) moves a custom album or
  artist cover only when all its songs went to one new key that has no cover.
  Other covers stay and are reported. History and saved queues keep the old
  keys.
- Songs that still use an old key: those in the Library and missing files.
  Hidden duplicates, excluded or removed files and online songs outside the
  Library do not count. A missing file of a folder-grouped various artists
  album holds its own base key, not the folder album's.
- A merge is counted only when the target album has a shown song.
- An artist is renamed when one name table (artists, album artists,
  composers) of a song lost exactly that name and gained exactly one. Tables
  that disagree, and several names becoming one, keep the covers. An album
  artist list only derived from the artists (no album artist tag) says nothing
  when it empties.
- Plugin rows have their own rebuilder in `lib/src/online/data/edits/`, handed
  over in `lib/hilody.dart` (`pluginTrackRebuilderProvider`).

## Pipeline overview and boundaries

`runScanPass` (`lib/src/library/data/scan/scan_pipeline.dart`):

1. Check audio permissions (`MediaPermissionState.audioBlocked`).
2. Per enabled folder (`liveScanFolders`): `LocalFolderSource` list ->
   `ScanRules` -> `diffScan` -> `runTagPass` -> `applyDuplicateHiding` ->
   record `library.read_rules_applied` when `readEveryRow` holds.
3. `finally`: `runLibraryPasses` (`albumResolvePass`) over
   `affectedAlbumBaseTitles`, even if stopped early.
4. `runCoverPhase` over finished folders (covers + `cover_colors`).
5. `ScanController` then publishes `ScanFinished` and runs `runTrackGc` +
   `CustomCoverStore.collectUnreferencedFiles` in its loop.

Cloud scans (WebDAV, Subsonic, `lib/src/library/data/cloud/range_tags/`):
`docs/cloud.md`. Schemas, upserts, GC SQL: `docs/database.md`.

## Audio sources, folder lifecycle, and first-run data

`LocalAudioCatalog` (`lib/src/platform/domain/local_audio_catalog.dart`,
[platform.md](platform.md)):

- **Android (`media_store_audio_catalog.dart`):** `FolderChoice.mediaStoreSheet`,
  MediaStore only (no SQL ASCII lowercasing so accented folders match; Kotlin
  re-checks prefix). `audioFolders()` counts `audioExtensions` only; failures
  or >10 s timeouts -> `AudioFoldersFailed` / `reachable: false`.
  `refreshMediaIndex` indexes volume/music folders.
- **Linux (`file_tree_audio_catalog.dart`):** `FolderChoice.systemDialog`.
  Walks FS, reads `/proc/self/mounts` for empty mounts, resolves
  `suggestedMusicFolder` from `XDG_MUSIC_DIR` (`XDG_CONFIG_HOME` /
  `~/.config/user-dirs.dirs`, fallback `~/Music`; rejects `$HOME`, `/`, parents
  of home, relative paths, `..`).
- **iOS (`documents_audio_catalog.dart`, `ios_music_folder.dart`):**
  `FolderChoice.filesDialog` over `hilody/documents` (pick/bookmark/access/keepOffline).
  `prepareIosFolders` ([ARCHITECTURE.md](../ARCHITECTURE.md)) rebases
  `Documents` roots on container UUID change (`library.last_ios_documents`),
  ensures a `Documents` source, calls `reopenIosFolders` (also in
  `ScanController.beforePass`, outside DB tx, 5 s timeout): updates moved
  paths/stale bookmarks, rejects conflicting chains (allows swap cycles), clears
  bookmarks inside `Documents`. Only `Documents` folders may be empty during
  presence checks; exclusions (`pickFolder`) never request bookmarks.
- **All platforms:** listing failures are reported in `AudioListing`, never
  thrown. Skip dot-folders and case-insensitive `isSkippedFolderName` dirs
  (shared with WebDAV, including `__MACOSX` and `System Volume Information`);
  scan only the 15 `audioExtensions`; skip non-regular files (broken symlinks ->
  `unstattable`); failing/timed-out roots never stop others.
- **Editor & first-run (`music_folder_editor.dart`,
  `music_folder_editor_defaults.dart`, `setup_completion.dart`):**
  `MusicFolderEditor` returns values, never throws. Android requests audio
  permission before images (`mediaPermissionStateProvider`).
  `applyFirstRunDefaults()` runs once (`library.setup_defaults_applied` set
  first so deleted defaults never return) when audio is allowed with no folder,
  adding `suggestedMusicFolder` + Android exclusions (`ringtones`,
  `notifications`, `alarms`). First-run UI ([shell-and-navigation.md](shell-and-navigation.md))
  mounts `CloudSection` and enables `completeSetup` (`library.setup_done = true`)
  with a local folder **or** cloud account (`hasAccount`).

## Walk, diff, and tag pass

- **Diff (`scan_diff.dart`):** pure (isolate above `isolateDiffAbove` = 5000).
  Reads new, `missing`, changed size/mtime, `tags_version < tagsPassVersion`,
  `keys_version < libraryKeysVersion`, or `full`. Rows with `scan_error` or
  `cover_error` are also read when the pass retries them
  (`LibraryScanCommands.rescanUnreadable`, the button of the unreadable files
  page): a permission given back changes no mtime. Ordinary scans never do. Unchanged files with changed
  `.lrc` emit `LrcUpdate` (`upsertTrackDetails` only); unchanged rows below
  `minDurationMs` -> `shortDropped`.
- **Anti-data-loss guards:**
  - Throwing catalog reads as unreachable (`UnreachableReason.failed`), never
    empty.
  - `filteredOut = excludedOut + shortOut` **only** — never `skippedOut` or
    `ruleOut` (`ScanRules.applyTo`).
  - Reachable empty listing with `filteredOut == 0` and present rows sets
    `rootSuspect = true`, marking **nothing** missing.
  - Rows under `unstattable` paths or `uncertainPrefixes` stay untouched
    (`uncertainKept`).
  - Before `markTracksMissing` (explicit `present` ids only), `runTagPass` calls
    `TagPassDeps.rootStillThere()` (built before listing); vanished root marks
    nothing; vanished nested mount protects its subtree (`keptUnderLostMount`).
- **Tag pass & writes (`tag_pass.dart`, `track_row_builder.dart`,
  `scan_writer.dart`, `scan_yield.dart`):** `tagBatchSize(n) =
  ceil(n / 20).clamp(32, 256)`, 90 s `tagTimeout`. Writes `<= writeBatchRows`
  (64) rows/tx with yield (~6 ms budget) between batches, bulk statements in
  `<= 200`-row chunks, UI notified at most every 300 ms, so other queries
  interleave on the DB isolate. `ShortFileMemo` caches short files per session
  by `(mtime, size, duration)` so relaxing `minDurationMs` re-reads.
  `buildTrackRow`/`buildSnapshotRow` enforce stored-column rule
  ([library.md](library.md)), normalise release types (`normalizeReleaseType`,
  `release_type.dart`; `compilation`/`live`/`soundtrack`/`remix` override
  `album`/absent only), and reset `cover_scan_version = 0` only on new rows,
  revision changes and rows that recorded an error.

- **What could not be read:** the unreadable files list
  (`data/info/unreadable_files_query.dart`) is the local `present`, not excluded
  rows with `scan_error` or `cover_error`; a `scan_error` with no `revision` is
  a new file that met a passing error. Two things leave no row and live in
  `ScanController.problems` for the run of the app, replaced by each pass that
  ends well: folders the pass could not enter (unreachable roots, suspect roots
  that neither the scan rules nor a locked folder below explain, and those
  locked folders; emptied nested mounts are kept but not listed), and files kept
  as they were after a passing error that the list does not already name
  (excluded and missing songs do not count).

## Scan rules, read rules, album grouping, and duplicate hiding

- **Scan rules (`scan_rules.dart`):** read once/pass (`currentScanRulesProvider`):
  `minDurationMs` (mirrored to `library.skip_short_tracks`), `minSizeBytes`
  (`<= 0` unknown, never filtered), `allowedExtensions` (`formatGroupsProvider`),
  `respectNomedia` (Linux only). Dropped files become `missing` (7-day GC grace;
  playlists keep them), never deleted.
- **Read rules (`read_rules.dart`, `artist_split_rules.dart`):**
  `LibraryReadRules` has 5 fields (`separators`, `keepWhole`, `genreSeparators`,
  `genreKeepWhole`, `languageSource`), SHA-1 v2 `fingerprint` (`{"v":2,...}`,
  never `hashCode`). `library.read_rules_applied` updates per folder **only**
  when `FolderTagResult.readEveryRow` holds. Limits: `maxSplitEntryLength` 64,
  `maxSplitSeparators` 64, `maxKeepWholeEntries` 1000. Letter-leading entries
  split between whitespace only; symbols split anywhere; NUL and bracketed
  `(feat. ...)` always split; keep-whole names mask with private-use code units
  first.
  - **Split-rules JSON (`split_rules_file.dart`, `split_rules_editor.dart`):**
    1 MiB (`maxSplitRulesFileBytes`), `app: "hilody"`, `kind: "split-rules"`,
    `version: 1`; `SplitImportMode` (`merge`/`replace`),
    `isSingleAlphanumericSeparator` warning, `restoreDeletedDefaults`.
  - **Language:** Rust `whatlang` detects untagged files only;
    `LanguageSource.detectedOnly` disabled (decodes to `tagThenDetected`).
- **Album grouping (`library_passes.dart`, `album_resolve_pass.dart`,
  `album_grouping_settings.dart`):** `runLibraryPasses`/`AlbumGroupingRunner`
  (`SerialChain`) recompute `album_artist_key`, `album_title_key`, and R1
  `track_album_artists` from stored `album_base_artist_key`,
  `album_base_title_key`, and columns — **no disk re-read**, idempotent. Runs
  incrementally on `affectedAlbumBaseTitles` in scan, full-library on
  `library.album_by_album_artist`/`library.album_by_year` toggle:
  - **R1:** with `byAlbumArtist`, untagged local present tracks in one
    `(source_id, dir)` (`<= albumResolveMaxFolderTracks`, 50) with `>= 2` base
    artists merge under their single common artist, else folder-scoped VA
    (`vaArtistKey(vaAlbumScope(sourceId, dir))`) with empty owners.
  - **VA scoping:** tagged/compilation VA albums also get folder scope;
    `byAlbumArtist` off collapses artist key to `''`.
  - **R2 (MusicBrainz):** per `(finalArtist, baseTitleKey)`, if all visible
    tracks have `mb_album_id` with `>= 2` distinct IDs, append `\u001Fm<mbid>`
    to `album_title_key`.
  A row changed since the pass read it is left as it is (keys and album
  artists are written together).
- **Duplicate hiding (`duplicate_hiding.dart`, `track_duplicates.dart`):**
  serialised `applyDuplicateHiding` reads `dedupByFileNameProvider` at start.
  Display-only `dup_hidden` per `name_key` (`present` only): best by lossless
  (`losslessCodecs`/`losslessExtensions`), bitrate, mount root, source id,
  track id. Never deletes or marks missing.

## Covers, colours, and custom cover import

- **Song cover cache (`cover_layout.dart`, `cover_pass.dart`):**
  `<cacheDir>/covers/{thumb,full}/<2 hex>/<32 hex>.jpg` (256/1024 px, blake3 in
  Rust only). `cacheDir` must be absolute; malformed keys cannot escape cache
  (`isCoverKey`, `coverRelativePath` throws). Missing `.layout-v1`:
  `ensureCoverLayout` resets `cover_scan_version = 0` in 200-row chunks (not the
  cloud songs still waiting for their first play without a cover), writes
  marker **last**. `sidecars` run off Android or with images permission;
  unreadable sidecar/dir is transient `CoverError::Retry` (version kept). A
  cache that cannot be written records no `cover_error` on any song. Cover
  pass writes `cover_colors`; `_fillColors` backfills in 200-key batches
  (**track keys only**). `coverMissesProvider` debounces 2 s (`CoverMissQueue`).
- **Clearing custom covers (storage page):** `CustomCoverStore.clear` runs in
  the store's queue, deletes the rows and then every unpinned file whatever its
  age; files a pending undo needs go when the change is released.
- **Clearing the song cover cache (`extracted_cover_storage.dart`, storage
  page):** deletes only files named like covers, never through a link, and drops
  `.layout-v1` before the first file and again after the last, so an app closed
  halfway or a scan that ran meanwhile still ends in a full re-extract. The page
  keeps the trash off while a scan runs or `extractingCovers` is true, then
  clears the decoded images and calls `rescan()`.
- **Custom covers (`custom_cover_store.dart`):** `<dataDir>/custom_covers/covers/`
  (never cache; excluded from Android cloud backup, kept in device transfer —
  [ARCHITECTURE.md](../ARCHITECTURE.md)). `CustomCoverStore` serialises
  `import_cover_file(path, out_dir, crop)`, `cover_colors` write, DB write, and
  `collectUnreferencedFiles` (1 h `gcMinAge`, 60 s `importTimeout`, 30 s
  `coverGcTimeout`). Replaced keys stay pinned until `CoverChange.release()` for
  undo. `prepare_cover_preview(path, out_dir)` writes upright `<= 1024 px` JPEG
  in `<cacheDir>/cover-preview` (`coverPreviewDirProvider`, swept on startup by
  `coverLeftoversSweepProvider`, never throws). Both native calls use background
  pool.

## Pass versions, errors, scheduling, and GC

- **Versions (`scan_versions.dart`, `library_keys.dart`):** `tagsPassVersion`
  `6`, `coverPassVersion` `1`, `libraryKeysVersion` `3`. Cloud sources keep
  their own `cloudTagsVersion` (`6` in `cloud_versions.dart`) so bumping local
  `tagsPassVersion` does not re-read cloud rows.
- **Error invariant:** bump pass version **only** on success or permanent error.
  Transient errors on new files write filename-only rows (`tags_version = 0`,
  NULL `revision`/`mtime_ms`/`size_bytes`); on existing rows they never write
  (`ArgumentError`). Never map parser failures to `Io(Other)`. `scan_error` and
  `cover_error` stay separate.
- **Scheduling (`scan_controller.dart`, `scan_controller_provider.dart`,
  `scan_startup.dart`):** `scanControllerProvider` watches DB and paths only.
  `LibraryScanCommands.rescan` completes when accepted/queued, never waits for
  scan, never throws; failures arrive as `ScanFailed`. One loop collapses
  concurrent `rescan` calls; `ScanStatus` throttles 300 ms (quiet when
  `total == 0`). Timed-out native calls isolate a folder in `ScanSession.stuck`
  until `NativeResume` completes. Startup uses `scanStartupWorkProvider` (never
  call controller directly; Home post-frame): `startupDelay` (2 s) for
  incremental scan; `runTrackGc` at `startupDelay + garbageDelay` (2 s + 10 s;
  purges expired playlist/history tombstones, then `collectOrphanTracks`) +
  `collectCoverFiles`. `runTrackGc` never throws; GC failures never fail a scan.

## Rust media and bridge safety rules

- 8 MiB-stack pools ([ARCHITECTURE.md#rust-crates-and-thread-pools](../ARCHITECTURE.md#rust-crates-and-thread-pools))
  under `guarded` (panics -> permanent `NativeErrorKind::Panic`; requires
  `panic = "unwind"`). `unsafe` allowlist: [code-standards.md#rust](code-standards.md#rust).
- **`open_source` (`rust/crates/hilody_bridge/src/source.rs`):** regular files
  only (`O_NONBLOCK` + metadata); FIFOs/devices -> permanent `Unsupported`,
  never block scans.
- **Tags (`api/tags.rs`):** `read_tags` takes an `open` callback (`open_source`).
  `TagFieldsDto`: `release_date`, `description`, `compilation`, `release_types`,
  `mb_album_id`. Healthy files use `lofty`; broken ID3v2 in MP3/FLAC/WAV/AIFF
  use `tags_fallback.rs` bounded recovery (MP3 bitrate excludes stripped tag;
  mis-sized FLAC keeps prefixes; unreadable tags with valid audio -> filename-only
  rows, no error).

## Settings keys

`scan_settings.dart`, `read_rules_settings.dart`, `album_grouping_settings.dart`,
`ios_music_folder.dart`:

| Key | Provider / Setting | Default / rules |
|---|---|---|
| `library.setup_done` | `setupDoneProvider` | `false` (blocks scans, `/welcome`) |
| `library.setup_defaults_applied` | `setupDefaultsAppliedProvider` | `false` (one-shot defaults guard) |
| `library.min_duration_ms` | `minDurationMsProvider` | `30000` (`0..180000`, 5 s; `0` off) |
| `library.skip_short_tracks` | `skipShortTracksProvider` | `true` (compat mirror `min_duration_ms > 0`; keep) |
| `library.min_size_bytes` | `minSizeBytesProvider` | `0` (decimal bytes; `0` off) |
| `library.format_groups` | `formatGroupsProvider` | `allFormatGroupIds` (empty -> all) |
| `library.respect_nomedia` | `respectNomediaProvider` | `false` (Linux only) |
| `library.dedup_by_file_name` | `dedupByFileNameProvider` | `false` (display-only `name_key`) |
| `library.artist_separators` | `artistSeparatorsProvider` | `defaultArtistSeparators` (max 64) |
| `library.artist_keep_whole` | `artistKeepWholeProvider` | `defaultArtistKeepWhole` (max 1000) |
| `library.genre_separators` | `genreSeparatorsProvider` | `defaultGenreSeparators` (max 64) |
| `library.genre_keep_whole` | `genreKeepWholeProvider` | `defaultGenreKeepWhole` (max 1000) |
| `library.language_source` | `languageSourceProvider` | `LanguageSource.tagThenDetected` (`detectedOnly` -> default) |
| `library.read_rules_applied` | `readRulesAppliedSetting` | `{}` (scanner-only `{sourceUid: sha1}`) |
| `library.album_by_album_artist` | `albumByAlbumArtistProvider` | `true` (`runLibraryPasses`, no disk) |
| `library.album_by_year` | `albumByYearProvider` | `false` (`runLibraryPasses`, no disk) |
| `library.last_ios_documents` | `lastIosDocuments` | `''` (iOS UUID rebase) |
