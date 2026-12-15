import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../storage/domain/cloud/scan_state_reader.dart';

class ScanStateReaderImpl implements ScanStateReader {
  ScanStateReaderImpl(this.db, this.id);
  final AppDatabase db;
  final int id;

  @override
  Future<ScanNode?> readNode(String key) async {
    final row =
        await (db.select(db.remoteScanNodes)
              ..where((n) => n.sourceId.equals(id) & n.nodeKey.equals(key)))
            .getSingleOrNull();
    return row == null
        ? null
        : ScanNode(key: key, gen: row.listedGen ?? 0, etag: row.revision);
  }

  Future<void> save(Iterable<ScanNode> nodes) => db.batch((batch) {
    for (final node in nodes) {
      batch.insert(
        db.remoteScanNodes,
        RemoteScanNodesCompanion(
          sourceId: Value(id),
          nodeKey: Value(node.key),
          revision: Value(node.etag),
          listedGen: Value(node.gen),
        ),
        mode: InsertMode.insertOrReplace,
      );
    }
  });
}
