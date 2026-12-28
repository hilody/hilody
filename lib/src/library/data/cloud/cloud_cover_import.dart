import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;

import '../../../database/database.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../media/domain/cover_colors.dart' as media;
import '../../domain/cloud/cloud_versions.dart';
import '../../domain/scan/scan_versions.dart';
import '../scan/native_cover_import.dart';

/// Imports downloaded cloud artwork [bytes] into the shared cover cache, stores
/// extracted palette colors, and updates matching live tracks of [sourceId] in
/// one transaction: those of [coverSrc], or else the one at [locator], which
/// gets the key only while it has none. That is a source's small picture, so the
/// same statement marks the row as asked: a cover pass in between then keeps it.
Future<void> importCloudCoverBytes({
  required AppDatabase db,
  required String outDir,
  required CoverImporter importer,
  required String tempPrefix,
  required Uint8List bytes,
  required int sourceId,
  String? coverSrc,
  String? locator,
  required CancelToken cancel,
  bool onlyWhenMissing = false,
}) async {
  assert((coverSrc == null) != (locator == null));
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
      if (locator != null) {
        await db.customUpdate(
          'UPDATE tracks SET cover_key = ?, cover_error = NULL, '
          'cover_scan_version = '
          'CASE WHEN cover_scan_version >= ? THEN ? ELSE ? END '
          'WHERE source_id = ? AND locator = ? AND cover_key IS NULL',
          variables: [
            Variable(key),
            Variable(cloudCoverVersion),
            Variable(cloudThumbnailAsked),
            Variable(cloudThumbnailBeforePass),
            Variable(sourceId),
            Variable(locator),
          ],
          updates: {db.tracks},
        );
        return;
      }
      await db.customUpdate(
        '''
 UPDATE tracks SET cover_key = ?, cover_scan_version = ?, cover_error = NULL
 WHERE source_id = ? ${missingFilter}AND id IN
 (SELECT track_id FROM track_details WHERE cover_src = ?)
 AND EXISTS (SELECT 1 FROM sources WHERE id = tracks.source_id
 AND deleted_at IS NULL)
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
}
