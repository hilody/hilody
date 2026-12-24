import 'remote_entry.dart';
import 'scan_cursor.dart';
import 'scan_scope.dart';
import 'scan_state_reader.dart';

/// Apply the checkpoint only after persisting this batch.
final class ScanBatch {
  const ScanBatch({
    this.entries = const [],
    this.nodes = const [],
    this.cursor,
    this.completeScope,
  });
  final List<RemoteEntry> entries;
  final List<ScanNode> nodes;
  final ScanCursor? cursor;

  /// Only requested roots listed cleanly to the end, without hitting a cap.
  /// Null gives no permission to mark unseen files missing.
  final LibraryFolders? completeScope;
}
