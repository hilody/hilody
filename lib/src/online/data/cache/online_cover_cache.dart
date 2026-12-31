import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:logging/logging.dart';

import '../../../database/app_database.dart';
import '../../../foundation/domain/stored_data.dart';
import '../../../library/data/scan/native_cover_import.dart';
import '../../../media/domain/remote_covers.dart';
import '../../../playback/data/remote_open_coordinator.dart'
    show OpenClock, SystemOpenClock;
import '../../../plugins/data/net/plugin_http.dart';
import '../../../plugins/data/store/plugin_rows.dart';
import '../proxy/lock_gate.dart';
import '../../../playback/data/stream_proxy/proxy_limits.dart';
import 'cover_failures.dart';
import 'cover_file_ops.dart';
import 'cover_job.dart';
import 'cover_installs.dart';
import 'cover_job_queue.dart';
import 'cover_names.dart';
import 'cover_pipeline.dart';
import 'disk_lru.dart';

final _log = Logger('online.cover');

/// Covers of plugin items on disk. A cached cover needs only a live install;
/// a download also needs the install unlocked, checked when the job starts
/// and again once it holds a slot. Removing a plugin cancels its jobs and
/// seals its folder: reads go on, nothing new is stored, and the covers no
/// library row needs are deleted. A ref of a song whose source is not live
/// (removed, or another account) only reads that source's folder.
class OnlineCoverCache implements RemoteCovers, StoredData {
  OnlineCoverCache({
    required PluginRows rows,
    required AppDatabase database,
    required Future<Set<String>> Function() lockedIds,
    required Directory root,
    required PluginHttpClient client,
    required CoverImporter importer,
    OpenClock clock = const SystemOpenClock(),
    ProxyLimits limits = const ProxyLimits(),
    int capBytes = 100 * 1024 * 1024,
    int sealedCapBytes = 100 * 1024 * 1024,
    CoverFileOps fileOps = const CoverFileOps(),
    int maxRunning = 4,
    Duration importTimeout = const Duration(seconds: 60),
  }) : _clock = clock,
       _gate = LockGate(lockedIds, clock: clock, limits: limits),
       _lru = DiskLru(
         root: root,
         capBytes: capBytes,
         sealedCapBytes: sealedCapBytes,
         files: fileOps,
         now: clock.now,
       ),
       _queue = CoverJobQueue(maxRunning: maxRunning),
       _memory = CoverFailureMemory(now: clock.now) {
    _pipeline = CoverPipeline(
      client: client,
      importer: importer,
      lru: _lru,
      memory: _memory,
      limits: limits,
      now: clock.now,
      importTimeout: importTimeout,
    );
    _installs = CoverInstalls(
      rows: rows,
      database: database,
      lru: _lru,
      memory: _memory,
      emit: _emit,
      cancelJobsOf: _cancelJobsOf,
      isClosed: () => _closed,
    );
  }

  final OpenClock _clock;
  final LockGate _gate;
  final DiskLru _lru;
  final CoverJobQueue _queue;
  final CoverFailureMemory _memory;
  late final CoverPipeline _pipeline;
  late final CoverInstalls _installs;
  final _changes = StreamController<RemoteCoverChange>.broadcast();
  final _jobs = <String, CoverJob>{};

  var _closed = false;

  @override
  Stream<RemoteCoverChange> get changes => _changes.stream;

  @override
  String get id => 'online.covers';

  @override
  Future<int> sizeBytes() async {
    await _lru.scan();
    return _lru.totalBytes;
  }

  /// Keeps the covers in use (see [DiskLru.clearUnheld]).
  @override
  Future<void> clear() => _lru.clearUnheld();

  @override
  String groupOf(String installId) => _installs.groupOf(installId);

  RemoteCoverNone _later() =>
      RemoteCoverNone(retryAt: _clock.now().add(_memory.pause));

  /// Completes when the start work and every folder step queued so far have
  /// ended: the sealed folders are trimmed, stale ones swept.
  @visibleForTesting
  Future<void> whenIdle() => _installs.whenIdle();

  /// A new empty scratch folder in the cache root (see
  /// [DiskLru.newRootTempDir]); the caller deletes it.
  Future<Directory> newScratchDir() => _lru.newRootTempDir();

  void _emit(RemoteCoverChange change) {
    if (!_closed) _changes.add(change);
  }

  @override
  RemoteCoverLoad load(RemoteCoverRef ref, {bool urgent = false}) {
    if (_closed) return DoneRemoteCoverLoad();
    final item = remoteCoverItemKey(ref);
    // A card carries no account: once the install is known it is the live
    // one's, so a card and a saved song of one live file plugin share a job.
    final account = ref.account ?? _installs.view(ref.installId)?.account;
    var job = _jobs[coverJobKey(item, account)];
    final isNew = job == null;
    if (job == null) {
      job = CoverJob(
        itemKey: item,
        installId: ref.installId,
        account: account,
        urgent: urgent,
        url: ref.url,
      );
      _jobs[job.key] = job;
    } else {
      job.url ??= ref.url;
      if (urgent && !job.urgent) {
        job.urgent = true;
        final slot = job.slot;
        if (slot != null) _queue.promote(slot);
      }
    }
    job.holders++;
    _lru.hold(item);
    if (isNew) unawaited(_run(job));
    return CoverLoadHandle(job, _release);
  }

  void _release(CoverJob job) {
    if (_closed) return;
    _lru.unhold(job.itemKey);
    job.holders--;
    if (job.holders <= 0 && !job.done.isCompleted) _cancelJob(job);
  }

  void _cancelJob(CoverJob job) {
    if (_jobs[job.key] == job) _jobs.remove(job.key);
    job.cancel.cancel();
    // A running job frees its slot in [_run], once its work has ended.
    job.slot?.leave();
    if (!job.done.isCompleted) job.done.complete(const RemoteCoverNone());
  }

  Future<void> _run(CoverJob job) async {
    RemoteCoverResult result = const RemoteCoverNone();
    try {
      result = await _process(job);
    } on Object catch (e) {
      _log.warning('cover load failed (${e.runtimeType})');
      result = _later();
    } finally {
      if (_jobs[job.key] == job) _jobs.remove(job.key);
      job.slot?.release();
      if (!job.done.isCompleted) {
        job.done.complete(job.cancelled ? const RemoteCoverNone() : result);
      }
    }
  }

  bool _stop(CoverJob job) => _closed || job.cancelled;

  Future<RemoteCoverResult> _process(CoverJob job) async {
    await _installs.ready;
    if (_stop(job)) return const RemoteCoverNone();
    final first = _installs.view(job.installId);
    final live =
        first != null && (job.account == null || job.account == first.account);
    if (!live) return _readOnly(job);
    final group = CoverInstalls.groupOfView(first);
    await _installs.openFolder(first);
    if (_stop(job)) return const RemoteCoverNone();
    final hit = await _lru.lookup(group, job.itemKey);
    if (_stop(job)) return const RemoteCoverNone();
    if (hit != null) return _files(hit);
    // The folder could not be reopened (the plugin row is unreadable): no
    // download into it, ask again later.
    if (_lru.needsReopen(group)) return _later();
    final url = job.url;
    if (url == null) return const RemoteCoverNone();
    final blocked = _memory.blocks(job.itemKey, url);
    if (blocked != null) return RemoteCoverNone(retryAt: blocked.retryAt);
    if (await _gate.locked(job.installId) != GateAnswer.free) return _later();
    if (_stop(job)) return const RemoteCoverNone();

    final slot = _queue.request(urgent: job.urgent);
    job.slot = slot;
    if (!await slot.granted || _stop(job)) return const RemoteCoverNone();

    // The wait may have been long: the install may be gone, installed again
    // or locked now. The view read after the answer is the one the fetch uses.
    final answer = await _gate.locked(job.installId);
    if (_stop(job)) return const RemoteCoverNone();
    final view = _installs.view(job.installId);
    if (view == null || CoverInstalls.groupOfView(view) != group) {
      return const RemoteCoverNone();
    }
    if (answer != GateAnswer.free) return _later();
    return _pipeline.fetchAndStore(
      job: job,
      url: url,
      view: view,
      group: group,
      onStored: () => _emit(CoverStored(job.itemKey)),
    );
  }

  RemoteCoverFiles _files(LruHit hit) => RemoteCoverFiles(
    thumbPath: hit.thumbPath,
    fullPath: hit.fullPath,
    coverKey: hit.coverKey,
  );

  /// A song whose source is not the live install's: its own folder is read,
  /// never filled. No request, no gate, no queue slot, no failure memory.
  Future<RemoteCoverResult> _readOnly(CoverJob job) async {
    job.readOnly = true;
    final group = coverGroupName(job.installId, job.account);
    final hit = await _lru.lookup(group, job.itemKey);
    if (_stop(job) || hit == null) return const RemoteCoverNone();
    return _files(hit);
  }

  void _cancelJobsOf(String installId) {
    for (final job
        in _jobs.values
            .where((j) => j.installId == installId && !j.readOnly)
            .toList()) {
      _cancelJob(job);
    }
  }

  /// Cancels every job and stops listening. Later calls do nothing.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final job in _jobs.values.toList()) {
      _cancelJob(job);
    }
    _gate.close();
    await _installs.close();
    await _changes.close();
  }
}
