import 'dart:io';

import 'package:drift/drift.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../database/tables.dart';
import '../../extension/domain/local_copies.dart';
import '../../media/domain/track_id.dart';
import '../domain/playable.dart';
import '../domain/remote_origin.dart';
import 'stream_proxy/media_sniff.dart';

final _log = Logger('LocalCopyResolver');

/// Answers with the local copy of a remote track instead of its stream, when
/// the keeper has one that passes every check. It runs [_inner] first and
/// trusts the keeper for nothing: any doubt keeps the inner answer.
class LocalCopyResolver implements PlayableResolver {
  LocalCopyResolver(
    this._inner,
    this._db, {
    required this._copies,
    required this._dataDir,
  });

  final PlayableResolver _inner;
  final DatabaseConnectionUser _db;
  final LocalCopies _copies;
  final String _dataDir;

  /// Track id -> the copy that did not open in this run. A new entry from the
  /// keeper is tried again.
  final _refused = <int, LocalCopyFile>{};

  /// [copy] did not open: its stream answers from now on.
  void refuse(LocalCopy copy) {
    _refused[copy.trackId] = copy.file;
    try {
      _copies.reportBroken(copy.trackId);
    } on Object catch (e) {
      _log.warning('reportBroken failed: ${e.runtimeType}');
    }
  }

  /// Only a cloud stream, or a cloud track that cannot stream now. A plugin
  /// track is never replaced.
  static bool _replaceable(Playable? got) => switch (got) {
    RemoteStream(:final origin) => origin is CloudOrigin,
    Unplayable(reason: UnplayableReason.remote) => true,
    Unplayable(reason: UnplayableReason.missing, :final origin) =>
      origin is CloudOrigin,
    _ => false,
  };

  @override
  Future<Map<TrackId, Playable>> resolve(List<TrackId> ids) async {
    final answers = await _inner.resolve(ids);
    final ready = _copies.ready;
    final wanted = <int, LocalCopyFile>{};
    for (final MapEntry(key: id, value: got) in answers.entries) {
      final file = ready[id.value];
      if (file != null &&
          !identical(_refused[id.value], file) &&
          _replaceable(got)) {
        wanted[id.value] = file;
      }
    }
    if (wanted.isEmpty) return answers;
    // The app's own check: a removed account answers like a lost network.
    final rows = await _db
        .customSelect(
          'SELECT t.id, t.duration_ms FROM tracks t '
          'JOIN sources s ON s.id = t.source_id '
          'WHERE t.id IN (${List.filled(wanted.length, '?').join(', ')}) '
          'AND s.deleted_at IS NULL AND s.kind NOT IN (?, ?) '
          'AND t.status IN (?, ?)',
          variables: [
            for (final id in wanted.keys) Variable.withInt(id),
            Variable.withString(SourceKind.local),
            Variable.withString(SourceKind.plugin),
            Variable.withString(TrackStatus.present),
            Variable.withString(TrackStatus.remote),
          ],
        )
        .get();
    final out = {...answers};
    for (final row in rows) {
      final id = row.read<int>('id');
      final file = wanted[id]!;
      final path = _pathOf(id, file);
      if (path == null) continue;
      out[TrackId(id)] = LocalCopy(
        path,
        row.readNullable<int>('duration_ms'),
        trackId: id,
        file: file,
      );
    }
    return out;
  }

  /// The path of [file], or null unless it is `<trackId>.<extension>`, a plain
  /// file (not a link) directly in the copies folder, with a format the engine
  /// can be pinned to. The folder itself may be a link (another disk).
  String? _pathOf(int trackId, LocalCopyFile file) {
    final name = file.fileName;
    if (name.contains('/') || name.contains(r'\')) return null;
    final parts = name.split('.');
    if (parts.length != 2 ||
        parts[0] != '$trackId' ||
        parts[1].isEmpty ||
        parts[1] == 'partial' ||
        !cloudSniffFormats.contains(file.format)) {
      return null;
    }
    final path = p.join(_dataDir, localCopiesDirName, name);
    try {
      final type = FileSystemEntity.typeSync(path, followLinks: false);
      return type == FileSystemEntityType.file ? path : null;
    } on FileSystemException {
      return null;
    }
  }
}
