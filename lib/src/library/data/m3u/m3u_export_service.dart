import 'dart:convert';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../../database/database.dart';
import '../../../foundation/path/posix_path.dart';
import '../../../foundation/result.dart';
import '../../../media/domain/track_id.dart';
import '../../../platform/domain/document_picker.dart';
import '../../../storage/domain/m3u/m3u_relative_path.dart';
import '../../../storage/domain/m3u/m3u_write.dart';
import 'm3u_export_entries.dart';
import 'm3u_results.dart';

final _log = Logger('library.m3u');

/// Writes a playlist to [target] as an extended M3U file.
class M3uExportService {
  M3uExportService(
    this._db,
    this._picker,
    this._canonicalize, {
    this.iosDocuments,
  });

  final Future<String> Function()? iosDocuments;

  final AppDatabase _db;
  final DocumentPicker _picker;
  final Future<String> Function(String) _canonicalize;

  /// [relative] uses Documents on iOS and the target folder elsewhere.
  /// Rows with no file of their own (remote, CUE) and lines the writer
  /// cannot express count as skipped. Failures discard any created target.
  Future<Result<M3uExportResult, M3uExportError>> exportPlaylist(
    String playlistUid,
    DocumentDestination target, {
    required bool relative,
  }) =>
      _guarded(target, () => loadM3uExportEntries(_db, playlistUid), relative);

  /// Writes the songs [trackIds], in that order, to [target]: the same file
  /// as a playlist's, for a list that is not one (Most played, History).
  /// Rows with no file of their own are counted in `skipped` as in
  /// [exportPlaylist].
  Future<Result<M3uExportResult, M3uExportError>> exportTracks(
    List<TrackId> trackIds,
    DocumentDestination target, {
    required bool relative,
  }) => _guarded(
    target,
    () =>
        loadM3uExportEntriesByTracks(_db, [for (final t in trackIds) t.value]),
    relative,
  );

  Future<Result<M3uExportResult, M3uExportError>> _guarded(
    DocumentDestination target,
    Future<List<M3uExportEntry>?> Function() load,
    bool relative,
  ) async {
    try {
      return await _export(load, target, relative);
    } on Object {
      // Unexpected failure: give the created target up, then let it surface.
      await _discardQuietly(target);
      rethrow;
    }
  }

  Future<Result<M3uExportResult, M3uExportError>> _export(
    Future<List<M3uExportEntry>?> Function() load,
    DocumentDestination target,
    bool relative,
  ) async {
    final entries = await load();
    if (entries == null) return _fail(target, M3uExportError.playlistGone);
    String? dir;
    if (relative) {
      if (target is ExportCopy) {
        dir = await iosDocuments?.call();
      } else if (target case SaveTarget(localPath: final local?)) {
        dir = await _canonicalize(p.posix.dirname(local));
      }
      if (dir == null) return _fail(target, M3uExportError.folderUnknown);
    }
    final items = <M3uWriteItem>[];
    final noFile = <int>{}, writtenIds = <int>{}, badIds = <int>{};
    for (final e in entries) {
      final path = e.absolutePath;
      if (path == null) {
        noFile.add(e.trackId);
        continue;
      }
      final item = M3uWriteItem(
        path: dir == null || (target is ExportCopy && !isPathInside(path, dir))
            ? path
            : relativeM3uPath(dir, path),
        title: e.title,
        artist: e.artist,
        durationMs: e.durationMs,
      );
      items.add(item);
      // The writer's verdict depends on the item alone, so test it per song.
      if (writtenIds.contains(e.trackId) || badIds.contains(e.trackId)) {
        continue;
      }
      (writeM3u([item]).skipped == 0 ? writtenIds : badIds).add(e.trackId);
    }
    final written = writeM3u(items);
    final bytes = utf8.encode(written.text);
    final String fileName;
    switch (target) {
      case ExportCopy(:final suggestedName):
        final export = _picker.exportDocument;
        if (export == null) return const Err(M3uExportError.writeFailed);
        final saved = await export(suggestedName, bytes);
        if (saved == null) return const Err(M3uExportError.cancelled);
        fileName = saved;
      case SaveTarget(:final name):
        final wrote = await _picker.write(target, bytes);
        if (wrote is Err) return _fail(target, M3uExportError.writeFailed);
        fileName = name;
    }
    return Ok(
      M3uExportResult(
        fileName: fileName,
        written: writtenIds.length,
        skipped: noFile.length + badIds.length,
      ),
    );
  }

  Future<Result<M3uExportResult, M3uExportError>> _fail(
    DocumentDestination target,
    M3uExportError error,
  ) async {
    await _discardQuietly(target);
    return Err(error);
  }

  Future<void> _discardQuietly(DocumentDestination target) async {
    if (target is! SaveTarget) return;
    try {
      await _picker.discard(target);
    } on Object catch (e, st) {
      _log.warning('discarding the export target failed', e, st);
    }
  }
}
