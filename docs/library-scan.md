# Library scan

Read this when working on local audio discovery, tag/cover Rust pipelines,
scan/read/album-grouping rules, custom cover import, iOS local folder
bookmarks, or first-run folder data. Scope: `lib/src/library/{domain,data,state}/scan/`,
`custom_cover_store.dart`, `lib/src/platform/data/local_files/`,
`rust/crates/hilody_media/`, and `rust/crates/hilody_bridge/src/api/{tags,covers}.rs`.
Related: [library.md](library.md), `docs/database.md`, [platform.md](platform.md),
[shell-and-navigation.md](shell-and-navigation.md), [code-standards.md](code-standards.md),
[ARCHITECTURE.md](../ARCHITECTURE.md), `docs/cloud.md`.

## Pipeline overview and boundaries

`runScanPass` (`lib/src/library/data/scan/scan_pipeline.dart`) orchestrates
local scans:

1. Check audio permissions (`MediaPermissionState.audioBlocked`).
2. Per enabled local folder (`liveScanFolders`): list (`LocalFolderSource`) ->
   `ScanRules` -> `diffScan` -> `runTagPass` -> `applyDuplicateHiding` ->
   record `library.read_rules_applied` when `readEveryRow` holds.
3. In `finally`: run `runLibraryPasses` (`albumResolvePass`) over
   `affectedAlbumBaseTitles` even if stopped early.
4. `runCoverPhase` over finished folders (covers + `cover_colors`).
5. Publish `ScanFinished`, then schedule `runTrackGc` and
   `CustomCoverStore.collectUnreferencedFiles`.

Cloud scanning (WebDAV, Subsonic, `lib/src/library/data/cloud/range_tags/`)
lives in `docs/cloud.md`. Table schemas, upsert rules, and GC SQL live in
`docs/database.md`.

## Audio sources, folder lifecycle, and first-run data

`LocalAudioCatalog` (`lib/src/platform/domain/local_audio_catalog.dart`)
abstracts OS discovery ([platform.md](platform.md)):

- **Android (`media_store_audio_catalog.dart`):** `FolderChoice.mediaStoreSheet`.
  MediaStore only (no SQL ASCII lowercasing so accented folders match; Kotlin
  re-checks prefix). Never throws on platform errors: failures or >10 s
  `audioFolders()` timeouts return `AudioFoldersFailed` / `reachable: false`.
  `refreshMediaIndex` asks Android to index volume/music folders.
- **Linux (`file_tree_audio_catalog.dart`):** `FolderChoice.systemDialog`.
  Walks filesystem, reads `/proc/self/mounts` for empty mount points, and
  resolves `suggestedMusicFolder` from `XDG_MUSIC_DIR` (`XDG_CONFIG_HOME` or
  `~/.config/user-dirs.dirs`, fallback `~/Music`, rejecting `$HOME`, `/`,
  parents of home, relative paths, or `..`).
- **iOS (`documents_audio_catalog.dart`, `ios_music_folder.dart`):**
  `FolderChoice.filesDialog` over `hilody/documents` (`pickMusicFolder`,
  `takeBookmark`, `openAccess`, `adoptAccess`, `closeAccess`, `keepOffline`).
  `prepareIosFolders` (bootstrap, [ARCHITECTURE.md](../ARCHITECTURE.md))
  rebases `Documents` roots when container UUID changes
  (`library.last_ios_documents`), ensures a `Documents` source, and calls
  `reopenIosFolders`. `reopenIosFolders` also runs in
  `ScanController.beforePass` (outside DB transactions; 5 s timeout), updates
  moved paths/stale bookmarks, rejects conflicting chains (allowing swap
  cycles), and clears bookmarks inside `Documents`. Only `Documents` folders
  may be empty during presence checks; exclusions (`pickFolder`) never request
  bookmarks.
- **All platforms:** skip dot-folders and `isSkippedFolderName` junk dirs; scan
  only the 15 `audioExtensions`; skip non-regular files (broken symlinks ->
  `unstattable`); failing/timed-out roots never stop others.
- **First-run data (`music_folder_editor_defaults.dart`, `setup_completion.dart`):**
  `applyFirstRunDefaults()` runs once (`library.setup_defaults_applied` set
  first so deleted defaults never return) when audio is allowed and no folder
  exists, adding `suggestedMusicFolder` + Android exclusions (`ringtones`,
  `notifications`, `alarms`). First-run UI ([shell-and-navigation.md](shell-and-navigation.md))
  mounts `CloudSection` and enables `completeSetup` (`library.setup_done =
  true`) once a local folder **or** cloud account (`hasAccount`) exists.

## Walk, diff, and tag pass

- **Diff (`scan_diff.dart`):** pure function (isolate above `isolateDiffAbove`
  = 5000 rows). Reads new, `missing`, changed size/mtime, `tags_version <
  tagsPassVersion`, `keys_version < libraryKeysVersion`, or `full` files.
  Unchanged files with changed `.lrc` sidecars emit `LrcUpdate`
  (`upsertTrackDetails` only); unchanged rows below `minDurationMs` go to
  `shortDropped`.
- **Anti-data-loss guards:**
  - `filteredOut = excludedOut + shortOut` **only** — never `skippedOut` or
    `ruleOut` (`ScanRules.applyTo`).
  - Reachable empty listing with `filteredOut == 0` and present rows sets
    `rootSuspect = true` and marks **nothing** missing.
  - Rows under `unstattable` paths or `uncertainPrefixes` stay untouched
    (`uncertainKept`).
  - Before `markTracksMissing` (explicit `present` ids only), `runTagPass`
    calls `TagPassDeps.rootStillThere()` (built before listing); a vanished
    root marks nothing, and a vanished nested mount protects its subtree
    (`keptUnderLostMount`).
- **Tag pass (`tag_pass.dart`, `track_row_builder.dart`):** batches of
  `tagBatchSize(n) = ceil(n / 20).clamp(32, 256)` with 90 s `tagTimeout`.
  `ShortFileMemo` caches short files per session by `(mtime, size, duration)`
  so relaxing `minDurationMs` re-reads them. `buildTrackRow`/`buildSnapshotRow`
  enforce the stored-column rule ([library.md](library.md)), normalise release
  types via `normalizeReleaseType` (`release_type.dart`; secondary types
  `compilation`/`live`/`soundtrack`/`remix` override `album` or absent only),
  and reset `cover_scan_version` to `0` only on new rows or revision changes.

## Scan rules, read rules, album grouping, and duplicate hiding

- **Scan rules (`scan_rules.dart`):** read once per pass
  (`currentScanRulesProvider`): `minDurationMs` (default 30 s, 5 s steps,
  0..180 s; mirrored to `library.skip_short_tracks`), `minSizeBytes` (0 = off;
  size `<= 0` is unknown and never filtered), `allowedExtensions`
  (`formatGroupsProvider`; empty = all), `respectNomedia` (Linux only). Dropped
  files become `missing` (7-day GC grace; playlists keep them), never deleted.
- **Read rules (`read_rules.dart`, `artist_split_rules.dart`):**
  `LibraryReadRules` has 5 fields (`separators`, `keepWhole`,
  `genreSeparators`, `genreKeepWhole`, `languageSource`) hashed to a SHA-1 v2
  `fingerprint` (`{"v":2,...}`, never `hashCode`). `library.read_rules_applied`
  updates per folder **only** when `FolderTagResult.readEveryRow` holds.
  - Limits: `maxSplitEntryLength` 64, `maxSplitSeparators` 64,
    `maxKeepWholeEntries` 1000. Letter-leading entries are word separators
    (between whitespace only); symbols split anywhere. NUL and bracketed
    `(feat. ...)` always split. Keep-whole names mask with unused private-use
    code units before splitting.
  - **Split-rules JSON import/export (`split_rules_file.dart`,
    `split_rules_editor.dart`):** 1 MiB cap (`maxSplitRulesFileBytes`),
    `app: "hilody"`, `kind: "split-rules"`, `version: 1`; `SplitImportMode`
    (`merge`/`replace`), `isSingleAlphanumericSeparator` warning,
    `restoreDeletedDefaults`.
  - **Language:** Rust `whatlang` detects only untagged files;
    `LanguageSource.detectedOnly` stays disabled (decodes to `tagThenDetected`).
- **Album grouping (`library_passes.dart`, `album_resolve_pass.dart`,
  `album_grouping_settings.dart`):** `runLibraryPasses` / `AlbumGroupingRunner`
  (`SerialChain`) recompute `album_artist_key`, `album_title_key`, and R1
  `track_album_artists` purely from stored `album_base_artist_key`,
  `album_base_title_key`, and columns — **no disk re-read**, idempotent. Runs
  incrementally on `affectedAlbumBaseTitles` during scan and full-library when
  `library.album_by_album_artist` or `library.album_by_year` toggles:
  - **R1:** with `byAlbumArtist`, untagged local present library tracks in one
    `(source_id, dir)` (`<= albumResolveMaxFolderTracks`, 50) with `>= 2` base
    artists merge under their single common track artist, else a folder-scoped
    VA key (`vaArtistKey(vaAlbumScope(sourceId, dir))`) with empty owner rows.
  - **VA scoping:** tagged/compilation VA albums also get folder scope. With
    `byAlbumArtist` off, artist key collapses to `''`.
  - **R2 (MusicBrainz):** within each `(finalArtist, baseTitleKey)`, if every
    visible track has `mb_album_id` and `>= 2` distinct IDs exist, append
    `\u001Fm<mbid>` to `album_title_key`.
- **Duplicate hiding (`duplicate_hiding.dart`, `track_duplicates.dart`):**
  serialised `applyDuplicateHiding` reads `dedupByFileNameProvider` at run
  start. Display-only `dup_hidden` per `name_key` (`present` rows only): keeps
  best copy by lossless (`losslessCodecs`/`losslessExtensions`), bitrate, mount
  root, source id, track id. Never deletes or marks rows missing.

## Covers, colours, and custom cover import

- **Song cover cache (`cover_layout.dart`, `cover_pass.dart`):**
  `<cacheDir>/covers/{thumb,full}/<2 hex>/<32 hex>.jpg` (256 / 1024 px, blake3
  in Rust only). Missing `.layout-v1` makes `ensureCoverLayout` reset
  `cover_scan_version = 0` in 200-row chunks and recreate the marker **last**.
  `sidecars` run off Android or with images permission. Cover pass writes
  `cover_colors`; `_fillColors` backfills missing rows in 200-key batches
  (**track keys only**). `coverMissesProvider` debounces 2 s (`CoverMissQueue`).
- **Custom covers (`custom_cover_store.dart`):** under
  `<dataDir>/custom_covers/covers/` (never cache; excluded from Android cloud
  backup, kept in device transfer — [ARCHITECTURE.md](../ARCHITECTURE.md)).
  `CustomCoverStore` serialises `import_cover_file(path, out_dir, crop)`,
  `cover_colors` write, DB write, and `collectUnreferencedFiles` (1 h
  `gcMinAge`, 60 s `importTimeout`, 30 s `coverGcTimeout`). Replaced keys stay
  pinned until `CoverChange.release()` for undo.
  `prepare_cover_preview(path, out_dir)` writes an upright `<= 1024 px` JPEG in
  `<cacheDir>/cover-preview` (`coverPreviewDirProvider`, swept on startup by
  `coverLeftoversSweepProvider`). Both native calls use the background pool.

## Pass versions, errors, scheduling, and GC

- **Versions (`scan_versions.dart`, `library_keys.dart`):** `tagsPassVersion`
  `5`, `coverPassVersion` `1`, `libraryKeysVersion` `3`.
- **Error invariant:** bump pass version **only** on success or permanent
  error. Transient errors on new files write filename-only rows (`tags_version
  = 0`, NULL `revision`/`mtime_ms`/`size_bytes`); on existing rows they never
  write (`ArgumentError`). Never map parser failures to `Io(Other)`.
  `scan_error` and `cover_error` stay separate.
- **Scheduling (`scan_controller.dart`, `scan_controller_provider.dart`,
  `scan_startup.dart`):** `scanControllerProvider` watches DB and paths only.
  One loop collapses concurrent `rescan` calls; `ScanStatus` throttles 300 ms
  (quiet when `total == 0`). Timed-out native calls isolate a folder in
  `ScanSession.stuck` until `NativeResume` sees completion. Startup runs via
  `scanStartupWorkProvider` (never call controller directly; called post-frame
  by Home): 2 s `startupDelay` for incremental scan, 10 s `garbageDelay` for
  `runTrackGc` (purges expired playlist/history tombstones, then
  `collectOrphanTracks`) + `collectCoverFiles`. GC failures never fail a scan.

## Rust media and bridge safety rules

- Runs on 8 MiB-stack worker pools ([ARCHITECTURE.md#rust-crates-and-thread-pools](../ARCHITECTURE.md#rust-crates-and-thread-pools))
  under `guarded` (panics -> permanent `NativeErrorKind::Panic`; requires
  `panic = "unwind"`). Workspace `unsafe` allowlist:
  [code-standards.md#rust](code-standards.md#rust).
- **`open_source` (`rust/crates/hilody_bridge/src/source.rs`):** regular files
  only (`O_NONBLOCK` + metadata check); FIFOs/devices return permanent
  `Unsupported` and never block scans.
- **Tags (`api/tags.rs`):** `TagFieldsDto` includes `release_date`,
  `description`, `compilation`, `release_types`, `mb_album_id`. Healthy files
  use `lofty` directly. For broken ID3v2 tags in MP3, FLAC, WAV, or AIFF,
  `tags_fallback.rs` attempts bounded recovery and property re-reads (recovered
  MP3 bitrate excludes stripped tag; mis-sized FLAC keeps prefixes only;
  unreadable tags with valid audio produce filename-only rows without error).

## Settings keys

In `scan_settings.dart`, `read_rules_settings.dart`,
`album_grouping_settings.dart`, `ios_music_folder.dart`:

| Key | Provider / Setting | Default / rules |
|---|---|---|
| `library.setup_done` | `setupDoneProvider` | `false` (`false` blocks scans, redirects to `/welcome`) |
| `library.setup_defaults_applied` | `setupDefaultsAppliedProvider` | `false` (one-shot `applyFirstRunDefaults` guard) |
| `library.min_duration_ms` | `minDurationMsProvider` | `30000` (`0..180000`, 5 s steps; `0` = off) |
| `library.skip_short_tracks` | `skipShortTracksProvider` | `true` (compat mirror of `min_duration_ms > 0`; keep) |
| `library.min_size_bytes` | `minSizeBytesProvider` | `0` (decimal bytes; `0` = off) |
| `library.format_groups` | `formatGroupsProvider` | `allFormatGroupIds` (empty/damaged -> all) |
| `library.respect_nomedia` | `respectNomediaProvider` | `false` (Linux only) |
| `library.dedup_by_file_name` | `dedupByFileNameProvider` | `false` (display-only dedup by `name_key`) |
| `library.artist_separators` | `artistSeparatorsProvider` | `defaultArtistSeparators` (max 64, 64 chars) |
| `library.artist_keep_whole` | `artistKeepWholeProvider` | `defaultArtistKeepWhole` (max 1000, 64 chars) |
| `library.genre_separators` | `genreSeparatorsProvider` | `defaultGenreSeparators` (max 64, 64 chars) |
| `library.genre_keep_whole` | `genreKeepWholeProvider` | `defaultGenreKeepWhole` (max 1000, 64 chars) |
| `library.language_source` | `languageSourceProvider` | `LanguageSource.tagThenDetected` (`detectedOnly` -> default) |
| `library.read_rules_applied` | `readRulesAppliedSetting` | `{}` (scanner-only `{sourceUid: sha1}`) |
| `library.album_by_album_artist` | `albumByAlbumArtistProvider` | `true` (runs `runLibraryPasses`, no disk read) |
| `library.album_by_year` | `albumByYearProvider` | `false` (runs `runLibraryPasses`, no disk read) |
| `library.last_ios_documents` | `lastIosDocuments` | `''` (iOS container UUID rebase tracker) |
