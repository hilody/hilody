import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:logging/logging.dart';

import '../../../../database/database.dart';
import '../../../../foundation/async/cancel_token.dart';
import '../../../../foundation/result.dart';
import '../../../../media/domain/cover_colors.dart' as media;
import '../../../../storage/domain/cloud/storage_provider.dart';
import '../../../domain/scan/scan_versions.dart';
import '../../scan/native_cover_import.dart';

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
      final dir = await Directory.systemTemp.createTemp('webdav-cover-');
      try {
        final file = await File('${dir.path}/image').writeAsBytes(bytes);
        final result = await importer.import(path: file.path, outDir: outDir);
        final key = result.key;
        if (key == null || cancel.isCancelled) return;
        final colors = result.colors;
        await db.transaction(() async {
          if (key.isNotEmpty && colors != null && colors.palette.isNotEmpty) {
            await upsertCoverColors(
              db,
              coverKey: key,
              seed: colors.seed,
              colors: colors.palette,
              version: media.coverColorsVersion,
              now: DateTime.now().millisecondsSinceEpoch,
            );
          }
          await db.customUpdate(
            '''
 UPDATE tracks SET cover_key = ?, cover_scan_version = ?, cover_error = NULL
 WHERE source_id = ? AND cover_key IS NULL AND id IN
 (SELECT track_id FROM track_details WHERE cover_src = ?)
 AND EXISTS (SELECT 1 FROM sources WHERE id = tracks.source_id
 AND deleted_at IS NULL AND kind = 'webdav')
 ''',
            variables: [
              Variable(key),
              Variable(coverPassVersion),
              Variable(sourceId),
              Variable(coverSrc),
            ],
            updates: {db.tracks},
          );
        });
      } finally {
        await dir.delete(recursive: true);
      }
    } on Exception catch (e) {
      _log.warning('webdav browse cover import failed (${e.runtimeType})');
    }
  }
}
