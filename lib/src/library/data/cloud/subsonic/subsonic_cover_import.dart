import 'package:logging/logging.dart';

import '../../../../database/database.dart';
import '../../../../foundation/async/cancel_token.dart';
import '../../../../storage/data/subsonic/subsonic_client.dart';
import '../../scan/native_cover_import.dart';
import '../cloud_cover_import.dart';

final _log = Logger('library.cloud.subsonic_cover_import');

/// Call after committing cover_src. Concurrent adds on one account share work.
class SubsonicCoverImport {
  SubsonicCoverImport(
    this.db,
    this.outDir, {
    this.importer = const RustCoverImporter(),
  });
  final AppDatabase db;
  final String outDir;
  final CoverImporter importer;
  final _pending = <(int, String), Future<void>>{};

  Future<void> load(
    int sourceId,
    String ref,
    SubsonicClient client,
    CancelToken cancel,
  ) {
    final key = (sourceId, ref);
    return _pending.putIfAbsent(
      key,
      () => _load(sourceId, ref, client, cancel).whenComplete(() {
        _pending.remove(key);
      }),
    );
  }

  Future<void> _load(
    int sourceId,
    String ref,
    SubsonicClient client,
    CancelToken cancel,
  ) async {
    try {
      final bytes = await client.cover(ref, cancel);
      if (bytes == null || cancel.isCancelled) return;
      // Match current references at completion, even if the album changed
      // while the image was downloading.
      await importCloudCoverBytes(
        db: db,
        outDir: outDir,
        importer: importer,
        tempPrefix: 'subsonic-',
        bytes: bytes,
        sourceId: sourceId,
        sourceKind: SourceKind.subsonic,
        coverSrc: ref,
        cancel: cancel,
      );
    } on Exception catch (e) {
      // Missing artwork, offline servers and native import failures are optional.
      _log.warning('subsonic cover import failed (${e.runtimeType})');
    }
  }
}
