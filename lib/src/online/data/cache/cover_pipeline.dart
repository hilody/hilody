import 'dart:io';
import 'dart:typed_data';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../../foundation/result.dart';
import '../../../library/data/scan/native_cover_import.dart';
import '../../../media/domain/cover_files.dart';
import '../../../media/domain/remote_covers.dart';
import '../../../plugins/data/net/plugin_http.dart';
import '../proxy/install_view.dart';
import '../../../playback/data/stream_proxy/proxy_limits.dart';
import 'cover_failures.dart';
import 'cover_fetch.dart';
import 'cover_job.dart';
import 'cover_verdicts.dart';
import 'disk_lru.dart';

final _log = Logger('online.cover');

/// The slow half of a load, once the job holds a queue slot and the install
/// passed the gate: download, import (decode and resize to a 256 px and a
/// 1024 px JPEG, in Rust), move into the cache. Nothing here prints an id or a
/// link.
class CoverPipeline {
  CoverPipeline({
    required this.client,
    required this.importer,
    required this.lru,
    required this.memory,
    required this.limits,
    required this.now,
    this.importTimeout = const Duration(seconds: 60),
  });

  final PluginHttpClient client;
  final CoverImporter importer;
  final DiskLru lru;
  final CoverFailureMemory memory;
  final ProxyLimits limits;
  final DateTime Function() now;

  /// A native import that takes longer is treated as a temporary failure, so
  /// one stuck call cannot hold a queue slot for good.
  final Duration importTimeout;

  RemoteCoverNone _later() => RemoteCoverNone(retryAt: now().add(memory.pause));

  /// Stores the cover at [url] for [job] under [group]; [onStored] runs once
  /// the files are indexed.
  Future<RemoteCoverResult> fetchAndStore({
    required CoverJob job,
    required String url,
    required InstallView view,
    required String group,
    required void Function() onStored,
  }) async {
    final fetched = await fetchCover(
      url,
      site: view.site,
      client: client,
      cancel: job.cancel,
      limits: limits,
    );
    final Uint8List bytes;
    switch (fetched) {
      case Err(:final error):
        if (error == CoverFetchFailure.cancelled) {
          return const RemoteCoverNone();
        }
        // A job cancelled meanwhile (its install was removed) records nothing:
        // the failure would outlive the install it belongs to.
        if (job.cancelled) return const RemoteCoverNone();
        memory.record(job.installId, job.itemKey, url, error);
        _log.fine('cover fetch failed: ${error.name}');
        return error.definite ? const RemoteCoverNone() : _later();
      case Ok(:final value):
        bytes = value;
    }
    if (job.cancelled) return const RemoteCoverNone();
    final tmp = await lru.newTempDir(group);
    if (tmp == null) return const RemoteCoverNone();
    try {
      return await _importAndCommit(job, url, bytes, tmp, group, onStored);
    } finally {
      await removeCoverEntity(tmp);
    }
  }

  Future<RemoteCoverResult> _importAndCommit(
    CoverJob job,
    String url,
    Uint8List bytes,
    Directory tmp,
    String group,
    void Function() onStored,
  ) async {
    final source = File(p.join(tmp.path, 'source'));
    try {
      await source.writeAsBytes(bytes, flush: true);
    } on FileSystemException {
      return _later();
    }
    if (job.cancelled) return const RemoteCoverNone();
    final CoverImportResult imported;
    try {
      imported = await importer
          .import(path: source.path, outDir: tmp.path)
          .timeout(importTimeout);
    } on Object catch (e) {
      // The native library may be unavailable; not the image's fault.
      _log.warning('cover import failed (${e.runtimeType})');
      return _later();
    }
    final key = imported.key;
    if (key == null || !isCoverKey(key)) {
      // Only a verdict on the image is final. I/O errors (a full disk, a moved
      // folder), timeouts and the like say nothing about the image.
      if (!isCoverImageVerdict(imported.failure?.kind)) return _later();
      if (job.cancelled) return const RemoteCoverNone();
      memory.record(
        job.installId,
        job.itemKey,
        url,
        CoverFetchFailure.badImage,
      );
      _log.fine('cover import refused');
      return const RemoteCoverNone();
    }
    if (job.cancelled) return const RemoteCoverNone();
    final hit = await lru.commit(
      group: group,
      item: job.itemKey,
      coverKey: key,
      thumbSource: p.join(tmp.path, coverRelativePath(key, CoverSize.thumb)),
      fullSource: p.join(tmp.path, coverRelativePath(key, CoverSize.full)),
    );
    if (hit == null) return _later();
    onStored();
    return RemoteCoverFiles(
      thumbPath: hit.thumbPath,
      fullPath: hit.fullPath,
      coverKey: hit.coverKey,
    );
  }
}
