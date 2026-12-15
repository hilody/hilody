import 'package:drift/drift.dart';

import 'library_source_tables.dart';

@DataClassName('RemoteLibraryFolder')
@TableIndex(name: 'remote_folder_key', columns: {#sourceId, #folderKey})
class RemoteLibraryFolders extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uid => text().unique()();
  IntColumn get sourceId =>
      integer().references(Sources, #id, onDelete: KeyAction.cascade)();
  TextColumn get folderKey => text()();
  TextColumn get displayPath => text()();
  IntColumn get addedAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
}
