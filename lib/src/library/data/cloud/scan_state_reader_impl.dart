import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../storage/data/webdav/webdav_tree_listing.dart';
import '../../../storage/domain/cloud/remote_entry.dart';
import '../../../storage/domain/cloud/scan_state_reader.dart';
import 'webdav/webdav_sidecars.dart';

class ScanStateReaderImpl implements DavProbedState {
  ScanStateReaderImpl(this.db, this.id);
  final AppDatabase db;
  final int id;
  final _revisit = <String>{};
  final _retained = <String>{};
  final sidecars = WebDavSidecars();

  @override
  void recordSidecar(RemoteEntry entry) => sidecars.add(entry);

  @override
  Future<bool> retainPresentTree(String key, int gen) async {
    if (_revisit.contains(key)) return false;
    _retained.add(key);
    return true;
  }

  void revisitParents(String path) => _revisit.addAll(_parents(path));

  bool isRetained(String path) =>
      _retained.isNotEmpty && _parents(path).any(_retained.contains);

  Iterable<String> _parents(String path) sync* {
    for (
      var i = path.lastIndexOf('/');
      i > 0;
      i = path.lastIndexOf('/', i - 1)
    ) {
      yield path.substring(0, i);
    }
  }

  // A partial page cannot certify the child list. Resume by walking it.
  @override
  Future<List<String>?> listedChildren(String key, int gen) async => null;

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
