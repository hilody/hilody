import '../foundation/domain/stored_data.dart';
import 'app_database.dart';

/// What the whole database holds. Counted from its pages in use, so the number
/// drops after a clear even though SQLite keeps the free pages in the file.
class DatabaseUsage implements StoredData {
  DatabaseUsage(this._db);

  final AppDatabase _db;

  @override
  String get id => 'database';

  @override
  Future<int> sizeBytes() async {
    final row = await _db
        .customSelect(
          'SELECT (page_count + 0 * freelist_count) * page_size AS bytes '
          'FROM pragma_page_count(), pragma_freelist_count(), '
          'pragma_page_size()',
        )
        .getSingle();
    return row.read<int>('bytes');
  }

  /// The user's own data: never cleared as a whole.
  @override
  Future<void> clear() => throw UnsupportedError('the database is not cleared');
}
