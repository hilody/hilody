import '../foundation/domain/stored_data.dart';
import 'app_database.dart';

/// What the database holds apart from [cachesInside], which are shown on their
/// own. Counted from its pages in use, so the number drops after a clear even
/// though SQLite keeps the free pages in the file.
class DatabaseUsage implements StoredData {
  DatabaseUsage(this._db, {required this.cachesInside});

  final AppDatabase _db;
  final List<StoredData> cachesInside;

  @override
  String get id => 'database';

  @override
  Future<int> sizeBytes() async {
    final row = await _db
        .customSelect(
          'SELECT (page_count - freelist_count) * page_size AS bytes '
          'FROM pragma_page_count(), pragma_freelist_count(), '
          'pragma_page_size()',
        )
        .getSingle();
    var bytes = row.read<int>('bytes');
    for (final cache in cachesInside) {
      bytes -= await cache.sizeBytes();
    }
    return bytes < 0 ? 0 : bytes;
  }

  /// The user's own data: never cleared as a whole.
  @override
  Future<void> clear() => throw UnsupportedError('the database is not cleared');
}
