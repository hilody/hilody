import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnectionUser;
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../../database/cover_colors_store.dart';
import '../../../library/data/scan/native_cover_maker.dart';
import '../../../media/domain/cover_colors.dart';
import '../../../media/domain/cover_files.dart';
import '../../../media/domain/remote_cover_colors.dart';
import '../../../media/domain/remote_covers.dart';
import 'cover_verdicts.dart';
import 'disk_lru.dart' show removeCoverEntity;

final _log = Logger('online.cover');

/// Colours of cached plugin covers, from the same Rust call the scanner uses.
///
/// A stored `cover_colors` row of the current version answers at once.
/// Otherwise the cached thumb is copied into a scratch folder laid out like
/// the scanner's cache (`covers/thumb/<shard>/<rest>.jpg`), the native call
/// reads it there, and the result is stored under the content key (so a local
/// song with the same image shares the row). Nothing here prints a key, link
/// or path.
class OnlineCoverColors implements RemoteCoverColors {
  OnlineCoverColors({
    required this.db,
    required this.maker,
    required this.newScratchDir,
    required this.now,
    this.timeout = const Duration(seconds: 10),
    this.memory = 512,
  });

  final DatabaseConnectionUser db;
  final CoverMaker maker;

  /// Makes an empty folder for one computation; this class deletes it.
  final Future<Directory> Function() newScratchDir;

  /// Milliseconds since the epoch.
  final int Function() now;

  /// How long one caller waits for the native call.
  final Duration timeout;

  /// How many keys without colours are remembered for the run.
  final int memory;

  /// Keys that will never give colours (near-gray, or an image the decoder
  /// refuses), oldest first.
  final _noColors = <String>{};

  /// One computation per key. It outlives a caller that gave up waiting: it
  /// stores its late answer and removes its scratch folder only when the
  /// native call has really ended.
  final _inFlight = <String, Future<CoverColors?>>{};

  @override
  Future<CoverColors?> colorsOf(RemoteCoverFiles files) async {
    final key = files.coverKey;
    if (key == null || !isCoverKey(key)) return null;
    // The cleanup must not return the removed future: whenComplete would
    // wait for it, that is, for itself.
    final run = _inFlight[key] ??= _compute(key, files.thumbPath).whenComplete(
      () {
        _inFlight.remove(key);
      },
    );
    try {
      return await run.timeout(timeout, onTimeout: () => null);
    } on Object catch (e) {
      _log.warning('cover colours failed (${e.runtimeType})');
      return null;
    }
  }

  /// The end of the line of native calls: one runs at a time over all keys,
  /// so calls that outlive their callers' timeout cannot pile up on the
  /// shared Rust pool. A call keeps its place until it really returns.
  Future<void> _tail = Future.value();

  Future<T> _exclusive<T>(Future<T> Function() job) async {
    final before = _tail;
    final done = Completer<void>();
    _tail = done.future;
    await before;
    try {
      return await job();
    } finally {
      done.complete();
    }
  }

  /// Never throws.
  Future<CoverColors?> _compute(String key, String thumbPath) async {
    try {
      final stored = await _stored(key);
      if (stored != null) return stored;
      if (_noColors.contains(key)) return null;
      return await _exclusive(() => _fromThumb(key, thumbPath));
    } on Object catch (e) {
      _log.warning('cover colours failed (${e.runtimeType})');
      return null;
    }
  }

  Future<CoverColors?> _stored(String key) async {
    try {
      final row = await coverColorsFor(db, key);
      if (row != null && row.version >= coverColorsVersion) {
        return CoverColors(seed: row.seed, palette: row.colors);
      }
    } on Object catch (e) {
      // A failed read is not "no colours": compute anyway.
      _log.warning('cover colours read failed (${e.runtimeType})');
    }
    return null;
  }

  Future<CoverColors?> _fromThumb(String key, String thumbPath) async {
    Directory? scratch;
    try {
      scratch = await newScratchDir();
      final target = File(
        p.join(scratch.path, coverRelativePath(key, CoverSize.thumb)),
      );
      await target.parent.create(recursive: true);
      await File(thumbPath).copy(target.path);
      final reads = await maker.colorsFor(cacheDir: scratch.path, keys: [key]);
      final read = reads.where((r) => r.key == key).firstOrNull;
      if (read == null) return null;
      final error = read.error;
      if (error != null) {
        if (isCoverImageVerdict(error.kind)) _remember(key);
        _log.fine('cover colours refused: ${error.kind}');
        return null;
      }
      final colors = read.colors;
      if (colors == null || colors.palette.isEmpty) {
        _remember(key);
        return null;
      }
      await _store(key, colors);
      return colors;
    } on Object catch (e) {
      _log.warning('cover colours failed (${e.runtimeType})');
      return null;
    } finally {
      if (scratch != null) await removeCoverEntity(scratch);
    }
  }

  Future<void> _store(String key, CoverColors colors) async {
    try {
      await upsertCoverColors(
        db,
        coverKey: key,
        seed: colors.seed,
        colors: colors.palette,
        version: coverColorsVersion,
        now: now(),
      );
    } on Object catch (e) {
      // The colours are still returned for this run.
      _log.warning('cover colours not stored (${e.runtimeType})');
    }
  }

  void _remember(String key) {
    _noColors.add(key);
    while (_noColors.length > memory) {
      _noColors.remove(_noColors.first);
    }
  }
}
