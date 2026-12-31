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

Never in the file: logins and keyring entry names of accounts, the device id,
plugin settings and storage, chat text, the queue, caches, and anything the app
derives again.
