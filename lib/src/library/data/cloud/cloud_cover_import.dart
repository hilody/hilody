import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;

import '../../../database/database.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../media/domain/cover_colors.dart' as media;
import '../../domain/scan/scan_versions.dart';
import '../scan/native_cover_import.dart';

/// Imports downloaded cloud artwork [bytes] into the shared cover cache, stores
/// extracted palette colors, and updates matching live tracks for [sourceId]
/// and [coverSrc] in one transaction.
Future<void> importCloudCoverBytes({
  required AppDatabase db,
  required String outDir,
  required CoverImporter importer,
  required String tempPrefix,
  required Uint8List bytes,
  required int sourceId,
  required String sourceKind,
  required String coverSrc,
  required CancelToken cancel,
  bool onlyWhenMissing = false,
}) async {
  if (bytes.isEmpty || cancel.isCancelled) return;
  final dir = await Directory.systemTemp.createTemp(tempPrefix);
  try {
    final file = await File('${dir.path}/image').writeAsBytes(bytes);
    final result = await importer.import(path: file.path, outDir: outDir);
    final key = result.key;
    if (key == null || cancel.isCancelled) return;
    final colors = result.colors;
    final missingFilter = onlyWhenMissing ? 'AND cover_key IS NULL ' : '';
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
 WHERE source_id = ? ${missingFilter}AND id IN
 (SELECT track_id FROM track_details WHERE cover_src = ?)
 AND EXISTS (SELECT 1 FROM sources WHERE id = tracks.source_id
 AND deleted_at IS NULL AND kind = ?)
 ''',
        variables: [
          Variable(key),
          Variable(coverPassVersion),
          Variable(sourceId),
          Variable(coverSrc),
          Variable(sourceKind),
        ],
        updates: {db.tracks},
      );
    });
  } finally {
    await dir.delete(recursive: true);
  }
}
