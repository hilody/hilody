import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:logging/logging.dart';

import '../../../../database/database.dart';
import '../../../../foundation/async/cancel_token.dart';
import '../../../../media/domain/cover_colors.dart' as media;
import '../../../../storage/data/subsonic/subsonic_client.dart';
import '../../../domain/scan/scan_versions.dart';
import '../../scan/native_cover_import.dart';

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
      final dir = await Directory.systemTemp.createTemp('subsonic-');
      try {
        final file = await File('${dir.path}/image').writeAsBytes(bytes);
        final result = await importer.import(path: file.path, outDir: outDir);
        final key = result.key;
        if (key == null || cancel.isCancelled) return;
        final colors = result.colors;
        // Match current references at completion, even if the album changed
        // while the image was downloading.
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
 WHERE source_id = ? AND id IN
 (SELECT track_id FROM track_details WHERE cover_src = ?)
 AND EXISTS (SELECT 1 FROM sources WHERE id = tracks.source_id
 AND deleted_at IS NULL AND kind = 'subsonic')
 ''',
            variables: [
              Variable(key),
              Variable(coverPassVersion),
              Variable(sourceId),
              Variable(ref),
            ],
            updates: {db.tracks},
          );
        });
      } finally {
        await dir.delete(recursive: true);
      }
    } on Exception catch (e) {
      // Missing artwork, offline servers and native import failures are optional.
      _log.warning('subsonic cover import failed (${e.runtimeType})');
    }
  }
}
