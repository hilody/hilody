import '../cancel_token.dart';
import '../result.dart';
import 'scan_batch.dart';
import 'scan_capabilities.dart';
import 'scan_cursor.dart';
import 'scan_probe.dart';
import 'scan_scope.dart';
import 'scan_state_reader.dart';
import 'source_error.dart';

/// Optional capability implemented by accounts that support library scans.
abstract interface class RemoteScanProvider {
  /// Starts a scan pass; called once, before its first [probe]. [stored] is
  /// what an earlier pass measured, null when there is none. With [full] the
  /// provider measures again and uses [stored] only when that fails.
  void beginScan(ScanCapabilities? stored, {required bool full});

  Future<Result<ScanProbe, SourceError>> probe(
    String folderKey, {
    required CancelToken cancel,
  });

  Stream<ScanBatch> listAll(
    LibraryFolders scope, {
    ScanCursor? resume,
    required ScanStateReader state,
    required CancelToken cancel,
  });

  /// Fully list any requested key absent from the cursor.
  Stream<ScanBatch> listChanges(
    LibraryFolders scope,
    ScanCursor cursor, {
    required ScanStateReader state,
    required CancelToken cancel,
  });
}
