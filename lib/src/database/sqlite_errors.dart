import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:sqlite3/common.dart' show SqlExtendedError, SqliteException;

/// Unwraps a [SqliteException] that crossed Drift's background isolate
/// boundary inside [DriftRemoteException], returning `null` for any other
/// error.
SqliteException? unwrapSqliteException(Object error) {
  Object? current = error;
  for (var i = 0; i < 4 && current != null; i++) {
    if (current is SqliteException) return current;
    if (current is DriftRemoteException) {
      current = current.remoteCause;
    } else {
      break;
    }
  }
  return null;
}

/// Whether [error] is a SQLite `SQLITE_CONSTRAINT_UNIQUE` (2067) error,
/// directly or wrapped in [DriftRemoteException].
bool isSqliteUniqueConstraintError(Object error) =>
    unwrapSqliteException(error)?.extendedResultCode ==
    SqlExtendedError.SQLITE_CONSTRAINT_UNIQUE;
