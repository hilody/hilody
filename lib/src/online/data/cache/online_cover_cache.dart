import 'dart:async';
import 'dart:io';

import 'package:logging/logging.dart';

import '../../../library/data/scan/native_cover_import.dart';
import '../../../media/domain/remote_covers.dart';
import '../../../playback/data/remote_open_coordinator.dart'
    show OpenClock, SystemOpenClock;
import '../../../plugins/data/net/plugin_http.dart';
import '../../../plugins/data/store/plugin_rows.dart';
import '../proxy/lock_gate.dart';
import '../proxy/proxy_limits.dart';
import 'cover_failures.dart';
import 'cover_job.dart';
import 'cover_installs.dart';
import 'cover_job_queue.dart';
import 'cover_pipeline.dart';
import 'disk_lru.dart';

final _log = Logger('online.cover');

/// Covers of plugin items on disk. A cached cover needs only a live install;
/// a download also needs the install unlocked, checked when the job starts
/// and again once it holds a slot. Removing a plugin cancels its jobs and
/// deletes its folder; a plugin installed again starts with an empty one.
class OnlineCoverCache implements RemoteCovers {
  OnlineCoverCache({
    required PluginRows rows,
    required Future<Set<String>> Function() lockedIds,
    required Directory root,
    required PluginHttpClient client,
    required CoverImporter importer,
    OpenClock clock = const SystemOpenClock(),
    ProxyLimits limits = const ProxyLimits(),
    int capBytes = 100 * 1024 * 1024,
    int maxRunning = 4,
    Duration importTimeout = const Duration(seconds: 60),
  }) : _clock = clock,
       _gate = LockGate(lockedIds, clock: clock, limits: limits),
       _lru = DiskLru(root: root, capBytes: capBytes, now: clock.now),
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
  String groupOf(String installId) => _installs.groupOf(installId);

  RemoteCoverNone _later() =>
      RemoteCoverNone(retryAt: _clock.now().add(_memory.pause));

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
    var job = _jobs[item];
    final isNew = job == null;
    if (job == null) {
      job = CoverJob(
        itemKey: item,
        installId: ref.installId,
        urgent: urgent,
        url: ref.url,
      );
      _jobs[item] = job;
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
    if (_jobs[job.itemKey] == job) _jobs.remove(job.itemKey);
    job.cancel.cancel();
    job.slot?.release();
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
      if (_jobs[job.itemKey] == job) _jobs.remove(job.itemKey);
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
    if (first == null) return const RemoteCoverNone();
    final group = CoverInstalls.groupOfView(first);
    _installs.record(job.installId, group);
    final hit = await _lru.lookup(group, job.itemKey);
    if (_stop(job)) return const RemoteCoverNone();
    if (hit != null) {
      return RemoteCoverFiles(
        thumbPath: hit.thumbPath,
        fullPath: hit.fullPath,
        coverKey: hit.coverKey,
      );
    }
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

  void _cancelJobsOf(String installId) {
    for (final job
        in _jobs.values.where((j) => j.installId == installId).toList()) {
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
