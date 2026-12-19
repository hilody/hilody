import 'package:logging/logging.dart';

import '../../../../database/database.dart';
import '../../../../foundation/async/cancel_token.dart';
import '../../../../foundation/result.dart';
import '../../../../storage/domain/cloud/storage_provider.dart';
import '../../scan/native_cover_import.dart';
import '../cloud_cover_import.dart';

final _log = Logger('library.cloud.webdav_browse_cover_import');

/// Imports sidecar artwork for browsed WebDAV tracks into the shared cover
/// cache. Concurrent calls for the same `(sourceId, coverSrc)` share work.
class WebDavBrowseCoverImport {
  WebDavBrowseCoverImport(
    this.db,
    this.outDir, {
    this.importer = const RustCoverImporter(),
  });

  final AppDatabase db;
  final String outDir;
  final CoverImporter importer;
  final _pending = <(int, String), Future<void>>{};

  Future<void> load(
    int sourceId, {
    required String coverLocator,
    required String coverSrc,
    required StorageProvider provider,
    required CancelToken cancel,
  }) {
    final key = (sourceId, coverSrc);
    return _pending.putIfAbsent(
      key,
      () => _load(sourceId, coverLocator, coverSrc, provider, cancel)
          .whenComplete(() {
            _pending.remove(key);
          }),
    );
  }

  Future<void> _load(
    int sourceId,
    String coverLocator,
    String coverSrc,
    StorageProvider provider,
    CancelToken cancel,
  ) async {
    try {
      final fetched = await provider.fetchCover(coverLocator, cancel: cancel);
      if (cancel.isCancelled) return;
      final bytes = switch (fetched) {
        Ok(:final value) => value,
        Err() => null,
      };
      if (bytes == null || bytes.isEmpty || cancel.isCancelled) return;
      await importCloudCoverBytes(
        db: db,
        outDir: outDir,
        importer: importer,
        tempPrefix: 'webdav-cover-',
        bytes: bytes,
        sourceId: sourceId,
        sourceKind: SourceKind.webdav,
        coverSrc: coverSrc,
        cancel: cancel,
        onlyWhenMissing: true,
      );
    } on Exception catch (e) {
      _log.warning('webdav browse cover import failed (${e.runtimeType})');
    }
  }
}
