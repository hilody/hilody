import 'package:drift/drift.dart';

/// `restore_pending.part` of a mark, not a line of a file: the song in
/// `row_key` was excluded and then restored here, so an import never excludes
/// it again. It is never counted, discarded or pruned.
const unexcludedPart = 'unexcluded';

/// Lines of an imported backup whose song or source is not on this device yet,
/// kept until a scan or an added account brings it. Song and source lines are
/// here only while another line names them, or may claim the file of one named.
/// No foreign key: what a line names does not exist yet.
@DataClassName('RestorePendingRow')
@TableIndex(
  name: 'restore_pending_key',
  columns: {#part, #rowKey},
  unique: true,
)
@TableIndex(name: 'restore_pending_track', columns: {#trackRef})
class RestorePending extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// The part of the file, by its folder name.
  TextColumn get part => text()();

  /// What makes the line the same line in another file.
  TextColumn get rowKey => text()();

  /// `uid` of the song the line names.
  TextColumn get trackRef => text().nullable()();

  /// `uid` of the source the line names.
  TextColumn get sourceRef => text().nullable()();

  /// The checked line, a JSON object.
  TextColumn get payload => text()();
}
