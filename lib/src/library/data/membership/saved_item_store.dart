import '../../../database/database.dart' hide SavedItems;
import '../../domain/membership/saved_items.dart';
import 'saved_item_writes.dart';

class SavedItemStore implements SavedItems {
  SavedItemStore(this._db);
  final AppDatabase _db;

  @override
  Future<int> unsaveImpact(SavedRef ref) =>
      _db.transaction(() => unsaveImpactQuery(_db, ref));

  @override
  Future<Unsave?> unsave(SavedRef ref, int now) =>
      _db.transaction(() => unsaveWrite(_db, ref, now));

  @override
  Future<void> undoUnsave(Unsave receipt, int now) =>
      _db.transaction(() => undoUnsaveWrite(_db, receipt, now));

  @override
  Future<void> commitUnsave(Unsave receipt) =>
      _db.transaction(() => commitUnsaveWrite(_db, receipt));

  @override
  Future<Set<String>> savedRemoteIds(
    String sourceUid,
    String kind,
    Iterable<String> remoteIds,
  ) => savedRemoteIdsQuery(_db, sourceUid, kind, remoteIds);

  @override
  Stream<bool> watchSaved(SavedRef ref) => watchSavedQuery(_db, ref);
}
