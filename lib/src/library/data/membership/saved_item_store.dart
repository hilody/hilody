import '../../../database/database.dart' hide SavedItems;
import '../../domain/membership/saved_items.dart';
import 'saved_item_writes.dart';

class SavedItemStore implements SavedItems {
  SavedItemStore(this._db);
  final AppDatabase _db;

  @override
  Future<UnsaveImpact> unsaveImpact(SavedRef ref) async {
    requireSavedItemKind(ref.kind);
    return _db.transaction(() => unsaveImpactQuery(_db, ref));
  }

  @override
  Future<Unsave?> unsave(SavedRef ref, int now) async {
    requireSavedItemKind(ref.kind);
    return _db.transaction(() => unsaveWrite(_db, ref, now));
  }

  @override
  Future<void> undoUnsave(Unsave receipt, int now) async {
    requireSavedItemKind(receipt.kind);
    return _db.transaction(() => undoUnsaveWrite(_db, receipt, now));
  }

  @override
  Future<void> commitUnsave(Unsave receipt) async {
    requireSavedItemKind(receipt.kind);
    return _db.transaction(() => commitUnsaveWrite(_db, receipt));
  }

  @override
  Future<Set<String>> savedRemoteIds(
    String sourceUid,
    String kind,
    Iterable<String> remoteIds,
  ) async {
    requireSavedItemKind(kind);
    return savedRemoteIdsQuery(_db, sourceUid, kind, remoteIds);
  }

  @override
  Stream<bool> watchSaved(SavedRef ref) {
    requireSavedItemKind(ref.kind);
    return watchSavedQuery(_db, ref);
  }
}
