# Library

> Design of the library module: stored-column rules and contracts consumed by
> other modules (first half), then the browse data layer, the library UI
> (lists, detail pages, folders, menus, multi-select) and the `hilody_ui`
> collection widgets it uses. The scanner that fills the data is in
> [system-architecture-library-scan.md](./system-architecture-library-scan.md).

## Keys

`lib/src/media/domain/library_keys.dart`. Pure functions; the scanner writes
them, the library reads the stored columns.

| Function | Result |
|---|---|
| `groupKey(String name)` | Invisible characters (soft hyphen, U+200B-U+200F, bidi marks, U+2060-U+2064, BOM; `stripInvisible`) dropped first; control characters become spaces; NFC; lower case; trimmed; inner whitespace collapsed. Accents kept (`ł`, `ø`, `ß` too; fullwidth letters unchanged): "Hà" and "Ha" are different artists. |
| `searchForm(String text)` | `groupKey` with diacritics folded (`foldDiacritics`: also `đ ð ø ł ß æ œ þ ı` to ASCII, `ß` to `ss`, fullwidth ASCII to ASCII, ideographic space to a space). Used for FTS columns and the in-list filter. |
| `sortForm(String text)` | Same as `searchForm`. A leading "the" or "a" is not removed. |
| `#` group rank (`sectionRankOf` in `library/domain/browse/section_keys.dart`, SQL twin `sectionRankSql` in `library/data/browse/section_rank_sql.dart`) | Name lists order by rank, then the sort form: rank 1 when the folded sort form starts with `a`-`z`, else 0 (digits, symbols, kana, Hangul, emoji, empty). A to Z gives one contiguous `#` block first; Z to A reverses everything, so `#` is last; NULL artist / album stay last both ways. Order inside `#` and inside a-z is unchanged (code point; `NaturalKey` for folders and playlists). One Dart function (`compareSortForms`) and one SQL helper, kept equal by `section_rank_parity_test.dart`. |
| `albumArtistKeyFor({String? albumArtist, required List<String> artists})` | Raw (apply `groupKey` yourself): album artist, else first non-empty track artist, else `''`. |
| `songKey({required String title, required List<String> artists})` | Stable 16-hex hash of `groupKey(title)` and `groupKey(first artist)`. |
| `albumKeyFor({String? album, String? albumArtist, required List<String> artists})` | `AlbumKey?`; null when the album is empty. Both parts go through `groupKey`. |
| `languageKey(String? raw)` | ISO 639-3 key of a language code: trims, lower-cases, maps ISO 639-1 and ISO 639-2/B codes of common languages (`vi` to `vie`, `chi` to `zho`, `fre` to `fra`), keeps any other three-letter `[a-z]` code. `und`, `zxx`, `mul`, empty and anything else give null (unknown). |
| `encodeKey(String)` / `decodeKey(String)` | base64url of UTF-8, no padding. `decodeKey` returns null for anything that is not the canonical encoding. |

- `AlbumKey(artistKey, titleKey)`: `encode()` and `static decode(String)`.
  `ArtistKey(key)`: `encode()` and `static decode(String)`. Both decoders return
  null for a malformed or non-canonical id.
- `libraryKeysVersion` (2): bump it when any function changes. A bump makes
  the scanner re-read every local file (a full tag read) and rewrite the keys
  of rows whose `tracks.keys_version` is lower. Rows the scanner does not read
  (online rows in `card_track_row.dart`, playlist-import rows in
  `playlist_import_writes.dart`) are not recomputed.
  Stored references that hold encoded keys (custom covers, history and saved-queue
  contexts, `playback.context`, AI chat chips) are not re-keyed: before release a
  keys change relies on the dev wipe; the first bump after release must re-key them.

### Stored-column rule

Each derived column has one writer. The scanner calls the function, and the
database helper checks the pairs. Readers use the stored column and never
recompute it, so a writer and a reader cannot disagree.

| Stored column | Written from |
|---|---|
| `title_sort` | `sortForm(titleSortTag ?? title)` |
| `title_search` | `searchForm(title)` |
| `artist_search` | `searchForm(artists.join(' '))` |
| `album_search` | `searchForm(album)` |
| `album_artist_search` | `searchForm(albumArtist ?? first non-blank artist)` |
| `genre_search` | `searchForm(genre)` |
| `composer_search` | `searchForm(split composer names joined ' ')` |
| `album_artist_key`, `album_title_key` | `albumKeyFor`; both NULL for an empty album. Album identity only, from the raw joined tag text: split rules never change it. Which artists own the album = `track_album_artists` rows |
| `song_key` | `songKey` |
| `language` | `languageKey(tag or detected)`: ISO 639-3 lower case, NULL = unknown ("Chưa rõ") |
| `language_detected` | 1 when `language` comes from detection, 0 when read from a tag |

`upsertTrackSnapshot` throws `ArgumentError` when `title` and `title_search`,
or `album` and its keys do not go together.

## Track identity and info

`lib/src/media/domain/`:

- `TrackId`: `extension type const TrackId(int)`, the value of `tracks.id`.
- `TrackAvailability`: `present`, `missing`, `hidden`, `remote`.
- `TrackInfo`: what every list, the player and the media controls show.
  Fields: `id`, `title`, `status`, `relPath`, `artist`, `album`, `albumArtist`,
  `artists` (from `track_artists`, tag order; empty means use `artist`), `year`,
  `trackNo`, `discNo`, `durationMs`, `coverKey`, `albumKey` (null without an
  album), `genre`, `language`, `languageDetected`, `format`, `sampleRate`,
  `bitrate`, `bitDepth`, `playCount`.
- `format` is the `codec` column, else `formatFromLocator(relPath)`: the
  extension in upper case. A CUE suffix (`#NN`) is stripped; a `.cue` sheet
  gives null.
- `PlayContext(kind, {ref, label})`: where playback started. `kind` is one of
  `songs`, `album`, `artist`, `genre`, `language`, `folder`, `favorites`,
  `selection`, `queue`. `ref` is the encoded key, or `'<sourceUid>:<folderKey>'`
  for a folder. `label` is captured at play time.

### Building rows

`lib/src/playback/data/track_info_rows.dart` (foundation, the only mapping):

```dart
TrackInfo trackInfoFromRow(Track row, {List<String> artists = const [], int playCount = 0});
Future<List<TrackInfo>> loadTrackInfos(AppDatabase db, List<TrackId> ids);
```

- `loadTrackInfos` queries in chunks of `trackInfoChunkSize` (500), yields
  between chunks, keeps the input order (a repeated id repeats), drops ids with
  no row, and returns every status (`missing` and `hidden` included; the caller
  decides).
- Lists build their rows from their own query with `trackInfoFromRow`. They
  never watch a per-row stream.
- `trackInfoProvider`: `StreamProvider.family<TrackInfo?, TrackId>`,
  `isAutoDispose`. For single-item screens only.
- Rule: list queries are debounced (at least 300 ms) while a scan writes, so
  each scan batch does not re-query every list.

### Cover widget

`lib/src/playback/ui/track_cover.dart`: `TrackCover({art, size, dimension, radius, circle})` (`art` is a `TrackArt`).
`size` is `CoverSize.thumb` for tiles and `CoverSize.full` for Now Playing. The
placeholder colour comes from `seed` (album key or title). A missing file is
reported to `coverMissesProvider`. The widget does not read the file path from
the database; it builds it from `cacheDir` and the key.

## Locations

`lib/src/library/ui/library_locations.dart`: `LibraryLocations`, static only.
The library registers the matching routes. Other modules navigate through
these functions and never build the paths themselves.

| Function | Location |
|---|---|
| `root` | `/library` |
| `list(LibraryTab tab)` | `/library/<tab.name>`: `songs`, `albums`, `artists`, `genres`, `languages`, `folders` |
| `album(AlbumKey key)` | `/library/albums/<key.encode()>` |
| `artist(ArtistKey key)` | `/library/artists/<key.encode()>` |
| `genre(String genreKey)` | `/library/genres/<encodeKey(genreKey)>` |
| `language(String? languageKey)` | `/library/languages/<encodeKey>`, or `/library/languages/_unknown` for null |
| `playlists` | `/playlists` |
| `playlist(String uid)` | `/playlists/<uid>`; Favorites is `/playlists/favorites` (`PlaylistUids.favorites`) |

## Library membership

`libraryMembershipProvider` exposes `LibraryMembership`. The repository uses
track IDs and status for all sources. `addRemote(ids, now)` counts distinct
new members, existing members and non-remote or unknown IDs. Only new members
get a new `added_at`, so sorting an album by date added uses the time its
latest member joined. `inLibraryOf` returns the remote members of a selection.
`kindsOf` counts visible local and remote songs in a scope.

`impactOf` reports local and remote IDs, current remote members, their hearts
and the distinct live user playlists affected per song. Both the read and
`removeRemote` use the writable playlist predicate. Removing a remote member
clears its heart and tombstones every occurrence in those playlists. Saved
queues, mood playlists and deleted playlists keep their entries. Removal
refreshes `updated_at` so orphan collection leaves time for undo.

The in-memory `RemoteRemoval` receipt holds original add dates and one
`PlaylistRemoval` per affected playlist. Undo restores membership first,
then revives the same entries in place. A newer add or heart keeps its date.
Commit purges the receipt's tombstones. If the process exits, removal stands
and normal playlist cleanup can purge the tombstones later.

`exclude` timestamps non-remote tracks and leaves their playlists intact.
An `Exclusion` records only changed IDs and the timestamp checked by undo.
`restore` and `restoreAll` also clear exclusions on unavailable files.
`excludedSongsProvider` and `excludedCountProvider` show only present
excluded tracks, newest first. `excludeOrRemove` and `undoExcludeOrRemove`
each use a single transaction for both parts of a mixed selection.

## Favorites

`lib/src/library/domain/favorites.dart` (interface), `lib/src/library/data/favorites_repository.dart` (implementation), `lib/src/library/state/favorites_providers.dart`.
Favorites is the playlist with uid `favorites`. Unfavorite is a hard delete of
the entry; a tombstoned Favorites playlist is revived by the next favorite.

| Symbol | Type | Notes |
|---|---|---|
| `FavoritesController.setFavorite(List<TrackId> tracks, bool favorite)` | `Future<void>` | One transaction; idempotent; `ArgumentError` (nothing changed) for an unknown track when favoriting |
| `FavoritesController.toggle(TrackId track)` | `Future<void>` | |
| `favoriteTrackIdsProvider` | `StreamProvider<Set<TrackId>>` | One query for the whole set |
| `isFavoriteProvider(id)` | `Provider.family<bool, TrackId>`, `isAutoDispose` | Selects from the set |
| `favoritesControllerProvider` | `Provider<FavoritesController>` | |

Every "Add all to favorites" row (album, artist, genre, language, Most played,
saved queue, playlist) is `favoriteAllRow` in `ui/menus/menu_items.dart`; it runs
`addAllToFavoritesAndSay` (`ui/menus/favorite_all.dart`), which writes through
`PlaylistStore.addToPlaylists` (a playlist: `addAllToFavorites`) and toasts the
counts from that transaction. Duplicate-hidden songs are written but left out of
the added / skipped counts, as Favorites does not show them; the add-to-playlist picker's ♥ count follows
the same rule.

## Playlists

Domain `library/domain/playlists/` (no Flutter), data `library/data/playlists/`,
state `library/state/playlists/`. A repository on the existing `playlists` and
`playlist_entries` tables: no schema change.

- **Domain.** `PlaylistUids.favorites` (equals the database's
  `favoritesPlaylistUid`), name and description rules (`cleanPlaylistName`,
  `checkPlaylistName`, `capPlaylistName`; limits in graphemes), `PlaylistSummary`
  (counts, duration, `updatedAt`, up to four `autoCovers`: `List<TrackArt>`, local covers first, then plugin songs), `PlaylistDetail`
  (entries in order, `unavailableCount`, `duplicateCount`, `playableIds`),
  `PlaylistEntryView` (`available` = track not missing or hidden), the result
  types (`PlaylistUpdate`, `PlaylistMove`: "unchanged" and "gone" are never one
  `false`), and the cover rule (the first distinct album covers in playlist
  order, one track without album counts as its own group).
- **`PlaylistStore`** (`playlist_store.dart`, implemented by
  `PlaylistRepository`): `watchSummaries` (also re-emits when track rows change, so covers and durations follow a scan), `watchPlaylist`, `loadPlaylist`,
  `countExisting`, `createPlaylist`, `createImportedPlaylist`, `updatePlaylist`,
  `deletePlaylist`, `addToPlaylists` (duplicate policy `skipExisting`,
  `moveToEnd`, `addAll` applies only to targets that already hold a batch
  track), `moveEntry`, `removeEntries`, `removeDuplicates`, `undoRemoval`,
  `commitRemoval`, `duplicatePlaylist`, `addAllToFavorites`. Every write is one
  transaction. Watchers use `throttledQuery`. Only user playlists and Favorites
  take writes: a playlist of another kind counts as gone.
- **Keys.** Entries are ordered by a fractional `sort_key` (then uid). An
  append or a move computes its key against **all** rows of the playlist,
  tombstones included, so it never reuses the key of a pending removal. The
  favorites append (`favorite_entries.dart`, also behind `FavoritesRepository`)
  follows the same rule; a revived favorite takes a fresh key.
- **Removal.** `removeEntries` / `removeDuplicates` set `deleted_at` (a
  tombstone, hidden from every read) and return a `PlaylistRemoval`.
  `undoRemoval` revives exactly those rows (same `deleted_at`); `commitRemoval`
  deletes them. Tombstones nobody settled are purged by the track GC
  (`runTrackGc`) once older than `removedEntryGraceMs` (1 h), so a removal never
  pins its tracks for good.
- **Integer ids (AI chat).** `PlaylistSummary.id` and `PlaylistEntryView.id`
  carry `playlists.id` / `playlist_entries.id`. Favorites is always id `0`
  (`favoritesPlaylistId`) in summaries and `listWritable`, also before its row
  exists; its real row id is never shown and `resolvePlaylistIds` does not
  resolve it. `resolvePlaylistIds(ids)` maps ids to uids for live, writable
  playlists only, with the same predicate as `livePlaylistId`
  (`writablePlaylistPredicate`), so queues, moods and deleted playlists are
  absent; id 0 resolves to `PlaylistUids.favorites` before any lookup.
  `listWritable()` returns Favorites first, then user playlists by creation.
  `resolveEntryIds(playlistUid, ids)` (not for dup-hidden Favorites entries, like the detail view) maps entry ids of that playlist only, live
  entries only (tombstones pending undo are absent). `removeEntriesNow` removes
  and commits in one transaction and returns exactly the entries removed;
  only rows live at that moment are touched, so a user's pending-undo removal
  from another call stays undoable.
- **`updated_at`.** Every real write sets the playlist's `updated_at` to
  `MAX(now, updated_at + 1)`: strictly increasing per playlist, also when two
  writes share a millisecond or the clock steps back, and also for un-favoriting
  (`FavoritesRepository` does it). A write that changes nothing writes and
  notifies nothing (`writeNotifyingOnChange`), so no watcher wakes.
- **Import.** `createImportedPlaylist` takes `ImportedTrack` and
  `ImportedMissing` entries in file order. An `ImportedMissing` line (a file under
  a live local music folder with no `tracks` row) reuses the row of its
  `(source, locator)` or creates a `missing` placeholder (`hidden` under a live
  exclusion) holding the title, artist and duration of the `#EXTINF` line; the
  next scan adopts it when the file is there (see the database doc, "Track
  status"). The entry then shows as unavailable until then.
- **SQL.** The bundled SQLite of the `sqlite3` package (3.54 on Android and
  Linux) is the only one used: the summary query needs the aggregate `ORDER BY`
  of SQLite 3.44, and Android 11 to 13 ship 3.32. Never switch to the system
  library. Lists of ids go in as one JSON array parameter read by `json_each`
  (`jsonEach`, `jsonList`), so there is no variable limit and no chunking; the
  summary covers come from a per-playlist subquery that stops after 64 entries
  with a cover.
- **State** (`library/state/playlists/`). `playlistStoreProvider` (tests
  override it), `playlistSummariesProvider` with `playlistsProvider`,
  `favoritesSummaryProvider` and `sortedPlaylistsProvider` (the order of
  `libraryListViewsProvider` for `BrowseList.playlists`),
  `playlistDetailProvider(uid)`, `playlistMembershipProvider(TrackIdList)`
  (`countExisting`), `playlistEditorProvider`.
  `playlistTrackSortsProvider` keeps the track sort of each playlist in
  `library.playlist_track_sorts` (`{uid: [{by, desc}, ...]}`; default:
  playlist order, the filter text is not kept; a corrupt entry is dropped);
  `playlistTrackSortProvider(uid)` reads one.
- **Page write gate** (`playlistPageProvider(uid)`,
  `PlaylistPageController`; state = detail shown plus `busy`). `move`, `remove`,
  `removeDuplicates`, `removeUnavailable` and `undo` run one at a time in
  call order. Each shows its effect at once, before its first await (an
  optimistic edit of the entry list, `playlist_overlay_edits.dart`; a move is
  shown where it will land), and the stored state is read again after the last
  one. When a write fails, the ones queued behind it are cancelled
  (`PlaylistWriteFailure(cancelled: true)`; one message per burst, from the
  call that is not cancelled) and the stored state is read once. While busy,
  values of the stored stream are held; when idle a value replaces the shown one
  unless it is older by `updatedAt`, so a load that began before the last write
  never brings back the old order. A rebuild of the provider keeps the queue
  and the shown state while busy; a page that is disposed with writes queued
  still runs them, and calls on a kept notifier after dispose keep working (only
  state updates stop).
- **`PlaylistEditor.save(uid, name:, description:, cover:)`**: name and
  description in one transaction (`ArgumentError` for an invalid value), then
  the cover (`PlaylistCoverEdit.keep` / `automatic` / `choice(CoverChoice)`; a choice goes through `changeCover` and is released at once, the form has no undo). A cover failure
  is reported in the result (`coverFailed`) and the text stays saved.

### Playlist UI glue

`library/ui/playlist_common/` (shared) and the seed pages below.

- **Routes** (`playlist_registration.dart`, called from `LibraryExtension`):
  nav items `playlists` (210, mobile 30), `favorites` (220, `parentId:
  'playlists'`, not a tab) and `queue` (230, see "Saved queues (pages)"); route
  `/playlists` (`PlaylistsPage`) with the child `favorites` first, then `:uid`,
  both through `KDetailPage` (`hilody_ui`: the detail transition and surface
  ground). A static child always goes before `:uid`, so a fixed name is never
  read as a playlist id (History, Most played and the saved queues have their
  routes, see "History", "Most played" and "Saved queues (pages)").
- **Seeds** (the placeholder body is replaced by the owner lane, the
  declaration stays): `PlaylistsPage`, `PlaylistPage({uid})` (playlist screens)
  were seeds (placeholder bodies replaced by
  their owner lane). `pickCustomCover(context, kind, itemKey)` in
  `covers/pick_custom_cover.dart` was a seed and is now the real cover dialog (see
  "Cover dialog state" in the scan doc). `showAddToPlaylist` and the M3U entry
  points (`m3uAvailable` / `importM3u` / `exportM3u` / `M3uImportProgressSliver` in
  `m3u/m3u_entry_points.dart`) were seeds and are now real: see "Add to playlist"
  and "M3U import and export" below.
- **`PlaylistCover({uid, autoCovers, dimension, radius, automaticOnly})`**:
  Favorites has no custom cover. It always shows its automatic cover (no heart tile; the hub shortcut tile is an icon tile, not a `PlaylistCover`); its keys are the distinct albums of the 4 most recently added favourites, newest first (`added_at`, in `playlist_reads.dart`), and the page tint comes from the first key (`watchCoverTint`). Others
  show the custom cover when there is one, else the automatic one: 2 to 4 keys
  in a `KCoverMosaic`, 1 key as that cover, none as a neutral tile (`surfaceContainerHighest`, playlist icon in `onSurfaceVariant` at 0.42 of the side). `automaticOnly` skips the custom cover (the Edit preview). Size
  rule: when the decoded side (`dimension`, or the mosaic tile's longer side)
  times the device pixel ratio is above 256, it reads the `full` file, else the
  `thumb`; a thumb path is derived from the key of the cover shown, so it never
  pairs with an older cover. `ItemCover` (public, in `browse/item_covers.dart`;
  `thumb:` picks the small file) is the one widget for a custom or automatic
  cover. `playlistDisplayName(l10n, summary)` gives Favorites its localized name.
- **`DetailFrame(actions:, showBack:, shellActions:)`** (`detail/detail_header.dart`):
  `actions` go to the page header before the scope's trailing buttons;
  `shellActions: false` hides the scope's trailing buttons (✦, the plugin mark,
  search): every online page passes it, so the header is `[←]` only;
  `showBack: false` drops the `[←]`, which makes it a root header, so the scope's
  `leading` and `rootTrailing` show (nothing on the desktop shell; ☰ and the Search
  button on the mobile one), so pass it on desktop only (Favorites is a sidebar item there).
  Defaults leave the other callers unchanged.
- **Menu hooks** (`library/ui/menus/`). `menu_model.dart` (specs, header)
  re-exports `menu_actions.dart` (`MenuAction` and its cases). `MenuAction.run`
  = `RunAction`: runs the caller's function with the root navigator's context
  once the menu closed; a failure is logged and shown as the `libraryActionFailed`
  toast. `MenuAction.runOver(Future<bool> Function(ctx))` (`RunOverAction`) is the
  header-action variant for a dialog that opens OVER the menu: the menu stays open
  underneath (outside tap / Esc / Back / Cancel pop only the dialog) and closes too
  only when the callback returns true (a saved cover); every other action closes the
  menu first. `MenuSpec.origin` (kept for rows that depend on the page; `copyWith`
  replaces the groups), `MenuOrigin.playlist(uid)` (`PlaylistOrigin`),
  `MenuItemSpec.hint` (the row's accessible description, never the subtitle),
  `MenuImage.playlist` with `MenuHeader.autoCovers` (`List<TrackArt>`); a header's single picture is `MenuHeader.art`, `note` (third line, one
  line, ellipsis) and `action` (a `MenuTrailingSpec` icon button at the header's
  end, e.g. "change cover"). `MenuItemId` has the playlist ids
  (`playlistMoveUp` ... `playlistAskAi`). `openMenu(context, build, {viaKeyboard})`
  is public (same load guard as the typed openers). `openSongMenu(...,
  playlistGroup:, favoriteRow:)` goes through `withSongPageRows`: the page's
  own group is inserted at index 1, right after the "Go to" group, and
  `favoriteRow: false` drops the heart row. `openSongMenu` also takes
  `aroundLyrics: (before:, after:)` (rows in the lyrics row's group, or a group of
  their own right after "Go to" when there is none), `selectRow: false`,
  `queueButtons: false` (empty `queueIds`, no footer) and `openLyrics:` (replaces
  what the lyrics row opens, e.g. "Lyrics for this song" that follows the playing
  track), `leadingGroup:` (a group before "Go to"), `selectReplacement:` (a row
  that takes the "Select" row's place, e.g. the queue selection) and
  `beforeAdvanced:` (a group right before "Advanced", last when there is none);
  all default to the old behaviour. `MenuItemSpec.shortcut` is a key hint at the
  row's end (`KMenuRow.shortcutLabel`, plain text; the caller sets it on desktop
  only). Ids `playThis`, `playNext`, `removeFromQueue` belong to the Now Playing
  queue row menu. Its future also waits for a chosen `MenuAction.run` to finish
  (`MenuActionRunner.settled`). `MenuItemSpec.liveTitle` / `liveSubtitle`
  (`ValueListenable<String>`) become `KMenuRow.liveTitle` / `liveSubtitle`; ids
  `sleepTimer`, `translate`, `visualEffects`. The song menu's groups are Go to ·
  Lyrics source · actions (playlist, heart, edit, select, Ask AI) · Advanced; on a
  playlist page the order is Go to · the page's playlist rows · Lyrics source ·
  actions · Advanced. The menu of an online song (`online_song_menu_spec.dart`,
  built by `buildSongMenu` for `TrackAvailability.remote`; nothing of it is in
  the local builder) has: heart · Add to playlist · Select · Lyrics source ·
  Go to artist / album (`OnlineSongLinks` places; `MenuAction.go(location,
  extra: name)`; several artists are chips, only those with a page) · Copy link
  · Open on <source> (`web_link_rows.dart`, shared with the online tab). Its
  facts (`OnlineMenuFacts`: source state, name, links) are read once by
  `loadOnlineMenuFacts` before the menu opens: state and name from
  `remoteSourcesProvider` (waits when it is still `unknown`), links
  from `OnlineSongEntry.readLinks` (one-time read of the same rule as the
  watched `linksOf`); a port that is missing, fails or takes over 3 s drops
  the last two groups and the menu still opens. Go to is left out for a
  removed or locked source, a song without a stored id and a plugin without
  the page; the link rows stay for a removed plugin that has a usable link.
  The Play next / Add to queue footer is only for an available source. The
  queue row menu dims Play this / Play next for a removed or locked source.
  `withSongPageRows` puts a page's playlist group right after the first group (Go to
  in a local menu, the heart group in an online one), whatever groups follow.
  One 3 s budget covers the whole facts load (source rows, then the port); rows that
  fail before their first value end the wait at once. A playlist menu builder throws
  `ItemGoneException('playlist <uid>')` when `loadPlaylist` returns null: the
  `libraryNotFoundMessage` toast, no menu.
- **`SongTile`** (`songs/song_tile.dart`, with `song_tile_edit.dart`,
  `song_tile_cover.dart`): `markCurrent: false` never shows the row as playing;
  `menuExtras` and `menuFavoriteRow` go to `openSongMenu` from ⋮, right click and
  the Menu key; `onMenu` replaces the menu. `edit: SongTileEdit(handle,
  removeLabel, onRemove)` is edit mode: the handle sits before the row end, the
  desktop shell also has a destructive ✕, ♥ and ⋮ are not built, tap and long
  press do nothing, right click and Menu key open nothing, the swipe is
  `KSwipeActions.remove` (a `false` result or a throw springs back) and Delete on
  the focused row removes; the swipe, ✕ and Delete share one pending removal per
  row. `unavailable: true` is the missing row: dashed, dimmed, "not in library"
  as line 3, `KIcons.musicOff` cover, not playable, no ♥ and no capped swipes;
  its ✕ (`onRemove`, always on mobile, on hover or focus on desktop) removes it.
  Selection stays the app-wide `TrackId` selection. Toggling `edit` does not
  remount the row.

### Add to playlist

`library/ui/add_to_playlist/`. `showAddToPlaylist(context, request)` is the real
flow (no longer a seed). The folder splits as `add_to_playlist.dart` (flow and
guard), `_model` (pure rules, no Flutter), `_options` (`AddToPlaylistPickerContent`:
what the picker shows), `_confirm` (`AddConfirmStep`), `_message` (toast text),
`already_in_playlist_dialog.dart`. The "New playlist…" option opens the shared
`PlaylistNameDialog` (`playlists/dialogs/`), whose filter lives in `PlaylistNameField`.

1. **Request**: `AddToPlaylistRequest({tracks, sourceLabel, excludePlaylistUid})`
   (`playlists/playlist_models.dart`; compares tracks in order). An empty list
   does nothing. One flow runs at a time: a second call while one is open is
   ignored. The navigator, messenger, store and l10n are taken before the first
   await (the page that asked may be gone), from the root navigator, so the
   toast is not trapped in a panel's own Scaffold.
2. **Load**: `watchSummaries().first` and `countExisting(tracks)`, read on every
   open and each limited to `addToPlaylistLimit` (10 s). Failure or timeout:
   `playlistAddFailed` / `plAddTimedOut` toast, no picker.
3. **Picker**: `showMultiSelectionPicker<String>`, option keys are uids,
   `PlaylistUids.favorites` or `new:<n>`. Rows: Favorites pinned (hidden when
   it is `excludePlaylistUid`) → divider → "New playlist…" (`leadingAction`) →
   pending new playlists (with a badge, ticked when added) → the other playlists
   by date modified, newest first; the source playlist is hidden. Each subtitle
   is the song count plus "has this" / "has n of m" for the batch. The filter
   field shows above 10 playlists (Favorites not counted). No select-all row.
   The title is "Add to playlist"; the visible caption under it is
   `N songs · <source>` (`N songs` when the label is empty; N counts distinct
   songs, repeats of a queue once). The Favorites hint is only its accessible
   description. No ⓘ. The footer shows the count of ticks, or the error of the
   last confirm in the error colour until the ticks change.
4. **Name dialog** (`PlaylistNameDialog`, the create / duplicate dialog): a
   prefilled and selected default name (`nextDefaultName` over existing and
   pending names). Nothing is created here: a pending playlist is created on
   Add only if its key is still ticked.
5. **`confirm:` step** (`AddConfirmStep`, runs with the picker open, so a failure
   keeps the ticks; `confirmTimeout: null`, the step bounds each read and the
   write itself by the same 10 s): fresh summaries drop playlists deleted
   meanwhile (`knownGone`; all ticks gone → footer error, picker stays); songs
   with no row are dropped (all gone → footer error); fresh `countExisting`. If
   a ticked playlist (Favorites excluded: it always skips what it holds, never
   asks) holds some songs, the "Already in playlist" dialog (centred on both
   shells) asks for `skipExisting` (preselected), `moveToEnd` or `addAll`;
   Cancel, Esc or Back returns to the picker with the ticks. Then one
   `addToPlaylists(tracks, playlistUids, newPlaylistNames, policy)`. A vanished
   song (`ArgumentError`) re-filters and retries once. A write that passes the
   limit may still commit (drift cannot cancel): toast `plAddNotConfirmed` and the
   picker closes so it is not pressed twice.
6. **Toast** (`addToPlaylistMessage`): from `AddSummary`: one target "Added n to
   X" with skipped / moved suffixes, "nothing new" when all were held, several
   targets a summary of songs, playlists, created and skipped; plus the dropped
   songs suffix and, after `. `, the playlists that were gone. Nothing written
   anywhere: `playlistAddFailed`.

| Entry point | Request (`sourceLabel`, `excludePlaylistUid`) |
|---|---|
| Song, album, artist, genre, language and folder menus: `addToPlaylistRow` → `MenuAction.addToPlaylist` (`AddToPlaylistAction`) run by `menu_action_runner.dart` | the menu's ids; label = song title (song menu) or `playlistPickerFrom(name)`; the song menu opened from a playlist page excludes that playlist |
| Selection panel button (`selection_panel.dart`) | `librarySelectionProvider.ids` in panel order, empty label; the selection stays |
| Now Playing ⋮ item and desktop header button (`now_playing_playlist_actions.dart`: `addCurrentToPlaylist`) | the current track, label = its title |
| Queue Save: mobile sheet head and desktop panel head (`queue_panel.dart` → `saveQueueToPlaylist`) | whole queue in play order, repeats kept, ids taken at open, label `plAddSourceQueue`; empty queue does nothing |

Queue Save reaches the flow through the `onSave` callback of `QueueActions` /
`QueueSaveButton` (`playback/ui/queue/queue_actions.dart`) because `playback`
is below `library`; without `onSave` the button is dimmed with "Coming soon".
### Playlist screens

`library/ui/playlists/` (the screens, owned by the playlist-screens lane):
the dialogs and flows shared by every entry point (FAB, menus, pages), then the
list page, the playlist page and their behaviour:

- **Create** `showCreatePlaylistDialog(context) -> uid?`; **Duplicate**
  `showDuplicatePlaylistDialog(context, summary) -> uid?`. Both are
  `PlaylistNameDialog` (440 dp `showKDialog`): a prefilled, fully selected
  Name field, `n / 200` counter on the cleaned value, Enter submits, one submit
  at a time, a throw keeps the dialog open with the `playlistSaveFailed` toast.
  Create then opens the playlist's page; Duplicate stays on the page and toasts
  `playlistDuplicated`. Duplicate shows the "copy the custom cover" `KSwitchRow`
  (off) only when `customCoverKeyProvider` has a cover; no explanation text.
- **Edit** `showEditPlaylistDialog(context, summary)`: full-screen dialog on the
  mobile shell (`showKFullScreenDialog`, `actionEnabledListenable` = form
  validity, the action pops the route itself), 620 dp `showKDialog` with the cover
  on the left on the desktop shell. `PlaylistFormModel` holds the controllers,
  the validity and the staged "automatic cover"; the cover is written only by
  Save, through `playlistEditorProvider`. Unchanged text with no cover change
  closes without a write. Results: gone -> `playlistNotFoundTitle`, cover failure
  -> `plScreensCoverFailed`, saved -> `playlistSaved`, a throw keeps the dialog.
- **`deletePlaylistFlow(context, summary, {pageRoute})`**: confirm,
  then (with `pageRoute`, the own page's route) leave the page and wait for `pageRoute.completed` (exit animation
  dismissed or the page element unmounted, at most 1 s) before
  `deletePlaylist`, so the page never shows "not found" while sliding out. All
  objects used after an await (container, root messenger, router) are captured
  before it. Also forgets the playlist's remembered track sort.
- **`clearFavoritesFlow(context, favorites)`**: confirm, then remove the entries
  seen in the dialog, through the Favorites page controller when that page is
  open (`playlistPageProvider(favorites)` exists) or straight through the store,
  with an Undo toast. A cancelled write (queued behind one that failed) is
  silent; any other failure toasts `playlistSaveFailed` once
  (`reportRemovalFailure`, shared with the menu cleanup rows).
- **`playlist_removal_toasts.dart`**: `PlaylistRemovalHolder` (provider
  `playlistRemovalHolderProvider`, keep-alive) keeps at most one removal waiting
  for its toast and commits it when the toast closes untouched, when the next
  removal replaces it and when the container ends (idempotent per removal).
  `showRemovalToast(rootContext, container, removal, message)` shows the Undo
  toast on the root messenger; Undo goes through the open page's controller (the
  controller finishes its write queue even if the page closes meanwhile, so no
  listener is needed) or the store, and a result of 0 or a throw shows
  `libraryMenuUndoFailed`.
- **Menus** (`playlists/menu/`): `openPlaylistMenu(context, uid, {onOwnPage,
  pageRoute, viaKeyboard})` is one `openMenu` builder, so the single-load guard
  and the 10 s limit apply. On the playlist's own page it first awaits
  `playlistPageProvider(uid).afterWrites()`, then `loadPlaylist(uid)`; `null`
  throws `ItemGoneException` (not-found toast, no menu). The snapshot fixes the
  counts, the playable ids (Play, queue buttons, copy to playlist) and the uids
  of missing entries ("Remove missing songs" acts on those uids, so entries a
  scan marks missing later stay). `buildPlaylistMenu` / `buildFavoritesMenu` are
  pure functions of the snapshot: head = the playlist's row (cover button only
  for a playlist, not Favorites), `onOwnPage` drops Go to / Play / Shuffle,
  cleanup rows exist only above 0, Delete lives in Advanced (`pageRoute` goes to
  `deletePlaylistFlow` on the own page), "Ask AI" is a dimmed non-Pro row.
  Explanations are `MenuItemSpec.hint` (screen readers); state and warning lines
  (duplicate and missing counts, "Music files stay") are subtitles. Row bodies
  (`playlist_menu_actions.dart`) route a removal through the page controller
  when the page is open, else the store, then show the Undo toast; a gone
  playlist toasts `libraryNotFoundMessage`, a throw `playlistSaveFailed` (a
  cancelled page write stays silent). M3U rows call `exportM3u`, live wherever
  `m3uAvailable` (a document picker exists: Linux, Android).
- **List page** (`playlists_page.dart`, `list/`): `PlaylistsPage` shows the
  playlists as a grid or a list (`list_view_prefs`), sorted by `SortOrder` on
  `BrowseList.playlists`, with a filter field (`ListFilter`, the same one
  every list page uses; see "Page layers"). The FAB menu holds "New
  playlist" and the M3U import entry (live; the empty state has the same
  button); `NewPlaylistShortcut` (Ctrl+N / Cmd+N)
  is a global key handler that runs only while the page is on screen: no dialog
  or sheet above, not in a hidden tab (`TickerMode`), no text field focused. The
  mobile hub (`playlists_hub.dart`) holds the shortcut tiles Favorites, History,
  Most played, Queue (from the registry's nav items) and Stats (Pro, coming
  soon), above "Playlist của bạn" and the playlists. The list listens for Back
  only while it is the current, visible route. `M3uImportProgressSliver` (the
  M3U progress card) sits at the top of the slivers. The page builds nothing until it is
  first shown (`TickerMode` latch, one-way), so a hidden tab root under a deep
  link starts no query.
- **Playlist / Favorites page** (`playlist_page.dart`, `page/`): one template on
  `DetailFrame(actions:, showBack:)`; `KDetailHero(framedCover: true)` gives the
  wide-column variant. Favorites' third hero line is the text
  `plScreensFavoritesLine` plus a filled heart (`KIcons.heartFilled`, `primary`,
  via `KDetailHero.line3Trailing`, read as `plScreensFavoritesLineSemantics`).
  Favorites has no "not found", so its pending and error
  frames are a local `DetailFrame(title: '', showBack: <page rule>)`
  (`playlist_page_states.dart`) because `DetailPending` / `DetailNotFound` take
  no `showBack`. **Counts** (hero, bar, filter "x / N") are distinct songs,
  missing ones included, computed from `detail.entries` so an optimistic removal
  shows at once; duration comes from the available entries; "Empty" only when
  there are no entries. **Play / Shuffle** (`playlist_play_gate.dart`): the play
  request is taken before any await, then `afterWrites()` (5 s limit,
  `playlistWriteWait`; the list tile's ▶ waits the same way when the page's
  controller exists), then the result is dropped when the page is unmounted or a
  newer request exists; entries are the page's sort (filter ignored), missing
  entries are never queued. The select-all claim and the play-wait state sit
  above the wide / narrow layout switch so a resize keeps them. Per-playlist
  sort is `BrowseList.playlistTracks`, remembered by
  `playlistTrackSortsProvider`.
- **Edit mode** (`page/playlist_edit_*.dart`, `playlist_reorder.dart`): a header
  toggle (`KTonalToggleButton`). It forces the stored order (the sort is
  labelled "Playlist order" in the bar, `plScreensEditBarLead`, and is never
  written) and closes the filter, restoring it on exit if it was open and the
  list still has entries. The drag handle (`KDragHandle`, default size) exists
  only in edit mode. During a drag the rows are frozen (`ReorderFreeze`: the
  list keeps indexes); a pointer up starts a 350 ms grace timer (drop animation
  + margin) that releases the freeze when the drop callback never ran, and only
  the last pointer up counts. Esc / Back, an emptied list and a tab switch end
  edit mode (ignored, or the drag cancelled, while dragging).
- **Removal**: one path (`removeEntryOnPage` in `playlist_page_actions.dart`)
  for swipe, the row's ✕ (always on mobile, hover / focus on desktop; mobile
  edit mode only on missing rows; the normal-mode ✕ of a missing row calls it
  directly) and Delete. `PlaylistEntryRemoval` adds only the focus heir in edit
  mode. It goes through the page controller, shows the Undo toast via the holder
  above, and moves focus to the next row (or the page node when the last goes).
  Removing from Favorites is un-favoriting.
- **Back and Esc**: one layer per press (edit mode, then the filter), then
  leave; the order and the owner are in "Page layers: filter, edit mode; Back
  and Esc order".
- The duplicate dialog's cover switch and the `cover` seed come from the
  custom-cover state; delete leaves the page first.
- **No ⓘ**: the screens are outside Settings. The `playlist*` hint strings are
  semantics `hint:` only, never visible text.
- l10n part `plscreens` (`lib/l10n/parts/plscreens_{en,vi}.arb`, prefix
  `plScreens`); every other string reuses the `playlist*` / `library*` keys.
- Known gap: the dialogs use `AlertDialog` inside `showKDialog` because
  `hilody_ui` has no form-dialog frame yet (only `confirmAction`).

## One playable rule

`isPlayableTrack` (`media/domain/track_playable.dart`) decides whether a
library song can go in a play queue, for History, Most played, playlists,
Favorites and saved queues: not missing and not hidden. An online (`remote`)
song passes even when its plugin was removed or is locked: such songs stay in
the queue and the player skips them with one notice. `TrackInfo.remote` carries
the install id and account, so rows read the state from `RemoteSources`
(`remoteSourcesProvider`, selected per row) and show it through `trackBlockOf`
(`playback/ui/track_block.dart`, the only place from state to words): dimmed,
the state as line 3 (a time or count in front in History and Most played; a
source past the Free limit shows only its name there, Pro is named on a tap), a
tap says why instead of playing. A list in which **every** song is blocked is
refused by the player's start guard (see the playback doc), so no button can
replace the running queue with it; `playIds` answers `false` then.
`PlayableQueue` is the ordered, de-duplicated id list of the playable songs of a
list, with the place of each. The SQL twin is `playableTrackWhere` in
`database/track_visibility.dart` (playlist to Favorites); a test keeps the two
in step. Browse lists show the songs with `tracks.lib = 1` (`visibleTrackWhere`): local files that are present, not excluded and not duplicate-hidden, and online songs the user put in the Library (see the database spec, Library membership).

## Saved queues (data)

Domain `library/domain/saved_queues/` (`SavedQueueStore`, `SavedQueueRow`:
summary plus `missingCount`, distinct tracks missing or hidden now), data
`library/data/saved_queues/`, state `library/state/saved_queues/`
(`savedQueueStoreProvider`). Rows are `playlists.kind = 'queue'`; the write
that creates them is `recordSavedQueue` in `database/` (see the database
doc), called by the player. `PlaylistSummary.savedQueue` (`SavedQueueInfo`:
`savedAt`, `contextKind`, `contextRef`, `contextLabel`) is set only for them
and is part of the summary's equality, so a watching page sees a new `savedAt`.

- **Reads.** `watchSavedQueues` (newest first; counts, duration and covers from
  `playlistStatsSql`, shared with the playlist list), `watchSavedQueue(uid)`
  (null unless `kind = 'queue'`).
- **Writes.** `touch(uid)` (move to the front, call right before playing it, so
  saving the queue it replaces cannot prune it), `deleteSavedQueue` (only
  `kind = 'queue'`), `removeMissingFromSavedQueue` (reads statuses at call
  time, hard delete, `saved_at` untouched).
- **Not a playlist.** Every playlist read and write already filters the kind.
  `loadDetail` / `loadPlaylist` do not (M3U export reads a queue through them),
  so a caller that must not show a queue checks `summary.savedQueue`;
  `playlistDetailProvider` does, so `/playlists/<queue uid>` is "not found".
  `PlaylistPageController` only runs on a page that opened, which a queue uid
  cannot.

## Saved queues (pages)

The Queue item of the sidebar and the hub tile open `/playlists/queues`, the
queues the player replaced or cleared; a row opens `/playlists/queues/<uid>`.
Files in `library/ui/saved_queues/`; state in `library/state/saved_queues/`
(`savedQueuesProvider`, `savedQueueDetailProvider(uid)`, both streams of the
store). Strings: arb part `savedqueue` (prefix `savedQueue`); the nav label is
`playbackNavQueue`. Specs: `mockups/screens/05d-history.md` (Hàng đợi).

- **Registration.** `saved_queue_registration.dart` (`savedQueuesNavItem()`:
  `id: 'queue'`, order 230, `parentId: 'playlists'`, `mobileTab: false`; Now
  Playing no longer registers one) and `saved_queue_routes.dart`
  (`savedQueueRoutes()`: `queues` with the child `:uid`, both `KDetailPage`),
  nested by `registerPlaylists` before `:uid`. `LibraryLocations.savedQueues`
  and `savedQueue(uid)` build the paths.
- **List** (`saved_queues_page.dart`): `HistoryPageFrame` (plain, untinted; the
  header names it, a back button on mobile only), a visible line saying what
  the list is (no ⓘ outside Settings), then `SavedQueueTile` rows (the playlist
  row shape: automatic cover 56, name, stats, `From …`, ▶, ⋮). Empty: the empty
  message alone. Loading: skeleton rows under the same line.
- **Name.** `savedQueueName(l10n, savedAt, today)`: `Today · 21:17`,
  `Yesterday`, the weekday up to 6 days back, `dd/MM`, `dd/MM/yyyy` for another
  year. Calendar days (`dayLabelKind`), so a 23 or 25 hour day is one day;
  `localDayProvider` rebuilds the page at midnight. The M3U name
  (`playlistDisplayName` for a queue) is `Queue dd/MM/yyyy HH:mm`, never
  "Today".
- **Source line.** `savedQueueSourceLine`: `From album|artist|genre|language|
  folder|playlist <name>`, `From Favorites`, `From Songs`, `From the selected
  songs`, History / Most played by their label; none for a plain queue with no
  name, an unknown kind or a source without its name. A queue with a name reads
  `From <name>`: that is how an online list (`From YouTube`) and the AI
  assistant (`From AI assistant`) are saved, and an online album, playlist or
  artist page (and every list of it) is saved as that kind labelled `<title> · <plugin>`
  with no `ref` (`From artist X · YouTube`); only the saved queue line reads the label (`ref` is a
  library key; an online page is no library item). Rows saved before that hold
  kind `selection` with the plugin or assistant name as label: a `selection`
  label that is not a song count (`isSelectionCountLabel`: the `librarySongCount`
  text of any supported language for the number in it, with or without its digit grouping: `2.400 bài` and `2400 bài`) is shown as `From <name>`;
  a count, null or blank label stays `From the selected songs`. No migration.
- **One queue** (`saved_queue_page.dart`): `HistoryPageFrame.layout` with
  `showBack: true` (a sub-page on both shells), tinted by the first cover. The
  hero (`saved_queue_hero.dart`) is the playlist hero without a description:
  name, `N songs · length`, source, `[▶ Play] [shuffle] [⋮]`. The bar says
  `N songs, in played order` (no sort, filter or edit). Rows
  (`saved_queue_rows.dart`) are `SongTile`s; a song that cannot be queued
  (missing or hidden) is dimmed, answers a tap with a toast and has no ✕; an
  online song is a normal row. A tap on a song that can play starts the
  playable songs from it under the saved source. Deleted, dropped or not a
  queue: "not found" (`saved_queue_states.dart`).
- **Replay** (`saved_queue_play.dart`, `playSavedQueue`): takes a play request
  number, reads the queue now, keeps the songs that can be queued (`PlaylistDetail.playableIds`, the
  one rule above), `touch`es the queue (it moves to the top and is renamed by
  the time), then `playTracks` under the saved `PlayContext` (a plain queue
  context when none), shuffle as for any play. The toast is `Playing queue
  <name> (N songs). The previous queue was saved.` with no Undo. Nothing
  playable or a queue that is gone: toast, no play.
- **Menu** (`saved_queue_menu.dart`, one spec for the list row and the page):
  Play, Shuffle, Add to the end of the queue, Save as playlist, Add all to
  Favorites, Export M3U, Remove missing songs (only when some are missing), a
  group apart with the red Delete. Actions (`saved_queue_actions.dart`) read the
  queue when chosen, never from the menu's snapshot. Delete
  (`saved_queue_delete.dart`) confirms in a dialog, and on the queue's own page
  leaves for the list before deleting, so the page never flashes "not found".

## M3U import and export

Playlists to and from `.m3u` / `.m3u8` files. Entry points
(`library/ui/m3u/m3u_entry_points.dart`): `m3uAvailable` is
`documentPickerSupported` (the same check `documentPickerProvider` uses, true on
Linux and Android), `importM3u(context)` runs `runM3uImport`,
`exportM3u(context, uid, relative:)` runs `runM3uExport`, and
`M3uImportProgressSliver` is the first sliver of the playlists page.

- **Layers.** Pure parsing and writing in `storage/domain/m3u/` (decode, line
  forms, parse, relative paths, write, limits). `storage/data/m3u/`: file
  system probe, reader (parse on a worker isolate), line resolver, document
  filter. `library/data/m3u/`: `M3uImportService`, `M3uExportService`, the
  track matcher, scan rules, result types. `library/state/m3u/`: service
  providers, busy guards (import and export separate, a second start is
  ignored), the progress notifier. `library/ui/m3u/`: the two flows, the report
  dialog, the progress card.
- **Document picker** (`platform/`: `domain/document_picker.dart`,
  `data/document_picker_{linux,android,unsupported}.dart`,
  `state/document_picker_provider.dart`). One document at a time, no storage
  permission and no persisted grant. Linux: `file_selector`, the document is a
  path. Android: Storage Access Framework over the `hilody/documents` channel;
  the handle is a content URI, and `localPath` is set only for providers whose
  ids map to a path (primary / SD volumes, raw Downloads), else null. A second
  dialog while one is open fails `busy` and the tap is ignored; a cancelled
  dialog returns null and shows nothing. The open dialog widens the MIME list
  (providers misreport playlists) and the flow checks the name.
- **Import flow.** Dialog, then a playlist named after the file (one `.m3u` /
  `.m3u8` dropped, unsafe characters as spaces, 100 graphemes), then a toast and
  the playlist page when every line is usable, else a report dialog on the
  current page. A failure is a toast and nothing is created. Work after the
  dialog uses objects captured at the start (the page may be gone). The progress
  card shows after the import has run for one second ("FILE · N / M lines");
  it is cleared before the toast or report.
- **Reading.** At most 16 MiB, 4096 raw bytes per line, 50 000 path lines (the
  rest dropped and reported). Strict UTF-8 per line, Windows-1252 for a line
  that is not UTF-8; UTF-8 BOM, `\r\n`, `\n` and lone `\r` ends. `#EXTINF` title,
  artist and duration are kept for placeholders. URLs, bad `file:` URIs, drive
  letters, NUL and over-long lines are reported, not imported.
- **Root matching.** A line is an absolute path, a `file:` URI path, or relative
  to the folder of the M3U file (a Windows `Rock\a.mp3` is tried as `Rock/a.mp3`
  after the literal). Paths are canonicalised, only audio files are statted
  (each stat has a timeout: a stalled mount counts as not found), then matched
  to the longest live music folder containing the path; the locator is the path
  below that root. A relative line needs a known base folder: a file with no
  `localPath` (Android Downloads `msf:`) reports those lines as "no base folder".
  A line outside every live folder is reported and **not imported**.
- **Library rows.** A line whose file has a `tracks` row (any status,
  `missing` included) is linked to that row. An existing file under a live folder
  with no row yet gets a placeholder through `createImportedPlaylist` (see
  `system-architecture-database.md`) so the entry keeps its place; the next scan
  revives it. On Android shared storage an existing row is also found
  case-insensitively (one unique hit); a placeholder keeps the M3U's spelling. When placeholders were
  created, the import asks for a quiet rescan afterwards (a failure only logs).
- **Not scanned.** Lines the scanners would never list are not imported, so no
  placeholder stays grey forever. The rules mirror the scanners
  (`m3u_scan_rules.dart`): a folder below the root skipped by
  `isSkippedFolderName`, a dot-file name, `<volume>/Android/**` (Android only,
  unless the root itself is there), and a known duration below the short-track
  threshold while "Skip short songs" is on. They form their own report group.
- **Android index check.** The Android scan lists audio through MediaStore only,
  so a file on disk that MediaStore hides from the app (a pending row owned by
  another app, as left by `adb push`; or not indexed yet) would become a
  placeholder no scan revives. Before creating placeholders on Android the
  matcher asks `M3uIndexCheck` (`m3u_index_check.dart`, backed by
  `LocalAudioCatalog.listAudio`, injected into `M3uImportService.indexCheck`)
  what the scanner would list. It only lists, never starts a media scan: one
  listing per folder (a folder below another listed folder is covered by it; a
  volume root is never listed), without the short filter, all under one 20 s
  budget. Verdicts: listed (placeholder, using the listing's letter case as the
  locator so the scan revives it), listed but shorter than the threshold while
  "Skip short songs" is on (`notScanned` group), not listed (`notIndexed`
  group: no placeholder; the text points to Settings › Library › Music folders
  › Add folder › "Không thấy thư mục của bạn? Quét lại" / "Can't see your folder? Rescan", then import again). A listing that fails, throws,
  is unreachable or runs out of budget gives no verdict: those files keep the
  placeholder, as before. The first verdicts are reused if the match is retried.
  When no line is usable and some are `notIndexed`, the toast is
  `m3uImportNotIndexed` instead of "nothing found". Linux has no check: its
  scan walks the file system the resolver already stat'ed. Known gap: folders
  the user excluded from the scan are not mirrored (on both platforms).
- **Export.** The save dialog suggests `<name>.m3u8` (unsafe characters and
  path separators replaced, 100 graphemes). An existing target asks "Replace?"
  first. Playlists offer absolute and relative paths, Favorites absolute only.
  Relative paths need a known folder of the target file ("folder unknown" toast
  otherwise). Entries whose file is unknown are skipped and counted in the toast.
  Toast counts are distinct songs (a repeated song counts once); "lines" counts
  stay line counts. The report row "not in your library" is distinct songs too.
  A failed write discards the target.
- **Lists that are not playlists.** `exportM3uTracks` (`runM3uTrackListExport`
  in the flow, `M3uExportService.exportTracks`) writes a list of songs in the
  order given: `loadM3uExportEntriesByTracks` reads the rows by track id in
  chunks of 500 (a song listed twice counts once, an id with no song is left
  out) and the rest is the playlist export (same toasts, replace prompt,
  relative / absolute choice, skipped rows). The caller names the file and reads
  the ids when the export starts. Used by History and Most played.
- **Known limits.** On Linux a short track without `#EXTINF` duration becomes
  a placeholder that no scan revives: it stays "not in your library" until
  removed (Android takes the duration from the listing). On Android a file that exists but that
  MediaStore does not show to the app is never given a placeholder (see "Android
  index check"). A file in a `.nomedia` folder never
  revives (MediaProvider skips it). On Android shared storage the lookup of existing rows is
  case-insensitive and a new placeholder takes the listing's spelling. On Linux a differently
  cased path is a different file. A stalled mount counts its lines as not found.
- l10n part `m3u` (`lib/l10n/parts/m3u_{en,vi}.arb`, prefix `m3u`), plus the
  `playlistM3u*` keys of the playlist part.

## Library tabs

`lib/src/library/domain/library_tabs.dart`, `lib/src/library/state/library_tabs_providers.dart`.

- `LibraryTab`: `songs`, `albums`, `artists`, `genres`, `languages`, `folders`.
- `LibraryTabsConfig(order, enabled)`: `order` lists every tab once; at least one
  tab is enabled. `visible` is the enabled tabs in order. `reorder(from, to)`
  and `withEnabled(tab, on)` return a new config; the second throws `StateError`
  when it would leave no tab enabled.
- JSON: `{"order": [names], "disabled": [names]}`. A tab missing from `order` is
  appended in default order, so a later tab starts enabled.
- Setting `library.tabs`: `libraryTabsSetting`. Provider: `libraryTabsProvider`
  (`NotifierProvider<LibraryTabsNotifier, LibraryTabsConfig>`) with
  `reorder(from, to)` and `setEnabled(tab, enabled)`.

## Music folders

`lib/src/library/domain/music_folder.dart`, `lib/src/library/state/music_folders_providers.dart`.

- `MusicFolder({sourceId, sourceUid, root, volume, name})`. `root` is the absolute
  path; `volume` is the `StorageVolume` that holds it.
- `musicFoldersProvider`: `StreamProvider<List<MusicFolder>>`. Live local sources
  with an enabled mount and a root, ordered by root. Written by the scanner, read
  here.
- Volumes (`platform/domain/storage_volumes.dart`): `StorageVolumes.list()`
  refreshes the list; `volumeOf(path)` returns the volume with the longest root
  that contains the path (by path segment), else `otherVolume`.
  `StorageVolume(root, kind)`, `kind` is `StorageVolumeKind` (`internal`,
  `sdCard`, `usb`, `home`, `other`).
- iOS starts with the app's `Documents` when no local root is stored.
  `ensureDocumentsVisible` adds a note to an empty folder so Files can show it.
  Files chooses additional roots and exclusions (`FolderChoice.filesDialog`).
  Only folders inside the current `Documents` may be empty during the presence check.
- `prepareIosFolders` runs before queue restoration. After an app update, it
  rebases unbookmarked roots and exclusion labels under `lastIosDocuments`.
  It opens security-scoped bookmarks for enabled live roots and stores renamed
  paths and refreshed bookmarks together. Removing a source keeps access for
  the session so playback can finish. Exclusions never request a bookmark.

## Exclusions

`lib/src/library/domain/folder_exclusions.dart` (interface), `lib/src/library/data/folder_exclusion_repository.dart` (implementation), `lib/src/library/state/folder_exclusion_providers.dart`.

| Symbol | Behaviour |
|---|---|
| `FolderExclusions.exclude(MusicFolder folder, String folderKey, {required String displayPath})` | Excludes the folder and hides its tracks now. No question asked; the UI shows a toast with undo. |
| `FolderExclusions.include(MusicFolder folder, String folderKey)` | Removes the exclusion and requests a rescan. The rescan is not awaited; a failure is logged. |
| `FolderExclusions.watch(MusicFolder folder)` | `Stream<List<({String folderKey, String displayPath})>>` |
| `folderExclusionsProvider` | `Provider<FolderExclusions>` |

Storage: `excluded_folders`. `folderLocatorRange(folderKey)` (`database/folder_range.dart`)
gives the bounds `[key/, key0)`, so `Live` never matches `Live Albums`. The root
key `''` has no range and covers the whole source.

## Scan status as consumed

`lib/src/library/domain/scan_status.dart`. The scanner produces the
values (see [system-architecture-library-scan.md](./system-architecture-library-scan.md)).

| Symbol | Meaning |
|---|---|
| `ScanIdle` | No scan running |
| `ScanRunning(phase, done, total)` | `phase` is `ScanPhase.listing`, `tags` or `covers`; `total` 0 means not known yet |
| `ScanFinished(tracks, albums, artists, added, at)` | Totals; `added` is the tracks new since the previous scan |
| `ScanFailed(kind)` | `kind` such as `permission` or `io`; the UI maps it to a message |
| `scanStatusProvider` | `StreamProvider<ScanStatus>`; the status stream of the `ScanController` (starts at `ScanIdle`) |
| `libraryScanCommandsProvider` | `Provider<LibraryScanCommands>`; the `ScanController` |
| `LibraryScanCommands.rescan({bool full = false})` | Completes when the request is accepted or queued. Never waits for the scan. Failures come through `ScanFailed`. |

## Browse data: refresh and sort

`lib/src/library/domain/browse/` (no Flutter) and
`lib/src/library/data/browse/throttled_query.dart`.

- `BrowseList` (songs, albums, artists, genres, languages, folders,
  albumTracks, detailSongs, playlists, playlistTracks), `SortCriterion` (its
  `kind`, text / number / date / position, picks the direction wording: "A → Z /
  Z → A", "Tăng dần / Giảm dần", "Cũ trước / Mới trước", "First → last / Last →
  first" for `SortKind.position`), `SortSpec(criterion, descending)`.
  `criteriaOf(list)` lists the criteria in menu order; the first is the default
  (`defaultSortOf`; detail songs default to play count, languages to track
  count and playlists to date modified, all descending). Playlists offer
  `dateModified`, `name`; a playlist's songs (`playlistTracks`) offer
  `playlistOrder` (the hand-arranged order, default), `title`, `artist`,
  `album`, `duration`, `playCount`. The song SQL (`song_ids_query.dart`) rejects
  the playlist criteria (`ArgumentError`): playlists sort in memory
  (`playlists/playlist_sort.dart`: `sortPlaylists` by `updatedAt` or natural
  name, ties by name then uid; `sortPlaylistEntries`, stable, missing text last
  in both directions, `playlistOrder` = input position).
- `SortOrder` (`library/domain/browse/sort_order.dart`): the sort of a list as
  an ordered, non-empty, duplicate-free `List<SortSpec>`; the first criterion
  orders, each next one breaks ties. Immutable with value equality (it is part
  of provider family keys). All sort rules live here, not in the widgets:
  `pick(c)` (the dropdown: the order becomes `[c]` and keeps the direction of
  the current first criterion), `add(c)` (Nâng cao: always appends; date
  criteria start descending), `remove(c)` (the last criterion cannot be
  removed), `flip(c)`, `reversed()` (the "Đảo thứ tự" button: flips every
  criterion), `move(from, to)` (`to` is the final index of the moved row, as
  `onReorderItem`). Missing values (NULL) stay last in both directions and ties
  end with the title key then id; the SQL (`song_ids_query.dart`) and the
  in-memory comparators (albums, artists, genres, languages, folders) apply the
  same rule.
- `LibraryListViews`: sort and `CollectionView` (grid/list) per list plus
  `FolderView` (tree/flat). Stored in `library.list_views` (settings JSON, no
  schema change). Written as v2: `{"lists": {<list>: {"sort": [{"by":
  "artist", "desc": false}, ...], "view": "grid"}}, "folderView": ...}`. Read:
  v2, and v1 (`"sort": "artist", "desc": true`, one criterion; a missing `desc`
  means the list default's direction). Unknown lists, criteria the list does
  not offer, duplicates and unknown views are dropped (defaults; an empty
  sort becomes the default); only a non-map throws `FormatException`.
  `sortOrderToJson(order)` and `sortOrderFromJson(list, json, {fallback})`
  (public; never throws, unknown or repeated entries dropped, nothing usable
  gives `fallback`) are the one JSON form of a `SortOrder`, shared with
  `library.playlist_track_sorts` (below). A build
  from before v2 reading a v2 value does not throw: it compares the list
  `sort` with criterion names, finds none and uses the default sort (the view
  is kept); saving there writes v1 again. Albums, genres, languages and
  playlists default to a grid, the rest to rows.
- `AlbumSummary`, `ArtistSummary`, `GenreSummary`, `LanguageSummary` (code
  null = unknown): value types the list queries return.
- `NaturalKey` / `naturalCompare`: digit runs by value (any length), then
  folded text, then the raw strings, so names sort "2" before "10". A key
  folds and splits a name once; lists sort ready keys, not names.
- `compareCodePoints`: code point order, as SQLite's BINARY collation. Lists
  ordered in Dart (artists, languages) use it so they agree with the SQL-ordered
  ones (albums, genres) for characters above U+FFFF.
- `languageNameOf(code)`: native, English and Vietnamese names for about 40
  ISO 639-3 codes (also `cmn`, the detector's Mandarin); null for others (the UI shows the code).
- `throttledQuery(db, tables, load, {interval})`: lists are reloaded through
  it, not drift's `.watch()` (which restarts per write and never emits during
  a scan). The first load runs on listen; a write only marks the result dirty;
  a running load is never cancelled and two never overlap; the next load
  starts after the previous ended, `max(interval, duration of that load)`
  later (`browseRefreshInterval` 1 s, `folderRefreshInterval` 3 s), capped at
  `maxRefreshWait` (5 s): the database runs on a background isolate (frames stay
  free) but it is one serial worker shared with the scanner's writes, so
  back-to-back whole-library reloads (albums: 200-600 ms on 20k tracks) of one
  query may use only about half of it (several lists reload on their own
  timers, so the total can be higher). A result equal to the previous one
  (`equals`, default `==`) is not emitted; an error resets that memory. Errors
  are emitted and later writes still load. Pause defers loading, cancel stops the timer and drops a late result.

## List queries

`lib/src/library/domain/browse/song_scope.dart`,
`lib/src/library/data/browse/{song_ids_query,scope_sql,album_artist_queries,genre_language_queries}.dart`,
`lib/src/library/state/browse/{song_list_providers,collection_providers,track_window,list_prefs_providers}.dart`.

- `SongScope` (value type): `all`, `album(AlbumKey)`, `artist(ArtistKey)`
  (any `track_artists` row), `composer(ArtistKey)` (any `track_composers` row;
  menus treat it as a plain list), `albumArtist(ArtistKey)` (a track of an
  album the artist owns: any visible track of the album has a
  `track_album_artists` row of the key), `genre(genreKey)` (any `track_genres` row:
  a track in two genres is in both), `language(code?)` (null = no
  language), `folder(sourceId, folderKey, direct:)` (a locator range from
  `folderLocatorRange`; `direct` = no further `/`, so `Live` never matches
  `Live Albums`). `addScope` in `scope_sql.dart` turns a scope into `WHERE`
  clauses on `tracks t`; every value is a bound variable. A folder scope, the
  folder tree input (`folderRows`) and the folders of a scope read local and WebDAV files
  with `rel_path <> ''`, `lib = 1` and `status = 'present'`; the folder tree
  uses `tracks_status`, a folder's songs the `(source_id, locator)` index. `scopeTables(db,
  scope)` names the child table a scope reads (`track_artists`, `track_genres`,
  `track_composers`, `track_album_artists`): every scoped query lists it in `readsFrom` and its
  provider watches it.
- `songIds(db, scope, sort, filter)`: ids of visible (`lib = 1`) tracks. Sort
  keys: title `title_sort`, artist `artist_search`, album `album_search`, year,
  date added, play count (`LEFT JOIN play_stats`, only for this criterion),
  duration, track number (`disc_no, track_no`, both flip when descending).
  Every nullable key sorts NULL last in both directions
  (`(col IS NULL), col`). Ties end with `title_sort, id`; only the main key
  flips when descending.
- Filter: tokens of `searchForm(input)`; each must occur (`instr`, so `%` and
  `_` are literal) in `title_search + char(31) + artist_search + char(31) +
  album_search`. `songCount(db, scope)` is the unfiltered count ("6 / 34").
- Aggregates, name order (stored `album_search` / `genre_search`; artists by
  `sortKeyOf(name)`, a memoized `sortForm`): `albumSummaries` (grouped by album
  artist key and title key; albums without an album tag are not listed;
  display artist = `album_display_artist`, else `album_artist`, else the first
  `track_artists` entry of the group's lowest track id; optional `scope`,
  `ownedBy`, `notOwnedBy`, `newestFirst`; owned = a visible track of the album
  has an owner row of the key, so a two-owner album is in `own` of both and
  never in "appears on"), `artistSummaries` (one row per
  `track_artists` key, or per `track_composers` / `track_album_artists` key
  with `role: ArtistRole.composer` / `albumArtist`; album count = distinct
  owned albums, photo = cover of the newest owned album that has one), `genreSummaries` (from `track_genres`, ordered by key; a track in
  several genres counts once in each; the list provider sorts by name),
  `languageSummaries` (null code =
  unknown).
- Providers: every stream goes through `throttledQuery`. `songIdsProvider`
  watches `tracks`, the scope's child table, and `play_stats` only when sorted by play
  count, so playback does not refresh other lists. `albumSummariesProvider`,
  `artistSummariesProvider`, `genreSummariesProvider`,
  `languageSummariesProvider` watch the tables their query reads. An emission
  equal to the previous one is dropped. `albumListProvider` and its siblings
  return the sorted, filtered `AsyncValue` for a `CollectionViewKey`; "Chưa
  rõ" is last in both directions and shown only without a filter. All family
  providers are `isAutoDispose`. One-shot readers (play buttons) call
  `songIds` directly. `browseRefreshIntervalProvider` and
  `folderRefreshIntervalProvider` let tests shorten the interval.
- `TrackWindow`: rows of a song list keyed by `TrackId`, pages of 100, at most
  1200 cached (LRU by id), at most 2 reads in flight. The list calls
  `viewport(first, last)` each build with the whole range it has built, cache
  extent included (not only the painted rows, or the first row of each new
  page paints as a placeholder); only the pages of that range are read,
  nearest the centre first, and a queued page that left the range is dropped.
  `rowAt(i)` is `ids[i]`'s row or null, never another index's row. After
  `setIds`, cached rows of ids still listed stay and are read again when in
  view; rows delivered by a read that began before the last `setIds` are also
  marked for a re-read. Ids with no row, and rows that cannot be played (`missing`, `hidden`; online rows count), are absent. A failed read is exposed
  as `error` and `isFailed(i)` (per page); it is read again by `invalidate()`
  (a revision tick or the Retry button) and when the failed page leaves the
  range and comes back, and cleared by `setIds`. `invalidate()` marks
  every cached row stale and re-reads the pages in view: the list calls it on
  each tick of `songRowsRevisionProvider`, a throttled counter over `tracks`
  and `track_artists` that is never deduplicated, because a cover or title
  can change while the id order stays the same and `songIdsProvider` then
  emits nothing.
- Settings: see "Settings keys".

## List sections

`lib/src/library/domain/browse/{list_sections,section_keys}.dart`,
`lib/src/library/data/browse/song_sections_query.dart`,
`lib/src/library/state/browse/{section_providers,song_list_providers}.dart`.
The "which group starts where" data a fast scroller needs; no UI and no text
(the labels are the UI's l10n).

- `SectionKey` (sealed, pure Dart): letter `A`-`Z`, `other` (`#`), `missing`
  (`?`), year, month, duration band, play band, count band (songs per
  artist / folder `100+ 50-99 10-49 2-9 1`; albums per artist `10+ 5-9 2-4 1 0`),
  disc. Band edges are one constant each in `list_sections.dart`. Value
  equality.
- **One place computes a key:** `section_keys.dart` (`letterSectionOf`,
  `keyOfBucket` for a song query bucket, `yearSectionOf`, `monthSectionOf`,
  `durationSectionOf`, `playsSectionOf`, `songCountSectionOf`,
  `albumCountSectionOf`, `discSectionOf` for in-memory items). A letter key
  always comes from the exact string the list compares by (`title_sort`,
  `sortKeyOf(name)`, `NaturalKey.folded`; for playlist entries the raw text
  through `naturalKeyOf`), so it uses the same `#` rule (`sectionRankOf`) as
  the order.
- `ListSections { runs, total }`, `SectionRun(key, firstIndex, count)`:
  runs tile `0..total` in row order. `fromBuckets` merges neighbours with the
  same key; a key that returns later keeps its own run (no assert; the bubble
  stays right). `ofItems(sorted, keyOf)` is one pass over a list that is
  already sorted. `ListSections.none` is for a hand-arranged order.
- **Song lists:** `songSectionsQuery` is a `GROUP BY` of the first criterion's
  bucket (`substr(sort text, 1, 1)`, year, minutes, `added_at / 900000`, play
  count, disc) with a count. It adds no per-row column to the id query. Its
  `WHERE` is `songListWhere` (the id query's own builder) and its
  `ORDER BY` is `songOrderTerm(criterion, desc, grouped: true)`, the id query's
  term over `MIN(column)`: groups follow the rows whatever the term is (also
  when the `#` rank is changed). `added_at` is bucketed in 15-minute blocks
  because history days are local-time Dart (`history_sql`) and every zone is a
  multiple of 15 minutes off UTC, so a block lies in one local month;
  `keyOfBucket(..., localMonthOf:)` maps a block to its month (tests inject
  zones).
- **Ids and groups in one transaction:** `songListData` reads `songIds` and
  `songSections` inside `db.transaction`, so `sections.total == ids.length`
  by construction and a scan write cannot fall between the two reads.
  `songListDataProvider` is the throttled stream (same tables and refresh
  interval as before); `songIdsProvider` keeps its name and type and is
  derived from it, re-emitting only when the ids change, so a page that wants
  both runs the id query once.
- **In-memory lists:** `albumSectionsProvider`, `artistSectionsProvider`,
  `genreSectionsProvider` derive from the sorted list providers (no query);
  `sectionsOfFlatFolders`, `sectionsOfSubfolders` (the folder page uses `sectionsOfLevelRows`, which keeps merged chains) and
  `sectionsOfPlaylistEntries` are plain functions of the list a page already
  holds (those lists live in `ui/`, where state cannot reach). The playlist
  one takes the entries as shown (sorted, filtered, missing ones included).
- Cost, 100k songs, `sections_bench_test.dart` (`SECTIONS_BENCH=1`, prints
  only): the group query costs about as much as the id query itself (a scan of
  the visible rows); `added_at` is the worst bucket when songs were added at
  many distinct 15-minute blocks.

### Fast scroller on the Library tabs and detail pages

`lib/src/library/ui/browse/{library_fast_scroll,section_labels,fast_scroll_wiring}.dart`,
`lib/src/library/ui/songs/song_fast_scroll_feed.dart`,
`lib/src/library/ui/detail/detail_songs.dart`,
`lib/src/library/ui/playlists/page/{playlist_songs_slivers,playlist_rows_sliver,playlist_shown_entries,playlist_type_ahead}.dart`,
`lib/src/library/state/browse/type_ahead_providers.dart`,
`lib/src/library/data/browse/song_type_ahead_query.dart`,
`lib/src/library/ui/folders/folder_sections.dart`.
Songs, Albums, Artists, Genres and Folders (list and grid, flat folder list,
tree level, an opened flat folder) wrap their scroll view in `KFastScroller`.
Languages, Playlists, History, the queue, search and Online do not (spec). The
album, artist, genre, language and playlist pages are covered too (below).

- **One wrapper:** `LibraryFastScroll` owns the `ScrollController` and one
  `KFastScrollTargetController` per list sliver (plain objects held by the
  state, nothing to dispose; only the `ScrollController` is disposed),
  hands both to the page's `builder`, and builds the `KFastScroller`: the
  semantic label, the jump sheet words (`fastScrollSheetTexts`: "Sorted by
  <first criterion> · N <unit>", count line per `LibraryUnit`), the type-ahead
  hint (`typeAheadTip` / `typeAheadWhat`), `typeAheadIgnored` (`M`, `[`, `]`
  belong to the audio shortcuts) and `typeAheadTipInset` (the selection panel
  inset, desktop only, same `selectionPanelInset` as `SelectionInsetSliver`).
  Ctrl+F stays Search; the shell is untouched. The state and the config
  live in `LibraryFastScrollModel` (controller, targets, memoized labels,
  `config(...)` -> `KFastScrollerConfig`): the tabs reach it through
  `LibraryFastScroll`, the detail pages hold one themselves, so the texts and
  the desktop inset are decided in one place.
- **Section labels in one place:** `section_labels.dart` turns every
  `SectionKey` into text and joins the `ListSections` of all targets into
  `KFastScrollSections` (runs of one label that touch merge, a label that
  comes back keeps its own cell). The wrapper memoizes the labelled result per
  identical `ListSections` list and locale, so a rebuild does not walk the
  groups again.
- **Rows:** list rows go through `fastScrollRowsSliver` (target +
  `KFastScrollRowFocus` per row), grids through `fastScrollGrid`
  (`KCollectionGrid.fastScrollTarget`); `SongSlivers` takes the target itself.
  The focus ring / flash of a grid covers the row band, as `KFastScroller`
  draws it (the mockup shows no grid-specific one). The default Material
  scrollbar is off inside `KFastScroller`.
- **Groups:** songs read `songListDataProvider` (ids and groups in one
  transaction). Albums, artists, genres use `*SectionsProvider`. Folders: the
  flat list and tree level are memoized next to their rows
  (`flatSectionsProvider`, `levelRowsProvider` = rows + groups, both
  autoDispose families keyed like `flatRowsProvider`); never computed in a
  build. A sort with no groups (hand-arranged order) gives `ListSections.none`
  and the scroller shows no bubble and opens no sheet.
- **Tree level:** `SongList(lead: SongListLead)` puts the sub-folder rows and
  the songs in one scroll view with two targets (sub-folders first); groups
  are the sub-folders' then the songs'; the sheet counts "items".
- **Type-ahead (desktop):** songs: `songTypeAheadProvider` runs
  `songTypeAhead` (first track whose sort column starts with the typed text,
  `LIMIT 1`, same filter and order as the list), the id becomes a row through
  `TrackWindow.indexOf` (map built once per id list). Collections:
  `collectionTypeAhead` scans the sorted in-memory list by
  `sortKeyOf(name)` (album sorted by artist: the artist; folders:
  `naturalKeyOf(name).folded`; playlist pages: see below). In a tree level a sub-folder name
  is tried before the songs, and the songs' row index is offset by the
  sub-folder count.
- **Detail pages:** a page that scrolls inside `KDetailLayout` hands it the
  config (`KDetailLayout.fastScroll`; null keeps today's layout, so history and
  online pages are unchanged). Narrow: the one scroll view is wrapped. Wide: only
  the right list column is, so the bar belongs to the list, not the hero column.
  `DetailSongsHost` (album, artist, genre, language) owns the model and a
  `SongFastScrollFeed`; its `builder` gets the config (the genre / language page
  has no layout widget and wraps its own `CustomScrollView` with
  `fastScroll.wrap` + `controller`). Album shelves before the songs are plain
  slivers, not targets. The artist page with no songs of its own disables the
  scroller.
- **Pinned bar:** the sticky list bar (`KStickyBarSliver`) is subtracted from a
  jump: whoever builds the bar sets `target.pinnedExtent` to its height
  (`DetailSongsHost`, `PlaylistSongsHost`), so the target row's top sits right
  under the bar, also when the jump starts at the top of the page and the bar is
  not yet pinned.
- **Discs:** an order by track number groups by disc (`Disc N`) only when the
  list has two groups or more (`withoutLoneDisc`): one disc or no disc tag at
  all gives no groups (the bar still drags, no bubble, no sheet). Other sorts
  have their usual groups of the page's scope, sort and filter.
- **Playlists:** groups come from `sectionsOfPlaylistEntries` over the shown
  rows (after the filter, missing rows as shown); `ShownEntries` computes them
  once next to the rows (its memo keeps them across rebuilds), never in a
  build. The playlist's own order has no groups. Edit mode sets
  `enabled: false` (no bar; the drag handles keep the edge); selecting songs
  keeps it. Type-ahead is a linear search of the shown rows by the folded text
  the sort uses (`playlistTypeAheadKey`: artist / album when sorted by them,
  else the title, also in the playlist's own order).

## Folder tree

`lib/src/library/domain/browse/folder_tree.dart`,
`lib/src/library/data/browse/folder_rows_query.dart`,
`lib/src/library/state/browse/folder_providers.dart`.

- Input: the visible files as `FolderRow` records `(sourceId, locator,
  coverKey)`. The locator field carries `rel_path` for display. `buildSourceTrees`
  accepts sealed `FolderRootSource` values. Local folders come first, followed by
  live WebDAV selections ordered by account and folder name. Removed accounts
  and Subsonic contribute no roots. Each cloud root uses the last display path
  segment or the account name and includes only its display path subtree.
  Identity is (sourceId, folderKey). Links retain the source uid and full key.
  Navigation and reveal choose the longest matching folder prefix at a slash
  boundary. Back from a root returns to the root list when several exist.
- `FolderNode`: `key` (the root starts at its folder key), `name`, `directSongs`, `deepSongs`,
  `subfolders`, `children` in `naturalCompare` order, `directCoverKey` (the
  cover of most direct files, ties to the smaller key), `coverKey` (direct,
  else the subfolder with most files that has one, ties to the first).
  Excluded folders are absent because their tracks are hidden.
- `compactChain(child)`: the child plus, while the last one has no files and
  exactly one subfolder, that subfolder (the row joins the names with ` › `
  and opens the last). The switch is `library.compact_folders`.
- `flatFolders(roots)`: every folder with direct files, root included, with
  its ancestor names (the music folder's name first).
- `folderTreesProvider` combines `musicFoldersProvider` with a throttled read
  of the rows (folder refresh interval, 3 s). From `folderIsolateThreshold`
  (5000) rows the tree is built with `Isolate.run`, decided on the row count.
  The provider is autoDispose, so nothing reloads once the page is gone, and
  a paused subscription does not reload either. It compares local folders by
  value so a mount cursor update alone keeps the stream. Source and remote
  folder writes refresh cloud selections with the tree.

## Detail data

`lib/src/library/data/browse/detail_queries.dart`,
`lib/src/library/domain/browse/detail_data.dart`,
`lib/src/library/state/browse/detail_providers.dart`.

- `artistAlbums(db, artist)` returns `ArtistAlbums`: `own` (album artist key =
  the artist, newest first, no year last) and `appears` (other album artists'
  albums with a track by the artist; the count is the whole album, as the
  mockup shows).
- `groupShelves(db, scope)` (genre or language): artists, most tracks first,
  and albums, newest first, counted inside the scope. The page shows a shelf
  from two items up and lists every item (the row builds cards lazily).
- `groupTotals(db, scope)`: tracks and duration. The artist
  page reads it too (`groupTotalsProvider(playScope)`) for its third line.
- The providers are throttled streams (`artistAlbumsProvider`,
  `groupShelvesProvider`, `groupTotalsProvider`), deduplicated.

## Track search and visibility lookup

Two read APIs in `library/domain/search/`, implemented in `library/data/search/` and exposed by `library/state/track_search_provider.dart` (`trackSearchProvider`, `trackLookupProvider`). Both return `TrackHit {id, title, artist, album, year}`, not `TrackSnapshot`, and both use `visibleTrackWhere` (`lib = 1`: present and not excluded, or an online song in the Library, and not duplicate-hidden; missing and hidden rows, and online songs outside the Library, never show).

- `TrackSearch.searchTracks(query, {offset, limit})` is the shared search backend (AI tools now, the search screen later). It matches `ftsPrefixQuery(searchForm(query))` against `track_search`, best `bm25(track_search, 10, 6, 4, 3, 1, 0.5)` first (title, artist, album, album artist, genre, composer: a composer-only match ranks last), ties by `title_sort` then id. The query is cut to its first 16 words and 200 characters (an AND of thousands of prefix terms would block the single connection). Accents, case and spacing are folded like the indexed columns (`dung` finds `Đừng`). Count and page are read in one transaction. `limit` is clamped to 1..50, a negative `offset` is 0, `total` counts all matches. A blank query or one with no word gives an empty result without touching SQL. FTS operators are plain text (quoted by `ftsPrefixQuery`).
- `TrackLookup.visibleOf(ids)` splits ids into `visible` (input order, each track once) and `absent` (hidden, missing, remote, dup-hidden or unknown ids, input order, once). Reads in chunks of 900 ids. Every tool, chip and variable that takes a track id goes through it before reaching a store or the player.

## Search history

Recent searches of the online search pages (plan U0a, 2026-11-28); built to be shared with the library search (05c) later, so it lives in `library/`, not in `online/`.

- **Where.** Pure rules `library/domain/search_history/search_history.dart` (`SearchHistory`, `maxSearchHistory`, `maxRecordedQueryRunes`); `library/state/search_history/search_history_provider.dart` (`searchHistorySetting`, `SearchHistoryNotifier`, `searchHistoryProvider`). It is one `Setting` on the settings store, key `library.searchHistory`, stored as a JSON list of strings, newest first. No table, no schema change.
- **Rules.** `record(q)` trims, puts the query first and drops an older entry equal after `foldDiacritics` (case and accents folded, runs of whitespace collapsed to one space: `Levitating` and `levitating` are one entry; the newest spelling wins). A blank query, or one over 500 code points (`maxRecordedQueryRunes`), is not kept (the same instance comes back, so the notifier writes nothing). At most 20 entries (`maxSearchHistory`); the oldest falls off.
- **Undo.** `remove(entry)` returns the new history and the index the entry had (-1 when absent); `restore(entry, index)` puts it back at that index (clamped), unless an equal entry exists by then, and keeps the 20 cap. The notifier's `remove` returns the index for the undo toast; `clear` empties it (the page asks first).
- **Decode.** `SearchHistory.decode` never throws: anything that is not a list of usable strings is dropped, so a damaged settings file cannot make the app log the queries it holds.
- **When a query is recorded.** When the user opens its results (`openResults` in `online/ui/search/`: tap on a suggestion or a recent search, Enter in the box), before the page opens and without waiting for the write; not while typing, and not for a query the results route would refuse. A failed write is logged by exception type only.
- **Privacy.** Queries are private: nothing in this feature logs a query, a suggestion or a result (controllers log error types and counts only). The history is shared by every source's search page, and is cleared only by the user (Xoá tất cả, with a confirm; a single entry by ×, with Hoàn tác).

## Menu data

`lib/src/library/data/browse/menu_queries.dart`,
`lib/src/library/domain/browse/menu_targets.dart`,
`lib/src/library/ui/menus/menu_loaders.dart`.

Loaded once by `menu_loaders.dart` with direct reads when a menu opens (no
provider), never live: a menu acts on what it showed.

- `trackLinks(db, id)`: album key and title (null without an album), track
  artists in tag order, the album artist when its stored key is not among
  theirs (name = display artist if any; empty otherwise), and the folder as a `FolderRef` (`sourceId`, `sourceUid`,
  `folderKey`, `name`, direct file count; the music folder itself is named
  after its source). Null for a gone or hidden track. An empty `rel_path`
  leaves both `TrackLinks.folder` and `SongDetails.folder` null. Folder actions
  are omitted and the remaining links stay available.
- `foldersOf(db, scope)`: the distinct folders holding the scope's tracks with
  how many sit directly in each, most first.
- `TrackLinks.filePath`: absolute path of the song's file (mount root + `rel_path`
  without a CUE `#n`; null without a local root), for "Show in file manager"
  on the song's own folder page. `data/track_path_sql.dart` holds the SQL
  (`trackDirSql`) and the path rule (`trackFilePath`) that `trackLinks` and the
  song details query share.
- `selectionDuration(db, ids)`: one chunked (500) read of `id, duration_ms`;
  returns the total and the ids that are not visible.

## Selection state

`lib/src/library/state/browse/selection_providers.dart`.

- `SelectionState`: ordered `ids`, a `Set` index (O(1) `contains`), `anchor`
  (last track toggled on), `expanded`. Never mutated.
- `librarySelectionProvider` (app lifetime): `toggle`, `addRange`,
  `selectRangeTo(order, to)` (Shift-range from the anchor), `selectAll` (20k
  ids in one change, no row loads), `remove`, `removeAll`, `reorder(from, to)`
  (`to` = index after removal), `clear`, `setExpanded` (opens only with a
  selection; removing the last track resets everything).
- `isSelectedProvider(id)` selects `set.contains(id)`, so a tile rebuilds only
  when its own answer flips; `hasSelectionProvider`.
- `activeTrackListProvider`: the ordered ids of the list on screen for "select
  all"; `clear(ids)` only clears when `ids` is still the registered list.
- `selectionSummaryProvider`: duration of the selection, computed 60 ms after
  the last change and again after a write to `tracks`, through `throttledQuery`
  like the other library readers (at most once per refresh interval, never
  sooner than the last read took, so a big selection backs off during a scan);
  ids that are no longer visible are removed from the selection.

## Context menus

`lib/src/library/ui/menus/`. One menu model per kind of item, one renderer for
both shells. The builders are pure functions of loaded data (no
`BuildContext`, no providers), so they are unit-tested without widgets.

| File | Role |
|---|---|
| `menu_origin.dart` | `MenuOrigin`: `list`, `album(key)`, `artist(key)`, `genre(key)`, `language(code)`, `folder(sourceId, key)`, `playlist(uid)`, `own`. `MenuOrigin.ofScope(scope)` gives the origin of the songs of a list. It travels page -> tile -> builder |
| `song_menu_header.dart` | `songMenuHeader`: the head of every song menu (library row, plugin row, online card). Local: "artists · album". Remote: artist (or "Không rõ nghệ sĩ") + note "<source> · m:ss", or "Plugin đã gỡ · <source>" (`libraryMenuPluginGone`) when the `pluginGone` parameter is set; the caller passes it from the source state (`remoteSourcesProvider`, `TrackSourceState.removed`), the name from `RemoteSources.nameOf` (kept after a removal; `TrackLinks.sourceName`, `sources.name`, only when the rows are not known). Remote is decided by `TrackAvailability.remote` |
| `menu_model.dart` | `MenuSpec` (header, groups, `advanced` groups, named `pages`, `queueIds`, `origin`), `MenuItemSpec` (id, icon, title, subtitle, `hint`, `action` or `page` or `chips`, `trailing`, `enabled`, `soon`, `danger`, `pro`), `MenuHeader` (`art`, `autoCovers`, `note`, `action`), `MenuEnv` (l10n, `canReveal`, folder paths, Trash wording); re-exports `menu_actions.dart` |
| `menu_actions.dart` | `MenuAction` (`go`, `favorite`, `exclude`, `copy`, `reveal`, `select`, `play`, `run`) and its cases |
| `link_rows.dart` | The "Go to ..." rules in one place (below) |
| `{song,album,artist,group,folder,selection}_menu.dart` | The builder of each kind (`group` = genre and language) |
| `menu_items.dart` | Shared rows: Play / Shuffle, add all to favorites, the dimmed rows, the "Lyrics source" row (`lyricsSourceRow`), the "Advanced" row |
| `song_lyrics_entry.dart` | The lyrics seam (below): `SongLyricsEntry` and `songLyricsEntryProvider` |

**Link rules** (`contextModalLinksPageFrom = 4`, `linkPageFrom`): no target ->
a dimmed row saying "No album" / "No artist"; one -> a plain row with the name
that goes there; several -> a count line with the names as chips, open while
fewer than four; four or more -> a sub-page (album, artist, genre and language
targets). A song's artists are always chips (folded from four) and its
"Go to album artist" appears only when the album artists are not all among the
song's. The folder row: none -> no row; one -> the folder's path and a trailing
"Show in file manager" button; several -> `N songs in M folders` opening a page
with an intro and one row per folder. An artist's albums list its own albums
first, then the ones it appears on, under two headings on the page.

**Origins**: a menu does not link back to the item's own page. A song on its
album page has no "Go to album"; on its folder's page "Show in file manager"
replaces "Go to folder". Artists are the exception (decision C45, old app
`93af918d`): "Go to artist" on a song or album shown on an artist's page keeps
every artist, that page's included. On an item's own page (`own`, the page's ⋮)
the self link, Play and Shuffle are left out.

**Lyrics seam** (`song_lyrics_entry.dart`): `library` cannot import `lyrics`, so
the song menu owns `SongLyricsEntry` (`label(db, container, id, l10n)`,
`open(context, id)`) and `songLyricsEntryProvider` (null by default).
`lyrics/ui/song_lyrics_entry_impl.dart` implements it and `lib/hilody.dart`
overrides the provider. `songMenuSpec` reads the entry once; the label does no
file I/O and holds no provider subscription (one database read of the song's
choice gives "Lyrics off", else the loader's memory cache gives the summary,
else no subtitle) and an error in it is logged and leaves the row without a
subtitle. The row opens "Lyrics for this song" for that song
(`followsPlaying: false`). Without an entry the row is a dimmed "coming soon" row
at the same place.

**Items per kind** follow mockup 04c. Rows not built yet are dimmed and inert
(see "Coming soon"). "Exclude from library" of a folder (not on a music
folder) is real, with undo. "Show in
file manager" is dimmed where `FileManager.canReveal` is false (Android).
`queueIds` are captured when the menu is built, so the footer buttons act on
what the menu showed.

### Opening and acting

- `open_menu.dart`: `openSongMenu`, `openAlbumMenu`, `openArtistMenu`,
  `openGenreMenu`, `openLanguageMenu`, `openFolderMenu`, `openSelectionMenu`,
  `openMenu` (any builder, same load guard; the playlist menu uses it). A song
  that left the library (`ItemGoneException` from `songMenuSpec`; albums,
  artists and playlists throw it too) is the toast `libraryNotFoundMessage`,
  not a failed load; this holds for every song menu (⋮, right click, Menu key,
  selection panel ⋮).
  `openSongMenu` also wires the song info: the header `›` (and Alt+Enter) calls
  `showSongInfo` over the menu, and the heart row follows
  `isFavoriteProvider` while the menu is open (a live `KMenuRow`, the menu stays
  open when it is pressed). Asked with `headerCloses` (the menu was opened from
  the info's ⋮) its `›` only closes the menu, and `beforeNavigate` closes the
  info before a "Go to" row pushes its page.
  Each loads its data once (`menu_loaders.dart`: direct one-shot reads), builds
  the spec, and `presentMenu` (`menu_presenter.dart`) shows it with
  `showKLayeredMenu` on the root navigator (sheet
  on the mobile shell, centred dialog on desktop). A second tap while one is
  loading opens nothing; a failed load is a toast. `viaKeyboard` (a tile's
  Menu key or Shift+F10, `KContextRegion.onOpen(null)`) focuses the first row at
  once; a pointer-opened menu shows no focus ring until an arrow key (Linux
  always reports the traditional highlight mode, so autofocus would draw one).
- `menu_renderer.dart` maps a `MenuSpec` to `KMenuPage`s (`menu_header.dart`
  draws the picture and names). `KMenuPage` has `groupTitles` (headings) and
  `onHeaderTap` (the song header is a button that opens the song info over the
  menu).
- Triggers: a ⋮ on every row and page (`LibraryMoreButton`, a thin wrapper of
  `KMoreButton`; grid cards have no ⋮, they give screen readers a "More
  options" custom action), right click / Menu / Shift+F10 (`KContextRegion`),
  and a long press on an album, artist, genre, language or folder card on the
  mobile shell. A long press on a song selects it instead. The page ⋮ opens
  the same centred dialog on desktop.
- `menu_action_runner.dart` holds the `ProviderContainer` and a context of the
  root navigator, so an action chosen after its tile scrolled away still runs
  and its toast still shows. Every call is awaited; a failure is logged and
  shown as a toast. Navigation is a push (Back returns to the page the menu
  was opened from); an optional `beforeNavigate` runs first on every `GoAction`
  so the host can close what covers the page (the song info route).
  Exclusion is immediate with a toast whose undo holds the `FolderExclusions`
  instance and the key, not the page.

### Song info

`lib/src/library/ui/info/`; data in `domain/info/` (`SongDetails`),
`data/info/song_details_query.dart`, `state/info/song_details_providers.dart`
(`songDetailsProvider(id)` live stream, `songInfoShowEmptyProvider`).

- `open_song_info.dart`: `openSongInfo(context, info, {origin, playlistGroup,
  favoriteRow})` (a swipe right on a `SongTile`, with the tile's own menu
  parameters) and `showSongInfo(..., menuBelow, viaKeyboard)` (the menu's `›`).
  Both use `showKOverlayPage` on the root navigator. Below 600 dp, close the full-screen page with ⌄ or pull down
  on the header or past the top of the list. From 600 dp it fades in as a centred box up to 620 dp wide.
  The same route switches layout on resize. While it is active a second call opens nothing. Straight-open
  headers have a ⋮ that opens the song menu over the info with the same
  parameters; with the menu below there is no ⋮ and closing returns to the
  menu. A link closes the route with `SongInfoResult.open(location)`; the
  opener then removes the menu below (if any) and runs `GoAction` through a
  `MenuActionRunner` (a push; a link to the page already open only closes), so
  Back returns to the page the user came from.
- `song_info_groups.dart` (pure): `buildSongInfoGroups(l10n, details, now,
  {showEmpty, canReveal, desktop})` gives `InfoGroupSpec`s of `InfoRowSpec`s
  (`song_info_spec.dart`); rows in `song_info_tag_rows.dart` and
  `song_info_other_rows.dart`. Empty fields hide unless the eye is on;
  `songInfoEmptyCount` is the eye's badge (it leaves out the soon rows, the
  Description and the Codec). The Codec row shows only when its family differs
  from the format's (`codecDiffersFromFormat`, a table in `song_info_formats.dart`).
  The release date is the full date only when its year equals `tracks.year`.
  `SongDetails.artistText` is `tracks.artist`, read only when the song has no
  `track_artists` rows (an online song has none: the artists that have an id
  are in `track_details.extra_tags` under `online`); the hero and the Artist row show it as plain text then. It is part of
  the hand-written equality, or an open page would not follow a change.
- Online songs: `SongDetails.remote` (`RemoteTrackInfo?`: plugin install id,
  `sources.account`, locator, the stored cover and web links; from `s.root`,
  `s.account`, `s.kind`; null for a local song) is in the equality too. The
  online facts come through the port `ui/menus/online_song_entry.dart`
  (`OnlineSongEntry`, `onlineSongEntryProvider`, default null): for an
  `OnlineSongKey` (id, `remote`, artist text, album name) the family
  `onlineSongLinksProvider` gives `OnlineSongLinks`: the artist text as ordered
  pieces `{text, place?}`, the album `{name, place?}` and the usable web link
  or null; `OnlinePlace` is the router location plus the name the opened page
  gets. It is a watched provider, never a one-time read: a page watches it, so
  plugin removal, lock, update, reinstall and changed ids reach it. Without the
  port the texts are plain and there is no link. `library` does not import
  `online`; the implementation is in the online module.
- `song_info_view.dart` draws the states (loading bars, gone message, read
  error, groups) with `KInfoGroup` / `KInfoRow` / `KTextLink`; `song_info_rows.dart`
  and `song_info_path_row.dart` map a row spec to a `KInfoRow`;
  `song_info_hero.dart`, `song_info_notice.dart` (removed plugin of an online
  song > missing file > tag read error > few tags, at most one),
  `song_info_actions.dart` (eye and ⋮).
- Online songs in the view (`details.remote != null`; a local song is
  untouched). `_watchOnline` watches `remoteSourcesProvider` (state, name,
  `returnsOnReinstall`) and `onlineSongLinksProvider` and hands a
  `SongInfoOnline` to the spec builders (`song_info_source_specs.dart`):
  - Artist: pieces in order (`InfoRowKind.pieces`): a stretch with a place is
    a `KTextLink`, the text between stays plain in the same line; nothing
    linked is one plain, copyable text. Album: a link to the plugin's page or
    plain text, never a library album page. The hero line stays text.
  - A link carries an optional `extra` (the name) through `InfoLink`,
    `SongInfoResult.open`, `GoAction` and `openLibraryPage` (a push); library
    pages pass none. Closing the info and the menu first is unchanged.
  - The group Source replaces File: Plugin (`KSourceAvatar` 20 +
    `pluginIconProvider`, the name links to `pluginPageLocation`; removed: grey
    tile, plain name, "Plugin removed" in `error`), Link (only with a usable
    `webLink`: wrapping text, copy and "Open on {plugin}" through
    `linkOpenerProvider`, laid out like the path row by `songInfoButtonRow`;
    works for a removed plugin), Track ID (`locator`), Added.
  - Audio has no bit depth and no ReplayGain row for a stream, also with the
    eye on (they are not counted as empty fields either).
  - The notice for a removed plugin ("Plugin X removed", what stays, and the
    reinstall sentence only when `returnsOnReinstall`) beats the few-tags
    notice. A locked source has no text here: `trackBlockOf` stays the one
    place for that.
  - Nothing here autofocuses: only the keyboard-opened page focuses its first
    header button (`viaKeyboard`), so a mouse or touch open shows no ring.
- `ExtensionRegistry.songDetailSections` (`SongDetailSection {id, order,
  build(context, trackId)}`): drawn right after the Tags group; empty until the
  lyrics module registers its section.

## Multi-select

`lib/src/library/ui/selection/`. The selection lives in
`librarySelectionProvider` (see Selection state), so it follows the user
between screens. The queue's rows join it too (`QueueRowSelection`, see the
playback doc's Queue UI): selecting a queue row adds its track, every queued
occurrence of a selected track shows selected, and the same panel acts on it.
A Shift range in the queue runs over queue positions: the anchor is the queue
entry last picked there (`QueueSelection`, `screens/now_playing/state/`), not
the `TrackId` anchor of this provider, because a track can be queued twice.

- Enter: a long press on a song (mobile, with a light tick), Ctrl / ⌘ click or
  Shift click (desktop; Shift extends from the last clicked row in the order on
  screen), Ctrl+A, or "Select" in a song's menu. While a selection exists a tap
  on any `SongTile` toggles it instead of playing. A selected tile is tinted
  `KRowColors.selected` (light `secondaryFixedDim`, dark secondary tone 40;
  pickers keep `secondaryContainer`) with a check over its cover; a selected
  row that is also playing keeps the playing gradient and gets the check. While
  a selection exists the playing song shows no bars, selected or not (see
  `TrackRowCover` below); its playing background stays.
- Ctrl+A (`SelectAllShortcut`): a global key handler registered by the song
  list that is on screen, so it works right after a click on the sidebar. It
  adds the songs of `activeTrackListProvider` to the selection (it does not
  replace what other screens contributed) and stays quiet while a dialog,
  sheet or page covers the app or a text field has focus.
- `LibrarySelectionBar` (const, in both shells' slot) shows `SelectionPanel`
  when something is selected. The panel is a `KSelectionPanel`: clear, `N songs`
  (and the length when open), play all (replaces the queue with the selection
  in panel order; the selection stays), edit (dimmed), add to playlist (opens
  the picker for the selection ids in panel order, no source label; the
  selection stays), the selection's menu, "select all songs of this screen"
  (off without a list), and open / collapse. Open, it lists the selected songs in play order with a drag
  handle, a ♥ and the song's menu; that list is a `ReorderableListView.builder`
  over a `TrackWindow` that exists only while the panel is open, so a selection
  of thousands loads only the rows in view: the range is reported from the
  scroll position (fixed row height, two spare rows each side) as well as from
  the first build, since a scroll does not rebuild the state. The length is the chunked read of
  `selectionSummaryProvider`, also what drops tracks that vanished.
  Rows of the open panel are wrapped in `KSwipeActions.remove` (label
  "Deselect"): letting go after 70 % of the width plays the slide-out
  (`KMotion.fast`), then calls `LibrarySelection.remove(id)`. There is no toast
  and no undo, the drag reveals no icon (an icon halfway would read as already
  removed), the row fades like the queue's (1.0 to 0.3 at 70 %, then to 0 as it slides out), and a drag on the
  handle still wins over the swipe.
- Back and Esc (`SelectionBackScope`): they collapse the panel and never clear
  the selection (only the panel's ✕ does). Back is a `BackButtonListener`: the
  root dispatcher asks listeners before the router pops a sheet or dialog, so
  it answers only when the panel is open and its route is the current one
  (`ModalRoute.isCurrent`), else the modal closes first. Esc is a key handler
  with the same two conditions that also yields to a focused text field.
  Because the listener sits at the root, an open panel collapses before a page
  filter field or a folder level takes Back.
- Mounts of the bar: both shells' slot, and the mobile queue sheet (floating
  over the end of its list above the footer, so the panel is reachable there; Back
  collapses it first). On the desktop the shell's panel sits in the region that
  Now Playing covers, so it is hidden while Now Playing is open and the queue pane has none;
  it returns when Now Playing closes.
- Desktop slot: the shell puts the bar in a `Center` over the page, so the
  empty slot and the space beside the 440 wide panel pass clicks to the page.
  `SelectionInsetSliver` ends every library scroll view (lists, folders,
  see-all grids, the songs of detail pages) with room as high as the panel
  (`KSelectionPanel.heightFor`, which includes the cap at half the window), so
  the last row scrolls clear of it while the page keeps its full height and the
  rows beside the panel stay reachable. On the mobile shell the panel sits in
  the bottom bar, docked (`LibrarySelectionBar(docked: true)`), and pushes the page up by itself.

## Navigation and routes

`lib/src/library/ui/library_browse_registration.dart`,
`lib/src/library/ui/browse/{library_routes,library_navigation}.dart`.

| Item | Order | Notes |
|---|---|---|
| Library | 105 (mobile 20) | Tab, route `/library`; `sidebar: false` (the six lists replace it in the desktop sidebar) |
| Songs to Folders | 110-160 | Children of `library` (`parentId`, `mobileTab: false`), paths `LibraryLocations.list(tab)`; always all six in the sidebar, in default order (the tab setting steers the mobile sub-tabs only) |
| Playlists | 210 (mobile 30) | Tab, route `/playlists`; registered in `library/ui/playlist_common/playlist_registration.dart` (see "Playlists") |
| Favorites | 220 | Child of `playlists` (`parentId`, `mobileTab: false`), path `/playlists/favorites` |
| Queue | 230 | Child of `playlists` (`parentId`, `mobileTab: false`), path `/playlists/queues`, live; registered by `registerPlaylists` through `savedQueuesNavItem()` (see "Saved queues (pages)"). Its id `queue` is the one the hub tile looks up |
| History | 240 | Child of `playlists` (`parentId`, `mobileTab: false`), path `/playlists/history`, live; registered in `library/ui/history/history_registration.dart` (see "History") |
| Most played | 250 | Same parent and registration file, path `/playlists/most-played`, live (see "Most played") |

- `libraryRoute()` is `/library` with six sibling list routes under it
  (`songs` ... `folders`, `NoTransitionPage`, `state.pageKey`). The parent has
  no page: its redirect returns the last visited visible list (or the first
  visible one) **only when `state.uri.path == '/library'`**. go_router runs the
  redirect of every route in a matched chain, parents included, so an unguarded
  redirect would rewrite every `/library/...` location. It reads Riverpod with
  `ProviderScope.containerOf(context, listen: false)`. The detail routes are
  nested under it too (relative paths, `KDetailPage`). The Library nav item
  declares `isRootPath` (the six lists); Android Back is ended by `MobileShell`
  for every tab (list root to Home, a detail opened with `go` to the last list,
  Home exits), not by the route shape.
- `openLibraryPage(context, location)` is `context.push`: every open of a
  detail, see-all or folder page from another page uses it, so Back steps one
  page at a time. Switching list (sub-tab tap, swipe, sidebar) is `go`; folder
  levels are `replace` (see Folders tab).
- `lastLibraryTabProvider` (memory) holds the list shown last;
  `subTabOffsetProvider` the scroll offset of the mobile sub-tab row.

### List page frame

`LibraryListScaffold(tab, child)` is the frame of a list page. `PageHeader`
without `onBack` (a root page, so the shell's `PageHeaderScope` slots show);
the title is "Library" on the mobile shell and the list name on desktop. The
mobile shell adds `KSubTabBar` (the visible tabs from `libraryTabsProvider`;
a disabled tab's route still works, with no tab selected) and a horizontal
drag of more than 60 px moves to the next or previous visible tab. Only the
body slides in (from the side the new tab lies on, by the index change from
the last visited tab); the header and tab row do not move and the tab row
keeps its offset. Each tab has an icon (`libraryTabIcon`); only the selected
tab shows its label, under one underline that slides to the new tab over
`KMotion.normal` (instant with reduced motion); the other tabs keep their name
as tooltip and semantics label (`KIconTabRow`). `ScanBanner` shows under the tabs while a scan runs:
`listing` "Scanning…", `tags` "Scanning · done / total songs" with a
determinate bar (count only when the total is 0), `covers` "Fetching covers ·
done / total". A library with no visible track (and no scan running) shows
`LibraryEmptyState` in place of the body; its "Choose music folders" button
opens Settings › Library at the music folders (see "Settings › Library and
links").

`LibraryListFrame(list, filterHint, builder)` adds the list bar
(`KListSortFilterBar`: the page's left group, the sort chip, the filter
toggle) and the filter field. The builder gets `LibraryListInput` (remembered
sort and view, filter text, whether the field is open) and returns the left
group and the body. The sort chip opens `showKSortPopover` (a dropdown centred
under the chip, clamped to the screen: "Nâng cao…" first, then the criteria; no direction row). Picking
a criterion applies `SortOrder.pick` (the direction of the first criterion is
kept) and closes it; "Nâng cao…" closes it and opens `showKSortDialog`. The bar
also has "Đảo thứ tự" (`SortOrder.reversed`). Every change is stored in
`libraryListViewsProvider`, so list pages remember sort and direction. The
dialog applies each change at once; the library keeps the route it pushed
(`onRoute`) so it can close exactly that route when the list goes away. Detail
pages (album, artist, genre, language, folder) keep the sort for the session
only (`DetailSortOverrides`, a `SortOrder` per page); "Đặt lại" there removes
the page's override, so the page falls back to the kind's remembered sort. A
sort with `playCount` anywhere in it also reads and watches `play_stats`
(`readsFrom` of the song-ids query, and the provider's table watch), so each
counted play reloads the list. The filter text is the page's own state and is
never stored; closing the field clears it. The
text reaches the list query 250 ms after the last keystroke (`FilterDebouncer`,
also on the detail pages); emptying or closing the field applies at once. On
the mobile shell Back closes the field first.

`play_actions.dart`: `playFrom`, `playAll`, `shuffleAll` (shuffle with a random
start) and `playScope` (reads the ids of a scope with a direct
`songIds` call through `scopeIdsReaderProvider`, then plays; for a ▶ on a tile
that does not hold its ids). A newer library play request wins: a read that
finishes after one started later is dropped. The container, commands and root
context are taken before the read, so the play still happens, or the failure
toast shows, when the tile left the tree meanwhile.
Every call is awaited; a failure is logged and shows a snack bar.

**Play request numbers.** `PlayRequests`, `playRequestsProvider` and `playIds`
live in `library/state/play/play_requests.dart` (re-exported by
`play_actions.dart`).

**Every way to replace the queue from the library, online search and the AI chat takes a play request number with `PlayRequests.begin()` in the synchronous part of the action that starts it (a tap or menu handler, the AI tool's play call), before its first await. After any await it calls `playTracks` only in the same synchronous step as an `isNewest(request)` check; a request that is no longer the newest drops silently. A path whose "nothing to play" is known before any await takes no number.**

**One exception — the selection panel** takes its number after its local duration read, as today (`selection_panel.dart` → `playAll` → `_run`): a play started during that read is replaced by the selection's play, and a panel closed during the read takes no number (an older pending ▶ still plays). Accepted: the read is local and short.

History and Most played take the number in `HistoryActions`. A superseded
`playAllHistory` returns `true` (nothing to tell the user); `false` still means
"could not play".

### Page layers: filter, edit mode; Back and Esc order

A page layer is something a page opens over itself that one Back or one Esc
closes before the page is left: the filter field and the playlist page's edit
mode. Two classes own it, both in `ui/browse/`.

- `ListFilter` (`list_filter.dart`) is the filter's state: open flag, field
  controller, the debounced `text` the rows use (250 ms, `FilterDebouncer`;
  emptying or closing applies at once), `toggle`, `close`, `closeWhenEmpty`
  (the list under it emptied: the filter goes after the frame), `save` /
  `restore` (edit mode puts the filter back). Never stored. `LibraryListFrame`
  (Songs, Albums, Artists, Genres, Languages, Folders), `DetailSongsHost`
  (album, artist, genre, language pages), the playlist page and the Playlists
  list each own one (created with the state object, disposed in `dispose`, the
  listener added in `initState`), with their own `FocusNode`. History keeps
  its own query logic (180 ms, the scroll anchor it restores) and only plugs
  into the scope.
- `PageLayerScope` (`page_layer_scope.dart`) is the Back and Esc owner of a
  page. Inputs: `active` (a layer is open), `closeTop` (closes the outermost
  layer, true when it closed one), the page's `focusNode`, an optional
  `outerMenu` (the FAB menu) and an opt-in `backListener`.

Order, outermost first: a root modal (dialog, sheet, anchored menu), the
expanded selection panel, the FAB menu, the page layers (edit mode, then the
filter), then the page or the shell.

1. A layer is open: one Back or Esc closes the outermost one and the page
   stays. None is open: the key goes on to what handled it before (page pop,
   the desktop shell's history back, Home on mobile).
2. A root modal takes Back and Esc first; the scope ignores keys while one is
   open. The expanded selection panel takes Back before any page layer, as long
   as its listener is newer than the shell's (a known gap in the shell's Back
   listener: a shell rebuild can reorder them).
3. The panel and the FAB menu close themselves on Esc through global handlers
   in the same dispatch. An Esc that just closed one of them is swallowed (no
   layer closed, no history back): the scope remembers the close for the rest of
   the synchronous dispatch only.
4. A text field with focus owns Esc; `KFilterField` then closes itself.
5. While a layer is open the scope keeps focus inside the page (it takes focus
   after the frame when focus fell to nothing), so the desktop shell, which
   maps Esc to history back unless the focus tree handles it, sees the key as
   handled below. The scope's node skips traversal: Tab order does not change.
6. A page covered by a pushed page or hidden behind another tab never answers.
   Back: route-current and `TickerMode` checks. Esc: the page never takes focus
   while covered or hidden (the same checks in the focus retake), and the key
   handler only sees keys while focus is inside the page.
7. A layer that is not on screen is not a layer: `DetailSongsHost` passes
   `active: filter.open && hasSongs` and closes the filter when the songs part
   goes away.
8. `FolderBackGuard` keeps receiving `filterOpen`: climbing a Folders level
   happens only when no layer is open.

Back on the mobile shell reaches the page through the branch navigator's
`PopScope` (the scope has one), because the shell pops the branch before it
acts. Flutter asks `BackButtonListener`s newest first (a listener moves back
to the front when its callback changes), so a page listener would answer
before the selection panel's; only the Playlists list, whose own listener
existed before the shell's pop, passes `backListener: true`, and that listener
yields while the panel is expanded, a root modal is open, or the page is
covered or hidden.

## Songs list

`lib/src/library/ui/songs/{song_tile,song_list,songs_page}.dart`.

- `SongTile(info, index, ids, playContext, {showNumber, numberMax, showAlbum, rank})` on `KMediaCard`:
  cover (`TrackCover`, seed album key else title), title, artists joined with
  ", " (else the artist tag, else "Unknown artist": `trackArtistLine(info,
  unknown:)`, the same line 2 in `SongGridCard`, `SelectedSongRow`, `QueueRow`
  and the AI chat track row, so line 2 is never empty), `album • year`
  (`showAlbum: false` leaves line 3 empty, as on album pages; a missing row's
  status and `detailLine` still win), duration `m:ss` over the heart.
  The ♥ and ⋮ are `KIconButton`s (small icon, padding 8, so 36 dp boxes, no
  48 dp minimum); the duration sits 2 dp above the ♥ glyph and the pair is
  centred in the row. The gaps beside the right column, ▶ and ⋮ take a tap
  without acting (a near miss does not play the row). The ♥'s row band across
  the whole right column, including the few dp where its box overlaps the
  lower edge of the duration, belongs to the ♥; a tap on the duration text
  above that band is a tap on the row. The row's end padding right of the ⋮ belongs to the ⋮
  (`KEndHitExtension`), within the ⋮'s own band.
  `SongFavoriteButton` ignores a press while its favourite write runs, and
  shows a failure through the `ScaffoldMessenger` captured before the write
  (its screen-reader label is `libraryFavoriteLabel`). That write is the
  `FavoriteToggle` mixin (`library/ui/favorite_toggle.dart`), shared with the
  Now Playing `FavoriteButton`: one write per button at a time (a write
  of the previous track cannot free the next one), failure logged and shown
  as `libraryFavoriteFailed`.
  Tap = `playTracks(ids, startIndex: index)`. The whole row (inside its
  `KContextRegion`) is a `KSwipeActions.capped`: swipe left = "Play next"
  (`MenuActionRunner.playNext([id])`, same call and toast as the menu footer),
  swipe right = `openSongInfo`; both stay on while a selection is active. The moving row fades from 1.0 to 0.5 at
  the trigger (flat beyond) and is exactly 1.0 again at rest. The
  song list keys every row by track id, so a row that now holds another song
  starts over and a swipe begun on the old song never acts on the new one. A
  drag that starts on a song row belongs to the row (the sub-tab swipe of
  `LibraryListScaffold` is a plain horizontal drag behind it); a drag anywhere
  else (list bar, empty area) still changes the sub-tab. Every row has the neutral
  `KRowColors.fill`; the playing row is the `KRowColors.playingGradient`
  (`primaryContainer` to `tertiaryContainer`) with the equalizer over the cover. With `showNumber`
  (album pages) the number is the card's, not the tile's: `SongTile` passes
  `position: rank ?? (showNumber ? info.trackNo ?? 0 : null)` (0, not null, for
  a track without a number: the row still counts as numbered, so in column
  style it gets an empty number column and no cover; null would bring the
  cover back), `ranked`,
  `positionMax: numberMax` and `paused` (watched only while the row is
  current) to `KMediaCard`, which draws the badge on the cover or the column
  before the text by `KRowNumberStyleScope`, hides it on selected rows (a
  missing row keeps a rank, loses a track number) and shows the equalizer or
  the play glyph in the column on the playing row. `numberMax` is the
  list's largest number so every row's column has one width: the album page
  passes `AlbumSummary.maxTrackNo` (`MAX(track_no)` in the existing album
  summaries query, null when no track has a number), Most played the last
  entry's rank (ranks survive filtering, so the length is not the maximum).
  `SongRowPlaceholder(numbered, numberMax)` keeps the same slot while loading.
  The cover of every track row is `TrackRowCover` (`playback/ui/track_row_cover.dart`):
  `SongTileCover`, `SongGridCard` and `QueueRow` pass the picture, `current`
  and the real `selecting` / `selected`; the cover alone decides that the bars
  show only when `current && !selecting && !selected`, so no call site adds its
  own `!selected`. The playing mark is `hilody_ui`'s `KPlayingOverlay` (white
  bars over the 45 % scrim), also in the queue. The
  selection panel's `SelectedSongRow` puts the drag handle in
  `accessory` (the same `KDragHandle` as the queue row: 40 dp with a grab
  cursor on desktop, 48 dp on mobile, a tap swallowed) and ⋮ in `trailing`. The tile
  watches only `isCurrentTrackProvider(id)`, `isSelectedProvider(id)` and
  `isFavoriteProvider(id)` (all `select`); the
  equalizer widget alone watches play / pause. No per-row stream provider.
- `SongList(scope, sort, filter, playContext, {showNumber, leadingSlivers})`
  is a `CustomScrollView` with a `SliverFixedExtentList`. `songIdsProvider`
  gives the ids; a `TrackWindow` reads the rows. The list tells the window the
  range it has **built** (`didFinishLayout`, cache extent included), calls
  `setIds` on every ids emission and `invalidate` on every
  `songRowsRevisionProvider` tick (a cover or title changed, the order did
  not). A page not read yet is a same-size placeholder row with a cover block (`SongRowPlaceholder`, shared
  with the selection panel); a page that failed shows "Could not load" with
  Retry in the place of its rows (`SongRowFailed`, which uses the same row fill), and Retry reads again at
  once. The tap handler
  passes `window.ids`, so `ids[index]` is the painted row. `trackRowLoaderProvider`
  is the window's loader (tests override it).
- Select-all target: while its page is the current route and not offstage
  (`ModalRoute.isCurrentOf` and `TickerMode`), the list registers its ids in
  `activeTrackListProvider`; it clears them when the page goes under another
  one or is disposed. A notifier that is already disposed ignores `set` and
  `clear`.
- Songs page: left group is play all and shuffle (36 dp icon discs on both
  shells; the list bar has the sort chip, the view switch where the list has
  two layouts, and the filter toggle, all small icon buttons) and the count (`36 songs`, `6 / 34 songs` while
  filtering). The context is `PlayContext(songs, label)`.

## Collection lists

`lib/src/library/ui/collections/`.

- Albums and Artists: a grid (`KCollectionGrid` of `KGridCard`; albums 150 /
  160 px minimum, artists 100 / 160) or rows (`AlbumTile`, `ArtistTile` on
  `KMediaCard`, ▶ always on mobile and on hover or focus on desktop). The view
  switch (`LibraryViewToggle`: one icon on mobile, a double button on desktop)
  is stored per list. Albums, genres and languages open as a grid, every other list as
  rows, on both shells. Tiles get their summary by value and watch nothing.
  Line 2 of an album is `albumByLine` (`artist • year`), "Unknown artist" when it has neither.
- Album ▶ plays the album in track order (`playScope` with the `albumTracks`
  default sort), artist ▶ plays every song of the artist (`detailSongs`
  default); both with the album / artist `PlayContext`.
- Genre, language and folder rows have the same ▶. One helper per kind is
  shared by the detail page's Play, the menu's Play and the row:
  `genrePlayContext` / `languagePlayContext` / `playGenre` / `playLanguage`
  (`ui/browse/group_play.dart`; the songs come in the sort of the group's
  page, `detailSortProvider` of `genreDetailItem` / `languageDetailItem`, for
  the row ▶ and the menu Play alike; the "unknown" language is ref `_unknown`
  everywhere) and `folderPlayContext` /
  `folderPlayScope` / `playFolder` (`ui/folders/folder_play.dart`; tree rows
  take the subfolders too, flat rows their own songs; always in title order,
  the one sort of every folder page; a merged chain plays under the name of
  its last folder, like the page's Play). A music-folder row
  with no songs keeps its ▶ but dimmed (`KMediaCard.actionEnabled`).
- Artist photo: the `coverKey` of `ArtistSummary` (the cover of the newest own
  album that has one), a round `TrackCover`, else a letter placeholder seeded
  by the name.
- Genres: grid of `KColorTile` (150 / 200 px minimum; height 88 times the text
  scale) or rows (`GenreTile` on `KMediaCard`: coloured icon block, name,
  song count, ▶, ⋮). Opens as a grid; the view switch is stored per list: one
  small icon button between the sort chip and the filter toggle (it shows the
  layout it switches to), the same on both shells. The ▶ of a collection row is
  a plain small icon, no disc.
- Languages: grid of `KColorTile` (same sizes and view switch as Genres, seed
  `languageColorSeed`, shared with the row's icon block) or `LanguageTile`
  (`KMediaCard`, ▶) per language with `languages`
  (`help` for "unknown", always last), `N songs`, and the note above the list.
  Nothing on a row or tile says a language was detected. `languageDisplayName`: the native
  name, plus the name in the app language when it differs; an unknown code
  shows as the code.
- Loading: in list view `collectionBody` shows skeleton rows
  (`KMediaCardSkeletonList` in hilody_ui: `KMediaCard(loading: true)`, as
  many as fill the height left below the optional header (measured),
  `ceil(height / extentOf)`; round cover for artists) until the first
  answer. When the provider already has a value (cached, or a newer answer
  loading: refresh or reload, kept by `mapKeepingValue` in the derived list
  providers) the rows draw at once, no skeleton
  frame. The Languages note is drawn above the skeleton rows too, so rows do
  not jump. The grid shows nothing
  until data arrives. Errors, also after data, show the "Could not load the list" message.
- A tap on an item is `openLibraryPage` to the album, artist, genre or
  language location. A long press (mobile shell) opens the item's menu (see
  "Context menus"), not multi-select.
- Counts: `34 albums`, or `6 / 34 albums` while filtering (the total is the
  unfiltered summary count).

## Detail pages

`lib/src/library/ui/detail/{album_page,artist_page,group_page,see_all_page,detail_header,detail_songs}.dart`,
routes in `ui/browse/library_routes.dart`.

- Routes are flat siblings of the six list routes (a nested route would stack
  its parent page under it): `albums/:album`, `artists/:artist`,
  `artists/:artist/{albums,appears}`, `genres/:genre`,
  `genres/:genre/{artists,albums}`, `languages/:language` (`_unknown` = songs
  without a language) and `languages/:language/{artists,albums}`. They match
  `LibraryLocations` exactly, so Now Playing and the queue menus open the same
  pages. An id that does not decode, or an item no visible track has, shows
  "Not found" with a back button. Every open from a page is `openLibraryPage`
  (push): Back returns one page at a time. A page that was the first of the
  stack (a link from outside) goes back to its list.
- `DetailFrame(title, titleInContent: true)`: `PageHeader(title, titleInContent,
  onBack)` and the page, inside a `KDetailTitleHost` (itself inside the tint).
  The page shows its name once, in its content (`KDetailHero`, `KColorBanner`,
  `KGridHeading`, each a header for screen readers); the header is empty
  until that name is scrolled out of sight, then shows it. `DetailNotFound`
  passes `titleInContent: false` ("Not found" stays in the header);
  `DetailPending` has an empty title. No ⋮ in the header. `DetailActions`: Play (filled), shuffle (tonal), ⋮ (the page's own menu: a sheet on the mobile shell, a centred dialog on desktop). Play and shuffle take every song of the
  page in the page's current sort, ignoring its filter; the context carries the
  encoded key and the name.
- `DetailSongsHost(list, scope, ...)` owns the page's filter and builds the
  song slivers: a `KStickyBarSliver` list bar (`N songs · length`, or `6 / 34
  songs` while filtering; sort chip through `openListSort`; filter toggle), the
  filter field and `SongSlivers` (the rows of `SongList` as one sliver, same
  `TrackWindow` built-range rule). The sort starts at the remembered default
  of the page kind (`albumTracks`, `detailSongs`); a sort chosen on a page is
  kept for the session for that page only (`detailSortProvider`, keyed by kind
  and item id; not persisted). The host stays in the tree when an artist has no
  songs yet (`hasSongs: false` only drops the songs part), so a first song
  arriving keeps the filter and scroll. The sort popover is
  `openListSort` (`ui/browse/list_sort_popover.dart`). Back and Esc close the
  filter first (see "Page layers").
- Album: `KDetailLayout` (wide from 840 px of page width) with `KDetailHero`:
  cover, the name, line two (`KDetailLine`: the album artist as a link to the
  artist page, ` · year`; the year alone when there is no artist; plain text
  when the album has no artist key), line three `N songs · length` (the sticky
  list bar under it repeats the count on purpose) and the buttons. The page is tinted (see "Detail page tint"). Rows are
  `SongTile(showNumber: true, numberMax: album.maxTrackNo, showAlbum: false)`
  (line 3 empty: every row is that album); no disc headers and no "other
  albums".
- Artist: round photo (not faded; the page is tinted like an album), the name,
  line two `N albums` (own; else `Appears on N albums`; left out when neither),
  line three `N songs · length` (from `groupTotalsProvider(playScope)`, the
  same songs Play plays; left out until known or when empty), blocks Albums (newest
  first) and Appears on (`KShelfBlock`, collapsible), then the songs. A shelf with no item and the songs
  part of an artist with no `track_artists` row are left out. Play and shuffle
  of such an album-artist-only page play `SongScope.albumArtist(key)` (tracks
  of the albums the artist owns); `ArtistSongs` is not widened. Name:
  `artistNameProvider` (tag name, else the owner's own spelling `albumArtistName`, else the display artist of its first album). The album page, the album menu and the song menu / info row link to the first owner (`albumOwnerKey`: lowest owner position, then lowest track id); several owners get several links later.
- Genre / language: `KColorBanner` (colour from the name, the name as the
  headline, one line `N songs · length`; the unknown language adds a first
  line "No language tag"), artist block and album block (`KShelfBlock`) from two items up,
  every item in the row (a lazy horizontal list), the head showing the count, then the songs (`detailSongs`,
  most played first). The unknown language page has its note under the banner
  as a `KDetailDescription` (three lines, "Show more" / "Show less"); which
  pages are open is kept for the session in `detailDescriptionExpandedProvider`
  (keyed `'<kind>:<id>'`, not stored). No label anywhere says a language was
  detected (page, song rows, list row, menu header).
- See all: `ArtistAlbumsPage(appears)` and `GroupSeeAllPage(artists)` are
  `KCollectionGrid`s of `AlbumCard` / `ArtistCard` under a `KGridHeading`
  (`Albums · name`, `Appears on · name`, `Artists · name`, caption `N albums`
  / `N artists`); the header carries the same title once the heading scrolls
  away. `SeeAllLocations` builds the paths. A
  group that does not exist (or has no track) is "Not found" here too.
- Data: `albumDetailProvider`, `artistDetailProvider`, `artistNameProvider`,
  `genreNameProvider` on top of the throttled summaries; the shelves and totals
  are in "Detail data".
- Covers: `ui/browse/item_covers.dart` has `AlbumCover` and `ArtistCover`, the
  one place that decides which picture an album or artist shows (tiles, grid
  cards and page headers all use them). Order: the cover the user chose (a file
  drawn through `KCover`, so it decodes at display size), else the cover of the
  tracks (`coverKey`), else a placeholder. `itemKey` is the encoded `AlbumKey` /
  `ArtistKey`. A list holds thousands of covers, so they never watch the
  per-item `customCoverFileProvider` (`state/custom_cover_providers.dart`)
  directly: `shownCoverProvider` (`state/shown_cover_provider.dart`) selects
  the item's answer from ONE stream per kind (`customCoverIndexProvider`, in
  `state/browse/custom_cover_index_providers.dart`, a watch of the item keys in
  `custom_covers`), and only an item in that set watches its file. The answer
  is `ShownCoverLoading` (index or file not read yet: the cover is the
  `KCover.loading` skeleton, never the automatic cover first),
  `ShownCustomCover(coverKey, file)` (the key is read from the file's path, so
  picture and colours come from one stream), or `ShownAutomaticCover(coverKey?)`
  (no custom cover, its file is gone, or the index failed: logged once). When
  the answer becomes unknown after it was known (a cover just chosen on an open
  page) the last answer stays until the new one is ready: no skeleton flash. `customCoverFileProvider` stays loaded 5 s after its last listener
  (`customCoverKeepAliveProvider`, 5 s; tests shorten it), so a tile scrolled back in within that time
  shows its custom cover at once instead of flashing the automatic one. A file
  that exists but cannot be decoded shows the automatic cover too (passed to
  `KCover` as `errorFallback`: only the picture falls back at paint time, the
  provider knows whether the file exists, not whether it decodes).

### Detail page tint

`ui/detail/detail_tint.dart`: `watchDetailTint(ref, item, automaticCoverKey)`
resolves `shownCoverProvider` (the same rule as the cover widget) and returns
the colours of the shown image from `coverColorsProvider`: the custom cover's
(written at import), else the automatic cover's (album: track cover; artist:
`coverKey`, else the cover of its first own album). While the image or its
colours are unknown it is `loading` with no palette; a cover with no colours
(near-gray) or no cover gives no tint. `DetailFrame(tint:)` wraps the whole
page, header band included, in `CoverTintBackground(strength: 0.5, fadeIn:
true)`: nothing is drawn until the colours are known, then a 300 ms fade-in;
choosing or removing the custom cover on an open page tweens (the old colours
stay while `loading`). The sticky list bar (`KStickyBarSliver`) paints the page ground: the ground's base plus the same tint gradient shifted by the bar's place in the ground, so no seam and no blur; `surface` on untinted pages. Group pages pass no
tint. `KDetailLayout` draws no background. The album artist link is
`onSurface` and underlined, so the tint does not affect its contrast.

## Folders tab

`lib/src/library/ui/folders/`.

- Location (`FolderLocation`): `/library/folders` (top),
  `?at=<encodeKey('<sourceUid>/<folderKey>')>` for a level and `&view=flat` for
  a level opened from the flat list. Anything malformed is the top.
  `resolveFolderPlace` turns a location and the trees into a place: the list
  of music folders (several), the only music folder (one), a level, the flat
  list, or one flat folder. A level that is gone opens its nearest ancestor;
  an unknown music folder is the top. `folderPlaceProvider` caches it.
- Moving between levels is `context.replace(location)`: the page stays the same
  page, so a Folders page that was pushed from elsewhere keeps the page below
  it. Entering from another page is `openLibraryPage`.
- Tree level: sub-folder rows first (`FolderTile`: `FolderArt`, name, counts;
  a merged chain is one row of up to two lines and opens its last folder; ▶
  and ⋮, no chevron). A level row's count line (`folderRowCounts`) leaves out a
  zero part (`2 songs`, `3 folders`, `2 songs · 3 folders`); the list of music
  folders always shows both (`folderCounts`). Then "Songs in this folder · N" and a
  `SongList` of the direct songs by title. The flat list's rows (filtered, ordered by precomputed
  natural keys) are computed once per place, sort and filter by
  `flatRowsProvider`; the list and the bar's count read the same result. The sort chip orders the folders (name in natural
  order, or number of songs below); the filter narrows folders by name (chain
  included) and the songs. Several music folders: a first level of rows with
  their location. Mobile names the location ("Internal storage", "SD card",
  "USB drive"); desktop shows the path with the home folder as `~`.
- Path (`folderSegments`): "All folders" first with several music folders; with
  one it starts at its location (desktop `~/Music`; mobile "Internal storage ›
  Music", used by "Go to folder"). Music folders that share a name are told
  apart by location.
- Desktop: the bar's left group is `FolderBreadcrumb` (`KBreadcrumb`). It
  collapses deep paths; "…" opens "Go to folder" (`showGoToFolder`: a
  `showSelectionPicker` of the hidden levels and the open one, indented by
  depth). Choosing a level jumps to it. Mobile has no breadcrumb: the bar shows
  counts and the path is the header.
- Mobile header (`FolderHeaderRow` → `KFolderHeader`, model in
  `folder_header_model.dart`): two lines over the bar. The small line is the
  parents joined with " › " (start-ellipsis, the nearest parent stays visible);
  the big line is the open folder. With a level up the icon is a folder with an
  up arrow, otherwise the kind (folder, SD card, USB). A tap goes to the real
  parent (`place.parent`, as Back does). A long press, Shift+F10 or the
  context-menu key opens "Go to folder" (the same picker); the list of music
  folders has none. The flat list and a tab without music folder have no header.
- Flat view (`FolderView.flat`, remembered): every folder with songs of its
  own; row = name, the folders above (mobile keeps the first and the two
  nearest), `N songs`. Opening one shows its direct songs only under "N songs
  in this folder (not including subfolders)", with the full path dim above and
  the path "All folders › name" (desktop breadcrumb, mobile header). The view
  switch replaces to the top.
- Play and shuffle in the bar play the songs below the level (tree) or its
  direct songs (flat), with `PlayContext(folder, ref: '<sourceUid>:<folderKey>')`;
  a tap on a song plays the level's direct songs with the same context.
- Back (mobile): `FolderBackGuard`. The page leaves at the top of the tab and at
  the level it was opened at; elsewhere Back replaces to the real parent
  (`LevelPlace.parent`: the folder above the level's own folder, the music-folder
  list above a root, the flat list above a flat folder). No levels are skipped:
  a chain row `A › B` opens B, and Back from B shows A, then the level above.
  While the filter field is open Back only closes it. A Folders page pushed
  from an album and drilled two levels deep needs three presses to return to
  the album. Desktop has the in-app back button and the breadcrumb; Alt+←,
  mouse buttons and Esc as history keys belong to the shell.
- Highlight after a move up: only a move up carries the folder it left
  (`FolderRouteExtra.left`, set by `openUp`: header tap, Back, a breadcrumb or
  "Go to folder" jump). `FoldersPage` passes it on to `folder_reveal.dart`, which
  finds the row to tint: the row whose chain holds that folder, the music folder
  on the list of music folders, the folder in the flat list. The row becomes a
  `KFastScrollReveal` on `KFastScrollerConfig.reveal`: it is scrolled to when not
  fully in view under the pinned headers, then tinted once (secondary container,
  held `KMotion.revealHold`, then fading, `KMotion.revealFlash` in all; reduced
  motion: still for `KMotion.revealHold`; a touch in the list ends it at once).
  Each id reveals once, also after a filter hid the row and showed it again. A
  row with no place within `KMotion.focusSettle`, or an index past the list, is
  dropped; so is the tint when the list narrows below its row. Row taps, menu links and
  the view switch never tint. The tint is rounded on desktop, flat on mobile.
- Folder menu (⋮, right click), `buildFolderMenu`: in the tree the header
  subtitle is the subfolder count or "No subfolders", its note `N songs ·
  duration`; in the flat list the subtitle is `N songs · duration` and there is
  no note. "Exclude" on a chain row excludes the chain's first folder
  (`excludeKey`), the head of `A › B`.

## Settings keys

| Key | Setting / provider | Default | Used by |
|---|---|---|---|
| `library.tabs` | `libraryTabsSetting`, `libraryTabsProvider` | all six tabs, default order | mobile sub-tabs; Settings › Appearance tabs block (the first-run section in `SetupMode.settings`, below Display) |
| `library.list_views` | `libraryListViewsSetting`, `libraryListViewsProvider` (`setSort`, `setView`, `setFolderView`) | first criterion per list (descending for detail songs and languages), albums as grid, others as rows, folders as tree | sort chip, view switch, folder view switch |
| `library.playlist_track_sorts` | `playlistTrackSortsSetting`, `playlistTrackSortsProvider` (`set`, `reset`, `forget`) | none (a playlist without an entry uses playlist order) | track sort of each playlist, by uid |
| `library.compact_folders` | `compactFoldersSetting`, `compactFoldersProvider` | `true` | `folder_place.dart` merges single-subfolder chains into one row (rows only; Back and the header climb real folders); Settings › Library › Organise switch |
| `library.min_duration_ms`, `library.min_size_bytes`, `library.format_groups`, `library.respect_nomedia` | `minDurationMsProvider`, `minSizeBytesProvider`, `formatGroupsProvider`, `respectNomediaProvider` (`library/state/scan/scan_settings.dart`) | 30 s, 0 (off), every group, `false` | the scan rules; Settings › Library › Scan (see `system-architecture-library-scan.md`) |

## Settings › Library and links

`/settings/library` (`LibrarySettingsPage`, `screens/settings/ui/library/`):
the overview card (counts from `libraryOverviewProvider`, "Rescan", the last
scan line only after a `ScanFinished` this session, `ProgressNoticeCard` while
tags and covers are read), the permission card on Android, the two first-run
blocks (`MusicFoldersSection`, `ExclusionsSection`) in
`SetupMode.settings` (`LibraryTabsSection` lives in Settings › Appearance below
Display), then Scan (`ScanRulesBlock`), Organise
(`OrganiseBlock`) and Removed (coming soon). Organise holds the Split artists row
("7 separators", opens `/settings/library/artist-split`: separators and kept names in a
`KChipEditor`, a live example, a confirmed restore), the Language source picker ("Detection
only" is dimmed, "Coming soon"), the
folder-merge switch and the "coming soon" album grouping row. Their changes start a scan
that re-reads the folders read with other rules (see "Read rules" in
`system-architecture-library-scan.md`).

`SetupMode.settings` differs from first run in: the caption sits behind the
section ⓘ (first run keeps it visible; the state line, such as the missing
permission, is visible in both), adding or removing a folder or an exclusion
rescans in the background with a SnackBar, removing a folder asks first and
the last folder cannot be removed, and the MediaStore reads (estimate, counts,
the no-music note's auto refresh) happen only while the page is shown
(`TickerMode`).

A rule change (duration, size, formats, `.nomedia`) shows "Applies at the
next scan" with a "Rescan" action; nothing scans by itself. The format picker
is `showMultiSelectionPicker` in live mode (`onChanged`, no footer) with
`minSelected: 1`: the last chosen format is locked and "Select all" is off
once everything is chosen.

Deep link: `openLibrarySettings(context, folders: true)`
(`library/ui/library_settings_links.dart`) goes to
`librarySettingsFoldersLocation` (`/settings/library?section=folders`). The page
is a `SettingsScaffold(revealable: true, buildAll: true)` and the music folders
block is a `KRevealTarget(id: 'folders')`; the scaffold reads `?section=`,
waits for the first frame and `KMotion.focusSettle`, scrolls the block to
alignment 0.1 and pulses it once (reduced motion: jump, no pulse). The query is
never stripped: the page remembers the last location it handled, so the same
location never reveals twice and a location of the page without `section`
resets it. A reveal only runs while the page is the top of the router
(`library/ui/router_top_location.dart`). Used by the empty library's "Choose
music folders" and the Home scan card's "Change folders".

## Coming soon

Dimmed and inert, with the tooltip or subtitle "Coming soon" (`appComingSoon`,
"Sắp có" in Vietnamese). Each waits for a feature outside this lane:

| Where | Item | Waits for |
|---|---|---|
| Context menus (`soonRow`) | Edit song / album info, remove from library, delete files (Move to Trash wording when `MenuEnv.trash`), split genres / artists, language detection settings | tag editor, lyrics, library management, Settings |
| Context menus (`proRow`) | Ask AI (song, album, artist, selection), with the Pro badge | the Pro build |
| Context menus | "Show in file manager" where `FileManager.canReveal` is false (Android) | a platform implementation |
| Selection panel | Edit | tag editor |
| Scan banner (failed scan) | "Grant permission" | the Android permission flow |

The empty state scrolls (centred when there is room), so a short window or
large text never overflows.

The app l10n key `emptyLibrary` is unused (the empty state uses `libraryEmptyMessage`).

## hilody_ui widgets used

`SelectionRow`, `showSelectionPicker` (`options`, `selected`, `title`, `header`,
`confirm`, `anchor`), `showKSheet`, `showAppSnackBar`, `showKDialog`,
`confirmAction`, `KPressable`, `KCover`, `KEqualizerIcon`, `KContextRegion`,
`KListRow`, `KChip`, `PageHeaderScope`, `KIcons`, `KSwipeActions`
(`.capped` for song rows, `.remove` for the queue and the selection panel; with
`KSwipeAction` and `kSwipeDevices`). A width-based layout (for
example the album page at 840 px and up) goes into a `collections` widget of
`hilody_ui`, not into `library/ui`.

## File manager

"Open in file manager" is a platform service, so `library/ui` never touches
D-Bus or processes.

| File | Role |
|---|---|
| `platform/domain/file_manager.dart` | `FileManager { canReveal; reveal(absolutePath) -> Result<void, FileManagerError> }`; errors `unsupported`, `notFound`, `failed` |
| `platform/data/file_manager_linux.dart` | `LinuxFileManager`: `org.freedesktop.FileManager1` on the session bus |
| `platform/data/file_manager_unsupported.dart` | `UnsupportedFileManager`: `canReveal` false, `reveal` gives `unsupported` (Android; the menu row is dimmed) |
| `platform/state/file_manager_provider.dart` | `fileManagerProvider`, by platform; tests override it |

Linux rules: a file calls `ShowItems`, a directory calls `ShowFolders` (`ShowItems`
on a directory would select it inside its parent). URIs come from `Uri.file`
(percent-encoded). The bus connection is created per call and closed after it,
also on error. Any bus failure (no session bus, no service) falls back to
`xdg-open` on the parent folder of a file, or on the directory itself,
started detached. A missing path is `notFound` before anything is called. The
bus and the process start are injected (`FileManagerBus`, `DetachedStarter`),
so the tests need no bus. A Flatpak portal (`OpenDirectory`) is a later
packaging step.

## hilody_ui collections: lists

`packages/hilody_ui/lib/src/widgets/collections/`, exported by
`collection_widgets.dart`. Presentational, no music types: strings, covers and
callbacks come from the caller. Width-based layout lives here.

| Widget | Notes |
|---|---|
| `KMediaCard` | Row card of the song, album track, queue, selection panel, folder, genre, language, album and artist rows. Three text lines always reserved (`titleLines: 2` lets a long name wrap over the title and second line, which is then not shown, in the same height); slots in order `leading` (cover only), text, right column (internal to `hilody_ui`, not exported: `top` duration over `bottom` heart, same horizontal centre, laid out from the measured `bottom` box so the text sits 2 dp above the visible icon with a 48 dp mobile button, a 40 dp desktop one or a bare icon; the heart box stays whole, the text ignores the pointer, and the heart has the same height with or without a duration), no gap after the right column or play button (heart, play and ⋮ boxes sit 48 dp apart); `accessory` to `trailing` keeps 4 dp, optional round `onAction` (always on mobile, hover or focus on desktop), `accessory` (the queue and selection-panel drag handle, both shells), `trailing` (the ⋮, always visible); `style` (`KMediaCardStyle.auto` is flat full-width on mobile and a rounded card on desktop; lists use `libraryRowGutter`, 0 on mobile), `loading` placeholder bars at the same height, and for a null `leading` a `KCover.loading` block (56 dp, radius 10, round with `circleLeading`; `KCover.loading` is the neutral `surfaceContainerHigh` box for "image not yet known", no icon, no shimmer; the seed placeholder stays for "no cover" or a failed image); icon buttons take the card's ink on tinted rows; states `current`, `selected` (check over the leading), `dimmed`. Background: every row draws `KRowColors.fill` (white 5 % on a dark theme, black 4.5 % on a light one, translucent over whatever is under it) in both styles, so the desktop card no longer uses `surfaceContainerLow`; `filled: false` (selection panel rows, `SelectedSongRow` and `SongRowPlaceholder(filled: false)`) keeps the old look (flat transparent, card `surfaceContainerLow`); `current` (also with `selected`) paints `KRowColors.playingGradient` (`primaryContainer` solid to 25 %, then `tertiaryContainer`, start to end, mirrored in RTL) over a transparent `Material` through an `Ink`; `selected` is `KRowColors.selected` (light `secondaryFixedDim`, dark secondary tone 40; pickers keep `secondaryContainer`); secondary text and icons on playing and selected rows are the row ink at `KRowColors.containerSoftAlpha` (85 %); hover and press are `onSurface` 8 % / 10 % state layers on the row's `InkWell`; keyboard focus on the row itself (not a button inside it) draws a 2 dp `primary` ring in the row shape only in keyboard highlight mode; the widget tree is the same in every state (the frame lives in the package-private `k_media_card_frame.dart`), so a state flip never remounts the row or drops focus; `dimmed` wraps the filled row in the 0.5 opacity. `KMediaCard.extentOf(TextScaler)` is the exact height with its bottom gap, for fixed list extents (it assumes a 56 dp leading; `hasLeading: false` for cards without one); `currentLabel` gives the playing state a screen-reader value; a test pins it to the laid-out height at 1.0, 1.3 and 1.5 |
| `KMoreButton`, `ViaKeyboardTracker` | The ⋮ button (`packages/hilody_ui/.../widgets/k_more_button.dart`): `onPressed({required bool viaKeyboard})` tells a menu opened by Enter or Space from a pointer or assistive tap; the tracker holds that flag and resets it on a pointer press. `LibraryMoreButton` wraps it with the library's tooltip |
| `KListSortFilterBar` | 40 tall on both shells: `leading` group, view switch, sort chip (label only, `"Nghệ sĩ +2"` when more criteria), "Đảo thứ tự" (`KIconButton`, icon from the direction of the first criterion) and filter toggle. The chip is announced as `<tooltip>: <label>`; it passes an anchor key to `onSortPressed`. The ▶ and ⤨ of a list bar are flat `KIconButton`s (xs 16, `KIconEmphasis.primary`) |
| `showKSortPopover<T>` | The sort dropdown, centred under the chip on both shells (clamped to the screen, 16 dp margin, shifts inward near an edge): "Nâng cao…" first, divider, then criteria (`KSortCriterion`) as compact icon rows (text 14, icon 20, the chosen one in `primary`; each row has a 40 dp hit area and a 36 dp centred visible shape on both shells, `KLayout.dropdownRowHeight` / `dropdownRowVisible`); no direction row. Width follows the content (160 to 280), height at most 360, criteria scroll. Picking closes it and is the result. Root navigator; Esc closes. It shares the vertical placement logic with `selection_picker.dart` (below the anchor, above when there is no room) but centres horizontally (follow-up: export one helper) |
| `showKSortDialog<T>` | "Sắp xếp theo", centred on both shells, at most `KLayout.sortDialog` (400) wide, `surfaceContainerHigh`. A deliberate exception to "modals under the breakpoint are sheets" (`k_layout.dart`). *Đã chọn*: drag handle, number, name, ↑/↓, ✕; *Chưa chọn*: icon, name, +, and a tap always appends (no exclusive criteria). It only reports intents (`onAdd`, `onRemove`, `onFlip`, `onMove`, reset); the rules are in `SortOrder` and the widget renders a `ValueListenable` of entries. Reorder by handle drag, Alt+Up / Alt+Down on a focused row, or the list's own screen-reader move actions. The slide of the other rows during a drag has a fixed duration and does not follow `MediaQuery.disableAnimations` (Flutter's `SliverReorderableList`); the lift of the dragged row does. Esc, Back, a tap outside and "Xong" close it |
| `KFilterField` | Outlined, 48 tall, autofocus; the cross and Esc clear the controller and call `onClose`. On Android and iOS a touch tap outside the focused field unfocuses it (the keyboard closes, the text stays); a drag keeps focus; other pointers keep the framework default |
| `KBreadcrumb` | `KBreadcrumbSegment`s, last one bold. Desktop above four levels: first and last three, rest behind "..."; mobile above two levels: tonal "..." then the open level. `onShowHidden` gets the hidden levels; the caller opens a `showSelectionPicker`. The mobile branch has no caller since the Folders header replaced the mobile bar; kept, a follow-up to remove it |
| `KFolderHeader` | Two-line header of an open folder: `parentPath` (start-ellipsis) over `title`, icon from `KFolderKind` when there is no `onUp`; `KFolderHeaderPlace.tab` (56 dp slot) or `picker` (40 dp slot, no caller yet). `onUp` = tap, `onJump` = long press, Shift+F10, the context-menu key and a custom semantics action; a null callback disables that gesture. At least 56 dp tall |
| `KShelf` | Titled horizontal list of fixed-width items without a card; the `>` on the title row opens "see all" (`seeAllLabel` is its semantics label). Kept for the home page; detail pages use `KShelfBlock` |
| `KShelfBlock` | Collapsible card (fill = `KRowColors.fill`, radius 20) around a titled horizontal row of cards: head with icon, title, full count, ⊞ "see all" (`KIconButton`) and a chevron; tapping the head calls `onToggle` (no hover or press fill, only the chevron reacts); the body shrinks over `KMotion.normal`; the row also scrolls by mouse drag. The caller owns `collapsed`: the library keeps it per block kind for the session (`shelfBlockCollapsedProvider`) |
| `KCollectionGrid` | Sliver; column count from the width and the shell's minimum tile width (`mobileMinTileWidth`, `desktopMinTileWidth`); tile height is width times `tileAspect` plus `footerExtent` |
| `KGridCard` | Tile of an album or artist grid: a cover as wide as the tile (drawn by `coverBuilder(context, side)`), one title line, one subtitle line; `footerExtent(scaler)` is the height under the cover for `KCollectionGrid`; `circle` centres the texts for round photos |
| `KColorTile`, `KColorBanner` | Pastel tile or banner for genres and languages (the banner: the name as headline, up to two lines, and `lines` under it); fill and ink from `KCoverPlaceholderColors.of(seed, brightness)`, so a tile matches the cover placeholder of the same seed |
| `KSubTabBar` | Scrolling tab row, underline on the selected tab, which scrolls to the centre. `initialOffset` and `onOffsetChanged` let the next page start where this row was |

Sizes that the mockups give and the tokens lack (card radius 14, panel radius
22) are constants inside the widget.

Number style: the setting `library.number_style` (`numberStyleSetting`,
`numberStyleProvider` in `screens/settings/state/display_settings.dart`) holds a
`KRowNumberStyle`, stored as the member name (`onCover` default, or `column`;
any other value reads as the default). `HilodyApp` wraps the router child in a
`KRowNumberStyleScope` that always exists, so a change never alters the tree
shape. A numbered `KMediaCard` (one with a `position`) reads the scope and
redraws at once, with the same row height and so the same scroll offset. The row
"Kiểu số thứ tự" in Cài đặt › Thư viện opens a preview-card picker whose two
cards are stacked, one per row, at every text size and on both shells (plain
options, `customisable: false`, are always one column: no well behind the
picture, the card filled with `surface`). The pictures (`NumberStylePreview`) are three
`KMiniMediaRow`s, 34 dp high with a 3 dp gap, as wide as the inside of the card:
a small row drawn like the mockup, with its colours from `KRowColors` and the
badge and veil alphas of `KCoverNumberBadge` / `KPlayingOverlay`.

## hilody_ui collections: menu, detail, selection

`KGridCard` and `KColorTile` have no ⋮ button: `onMenu` + `menuLabel` expose the menu to screen readers as a custom semantics action; the caller wraps the card in `KContextRegion` for long press, right click and the Menu key.

| Widget | Notes |
|---|---|
| `KDetailLayout` | `header` plus list `slivers`. Under 840 px of page width (measured on the page, not the window) the header sits above the list; from 840 the header is a fixed 320 column, aligned to the top and scrolling on its own when the window is short. Draws no background: a page tints itself by wrapping the layout in `CoverTintBackground` (see "Detail page tint") |
| `KDetailHero` | Top of an album or artist page for the `header` slot: the name (`KDetailTitle`), `line2` (`KDetailLine`), `line3`, buttons, optional description; narrow = 132 cover on the left, text centred on it; wide (asked of `KDetailLayout.isWide`) = cover as wide as the column, square (no corner radius) and faded at the bottom edge only (a round photo is not faded), same lines below |
| `KDetailLine` | Second line of a hero: text (a focusable underlined link when `onTap` is set, touch area at least 48 dp tall without growing the row) and a plain ` · trailing` (the year) |
| `KDetailDescription` | Text clamped to three lines with "more" / "less" only when it overflows; controlled (`expanded`, `onExpandedChanged`, labels from the caller) |
| `KDetailTitleHost` | Wraps a page's header and content; tells `PageHeader(titleInContent: true)` whether the name in the content (`KDetailTitle`) is scrolled out of sight, so the header shows it then |
| `KGridHeading` | Name (up to two lines) and one-line caption at the head of a "see all" grid |
| `KStickyBarSliver` | Pinned sliver bar, opaque: painted with the page ground (`KPageGround` of the `CoverTintBackground` above: base + tint gradient shifted by the bar's place) or `surface` without one. No blur |
| `showKLayeredMenu` | `KMenuPage` (header, groups of `KMenuRow`, footer of two `KMenuButton`s, note). A row either runs `onTap`, opens a sub-page (`opens`), or folds chips (`chips`); `soonLabel` or `enabled: false` dims it and makes it inert; `danger`, `proLabel`, `trailing` icon button. A chosen row closes the menu first and then runs its callback. Back, the arrow and Esc on a sub-page return one page; on the root they close |
| `KMenuRow.leading` | A picture (an album cover) in place of the row's icon |
| `KMenuPage` extras | `groupTitles` (a heading above each group; an empty group loses its heading) and `onHeaderTap` / `headerHint` (the header becomes a button with a `›` that runs the callback and keeps the menu open; Alt+Enter on the menu runs it with `viaKeyboard` true) |
| `KMenuRow.on` | Live toggle row: `on` (a `ValueListenable<bool>`) picks `onTitle` / `onIcon`; pressing runs `onTap` and keeps the menu open (the song menu's heart row) |
| `KTextLink` | The one link look of the app: `onSurface` text with a 1 px underline (hover 2 px, pressed 50 %), keyboard focus ring, touch area at least 48 dp (40 on desktop) without growing the row; `KTextLinkOverflow.wrap` for info values, `ellipsis` for hero lines |
| `showKOverlayPage`, `KOverlayPageScope` | One `KPullPageRoute` switches on resize between a full-screen page below 600 dp (⌄ or pull down) and a centred box from 600 dp (✕ or tap outside, up to 620 dp wide and 85 % of the height). Back and Esc close one layer in either layout. `KOverlayPageScope` tells content which layout is active. |
| `KInfoGroup`, `KInfoRow` | A titled card of label + value rows (label column 112 / 148, stacked at 200 % text); the row decides copy (selectable and a hover button on desktop, long press elsewhere), the "soon", unknown and missing looks; links go in `valueWidget` |
| `KInfoToggleButton` | Icon button that is an on / off switch with an optional count badge (the info page's eye) |
| `KSelectionPanel` | Frame of the multi-select panel: `header`, optional expanded `body` clamped to 460 dp (`bodyHeight`), no state. Mobile: as wide as its parent, radius 20, elevation 3 (also in the queue sheet). `docked: true` (the mobile shell's dock): radius 24 on the shared `KFloatingBlock` look, no elevation. Desktop: 440 wide, centred, radius 22, shadow. The frame is only as high as its content, so a full-width slot does not take taps beside it |

A menu page of more than 24 rows is a lazy list in the height the sheet or
dialog gives it (a sub-page of hundreds of rows builds only the visible ones);
a shorter page shrinks to its content. Back from a sub-page restores the
parent page's scroll offset. `KScrollInkSurface` (own transparent `Material`
inside a `ClipRect`) wraps the scrolling body of list and detail pages, so the
hover and splash of a card half under the header stay inside the body. The
sort chip of `KListSortFilterBar` is at most half of the bar (and dynamically
leaves room for leading actions on mobile); a long label is ellipsized.

`showKLayeredMenu` on the mobile shell is a bottom sheet (at most 85 % of the
height, grip, sticky footer); on desktop a centred dialog 400 wide and at most
640 tall on a 45 % barrier, arrow keys move (first row focused when opened
from the keyboard). Both open on
the root navigator, so the shortcut guard and the selection Back handling see
a modal route. It builds its own sheet instead of `showKSheet` (which is on the
root navigator by default, `useRootNavigator: true`): `showKSheet` turns into a 640 wide
dialog from 600 px, but this menu stays a sheet up to the desktop form factor
(1200 px) and is a 400 wide dialog above it.

## History

- Files in `library/ui/history/`: `history_registration.dart`
  (`registerHistory`: nav items `history` 240 and `most_played` 250, both live,
  `parentId: 'playlists'`, `mobileTab: false`; called by
  `LibraryExtension` right after `registerPlaylists`, the parent goes first),
  `history_locations.dart` (`HistoryLocations`: `history`, `track(id)`,
  `mostPlayed`, `mostPlayedTrack(id)`), `history_routes.dart` (`historyRoutes()`:
  `history`, `history/track/:trackId`, `most-played` and
  `most-played/track/:trackId`, each page in `KDetailPage`; both track routes
  build the same `TrackHistoryPage`).
- `registerPlaylists` nests them with one line, `...historyRoutes()`, in the
  `/playlists` route, before `:uid`. On desktop the sidebar item stays lit on
  the sub-route; on mobile the hub tile opens the page as a child of the
  Playlist tab (`openLibraryPage`).
- `TrackHistoryPage` is the single-song sub-page (see "Single-song page").
  Strings live in the `history` arb part (prefix `history`).

### History page

`HistoryPage` (`history_page.dart`; once there are plays it hands over to
`HistoryContent` in `history_content.dart`, which holds the filter and jump state) watches `historyYearsProvider`,
`historyOverviewProvider`, `historyShownYearProvider` and
`historyYearProvider(year)` and only calls `historyActionsProvider`; it imports
nothing from `data/` or `database/`. States: pending / load error (a frame with
no title), empty (`KEmpty` in the frame, the recording strip above it), and
the page. The hero and the overview render as soon as the overview is read; the
year's plays follow under a thin progress line. The hero's cover comes from the
newest year (`historyCoverKeys`: the playlist rule `pickAutoCoverKeys` over
the newest distinct albums whose file exists; one key one cover, 2 to 4 a
`KCoverMosaic`, built by the shared `autoCoverArt` of `playlist_common/`). The
hero is the playlist's: `KDetailHero(framedCover: true)`, `LibraryMoreButton`,
and the page is tinted from the first cover (`watchCoverTint` in `detail/detail_tint.dart`, shared with the detail pages).

- **Frame** (`history_page_frame.dart`, shared by the three 05d pages):
  `DetailFrame` + `KDetailLayout(header:, slivers:)`, two columns from 840 dp
  measured on the page, left column 320. The hero names the page, so the header
  title shows only once the hero's has scrolled out (narrow). Mobile: child of
  the Playlist tab with a back button; desktop: a sidebar page, no back button
  (`showBack` null decides from `FormFactor`).
- **Slivers**: `HistoryBar` (`2026 · N plays`, the jump and filter buttons,
  the jump and filter buttons; one `KChip` per year with plays, the shown year
  selected, no check mark; the filter field sits under the count line while
  open) then `HistoryTimeline` or, while a query is typed, `HistoryFilterList`.
  `HistoryHero` has Play all / shuffle (`playAllHistory`, a toast when nothing
  plays) and the page ⋮ (see "Menus, dialogs, filter and jump"). Shuffle on
  History and Most played (hero, menus, day menu) starts at a random song, as
  in the rest of the library (`playIds`); a plain play keeps its start.
- **Recording off**: `HistoryRecordingNotice` is a `KInlineNotice` above the
  hero. Turn on calls `enableRecording()`, shows the toast and folds the strip
  with `HistoryCollapse` (`KMotion.normal`, `AnimatedSize` + `AnimatedSwitcher`;
  with animations off it is removed at once, an `AnimatedSize` with no time to
  run re-dirties itself during layout).
- **Line metrics** (`history_line_metrics.dart`, pure): `row` =
  `KMediaCard.extentOf(scaler)`, `dayBar` = 2 x 10 dp padding + the `titleSmall`
  line + the `bodySmall` line, both at `lineHeight` 1.4 x the scaled font size
  (the bar's text styles set the same height, so the extent is what is drawn),
  `footer` = `row`. 56 dp at scale 1.0.
- **Timeline index** (`history_timeline_index.dart`, pure; input = plays per
  day, newest day first): lines are `header` (every day but the first: the
  pinned bar is the first day's header), `row`, `footer` (only with an older
  year). Prefix sums give `topOf(line)`, `lineAt(offset)` (binary search),
  `dayOffset(day)` (top of its header line, 0 for day 0), `dayAt(offset)` (the
  last day whose header reached the bar), `pushUp(offset)` in `(-dayBar, 0]`,
  and `playOffset(n)` / `lineOfPlay(n)`. Offsets are relative to the list's top.
- **Sticky day bar**: `HistoryTimeline` returns one `SliverMainAxisGroup`: a
  `KStickyBarSliver` of height `dayBar` and a `SliverVariedExtentList` of the
  lines. The header line of day n is `HistoryDayBar` at the same height as the
  pinned bar, so the swap is invisible. `HistoryStickyBar` listens to one
  `ValueNotifier<double>` fed by the scroll position (offset = pixels - the
  list's top, read from `SliverConstraints.precedingScrollExtent` at layout):
  it draws the day at the top and, while the next header slides under, the
  next day rising from below at `dy + dayBar`. Lines and the bar are one line
  each with an ellipsis, the whole text is the header's semantics label and, on
  desktop, a tooltip. The day's ⋮, a long press and a right click open the day
  menu.
- **Offset correction**: when a new list arrives with the old first play at
  index k > 0 and the reader is past the top of the list, the position is moved
  with `ScrollPosition.correctBy(playOffset(k) - 0)` while the timeline
  rebuilds, in the same frame, so the content under the viewport does not move.
  At the top the new play simply appears first. Removals are not corrected.
- **Rows**: `HistoryRow` = `SongTile` with `detailLine` (`21:42 · play #6`, or
  `21:42 · can't play` for a missing / hidden song), `markCurrent` only on the
  newest play of the song in the shown year, `onDelete` (desktop Delete on the
  focused row) and `onUnavailableTap` (toast). A tap plays `PlayableQueue`
  (the day's songs, each once at its first play, unplayable ones out) from the
  tapped song, `PlayContextKind.history`. Selection is by track, so every row
  of a selected song shows selected.
- **Removing a play** (`history_remove_toast.dart`, `removeHistoryPlay`):
  `historyActions.remove` then the root toast "Removed N plays" with Undo
  (`showAppSnackBarOn` on the root navigator's messenger). The holder merges
  removals while a toast is open; the new toast registers its own close handle
  first, so the replaced one does not commit. Undo calls `historyActions.undo`;
  closing any other way calls `toastClosed(handle)`; a failed remove, undo or
  commit shows an error toast (no "Removed" after a failed write). The close
  handle checks the messenger is still mounted (the holder also closes the toast
  when the container is disposed).
- `SongTile` got four intent parameters for these pages: `detailLine`,
  `rank` (drawn by `KMediaCard` as a badge or number column, replaces the
  track number, `primary` for ranks 1-3, hidden while the row is selected), `onDelete`, `onUnavailableTap` (a missing row
  that has `onUnavailableTap` and its own `onMenu` also gets a ⋮).

### Single-song page

`library/ui/history/track/`: `track_history_page.dart` watches
`trackHistoryProvider(TrackId)` (null for a song that does not exist) and
`localDayProvider`; `track_history_hero.dart`, `track_history_rows.dart`,
`track_history_labels.dart` (pure strings). The route builder passes the parsed
id (null when the path has none), so an unusable id and an unknown song show
the same empty line "No plays yet" in a plain frame; the page keeps the last
answer on screen while a change re-reads it.

- **Frame**: `HistoryPageFrame.layout` with `showBack: true` on both shells (a
  sub-page, unlike the sidebar History page), so there is no header title until
  the hero's name scrolls out of sight; two columns from 840 dp.
- **Hero**: `KDetailHero` with the song's cover (radius 14 narrow), title,
  artist (`line2`, left out when empty), `N plays` (`line3`) and `[▶ Play] [⋮]`
  (no shuffle for one song; Play is `historyActions.playFrom([song], song)`, a
  toast when it fails; ⋮ opens `openSongMenu`, the song menu of every row). The
  description is the summary as lines, one fact each and no full stop: `Last
  played: today 21:42`, `First played: 07/10/2026`, `Listened in total: 22 min`
  (today / yesterday by `dayLabelKind` against `localDayProvider`, else the
  date; facts without a figure are dropped). A song that cannot play (missing or
  hidden) dims the hero, disables Play with "Can't play this song" as its
  tooltip and has no ⋮. With no plays left the hero stays and the list gives way
  to the empty line.
- **Plays**: `trackHistoryRows` is a one-line table, newest first: the count
  line (`N plays, newest first`), a small header row `Day · Time · Listened`,
  then one 48 dp `TrackHistoryRow` per play: day ("Today" / "Yesterday", else
  `dd/MM/yyyy`), time and listened length (right-aligned, tabular figures,
  widths that follow the text scale; the length is blank when `listened_ms` is
  null) and a delete `KIconButton`. A play is not playable and has no menu or
  selection. The button, and the Delete key anywhere in the row, remove the play
  through `removeHistoryPlay`, so the merged Undo toast and the error toast are
  the History page's. One semantics label per row (`14/11/2026, 21:42, listened
  3:12`, always the full date); the button says "Remove the play at 21:42,
  14/11/2026". Removing the last play shows the empty line; Undo restores the
  rows.
- The `/playlists/most-played/track/:trackId` route (opened from a Most played
  row's "History of this song") builds the same widget.

### Menus, dialogs, filter and jump

`history_menus.dart` (page), `history_day_menu.dart`, `history_row_menu.dart`,
`history_clear_dialog.dart`,
`history_delete_day.dart`, `history_filter.dart`, `history_calendar_dialog.dart`,
`history_toasts.dart`. Every action goes through `historyActionsProvider`; the
menus use the 04c model (`openMenu`, `MenuSpec`): a sheet on mobile, a layered
menu on desktop.

- **Page ⋮** (`buildHistoryPageMenu`, head = a history tile + the play count):
  Play all, Shuffle, Add to playlist (all songs ever played, read when the row
  is chosen; the picker names the source "History"), Most played
  (`MenuAction.go` to `HistoryLocations.mostPlayed`, a push), Export M3U (one
  row, absolute paths, from `trackListExportRow` in `history_export_rows.dart`;
  the songs ever played, last played first, are read when it is chosen; the file
  is named "History"), Clear history (red). Play
  and add skip songs that are missing or hidden. Everything but Most played is
  off with no plays (export too), Clear also while a clear runs
  (`historyClearingProvider`). The export rows are "coming soon" where
  `m3uAvailable` is false.
- **Day menu** (`buildHistoryDayMenu`; also a long press or right click on the
  day bar, Menu key / Shift+F10 through `KContextRegion`): Play the day,
  Shuffle, Add to playlist (named by the full date), Remove the day from
  history (red, `confirmAction` with the count, no undo). "Open in Most played"
  (after Add to playlist) runs `openHistoryDayInMostPlayed`: it sets
  `mostPlayedRangeProvider` to that one day as a custom range and pushes the
  Most played page. There is no export on the day menu.
- **Row menu**: `SongTile.menuExtras` = "History of this song" (`MenuAction.go`
  to `HistoryLocations.track`) and "Remove from history" (the merged Undo toast
  of the Delete key). A missing play has no song to act on: `onMenu` opens a
  menu with its head and only those two rows. The song menu itself is
  untouched.
- **Clear dialog** (`showHistoryClearDialog`): four `SelectionRow` text rows
  (last hour, today, last 7 days, everything), each with its play count read
  when the dialog opens from one `now` (`historyClockProvider`); the delete
  uses the bounds of that same `now` (`ClearScope.bounds`). Clear is off until a
  row with plays above zero is chosen, while the counts load or failed (Try
  again), and while `historyClearingProvider` is true. Choosing it runs
  `historyActions.clear` -> `ListenRecorder.clearHistory` (the recorder parks
  the open listen, deletes on its write chain, then emits `cleared`) with
  progress in the button; Esc, Back and the scrim wait meanwhile. The toast
  "Removed N plays" has no Undo; a null result (the delete failed) shows the
  error toast instead. Delete day goes the same way with the day's local
  midnight bounds.
- **Filter**: `KFilterField` "Filter in 2026" in the bar. A query (trimmed)
  swaps the timeline for `HistoryFilterList`: a count line ("N plays match,
  not split by day"), a `SliverFixedExtentList` of `HistoryRow`s (at most
  `historyFilterCap` = 1000 plays of `historyFilterProvider`, `foldedMatcher`
  over title, artist and album) and a "showing the first 1000" line when cut;
  nothing matching shows an empty state. A tap plays the matched songs (one
  `PlayableQueue` for the result). When results start, the page scrolls the
  bar into view and remembers its offset; when the query empties (clear, Esc or
  the filter button) the new `HistoryTimeline` gets `restoreOffset` and puts the
  page back there. Switching year clears the query. The jump button is off
  while results show (they have no day bars).
- **Jump to date** (`showHistoryCalendar`, a port of the old hand-drawn grid
  with `KIconButton`, `showKDialog(maxWidth: 360)` and the history strings): a
  month grid within the shown year that opens on the month of the newest play,
  dots and a tap only on days with plays (counts come from the loaded year via
  `groupByDay`, no extra query), accessible label "date, N plays", [Close]. A
  pick closes the dialog and calls `HistoryTimelineController.jumpToDay`: the
  timeline sets the page offset to the list's top (`precedingScrollExtent`
  from its last layout) plus `index.dayOffset(day)` (minus one bar height for the
  first day, whose bar is the pinned one), clamped to the scroll extents, so
  the day's bar is pinned at the top with its first play right under it,
  whatever the hero, a notice or the text scale put above.

## Most played

"Phát nhiều nhất": the songs played most in a range, ranked. Files in
`library/ui/most_played/`; the page is `MostPlayedPage`, opened from the sidebar
item `most_played` or a hub tile, and from the History day menu. Nothing here
imports `data/` or `database/`: it watches `mostPlayedRangeProvider`,
`mostPlayedLimitProvider`, `mostPlayedProvider`, `playDaysProvider` and
`historyBoundsProvider` (`library/state/history/`) and calls
`historyActionsProvider.playTop`.

- **Frame**: `HistoryPageFrame.layout` like History (no header title, the hero
  names the page; the page tinted by the first cover through `watchCoverTint`;
  two columns from 840 dp of page width). The hero (`MostPlayedHero`) has a
  mosaic of the distinct albums of the top ranks in rank order (at most four,
  songs whose file is gone skipped; `pickAutoCoverKeys`), the period's dates (`16/10 – 14/11/2026`, "All time", or for the 1-day chip
  "Today" / "Yesterday" / the date: the chosen chip names the preset, and the
  hero's one-line detail has no room for both on a phone), `M songs
  · N plays` (the window's totals, not only the listed rows) and `[Play]
  [shuffle] [⋮]`. The first read shows an empty frame; a failed read keeps the
  hero (no totals line) and the chips and shows the error text in place of the
  rows; a retry keeps that frame until it answers.
- **Range** (`MostPlayedRangeChips`, `KChip` row that scrolls sideways; the chosen chip is
  scrolled into view): 1 day (the `today` preset), 7 days, 30 days, 6 months, 1 year, All time, Custom…. Default 30 days; the
  range and the number live in keepAlive notifiers, so leaving the page and
  coming back finds them (session only). Custom… is dim while no play exists at
  all (`historyBoundsProvider` is null) and opens the range dialog with the
  custom range in use; Save selects the chip, Cancel keeps the previous one.
- **Period row** (`MostPlayedPeriodRow`): `‹` period text `›` and the "Top N ▾"
  chip. The arrows step a whole period (a custom range by its own length); the chip
  stays lit, so a moved period never claims to be the current one (the 1-day
  chip's text turns "Yesterday", then the date; other presets show their dates);
  next is off once the period reaches today (`localDayProvider`, so a page left
  open overnight follows); All time has no arrows. The row wraps at large text.
  A thin progress line under it shows while a new range or number loads: the
  previous list stays (`MostPlayedState.stale`).
- **Top N** (`chooseMostPlayedLimit`): `showSelectionPicker` anchored under the
  chip on both shells (`SelectionPickerPresentation.anchored`): Top 5 / 10 / 50 / 100 and Custom…, whose subtitle is
  "From 1 to 1000 songs", or "Top 250 · from 1 to 1000 songs" when the number is
  not a preset (the row is then selected). Custom… closes the picker and opens
  `showMostPlayedLimitDialog` ("Số bài xếp hạng": digits only, four at most,
  helper text replaced in place by the error outside 1 to 1000, Save off when
  empty or invalid, Enter saves a valid number); Cancel, Esc, Back and the scrim
  keep the old number and do not reopen the picker. `checkMostPlayedLimitText`
  (domain) judges the text.
- **Rows** (`mostPlayedRows`, `MostPlayedRow`): `SongTile` with `rank` and
  `detailLine` `10 plays · album • year`; `PlayableQueue` (`media/domain/track_playable.dart`) holds the playable
  songs in rank order, so a tap plays them from the tapped row
  (`PlayContextKind.mostPlayed`). A song whose file is gone is dimmed, says "can't
  play", answers a tap with a toast, is left out of every play action and its ⋮
  holds only "History of this song"; a missing row keeps its rank.
  The ⋮ of a playable row is the song menu plus "History of this song"
  (`/playlists/most-played/track/:id`); nothing is deleted here.
- **Page ⋮** (`buildMostPlayedMenu`): Play (by rank), Shuffle, Add to playlist
  (named "Most played · 30 days", `mostPlayedListName`), Add all to Favorites
  (`FavoritesController.setFavorite`, then the "added N, skipped M" toast), and
  one M3U export row (`trackListExportRow`, absolute paths, file named like the
  list, rank order, songs whose file is gone included). Every row is off while
  the list reloads; all but export are off with nothing to play; the
  ⋮ button itself stays pressable (`LibraryMoreButton` has no disabled state).
- **Custom range dialog** (`most_played/range_dialog/`, a port of the old app's
  dialog; the only place that imports `table_calendar`, Apache-2.0): see its
  files' headers. Pure rules in `domain/history/`: `applyRangeTap`,
  `pickerBounds` (`history_ranges.dart`), `historySpanText`, `rangeDays`
  (`history_span.dart`). The page converts its result with
  `MostPlayedRange.withCustom`.
- **M3U track-list export**: see "M3U import and export".
- Strings: the `history` arb part, keys `historyMostPlayed*` and
  `historyRange*`.

## Home reads

The data and state under the Home page (`library/{domain,data,state}/home/`,
no widgets): five shelves of at most 20 (`homeShelfLimit`) and four see-all
lists of at most 100 (`homeSeeAllCap`, one constant for the id list, the count
in the header and what play / shuffle start), read in pages of 50
(`homeSeeAllPage`). `HomeStore` (domain) is implemented by `HomeRepository`
(`home_sql.dart`, `home_reads.dart`); no OFFSET anywhere.

- **Two predicates** (`home_sql.dart`). *Library* = `visibleTrackWhere` (`lib = 1`): Mới
  thêm, the newest-added probe and `hasTracks`; the Album / Nghệ sĩ gần đây
  key reads count local songs only: albums add `status = 'present'`, artists
  add `notOnlineLibraryWhere` (online songs of the Library out, covering
  `tracks_visible` kept). *Played* = library or `status = 'remote'`, in outer brackets because
  it follows `AND`: Nghe gần đây and Kí ức. No query knows the state of a
  plugin: a song of a locked or removed plugin stays, and its card shows the
  state (`trackBlockOf`). Removed (tombstoned) and skipped plays never count; a
  song with only skipped plays has `last_played_at` NULL and is absent.
- **Reads.** Recent: `play_stats` walked by `play_stats_last`, `CROSS JOIN
  tracks` so the track is a rowid probe. Memories: `play_log` by
  `play_log_played_at` in `[start, end)`, grouped by track, plays desc then
  last play desc then id; the played predicate sits inside the limited read, so
  a gone song never shortens the list. Added: `tracks_added_at` named with
  `INDEXED BY` (without `sqlite_stat1` the planner picks `tracks_visible` and
  sorts every visible row; a dropped index is a hard error the plan test
  catches), `added_at DESC, id DESC`, bounds `[since, until)`. Albums and
  artists: one window of the newest `homeRecencyCap` (5000) played songs, joined
  to library tracks (`track_artists` for artists), grouped by key; an online
  play moves nothing, and a song past the window is not looked at. Card numbers
  come from `albumSummariesFor` and `artistCardsFor` (`album_artist_queries`,
  key lists through `json_each`). Albums use the Albums page SQL. Artist cards
  read only what the card shows (name, song count, photo; `ArtistSummary`
  album count and duration stay 0): songs are counted through the
  `tracks_visible` index and the photo rule is the Artists page's, so the
  numbers match it, while the album count and duration reads (every song of the
  artist again, twice) are left out; they cost 80 ms of 120 for an artist who
  owns thousands of songs.
  Rows of any status come from `loadTrackInfos`; order is kept and a gone row
  is dropped.
- **Windows** (`home_windows.dart`, pure). `memoriesWindow(now)` is
  `[day-3, day+4)` of last year (29/2 is 28/2). `HomeAddedWindow` is 1d / 3d /
  7d / 30d / all (same wall-clock time N calendar days back); `defaultAddedWindow`
  is the smallest one holding the newest addition (none, or older than 30 days:
  all). `HomeAddedChoice` is a preset or a `HomeAddedRange` of local days; the
  slug is the preset's or `YYYYMMDD-YYYYMMDD` (malformed or reversed = none), a
  range reads `[midnight of the first day, midnight after the last)`.
- **Custom range.** The chips' "Tuỳ chọn…" opens the Most played range dialog
  with a `HistoryRangeSource` (bounds, marked days, screen-reader text): plays
  by default, the days songs were added for Home (`homeAddedRangeSource`).
  Marked days are one `EXISTS` probe per day of the 42-day grid on
  `tracks_added_at`, never a read of all rows (a first scan adds the whole
  library on one day).
- **Refresh and ownership** (`HomeRefresh`, `homeRefreshProvider`, an int every
  read watches). One rule for everything that reads:
  - A read is one tracked unit: `track(() => ...)` wraps the whole read of a
    shelf or of a see-all list (keys and rows together), never half of it.
    Reads that run together are a *batch*.
  - The answer comes before the next bump: a batch end is handled from a zero
    timer, after the caller used its answer, so a bump never discards the read
    that just finished.
  - Bumps wait for the batch. Plays (folded over 250 ms by `watchPlayLog`;
    checkpoints are updates and are ignored) and a new local day bump at once
    when idle, else once after the batch. A change of `tracks`: the first bump
    at once when idle; later ones wait for no running batch and a cooldown that
    starts when the batch *ends* and lasts as long as the batch took (1 to 5 s).
    A read slower than the minimum therefore still gets shown while a scan
    keeps writing.
  - A read that runs past 30 s stops counting and fails with a
    `TimeoutException` (logged by type); its shelf or see-all list keeps its
    rows and reads again at the next bump, so one stuck read cannot freeze
    Home.
  - The day is checked by the page (`checkDay`, on mount and on resume); no
    timer waits for midnight; everything is cancelled on dispose.
- **Shelf providers** are `FutureProvider.autoDispose`s with `retry` off: a
  failed read logs the error type only, keeps the previous rows and asks once.
  The added shelf returns its rows with the choice they were read for
  (`HomeAddedRows`), so a page can tell old rows from a failed chip change. The
  chip choice (`addedWindowChoiceProvider`) is session state, not
  auto-disposed, and remembers the last custom range after a preset replaced it.
- **See-all lists** (`HomeSeeAllList`) have one owner: a single loop runs the
  first read, a refresh or a page, one at a time. `loadNext()`, `retry()` and a
  bump only record what is wanted (more rows, a refresh). A refresh reads the
  key list and `max(shown, asked for)` rows as one read and replaces keys and
  rows together, so the list is never a mix of two versions, a shorter list is
  simply shorter, and a page asked for during a refresh is part of it. A list
  that was read keeps what it shows (also when empty) until the answer arrives,
  and a failed refresh keeps it. A failed list is repaired by the next
  refresh (success clears `failed`; another failure leaves it failed) as well
  as by `retry()`. A request for more rows is recorded before the state that
  answers the previous one is published, so a listener that scrolls on arrival
  is served. A key whose row is gone is dropped from the
  keys too; a failed page shows `failed` and `retry()` asks again. The count in
  the header is the length of the key list (at most 100).
- Cost: `home_query_plan_test.dart` checks every statement's plan with and
  without `ANALYZE`; `home_read_cost_test.dart` bounds each shelf read by a
  baseline that does the same kind of work (the rows of 20 songs; for albums
  and artists, which always look through the 5000-song window, a plain read of
  that window joined to its tracks plus the rows), fastest of 7 interleaved
  rounds; `home_bench_test.dart` (`HOME_BENCH=1`, local) is the 100k-song
  benchmark in three shapes: mixed, an online listener (3000 own songs, 15
  artists) and an uneven library (a few artists own thousands of songs).
- Shared bits that ship with it: `PlayContextKind.home`, `NavItem.childPrefix`
  (Home is `/`, its see-all pages live under `/home` and keep it selected),
  `KChipLine.alignStart`, `KGridCard` `dimmed` / `broken`, `SongGridCard`
  `selectable`, `HomeLocations`, `AddedWindowChips`, and the `home` arb part.

## Design pitfalls answered

- Wide providers rebuilt every tile on each change: per-tile families are
  `isAutoDispose`; tiles select from one set.
- Prefix exclusion hid `Live Albums` with `Live`: `folderLocatorRange` bounds
  whole path components.
- "Play next" moved in one menu and copied in another: `playNext` always
  inserts new entries.
- The queue row menu and the song menu are separate implementations; keep
  their item sets in sync by review (a shared menu model is a follow-up).
- Folding accents in the group key merged different artists: `groupKey` keeps
  accents; only `searchForm` folds them.
