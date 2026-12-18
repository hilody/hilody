import 'package:drift/drift.dart';

/// Values of `skins.origin`: where the installed skin came from. The column
/// has a CHECK on this set.
abstract final class SkinOriginValues {
  /// Installed from a repository entry (`repo_url` + `id`).
  static const repo = 'repo';

  /// Installed from a `.zip` file the user picked.
  static const file = 'file';

  static const values = {repo, file};
}

/// An installed (or removed) skin. Removing keeps the row as a tombstone
/// (`removed_at`), so a later install of the same id revives it cleanly.
/// Live = `removed_at IS NULL`.
///
/// The id is derived from the install source (`skin-` + 32 hex). Per device
/// (no uid column).
// One row per repository skin entry. File installs have `repo_url IS NULL`,
// and NULLs never collide in a SQLite unique index.
@TableIndex(name: 'skins_repo_entry', columns: {#repoUrl, #id}, unique: true)
@DataClassName('SkinRow')
class Skins extends Table {
  TextColumn get installId => text()();

  /// Skin identifier from `skin.json` (`^[a-z0-9][a-z0-9_-]{0,63}$`).
  TextColumn get id => text()();

  IntColumn get version => integer()();

  /// JSON array of part names (for example `["seekbar"]`).
  TextColumn get parts => text()();

  /// The original `skin.json` text (at most 256 KiB), parsed on read; unknown
  /// fields survive in it.
  TextColumn get manifestJson => text()();

  /// Folder of the package under `skins/<install_id>/` (`v<version>-<epochMs>`).
  /// Null for a tombstone and for a row waiting for its package to be restored.
  TextColumn get packageDir => text().nullable()();

  /// Lower-case hex SHA-256 of the skin zip.
  TextColumn get packageSha256 => text()();

  /// Size of the skin zip in bytes.
  IntColumn get size => integer()();

  TextColumn get origin =>
      text()
      // A drift column check refers to its own column.
      // ignore: recursive_getters
      .check(origin.isIn(SkinOriginValues.values))();

  /// Canonical repository address, set exactly when `origin = 'repo'`.
  TextColumn get repoUrl => text().nullable()();

  IntColumn get installedAt => integer()();

  /// Epoch ms of the last package switch or removal; strictly increases.
  IntColumn get updatedAt => integer()();

  /// Tombstone time; null while the skin is installed.
  IntColumn get removedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {installId};

  @override
  List<String> get customConstraints => [
    // A repository install names its repository; a file install never does.
    'CONSTRAINT skins_origin_repo CHECK ('
        "(origin = 'repo' AND repo_url IS NOT NULL) "
        "OR (origin <> 'repo' AND repo_url IS NULL))",
  ];
}
