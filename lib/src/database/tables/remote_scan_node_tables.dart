import 'package:drift/drift.dart';

import 'library_source_tables.dart';

@DataClassName('RemoteScanNode')
class RemoteScanNodes extends Table {
  IntColumn get sourceId =>
      integer().references(Sources, #id, onDelete: KeyAction.cascade)();
  TextColumn get nodeKey => text()();
  TextColumn get revision => text().nullable()();
  IntColumn get mtimeMs => integer().nullable()();
  IntColumn get listedGen => integer().nullable()();
  @override
  Set<Column> get primaryKey => {sourceId, nodeKey};
}
