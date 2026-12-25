import 'package:drift/drift.dart';

/// Allowed values of `track_edits.source_kind`. Validated in Dart rather than
/// by a SQL CHECK constraint so future source kinds need no table rebuild.
abstract final class TrackEditSourceKind {
  static const file = 'file';

  /// The tags came from a server, of any source that refreshes its songs.
  static const subsonic = 'subsonic';
  static const plugin = 'plugin';

  static const Set<String> values = {file, subsonic, plugin};
}

/// User-entered tag overrides stored independently of `tracks` so rescans and
/// transient tombstones keep edits intact.
///
/// Keyed by `tracks.uid` with no foreign key: a row may outlive a tombstoned
/// or retired remote/plugin track and re-attach when the same identity returns.
@DataClassName('TrackEditRow')
class TrackEdits extends Table {
  /// Stable `tracks.uid` of the edited track (no foreign key).
  TextColumn get trackUid => text()();

  /// JSON object `{v, <field>: <value | null>}` holding only overridden fields.
  TextColumn get edits => text()();

  /// JSON snapshot of the last authoritative tag read; NULL until one arrives.
  TextColumn get source => text().nullable()();

  /// Origin category (`file`, `subsonic`, or `plugin`).
  TextColumn get sourceKind => text()();

  /// Codec version of [edits] and [source].
  IntColumn get version => integer()();

  /// Epoch milliseconds of the last edit or source refresh.
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {trackUid};
}
