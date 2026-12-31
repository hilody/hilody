# Backup file

Read this when changing what a backup holds or adding a table, column or
setting. Scope: `lib/src/backup/`. The module sits above `ai` and below
`screens`. Related: [database.md](database.md).

A file, once a user has it, cannot be repaired: a field that was not written is
gone. `formatVersion` stays while parts and fields are only added; a reader
skips what it does not know.

## What goes in

`domain/backup_columns.dart` names every column of every table: exported in a
part, or omitted with a reason. `domain/backup_settings.dart` does the same for
every settings key. A key that is not listed as exported never leaves the
device. `test/backup/coverage_test.dart` fails for an undeclared table, column
or key.

A part marked `written: false` in `BackupPart` has its columns declared but is
not written yet. No settings are written yet.

Never in the file: passwords, tokens and keyring entry names of accounts, the
device id, plugin settings and storage, chat text, the queue, caches, scan
state (except `status` and `missing_since` of a song), and what the app can work out again from the fields that are written
(keys, search forms, covers).

The file is not secret-free. It holds:

- account names, server addresses and folder paths; a path often holds the
  user name of the computer;
- listening history and playlist names;
- song ids and links as a plugin or server gave them. An id or a path that is
  itself a token cannot be told apart and is written as it is.

## File layout

A ZIP:

```
playlists/0001.ndjson
playlist_entries/0001.ndjson
library_tracks/0001.ndjson
saved_items/0001.ndjson
saved_item_tracks/0001.ndjson
plays/0001.ndjson
plays/0002.ndjson
tracks/0001.ndjson
sources/0001.ndjson
manifest.json
```

- One JSON object per line. Field names are column names and values are the
  stored ones (booleans are 0 or 1). A NULL column has no field.
- Numeric keys become the `uid` of the row: `track`, `source`,
  `origin_source`, `playlist`, `item`.
- `sources.mount_root` is the folder of a local source on the exporting device.
- `tracks.artists`, `album_artists`, `composers` and `genres` are the names as
  the app holds them, in order. A reader takes a list as it is and never splits
  it again (`raw_names`, below, is the one exception): the text fields `artist`, `album_artist`, `composer` and `genre`
  cannot give the names back.
- `tracks.online` is the `online` object of `track_details.extra_tags`, and
  `tracks.extra_tags` holds its release date, description and ReplayGain keys.
  Keys that `backupExtraTagKeys` does not name stay on the device.
- A part is cut into chunks; a part with no rows has no entry.
- `manifest.json` is last: `format`, `formatVersion`, `appVersion`,
  `createdAt` (epoch ms), `choices` (the boxes picked), `parts`, `counts` per
  part, `dropped` (lines left out: over the line limit, or holding a number
  JSON cannot write), `random` (32 bytes, so the
  checksum of a later locked file says nothing about its content).

| Box | Parts |
|---|---|
| `playlists` | `playlists`, `playlist_entries` (live, no saved queues); `library_tracks` (online songs in the Library); `saved_items` (live) and their `saved_item_tracks`, removed ones included |
| `history` | `plays` (live rows, skips included) |

`tracks` and `sources` hold what those parts name, removed sources included
(`deleted_at`), so history and Favorites survive a removed folder, account or
plugin.

For an edited song every field a user can edit is that of the file or source,
taken from `track_edits.source`; ReplayGain, which cannot be edited, is the
stored one. Lists with `raw_names: true` are tag values, which a reader splits
as a tag read does. Without the source the line holds the edited values and
says `edited: true`. An album id the app made up (`hilody:`) is never written
as `mb_album_id`. The `_unsave` key is removed from `snapshot_json`.

## Writing

`exportBackup` reads one batch per statement by rowid and holds no
transaction: the app has one connection. Rows that change meanwhile may or may
not be in the file, and a line may name a song removed meanwhile, which a
reader drops. Children whose parent line was not written are left out.

The ZIP is written on its own isolate, which holds one chunk; the next batch is
read once the last one is taken. `BackupLimits` are checked against the file
being made, so the app never writes a file a reader with the same limits would
refuse. On any failure the file is deleted; write errors and limits are a typed
`BackupException`.

## Exporting from the app

*Settings › Data and storage › Export to a file* asks where to save, writes the
file to `<cacheDir>/backup/`, then `DocumentPicker.writeFile` copies it there
and reads it back. Only a matching SHA-256 counts as saved.

- The temporary file is removed however the export ends, and the next export
  clears what a killed run left.
- One export runs at a time, in an app provider: leaving the page does not stop
  it. It can be cancelled until the copy into the chosen place begins.
- The target is touched last, once the temporary file is complete. A failed or
  cancelled export discards the document the dialog made; if that fails too, the
  message names the file to delete.
- A document that already held something (the user chose to overwrite it) is
  never deleted. It is untouched until the copy begins; a copy that fails after
  that leaves it damaged, and the message says so.
- iOS hands the whole file to the system export sheet and reads nothing back.

## Fields an import matches on

No importer exists yet. These are the fields its matching and merge rules need.

| Rule | Fields | Part |
|---|---|---|
| Row already there | `uid`; `item` + `track` | every part |
| Same source and file | `uid`, `locator`, `source` | `sources`, `tracks` |
| Same account or plugin | `kind`, `account`, `root`, `locator` | `sources`, `tracks` |
| Same music folder | `mount_root`, `locator` | `sources`, `tracks` |
| Same file under another folder | `rel_path`, `size_bytes` | `tracks` |
| Same song | `title`, `artist`, `album`, `duration_ms`, not `edited` | `tracks` |
| Rebuild a removed source and its songs | `deleted_at`, `name`, `kind`, the song fields | `sources`, `tracks` |
| Create a plugin song | `locator`, `rel_path`, names and name lists, `cover_url`, `web_url`, `online` | `tracks` |
| Song in the Library | `track`, `added_at` | `library_tracks` |
| Song whose file is gone | `status`, `missing_since` | `tracks` |
| Entry order, Favorites | `sort_key`, `added_at`, `playlist`, `track` | `playlist_entries` |
| Same imported playlist | `origin_source`, `origin_locator` | `playlists` |
| Saved item identity | `source`, `kind`, `remote_id` | `saved_items` |
| Removed from a saved item | `deleted_at`, `kept` | `saved_item_tracks` |

`uid`s of local sources are random, so local songs never match by `uid` after a
reinstall.
