import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../../database/tables.dart';
import '../../../foundation/ids/stable_uid.dart';
import '../../../foundation/result.dart';
import '../../domain/net/net_policy.dart';
import '../../domain/package/image_header.dart';
import '../../domain/package/package_limits.dart';
import '../../domain/skins/skin_manifest.dart';
import '../net/fetcher.dart';
import '../repos/repo_address_guard.dart';
import '../store/plugin_package_cache.dart' show isPlainFile;
import 'skin_files.dart';

final _log = Logger('skin_previews');

/// Maximum in-memory preview bytes (LRU).
const skinPreviewMemoryMaxBytes = 8 * 1024 * 1024;

/// Maximum on-disk preview cache bytes under `<cacheDir>/skin-previews/`.
const skinPreviewDiskMaxBytes = 16 * 1024 * 1024;

/// Maximum concurrent preview downloads.
const skinPreviewMaxConcurrent = 4;

/// Retry backoff after a failed preview fetch.
const skinPreviewRetryAfter = Duration(seconds: 60);

/// Catalog and installed skin preview image cache (red team H5).
///
/// Catalog previews download through [HttpFetcher] under [NetPolicy.skinPreview]
/// (100 KiB cap) and [RepoAddressGuard] (repo address rules), pass a header
/// check (static PNG/WebP, ≤ 100 KiB, ≤ 2048 px) before caching or returning,
/// and persist on disk keyed by URL + optional `sha256` / `size`. Calling
/// [onRefreshAll] clears failures and cached previews so `refreshAll` picks up
/// fresh images.
class SkinPreviewCache {
  SkinPreviewCache({
    required this._fetcher,
    required this._guard,
    required this._files,
    required Directory cacheDir,
    this._memoryMaxBytes = skinPreviewMemoryMaxBytes,
    this._diskMaxBytes = skinPreviewDiskMaxBytes,
    this._retryAfter = skinPreviewRetryAfter,
    this._maxConcurrent = skinPreviewMaxConcurrent,
    DateTime Function()? clock,
  }) : cacheRoot = Directory('${cacheDir.path}/skin-previews'),
       _clock = clock ?? DateTime.now;

  final HttpFetcher _fetcher;
  final RepoAddressGuard _guard;
  final SkinFiles _files;
  final Directory cacheRoot;
  final int _memoryMaxBytes;
  final int _diskMaxBytes;
  final Duration _retryAfter;
  final int _maxConcurrent;
  final DateTime Function() _clock;

  final _memory = <String, Uint8List>{};
  var _memoryBytes = 0;
  final _loading = <String, Future<Uint8List?>>{};
  final _failedAt = <String, DateTime>{};
  var _running = 0;
  final _queue = Queue<Completer<void>>();
  var _generation = 0;

  /// In-memory cached bytes (for tests and diagnostics).
  int get cachedBytes => _memoryBytes;

  /// Fetches or returns the cached catalog preview image at [url] for [repo].
  /// Including [sha256] and/or [size] busts the cache automatically when the
  /// skin's catalog entry changes.
  Future<Uint8List?> catalogPreview(
    PluginRepoRow repo,
    Uri url, {
    String? sha256,
    int? size,
  }) {
    final key = _cacheKey(repo.id, url, sha256: sha256, size: size);
    final hit = _memory.remove(key);
    if (hit != null) {
      _memory[key] = hit;
      return Future.value(hit);
    }
    final failed = _failedAt[key];
    if (failed != null) {
      if (_clock().difference(failed) < _retryAfter) return Future.value();
      _failedAt.remove(key);
    }
    final gen = _generation;
    return _loading[key] ??= _load(key, repo, url, gen).whenComplete(() {
      _loading.remove(key);
    });
  }

  /// Reads the installed preview image of [row] from its package folder.
  Future<Uint8List?> installedPreview(
    SkinRow row,
    SkinManifest manifest, {
    required bool dark,
  }) => _files.readSeekbarPreview(row, manifest, dark: dark);

  /// Clears remembered failures only.
  void clearFailures() => _failedAt.clear();

  /// Hook invoked by `RepoRefresher.refreshAll`: clears failure memos,
  /// in-memory cache, and disk cache files so previews refresh with catalogs.
  Future<void> onRefreshAll() async {
    _generation++;
    _failedAt.clear();
    _memory.clear();
    _memoryBytes = 0;
    try {
      if (await cacheRoot.exists()) {
        await cacheRoot.delete(recursive: true);
      }
    } on FileSystemException catch (error) {
      _log.warning('Clearing skin preview cache failed: ${error.runtimeType}');
    }
  }

  /// Disk cache file path for a catalog preview (for tests and internal use).
  File diskFileFor(int repoId, Uri url, {String? sha256, int? size}) =>
      _diskFile(_cacheKey(repoId, url, sha256: sha256, size: size));

  String _cacheKey(int repoId, Uri url, {String? sha256, int? size}) =>
      '$repoId\n$url\n${sha256 ?? ''}\n${size ?? ''}';

  File _diskFile(String key) {
    final hash = stableHashHex(['skin-preview', key], 32);
    return File('${cacheRoot.path}/$hash.img');
  }

  Future<void> _acquire() {
    if (_running < _maxConcurrent) {
      _running++;
      return Future.value();
    }
    final turn = Completer<void>();
    _queue.add(turn);
    return turn.future;
  }

  void _release() {
    if (_queue.isNotEmpty) {
      _queue.removeFirst().complete();
    } else {
      _running--;
    }
  }

  Future<Uint8List?> _load(
    String key,
    PluginRepoRow repo,
    Uri url,
    int gen,
  ) async {
    final fromDisk = await _readDisk(key);
    if (fromDisk != null) {
      if (_generation == gen) _remember(key, fromDisk);
      return fromDisk;
    }
    await _acquire();
    try {
      return await _fetch(key, repo, url, gen);
    } finally {
      _release();
    }
  }

  Future<Uint8List?> _readDisk(String key) async {
    final file = _diskFile(key);
    try {
      if (!await isPlainFile(file.path) ||
          await file.length() > maxSkinPreviewBytes) {
        return null;
      }
      final bytes = await file.readAsBytes();
      if (!_isValidPreview(bytes)) return null;
      return bytes;
    } on FileSystemException {
      return null;
    }
  }

  Future<Uint8List?> _fetch(
    String key,
    PluginRepoRow repo,
    Uri url,
    int gen,
  ) async {
    try {
      final catalogKind = switch (await _guard.kindFor(repo)) {
        Ok(:final value) => value,
        Err() => null,
      };
      if (catalogKind == null) return _fail(key, gen);
      final got = await _fetcher.get(
        url,
        NetPolicy.skinPreview,
        catalogKind: catalogKind,
      );
      final bytes = switch (got) {
        Ok(:final value) => value.bytes,
        Err() => null,
      };
      if (bytes == null || !_isValidPreview(bytes)) return _fail(key, gen);
      if (_generation == gen) {
        _remember(key, bytes);
        await _writeDisk(key, bytes);
      }
      return bytes;
    } on Object catch (error) {
      _log.warning('Fetching a skin preview failed: ${error.runtimeType}');
      return _fail(key, gen);
    }
  }

  bool _isValidPreview(Uint8List bytes) =>
      bytes.length <= maxSkinPreviewBytes &&
      readPreviewImageHeader(bytes).problem == null;

  Uint8List? _fail(String key, int gen) {
    if (_generation == gen) _failedAt[key] = _clock();
    return null;
  }

  void _remember(String key, Uint8List bytes) {
    final prev = _memory.remove(key);
    if (prev != null) _memoryBytes -= prev.length;
    _memory[key] = bytes;
    _memoryBytes += bytes.length;
    while (_memoryBytes > _memoryMaxBytes && _memory.length > 1) {
      final oldest = _memory.keys.first;
      _memoryBytes -= _memory.remove(oldest)!.length;
    }
  }

  Future<void> _writeDisk(String key, Uint8List bytes) async {
    try {
      await cacheRoot.create(recursive: true);
      final target = _diskFile(key);
      final tmp = File('${target.path}.tmp-${_clock().millisecondsSinceEpoch}');
      try {
        final handle = await tmp.open(mode: FileMode.write);
        try {
          await handle.writeFrom(bytes);
          await handle.flush();
        } finally {
          await handle.close();
        }
        await tmp.rename(target.path);
      } on Object {
        if (await tmp.exists()) await tmp.delete();
        rethrow;
      }
      await _trimDisk();
    } on FileSystemException catch (error) {
      _log.fine('Caching a skin preview failed: ${error.runtimeType}');
    }
  }

  Future<void> _trimDisk() async {
    try {
      final files = <(File, int, DateTime)>[];
      var total = 0;
      await for (final entity in cacheRoot.list(followLinks: false)) {
        if (entity is! File || !entity.path.endsWith('.img')) continue;
        final stat = await entity.stat();
        files.add((entity, stat.size, stat.modified));
        total += stat.size;
      }
      if (total <= _diskMaxBytes) return;
      files.sort((a, b) => a.$3.compareTo(b.$3));
      for (final (file, size, _) in files) {
        if (total <= _diskMaxBytes) break;
        try {
          await file.delete();
          total -= size;
        } on FileSystemException {
          // Best-effort trim.
        }
      }
    } on FileSystemException {
      // Best-effort trim.
    }
  }
}
