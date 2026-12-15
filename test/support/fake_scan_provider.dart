import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/storage/domain/cloud/remote_entry.dart';
import 'package:kanaru/src/storage/domain/cloud/remote_scan_provider.dart';
import 'package:kanaru/src/storage/domain/cloud/scan_batch.dart';
import 'package:kanaru/src/storage/domain/cloud/scan_cursor.dart';
import 'package:kanaru/src/storage/domain/cloud/scan_probe.dart';
import 'package:kanaru/src/storage/domain/cloud/scan_scope.dart';
import 'package:kanaru/src/storage/domain/cloud/scan_state_reader.dart';
import 'package:kanaru/src/storage/domain/cloud/source_error.dart';
import 'package:kanaru/src/storage/domain/cloud/storage_provider.dart';

/// Each fixture represents one library root, including its descendants.
class FakeScanProvider implements StorageProvider, RemoteScanProvider {
  FakeScanProvider({
    required this.files,
    this.changes = const {},
    this.incomplete = const {},
    this.probes = const {},
  });

  final Map<String, List<RemoteEntry>> files;
  final Map<String, List<RemoteEntry>> changes;
  final Set<String> incomplete;
  final Map<String, ScanProbe> probes;

  @override
  Future<Result<ScanProbe, SourceError>> probe(
    String folderKey, {
    required CancelToken cancel,
  }) async {
    if (cancel.isCancelled) {
      return Err(const SourceError(SourceErrorKind.cancelled));
    }
    final probe = probes[folderKey];
    if (probe == null) return Err(const SourceError(SourceErrorKind.notFound));
    return Ok(probe);
  }

  @override
  Stream<ScanBatch> listAll(
    LibraryFolders scope, {
    ScanCursor? resume,
    required ScanStateReader state,
    required CancelToken cancel,
  }) => _list(scope, null, cancel);

  @override
  Stream<ScanBatch> listChanges(
    LibraryFolders scope,
    ScanCursor cursor, {
    required ScanStateReader state,
    required CancelToken cancel,
  }) => _list(scope, cursor, cancel);

  Stream<ScanBatch> _list(
    LibraryFolders scope,
    ScanCursor? cursor,
    CancelToken cancel,
  ) async* {
    for (final key in scope.keys) {
      if (cancel.isCancelled) {
        throw const SourceError(SourceErrorKind.cancelled);
      }
      final delta = cursor?.folders.containsKey(key) == true
          ? changes[key]
          : null;
      final entries = delta ?? files[key];
      if (entries == null) continue;
      yield ScanBatch(
        entries: entries,
        completeScope: delta != null || incomplete.contains(key)
            ? null
            : LibraryFolders([key]),
      );
    }
  }

  /// Fail on unrelated storage calls unless a test overrides them.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
