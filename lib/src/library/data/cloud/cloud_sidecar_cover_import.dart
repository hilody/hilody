import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../domain/cloud/cloud_versions.dart';
import '../scan/native_cover_import.dart';
import 'cloud_cover_import.dart';
import 'range_tags/range_tag_reader.dart' show fileScoped, serverError;

final _log = Logger('library.cloud.webdav_browse_cover_import');

/// The most songs one pass over the Library asks for a small picture.
const maxListedCoversPerPass = 200;

/// Imports sidecar artwork and the source's small pictures into the shared cover
/// cache. Concurrent calls for the same picture share work.
class CloudSidecarCoverImport {
  CloudSidecarCoverImport(
    this.db,
    this.outDir, {
    this.importer = const RustCoverImporter(),
  });

  final AppDatabase db;
  final String outDir;
  final CoverImporter importer;
  final _pending = <(int, String), Future<void>>{};
  final _listed = <(int, String), Future<void>>{};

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
        coverSrc: coverSrc,
        cancel: cancel,
        onlyWhenMissing: true,
      );
    } on Exception catch (e) {
      _log.warning('webdav browse cover import failed (${e.runtimeType})');
    }
  }

  /// Stores the small picture the source has of the file at [locator], while its
  /// song has no cover. The answer, "none" too, is kept for this version of the
  /// file. Only for a locator the source answers with a picture, never one whose
  /// `fetchCover` reads the file. Throws [SourceError] when the source did not
  /// answer about the file: it is asked again another time.
  Future<void> loadListed(
    int sourceId,
    String locator,
    StorageProvider provider,
    CancelToken cancel,
  ) {
    final key = (sourceId, locator);
    return _listed.putIfAbsent(
      key,
      () => _loadListed(sourceId, locator, provider, cancel).whenComplete(() {
        _listed.remove(key);
      }),
    );
  }

  Future<void> _loadListed(
    int sourceId,
    String locator,
    StorageProvider provider,
    CancelToken cancel,
  ) async {
    final wanted = await db
        .customSelect(
          'SELECT 1 FROM tracks WHERE source_id = ? AND locator = ? '
          'AND cover_key IS NULL AND cover_scan_version NOT IN (?, ?, ?)',
          variables: [
            Variable(sourceId),
            Variable(locator),
            Variable(cloudThumbnailBeforePass),
            Variable(cloudThumbnailAsked),
            Variable(cloudCoverDeferred),
          ],
        )
        .get();
    if (wanted.isEmpty || cancel.isCancelled) return;
    Uint8List? bytes;
    switch (await provider.fetchCover(locator, cancel: cancel)) {
      case Ok(:final value):
        bytes = value;
      case Err(:final error):
        if (!fileScoped(error) || serverError(error)) throw error;
    }
    if (cancel.isCancelled) return;
    if (bytes != null) {
      await importCloudCoverBytes(
        db: db,
        outDir: outDir,
        importer: importer,
        tempPrefix: 'listed-cover-',
        bytes: bytes,
        sourceId: sourceId,
        locator: locator,
        cancel: cancel,
      );
    }
    if (cancel.isCancelled) return;
    await db.customUpdate(
      'UPDATE tracks SET cover_scan_version = '
      'CASE WHEN cover_scan_version >= ? THEN ? ELSE ? END '
      'WHERE source_id = ? AND locator = ? AND cover_scan_version <> ?',
      variables: [
        Variable(cloudCoverVersion),
        Variable(cloudThumbnailAsked),
        Variable(cloudThumbnailBeforePass),
        Variable(sourceId),
        Variable(locator),
        Variable(cloudCoverDeferred),
      ],
      updates: {db.tracks},
    );
  }

  /// [loadListed] for the Library songs whose file was read and holds no
  /// picture, one at a time and at most [maxListedCoversPerPass] of them: the
  /// pass shares the source with playback and holds the account's queue. Stops
  /// at the first answer the source refuses (a rate limit, the network): the
  /// next pass goes on with the rest, in another order, so that one song the
  /// source always refuses does not hold the others back.
  Future<void> loadMissingListed(
    int sourceId,
    ThumbnailProvider provider,
    CancelToken cancel,
  ) async {
    final rows = await db
        .customSelect(
          'SELECT locator FROM tracks WHERE source_id = ? '
          'AND cover_key IS NULL AND cover_scan_version = ? '
          'AND NOT $cloudTagsStaleSql '
          "AND (status = 'present' OR (status = 'remote' AND in_library = 1)) "
          'ORDER BY random() LIMIT ?',
          variables: [
            Variable(sourceId),
            Variable(cloudCoverVersion),
            Variable(maxListedCoversPerPass),
          ],
        )
        .get();
    for (final row in rows) {
      if (cancel.isCancelled) return;
      final locator = row.read<String>('locator');
      try {
        await loadListed(sourceId, locator, provider, cancel);
      } on SourceError catch (e) {
        _log.fine('listed cover pass stopped (${e.kind.name})');
        return;
      } on Exception catch (e) {
        _log.warning('listed cover import failed (${e.runtimeType})');
      }
    }
  }
}
