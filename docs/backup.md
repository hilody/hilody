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
every settings key. A key that is not listed as exported is never read, so it
never leaves the device. `test/backup/coverage_test.dart` fails for an
undeclared table, column or key. A new part goes above `tracks` in
`BackupPart`: `tracks` and `sources` hold what the parts before them named.

Never in the file: passwords, tokens and keyring entry names of accounts, the
device id, the size of the stream cache, plugin settings and storage, package
content, permissions (of the AI and of plugin web pages), search history, chat
text, the queue, caches, scan state (except `status` and `missing_since` of a
song), and what the app can work out again (keys, search forms, the covers of
the music files, the cached readings and translations of lyrics).

The file is not secret-free. It holds:

- account names, server addresses and folder paths; a path often holds the
  user name of the computer;
- for some sources, the account number and the display name of the user as the
  account name, and chat titles as names of cloud folders;
- which plugins, skins, skills and repositories the user has, and which
  plugins are used (`provider_id`, `provider_name`, `ai_plugin`);
- the user's AI instructions, prompts and own skills, as typed;
- listening history and playlist names;
- the user's own changes: tags, lyrics they kept, pictures they chose, folders
  they excluded;
- song ids and links as a plugin or server gave them. An id or a path that is
  itself a token cannot be told apart and is written as it is.

### Links

A link with a query, a fragment or a login is cut to its host and port, since any of
them may be a token (`shareableLink`): repository addresses (`url`,
`repo_url`) and the lyrics id of a plugin (`remote_id`). Any other address
stays whole, a token in its path included. Of the link a plugin was installed
from, the host and port only stay in `origin_label`: a shared link may hold a token
anywhere.

A cut `remote_id` no longer names one result, and two `lyrics_rejects` lines of
one song may then share `track`, `provider_id` and `remote_id`: the import keeps
one of them, so a refused text may be suggested once more.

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
track_user/0001.ndjson
track_edits/0001.ndjson
song_speeds/0001.ndjson
track_lyrics_choices/0001.ndjson
lyrics_pins/0001.ndjson
lyrics_rejects/0001.ndjson
track_reading_prefs/0001.ndjson
track_translation_prefs/0001.ndjson
excluded_folders/0001.ndjson
covers/ab/0123456789abcdef0123456789abcdef.jpg
custom_covers/0001.ndjson
cloud_folders/0001.ndjson
settings/0001.ndjson
ai_guides/0001.ndjson
installed/0001.ndjson
tracks/0001.ndjson
sources/0001.ndjson
manifest.json
```

- One JSON object per line. Field names are column names and values are the
  stored ones (booleans are 0 or 1). A NULL column has no field.
- Numeric keys become the `uid` of the row: `track`, `source`,
  `origin_source`, `playlist`, `item`. `track_edits.track_uid` is `track` too.
- A field named `source` is a source `uid` in the other parts, but not in two:
  in `track_edits` it is a JSON text (next line), and in `track_reading_prefs`
  it is who reads (`auto`, `onDeviceOnly` or `aiPlugin`).
- `track_edits.edits` and `source` are the stored JSON texts: what the user
  changed, and the tags of the file or source before that. An `albumId` in
  `edits` that starts with `hilody:` was made up by the app to keep albums of
  one name apart; it is not a MusicBrainz id.
- A kept lyric (`lyrics_pins`) holds the transliteration its plugin sent
  (`romanized_text`, `romanized_language`, `ruby_json`): the device cannot make
  them all again. A line over the line limit loses those three and keeps the
  lyric.
- `custom_covers.item_key` is the app's key of the item: a playlist `uid`, or
  base64url of the album or artist key. A Various Artists album key holds the
  folder it came from as `<source uid>/<hash>`, where the app holds the number
  of the source. An app-made album id may be part of an album key.
- `plays.context_ref` is what `context_kind` started from: a key as in
  `item_key` (album, artist, genre, language; `_unknown` for songs without a
  language), with the source `uid` in the same place; a playlist `uid`; `<source uid>:<folder or id>`; or a Home shelf id. A
  play of a Various Artists album whose source is gone has no `context_ref`.
- The picture of a `custom_covers` line is the entry `covers/<cover_key>.jpg`,
  stored as it is (1024 px JPEG). Lines that share a picture share the entry.
  A line whose picture is gone, empty, unreadable or over the entry limit is
  left out.
- A `settings` line is `{"key", "value"}`, the stored JSON of one exported key.
  A key never changed has no line. `online.sources` holds its `pins` only, and
  `lyrics.reading.ai_plugin` the `id` of the plugin only: when it was installed
  belongs to the device.
- `ai_guides` holds the lines of `ai.instructions` and `ai.prompts`, in the same
  form, then one line per own skill (no `key`). No chat engine is needed to
  write them.
- An `installed` line says by `type` what it is: `plugin`, `skin`, `skill`
  (from a repository) or `repo`. Removed plugins and skins are not listed. The
  `name` of a skin comes from its manifest. A plugin with `origin` `link` holds
  the host and port of its link in `origin_label`.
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
  part, `dropped` (lines left out: over the line limit, holding a number JSON
  cannot write, or a cover without a picture to take), `random` (32 bytes, so the
  checksum of a later locked file says nothing about its content).

| Box | Parts |
|---|---|
| `playlists` | `playlists`, `playlist_entries` (live, no saved queues); `library_tracks` (online songs in the Library); `saved_items` (live) and their `saved_item_tracks`, removed ones included |
| `history` | `plays` (live rows, skips included) |
| `edits` | `track_user` (rating, lyrics offset, excluded songs; a cleared value keeps its time); `track_edits` of songs still in the library table; `song_speeds`, `track_lyrics_choices`, `lyrics_pins`, `lyrics_rejects`, `track_reading_prefs`, `track_translation_prefs`; `excluded_folders` (live); `custom_covers` and their pictures (no covers of saved queues or removed playlists) |
| `settings` | `cloud_folders` (live ones of live accounts); `settings`; `ai_guides`; `installed`. `sources` then lists every live cloud account, also one with no song or folder |

`tracks` and `sources` hold what those parts name, removed sources included
(`deleted_at`), so history, Favorites and edits survive a removed folder, account or
plugin.

`tracks` also holds the copies of a named song: every present song of a
music folder that is not removed with the same file name and size, or the same title,
artist (there must be one) and album, by the values the lines carry. Nothing else
names them; without them an import would take the named song for the only one of
that file.

For an edited song every field a user can edit is that of the file or source,
taken from `track_edits.source`; ReplayGain, which cannot be edited, is the
stored one. Lists with `raw_names: true` are tag values, which a reader splits
as a tag read does. Without the source the line holds the edited values and
says `edited: true`. An album id the app made up (`hilody:`) is never written
as `mb_album_id`. The `_unsave` key is removed from `snapshot_json`.

## Writing

`exportBackup` reads one batch per statement by rowid and holds no
transaction (`track_user` takes a range of the table per batch, so no statement
walks all of it; a batch of `lyrics_pins` or `track_edits` is bounded by the
bytes of its texts too): the app has one connection. Rows that change meanwhile may or may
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

## Reading

`copyBackup` copies the picked document to `<cacheDir>/backup-import/` with
`DocumentPicker.readFile` (64 KiB pieces, at most `fileBytes`; iOS takes it
through memory), not to `backup/`, which every export empties. Every copy has
a name of its own and a new pick does not wait for an earlier one: it removes
the older copies, and each removes only its own when done
(`deleteBackupCopy`).

`BackupFileReader` reads the copy on an isolate that ends with each call:
`inspect` answers what the file holds, `batches` hands the checked lines over.
Both read and check the whole file the same way, and nothing is written to disk
or to the database.

- Only `manifest.json`, `<part>/NNNN.ndjson` and `covers/<cover_key>.jpg` are
  unpacked. Other parts and entries are passed over, but every name is checked
  (path, symlink, two of one name). The `BackupLimits` add up over what is
  unpacked.
- A part with fewer lines than `counts` says is a damaged file.
- `domain/backup_rules.dart` names what each field may hold; a test fails for
  an exported column without a rule. Paths, ids, links and keys are at most
  64 Ki characters; shown text and name lists have the line limit only. A line
  with a field that breaks its rule
  is left out and counted; unknown fields are passed over. Two values are
  changed and one is dropped: a time ahead of this device becomes now, a lyrics
  offset past ±2^40 becomes 0, and an amount (duration, size, track numbers and
  the like) outside 0 to 2^40 loses the field only.
- A line whose parent was not taken is left out (`origin_source` alone is just
  removed from its playlist), as are a setting key that is not exported and a
  `custom_covers` line without its picture.
- A `settings` or `ai_guides` line over 256 KiB is left out and counted, and so
  is every one after the two parts reach 2 MiB together: they are held whole,
  and the settings are decoded at every start of the app.
- `batchesOf` is for a file `inspect` already passed: it ends after the last
  part asked for and unpacks no picture.
- Order: `sources`, `tracks`, `library_tracks`, the other parts in `BackupPart`
  order, `plays` last. A batch holds one part, at most 1,000 lines or 4 MiB.
  The next one is read once the last is taken. A fault found late ends the
  stream after earlier batches, so whoever writes them must be able to undo.
- A reader that stops or is killed ends the stream with an error.

Errors are `BackupException`s that hold no text of the file and no path:
`BackupNotBackup` (not a ZIP, no manifest, another `format`), `BackupDamaged`
(data that does not match its entry included), `BackupTooLarge` (only over a
limit), `BackupNewerVersion`, and `BackupUnreadable`, which says
nothing about the file (no space, the copy is gone, the reader stopped).

## Importing

`importBackup` (`data/import/`) takes the sources, songs, online songs of the
Library, playlists, Favorites, saved items and history of a file, what the user
set per song (rating, lyrics offset, exclusion, tag edits, speed, lyrics and
reading choices) and the excluded and cloud folders; what comes after is in
[After the library](#after-the-library). `test/backup/import_test.dart` and
`import_edits_test.dart` hold the rules.

The first batch is read before the transaction opens, so unpacking the file
holds up nothing else. Everything but the history is one transaction; the history follows, one
`runPlayStatsBulk` per batch. Inside them, never await the database once per
song: each answer waits for its turn on the UI isolate behind the frames being
drawn (7 ms on a laptop), while the import holds the only connection. A failure before it leaves the database as it
was; a failure in it ends `partial`, and importing the same file again writes
the rest without a play twice (`uid` is the key). It ends `partial` too when
the cleanup of lost songs removed one before its plays were written. Errors are logged by type and
SQLite code only: a database error quotes the values it was writing.

**Sources** are the same by `uid` and kind, else a remote one by kind, account
and address (a plugin: its install id and account), a music folder by its
path. A source removed here and alive in the file is left unknown. Created:
the source of a plugin, when its `uid` is the one its install gives (no plugin
is installed), and any source the file says was removed, with its mount off
and no credentials. A music folder or an account not added here is not
created.

**Songs** are matched in order, each step only when it names exactly one:

1. the same `uid`;
2. the same source and `locator` (Android also without letter case, for music
   folders);
3. a file of a music folder with the same name and size, then the most folders
   in common from the end;
4. a file of a music folder with the same title, artist, album (as the files
   have them, never edited ones) and a duration within 2 s. A song without an
   artist is not matched this way.

Steps 3 and 4 run only once at least one music folder is enabled and every
enabled one was scanned to the end, and never name a `missing` or `hidden` song (no file to play) or a song of a
removed or remote source.

In steps 3 and 4 a song of this device takes one song of the file. When two
name it, or one does and another already is that song (steps 1 and 2), the path
with more folders in common from the end gets it; on a tie neither does. The
others wait and their waiting line remembers that song (`lost` in the payload),
so no later run, and no later file, gives it to them; that song still counts when
their candidates are compared, so a tie stays one. The file holds the copies of
its songs (above), so a copy the user never touched holds its own file when
folders are added one at a time. The price: of two copies on the old device
of which this one keeps only one, the other waits for good, and on a tie both
do; *Discard* removes them. Song lines of music folders that share name and size, or the tags, with a
waiting one are kept with it, as they still claim their own file. A song line
no other line names is not in the file at all: a copy that has data may then
take the file of a copy that has none.

A song edited on this device is compared in step 4 by the names of its file,
kept in `track_edits.source`, so a second import finds the song the first one
renamed; without them it is left out of step 4. A song found by step 3 or 4 and
then hidden by an excluded folder of the same file is not found by name again:
its later lines wait.

**Created songs**: plugin songs and cloud songs of an account that is here
(`remote`), songs of removed sources (`remote` stays, the others `hidden`),
and songs of a music folder here that the old device had lost (`missing`, or
`hidden` in an excluded or turned off folder; only once steps 3 and 4 could
run). Songs of a removed music folder wait for steps 3 and 4 as well. The rest
wait for a scan, so an import made before any folder is added ends as one made
after its scan. Name lists are written as the file has them; `raw_names` are split by
the rules of this device. Cover and web links are kept for plugin songs only,
and only `https` to a public host without a credential: such a cover is loaded
from that host, which then sees the IP address.

**Writing**: an existing row stays as it is (what is set per song goes by the
next section); a removed one comes back when the
user asked for the import. A playlist keeps the name it has here and gains the
entries it lacks. Only user playlists and Favorites are taken. A Favorites
entry gets the `uid` of the song on this device. A play keeps its
`context_kind`; a `context_ref` that names a source of the old device is left
empty. Lines whose song or source is not here wait (next section).

**A music folder under another path** (Android to Linux) is not recognised as
the same source. Its files still match by name, but songs whose file is gone,
excluded folders and saved items of that source are not brought over. No guess
is made.

### What is set per song, and folders

All in the library transaction; a line whose song or source is not here waits.

| Part | Rule against what the device has |
|---|---|
| `track_user` | rating and lyrics offset each by their own time, the later wins, and its time is kept when the values are the same |
| `excluded_at` | added to a song found by step 1 or 2 that is not `remote` and not excluded; never to one restored on this device. A song found by step 3 or 4 may be the copy the user keeps: it stays in sight, and the exclusion is dropped, not kept waiting |
| `song_speeds`, `track_lyrics_choices`, `track_reading_prefs`, `track_translation_prefs`, `lyrics_pins` | the later `updated_at` wins the row, but for what is off here (below) |
| `lyrics_rejects` | added; a key that is there stays |
| `track_edits` | a field edited here stays, the others and the album id come from the file |
| `excluded_folders` | applied only when the device has no row for the folder, a removed one included |
| `cloud_folders` | taken only by an account with no folder row here, a removed one included |

- What is off here stays off, per song too, and such a line is neither kept
  waiting nor counted as invalid: lyrics turned off for a song stay off; a
  reading turned off (`enabled`, `style` = `off`) stays off; a reading line
  without a `source` leaves the one chosen here; and for a song read by AI the
  style of a language switched off in Settings is not taken, unless the song
  already shows that language. The last is judged by the settings of this device
  when the line is written, a waiting line included.
- A time ahead of this device counts as the time of each import, so a row from
  a device whose clock ran fast wins again at every import of that file, over a
  change made here in between.
- A cloud folder of an account that is not added again waits for good. It is
  not counted, and with nothing else waiting it cannot be discarded.
- **Restoring an excluded song** (`restoreWrite`, the only place) leaves a mark
  in `restore_pending` (`part = 'unexcluded'`, `row_key` the song `uid`), and no
  file excludes that song again. The user can still exclude it by hand. A song
  restored before this mark existed has none, so one import can exclude it.
- A file may come from someone else, so none may have the app send lyrics or
  song names somewhere the user did not choose here. A reading line that reads
  by an AI plugin (`source` = `aiPlugin`) is dropped: not written, not kept
  waiting, not counted as invalid. No line sets `ai_plugin`. The other per-song
  parts only narrow what is done, or pick a language for the translation
  service already chosen here. A `lyrics_pins` `uid` is made from the song of
  this device.
- Edited songs are built again by the `TrackRebuilder` of their source, their
  albums regrouped, and a chosen cover follows a renamed album or artist.
  `TrackEditsService.save` is not used: it would ask which album to join. The
  original values kept for an edit are those this device recorded, else those of
  the file for a song the import created, else the row's. A line of another
  version or with a broken text is counted as invalid; edits of the device that
  cannot be read stay untouched.
- No scan is asked for after cloud folders: the app's sync schedule finds them.
- `cloud_folders` go with the settings of the file: `importBackup` takes
  `cloudFolders: false` to neither write them nor keep them waiting. Lines an
  earlier import left waiting stay. No other part depends on it.

## Waiting lines

A line of the user (Library song, playlist entry, saved item or song, play,
anything set per song) or a folder line whose song or source is not here goes
into `restore_pending`, in the transaction that writes
the rest of its batch. The checked line is kept whole; the song and source
lines it names are kept beside it until nothing names them. A later file wins
over an earlier one for the same line.

The app writes them on its own (`state/backup_pending_provider.dart`,
`data/import/restore_retry.dart`): it watches which sources there are, whether
their folder is on and when it was last scanned, by value (a cloud sync writes
its cursor all the time), waits 2 s of quiet, and runs the writers of an import
with nothing brought back that was removed since. It writes nothing unless a
song is found or can be created (an account just added) or a saved item or a
folder got its source. The songs of the device are read only when a line of a music folder
waits, and of the history only the plays whose song is found. It never runs beside an export or an import, and an export or import
asked for meanwhile waits for it.

A line is removed in the transaction that writes it, history batch by batch, so
a run that stops half way is finished by the next. An entry of a playlist
removed meanwhile is dropped, and clearing history also clears the waiting
plays of that time. While a Favorites line waits, taking a heart back (or the
cleanup of removed entries) keeps the removed Favorites entry as a tombstone, so
the retry does not write it again. *Data and storage* counts the user's waiting
lines (folder lines and marks not among them) and can discard them all, except
while an import runs. Discarding keeps the marks of restored songs.

- A song added to the Library and taken out again before its waiting line is
  written is added again: the Library keeps no trace of a removal.
- Waiting lines are not exported: keep the file until none are left.

## After the library

Unless the import failed, `importExtras` (`data/import/import_extras.dart`)
reads the file again and writes chosen covers, then settings, then AI guides.
Of what it reads (`sources`, `custom_covers`, `settings`, `installed`) at most
16 MiB is held; lines over that are counted as left out.
Each catches its own failures; the result names the parts that failed and the
others stay. `test/backup/import_extras_test.dart` holds the rules.

**Covers**: the source `uid` in a Various Artists key becomes the number of the
source here. A cover of a source that is not here is left out and does not
wait: the ending asks for the file again after a scan or after the account is
added. One of a playlist that is not here is left out and counted on its own
line, a file that is no picture with the invalid lines. An item with
a cover keeps it, also one chosen while the import runs; an album with no song yet gets one all the same. Each picture
goes through a temporary file and `CustomCoverController`.

**Settings** (box on by default): the stored JSON of each exported key replaces
this device's. No value is checked, as `readSetting` reads an unknown one as
the default and logs the key only. `online.sources` adds the pins of the file
and keeps `used`.

A file never chooses who receives the user's data, nor starts a send, and what
is switched off on this device stays off (`data/import/import_off.dart`).
`lyrics.reading.ai_plugin`, `lyrics.translation.service` and
`lyrics.translation.on` are never written; the two plugins are named for the
user to pick again. `lyrics.reading.source` is not set to `aiPlugin`.
`lyrics.auto_search`, `lyrics.reading.enabled` and the three
`lyrics.reading.*_style` keys that are off here are not switched on, so turning
one on again on the old device does not carry over. When a key a scan reads
changed, the music folders are scanned once. No permission key is exported, and
none is taken.

**AI instructions, prompts and skills** (box off by default): only what
`BackupGuides` keeps, cleaned, which is also what the page shows before the
import. Instructions and prompts are written only when none were saved here. A
prompt of an unknown builtin, and a skill that `validateSkill` refuses, are left
out; a skill whose name is taken keeps this device's. At most 200 lines of
`ai_guides` are read.

Where this device keeps its own (a setting above, instructions, prompts, a
skill or a cover that differ), the ending does not say there is nothing to add
to this device. A cover is compared by its key, which a re-encoded copy changes,
so the same picture brought from another device counts as differing.

One info line logs the milliseconds of reading the file, the library
transaction, the slowest batch of plays and all that followed the transaction.

**Installed things and accounts** are named only (five names of a kind, each
cleaned, cut and quoted): nothing is installed or added, and nothing is fetched.

## Fields an import matches on

The fields the matching and merge rules need.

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
| The later change wins | `rating_updated_at`, `lyrics_offset_updated_at` | `track_user` |
| Same chosen cloud folder | `source`, `folder_key` | `cloud_folders` |
| Same setting | `key` | `settings`, `ai_guides` |
| Same own skill | `name` | `ai_guides` |
| What to install again | `type`, `name`, `install_id`, `origin`, `origin_label`, `repo_url`, `repo_slug`, `id`, `skill_id`, `url` | `installed` |
| The later change wins | `updated_at` | `track_edits`, `song_speeds`, `track_lyrics_choices`, `lyrics_pins`, `track_*_prefs`, `custom_covers`, `excluded_folders` |
| Put an edit back, or undo it | `edits`, `source`, `source_kind`, `version` | `track_edits` |
| Same rejected result | `track`, `provider_id`, `remote_id`, `content_hash` | `lyrics_rejects` |
| Same excluded folder | `source`, `folder_key` | `excluded_folders` |
| Same chosen cover | `kind`, `item_key` | `custom_covers` |

`uid`s of local sources are random, so local songs never match by `uid` after a
reinstall.

## Importing from the app

*Settings › Data and storage › Import from a file* asks for a file, copies and
reads it, and shows what it holds. Nothing is written before *Import*.

- The import lives in an app provider (`state/backup_import_provider.dart`):
  leaving the page does not stop it. It cannot be cancelled.
- One export or import at a time (`state/backup_work_provider.dart`). A picked
  file that is not imported yet does not count, so it can still be exported.
- The copy is removed once the import ends, and when the page with a picked
  file is left. It stays after a database failure, to try again.
- The page shows playlists, Favorites, plays, songs with edited tags or lyrics
  and chosen covers, and the two boxes above for a file that has settings or
  guides.
- The ending says how many lines wait, and what the user has to add by hand.
