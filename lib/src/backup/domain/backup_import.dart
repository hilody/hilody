/// What reading a backup file hands to whoever imports it.
library;

import 'backup_format.dart';

/// Checked lines of one part.
class BackupBatch {
  const BackupBatch(this.part, this.json, this.rows);

  final BackupPart part;

  /// A JSON array of [rows] objects holding checked fields only, ready for
  /// `json_each`.
  final String json;
  final int rows;
}

/// What a file holds, from a reading of all of it.
class BackupSummary {
  const BackupSummary({
    required this.rows,
    required this.favorites,
    required this.dropped,
    required this.choices,
    required this.createdAt,
    required this.appVersion,
  });

  /// Lines that passed, per part.
  final Map<BackupPart, int> rows;

  /// Entries of Favorites among [rows].
  final int favorites;

  /// Lines left out: a field that breaks a rule, a parent that is not in the
  /// file, a setting that is not exported, or a cover without its picture.
  final int dropped;

  /// The boxes the file was made with, those this app knows.
  final Set<BackupChoice> choices;

  /// Epoch ms; null when the manifest does not say.
  final int? createdAt;
  final String? appVersion;
}
