import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../database/tables.dart';
import '../../extension/domain/local_copies.dart';
import '../../media/domain/track_id.dart';
import '../domain/playable.dart';
import '../domain/remote_origin.dart';
import 'stream_proxy/media_sniff.dart';
import 'stream_proxy/proxy_limits.dart';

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
    this._typeOf = _fileType,
    this._sniff = _fileFormat,
    this._timer = Timer.new,
    this._lapsed = _neverLapsed,
    this._lockedPlugins = _noLocks,
  });

  static Future<Set<String>> _noLocks() async => const {};

  static bool _neverLapsed(String kind) => false;

  /// One limit for a whole batch of files: a sleeping or hung disk keeps the
  /// inner answers instead of holding the player.
  static const _fileTimeout = Duration(seconds: 2);

  static Future<FileSystemEntityType> _fileType(String path) =>
      FileSystemEntity.type(path, followLinks: false);

  final PlayableResolver _inner;
  final DatabaseConnectionUser _db;
  final LocalCopies _copies;
  final String _dataDir;
  final Future<FileSystemEntityType> Function(String path) _typeOf;
  final Future<String?> Function(String path, int size) _sniff;
  final Timer Function(Duration, void Function()) _timer;

  /// Whether sources of this kind are blocked only because the licence
  /// lapsed: their kept songs still play.
  final bool Function(String kind) _lapsed;

  /// The install ids of the plugins locked now. A stream answer does not prove
  /// that its plugin is open.
  final Future<Set<String>> Function() _lockedPlugins;

  /// Track id -> the copy that did not open in this run. A new entry from the
  /// keeper is tried again, once: after two refusals the track streams until
  /// the app restarts.
  final _refused = <int, LocalCopyFile>{};
  final _refusals = <int, int>{};

  /// Path -> what passed the format check, so each file is read once a run.
  final _passed = <String, (int, DateTime, String)>{};

  /// Queue entry -> its refused copy, until something shows whether the file
  /// or the engine was at fault.
  final _suspects = <int, LocalCopy>{};

  /// [copy] of the queue entry [entryId] did not open: its stream answers from
  /// this call on. The keeper hears of it only if the file is gone, or once
  /// [streamOpened] shows the engine can play the entry.
  Future<void> refuse(LocalCopy copy, int entryId) async {
    _refuse(copy.trackId, copy.file);
    _suspects[entryId] = copy;
    try {
      if (await _typeOf(copy.path) == FileSystemEntityType.notFound) {
        _report(copy);
      }
    } on FileSystemException catch (e) {
      _log.fine('refused copy not checked: ${e.runtimeType}');
    }
  }

  void _refuse(int trackId, LocalCopyFile file) {
    // Player, waveform and lyrics may all ask about it at once: one refusal.
    if (identical(_refused[trackId], file)) return;
    _refused[trackId] = file;
    _refusals[trackId] = (_refusals[trackId] ?? 0) + 1;
  }

  /// [copy] opened: an older refusal says nothing about this file.
  void copyOpened(LocalCopy copy) =>
      _suspects.removeWhere((_, c) => c.trackId == copy.trackId);

  /// The stream of the queue entry [entryId] opened.
  void streamOpened(int entryId) {
    final copy = _suspects[entryId];
    if (copy != null) _report(copy);
  }

  /// Tells the keeper once, and only while it still offers the same file.
  void _report(LocalCopy copy) {
    if (!_suspects.containsValue(copy)) return;
    _suspects.removeWhere((_, c) => c.trackId == copy.trackId);
    _tellBroken(copy.trackId, copy.file);
  }

  void _tellBroken(int trackId, LocalCopyFile file) {
    final now = _copies.ready[trackId];
    if (now?.fileName != file.fileName || now?.format != file.format) return;
    try {
      _copies.reportBroken(trackId);
    } on Object catch (e) {
      _log.warning('reportBroken failed: ${e.runtimeType}');
    }
  }

  /// Only a stream, a remote track that cannot stream now, or one of a locked
  /// source (kept only when the lock is a lapse). The track of a removed
  /// plugin is never replaced.
  static bool _replaceable(Playable? got) => switch (got) {
    RemoteStream() => true,
    Unplayable(reason: UnplayableReason.remote) => true,
    Unplayable(reason: UnplayableReason.sourceLocked) => true,
    Unplayable(reason: UnplayableReason.proLocked) => true,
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
          (_refusals[id.value] ?? 0) < 2 &&
          _replaceable(got)) {
        wanted[id.value] = file;
      }
    }
    if (wanted.isEmpty) return answers;
    // The app's own check: a removed account answers like a lost network.
    final rows = await _db
        .customSelect(
          'SELECT t.id, t.duration_ms, s.kind, s.root FROM tracks t '
          'JOIN sources s ON s.id = t.source_id '
          'WHERE t.id IN (${List.filled(wanted.length, '?').join(', ')}) '
          'AND s.deleted_at IS NULL AND s.kind != ? '
          'AND t.status IN (?, ?)',
          variables: [
            for (final id in wanted.keys) Variable.withInt(id),
            Variable.withString(SourceKind.local),
            Variable.withString(TrackStatus.present),
            Variable.withString(TrackStatus.remote),
          ],
        )
        .get();
    // Null: not known, and then no plugin track is replaced.
    Set<String>? locked = const {};
    if (rows.any((r) => r.read<String>('kind') == SourceKind.plugin)) {
      try {
        locked = await _lockedPlugins().timeout(_fileTimeout);
      } on Object catch (e) {
        _log.warning('reading the locked plugins failed: ${e.runtimeType}');
        locked = null;
      }
    }
    final out = {...answers};
    final late = Completer<bool?>();
    final timer = _timer(_fileTimeout, () => late.complete(null));
    try {
      await Future.wait([
        for (final row in rows)
          () async {
            final id = row.read<int>('id');
            final file = wanted[id]!;
            final kind = row.read<String>('kind');
            final plugin = kind == SourceKind.plugin;
            if (plugin && locked == null) return;
            final isLocked = switch (answers[TrackId(id)]) {
              Unplayable(
                reason: UnplayableReason.sourceLocked ||
                    UnplayableReason.proLocked,
              ) =>
                true,
              _ => plugin && locked!.contains(row.readNullable<String>('root')),
            };
            if (isLocked && !_lapsed(kind)) return;
            final path = _pathOf(id, file);
            if (path == null) return;
            final good = await Future.any([
              _check(path, file.format),
              late.future,
            ]);
            if (good == null) return;
            if (!good) {
              // The bytes themselves are wrong, and mpv may neither open nor
              // fail such a file.
              _refuse(id, file);
              _tellBroken(id, file);
              return;
            }
            out[TrackId(id)] = LocalCopy(
              path,
              row.readNullable<int>('duration_ms'),
              trackId: id,
              file: file,
            );
          }(),
      ]);
    } finally {
      timer.cancel();
    }
    return out;
  }

  /// Whether the file at [path] is a plain file holding [format]; null when
  /// that cannot be told.
  Future<bool?> _check(String path, String format) async {
    try {
      if (await _typeOf(path) != FileSystemEntityType.file) return null;
      final stat = await File(path).stat();
      final seen = (stat.size, stat.modified, format);
      if (_passed[path] == seen) return true;
      if (await _sniff(path, stat.size) != format) return false;
      _passed[path] = seen;
      return true;
    } on FileSystemException {
      return null;
    }
  }

  /// The format of the file's first bytes, read as far as the sniff asks.
  static Future<String?> _fileFormat(String path, int size) async {
    const limits = ProxyLimits();
    final file = await File(path).open();
    try {
      final head = BytesBuilder();
      var wanted = limits.markerScan;
      while (true) {
        final chunk = await file.read(wanted - head.length);
        head.add(chunk);
        final result = sniffMedia(
          head.toBytes(),
          total: size,
          allowed: cloudSniffFormats,
          // Scanned when the copy was made; here it would hold the UI thread
          // for every file of a batch.
          scanPlaylists: false,
        );
        if (result is SniffFormat) return result.format;
        if (result is! SniffNeedMore ||
            chunk.isEmpty ||
            result.atLeast > limits.maxTagBytes + 2 * limits.markerScan) {
          return null;
        }
        wanted = result.atLeast;
      }
    } finally {
      await file.close();
    }
  }

  /// The path of [file], or null unless it is `<trackId>.<extension>` directly
  /// in the copies folder, with a format the engine can be pinned to. The
  /// folder itself may be a link (another disk); [_check] rejects a file that
  /// is one.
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
    return p.join(_dataDir, localCopiesDirName, name);
  }
}
