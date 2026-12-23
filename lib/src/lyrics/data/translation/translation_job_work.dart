import 'dart:async';
import 'dart:math';

import 'package:logging/logging.dart';

import '../../domain/translation/translation_failure.dart';
import '../../domain/translation/translation_language.dart';
import '../../domain/translation/translation_lines.dart';
import 'translate_runner.dart';
import 'translation_cache_store.dart';
import 'translation_gate.dart';
import 'translation_job_types.dart';
import 'translation_services.dart';

final _log = Logger('translation_job');

/// A chunk whose plugin was switched this many times in a row ends the job:
/// each lost chunk may have been billed.
const _maxPluginSwitches = 3;

/// One pass of a job: send the missing chunks through the gate, [parallel] at
/// a time, cache each answer at once, then complete the row. Never throws.
class TranslationJobWork {
  TranslationJobWork({
    required this.runner,
    required this.cache,
    required this.services,
    required this.gate,
    required this.now,
    required this.mayRun,
    required this.alive,
    this.keepSent = false,
    this.parallel = 1,
    this.serverRetryDelays = const [],
  });

  /// A normal run remembers the lines it has: a cache cleared under it sends
  /// none of them again and gets them back with the next chunk.
  final bool keepSent;

  /// A chunk the service answered with a server error is sent again after each
  /// of these waits in turn, then fails; empty fails at once.
  final List<Duration> serverRetryDelays;

  /// Chunks of one job in flight at once; a round ends when all have answered.
  final int parallel;

  final TranslateRunner runner;
  final TranslationCacheStore cache;
  final TranslationServices services;
  final TranslationGate gate;

  /// Milliseconds since the epoch.
  final int Function() now;

  /// Whether this job may send now. Asked at its start, before each chunk,
  /// once it holds a slot and on an automatic retry.
  final bool Function(JobKey key, JobRequest request) mayRun;

  /// False once the engine is disposed: nothing is written after that.
  final bool Function() alive;

  bool _wanted(JobState job) =>
      alive() && job.wanted && mayRun(job.key, job.request);

  /// Runs [job]; [onProgress] gets the running status as chunks finish.
  Future<JobEnd> run(JobState job, void Function(JobStatus) onProgress) async {
    var busyRetried = false;
    var switches = 0;
    // How often each line was sent again after a server error in this pass.
    final serverRetried = <String, int>{};
    try {
      while (true) {
        if (!alive()) return const JobDropped();
        final snap = await services.snapshot(job.key.installId);
        if (!alive()) return const JobDropped();
        if (snap == null) {
          return const JobFailedEnd(TranslationFailure.pluginGone());
        }
        if (!snap.spec.languages.contains(job.key.target)) {
          return JobFailedEnd(
            TranslationFailure.unsupportedLanguage(job.key.target),
            version: snap.version,
          );
        }
        final lines = job.request.lines;
        final all = chunkLines(lines, snap.spec);
        if (exceedsTranslationCaps(lines, all)) {
          return JobFailedEnd(
            const TranslationFailure.tooLong(),
            version: snap.version,
          );
        }
        // What an older version left in memory is never reused; what an
        // earlier run kept (see TranslationJobs) is also dropped when the
        // settings changed since. A save during this pass keeps its chunks.
        final settingsChanged =
            !job.partialChecked && job.partialSettings != snap.settingsJson;
        job.partialChecked = true;
        if (job.partialVersion != null &&
            (job.partialVersion != snap.version || settingsChanged)) {
          job.dropPartial();
        }
        // A read failure is an error of this job (B1), never "no cache".
        var have = job.forcedLines;
        if (!job.forced) {
          final row = await cache.lookup(job.cacheKey);
          have = row?.lines ?? const {};
          if (keepSent) {
            // Kept lines stay marked with their own settings, also after the
            // row is cleared and written again.
            if (row != null && have.isNotEmpty) {
              job.partialSettings ??= row.settingsJson;
            }
            have = job.received..addAll(have);
          }
        }
        if (!alive()) return const JobDropped();
        final missing = [
          for (final line in lines)
            if (!have.containsKey(line)) line,
        ];
        if (missing.isEmpty) return await _finish(job, snap);
        if (!_wanted(job)) return const JobDropped();
        final remaining = chunkLines(missing, snap.spec);
        final batch = remaining.take(parallel).toList();
        var kept = 0;
        var keptLines = 0;
        var pending = batch.length;
        // Completes on a failure the user must act on: nothing is resent then.
        final blocked = Completer<void>();
        void progress() => onProgress(
          JobRunning(
            all.length - remaining.length + kept,
            all.length,
            forced: job.forced,
            linesDone: lines.length - missing.length + keptLines,
            linesTotal: lines.length,
          ),
        );
        progress();
        // Each answer is kept as it arrives; the round is judged once every
        // chunk sent has answered.
        final outcomes = await Future.wait([
          for (final chunk in batch)
            _chunk(job, snap, chunk, serverRetried, blocked).then((outcome) {
              pending--;
              if (outcome == (null, null)) {
                kept++;
                keptLines += chunk.length;
                // The last one is reported by the next round or the end.
                if (pending > 0) progress();
              }
              return outcome;
            }),
        ]);
        final changed = outcomes.any(
          (o) => o.$2 == RequeueReason.pluginChanged,
        );
        final busy = outcomes.any((o) => o.$2 == RequeueReason.busy);
        // After the whole round, so it does not matter which came back first.
        if (changed) job.dropPartial();
        if (!alive()) return const JobDropped();
        final failures = [
          for (final (end, _) in outcomes)
            if (end is JobFailedEnd) end,
        ];
        if (failures.isNotEmpty) {
          return failures.firstWhere(
            (f) => _userMustAct(f.failure),
            orElse: () => failures.first,
          );
        }
        final progressed = outcomes.contains((null, null));
        // A dropped waiter ends the job only when nobody wants it any more,
        // or nothing was kept (so the loop always ends).
        if (outcomes.any((o) => o.$1 is JobDropped) &&
            !(progressed && _wanted(job))) {
          return const JobDropped();
        }
        final failed = JobFailedEnd(
          const TranslationFailure.server(),
          version: snap.version,
        );
        if (changed) {
          if (++switches >= _maxPluginSwitches) return failed;
        } else if (progressed) {
          switches = 0;
        }
        if (progressed) {
          busyRetried = false;
        } else if (busy) {
          if (busyRetried) return failed;
          busyRetried = true;
        }
      }
    } on Object catch (e) {
      // Only the type: the message of a plugin or database error may hold
      // lyric text or settings.
      _log.warning('Translation job failed: ${e.runtimeType}');
      return const JobFailedEnd(TranslationFailure.server());
    }
  }

  /// Sends one chunk through the gate and keeps its answer; after a server
  /// error it waits and sends again (see [serverRetryDelays]), unless
  /// [blocked]. Never throws.
  /// `(null, null)`: kept. Otherwise how it ends the job, or why it is sent
  /// again.
  Future<(JobEnd?, RequeueReason?)> _chunk(
    JobState job,
    ServiceSnapshot snap,
    List<String> chunk,
    Map<String, int> serverRetried,
    Completer<void> blocked,
  ) async {
    var resending = false;
    var planned = snap;
    void block(TranslationFailure failure) {
      if (_userMustAct(failure) && !blocked.isCompleted) blocked.complete();
    }

    Future<ChunkResult> send() => gate.run(
      () => _wanted(job) && !(resending && blocked.isCompleted),
      () async {
        final result = await _send(job, planned, chunk);
        // Before the slot passes on, so a resend queued behind sees it.
        if (result case ChunkFailed(:final failure)) block(failure);
        return result;
      },
    );

    try {
      var result = await send();
      while (result is ChunkFailed &&
          result.failure is ServerFailure &&
          alive() &&
          !blocked.isCompleted) {
        // A re-split chunk goes by its most resent line.
        final used = chunk.map((line) => serverRetried[line] ?? 0).reduce(max);
        if (used >= serverRetryDelays.length) break;
        for (final line in chunk) {
          serverRetried[line] = used + 1;
        }
        resending = true;
        // Outside the gate: other jobs send while this one waits.
        final woke = Completer<void>();
        final timer = Timer(serverRetryDelays[used], woke.complete);
        await Future.any([woke.future, blocked.future]);
        timer.cancel();
        if (blocked.isCompleted) return (null, RequeueReason.server);
        // Settings saved during the wait are the ones this send uses.
        final fresh = await services.snapshot(job.key.installId);
        if (fresh != null && fresh.version == snap.version) planned = fresh;
        result = await send();
      }
      // A sent chunk is cached even when nobody wants the job any more;
      // only a disposed engine (database about to close) skips the write.
      if (!alive()) return const (JobDropped(), null);
      switch (result) {
        case ChunkDone(chunk: final answer):
          job.partialVersion = planned.version;
          // The first chunk's settings stay for the whole run.
          job.partialSettings ??= planned.settingsJson;
          job.detected.addAll(answer.detected);
          final end = await _keep(job, planned, answer.texts);
          if (end case JobFailedEnd(:final failure)) block(failure);
          return (end, null);
        case ChunkFailed(:final failure):
          return (JobFailedEnd(failure, version: planned.version), null);
        case ChunkRequeue(:final reason):
          return (null, reason);
        case ChunkCancelled():
          return const (JobDropped(), null);
      }
    } on TranslationSuperseded {
      // A resend that never went leaves the next round to decide.
      return resending
          ? (null, RequeueReason.server)
          : const (JobDropped(), null);
    } on Object catch (e) {
      _log.warning('Translation chunk failed: ${e.runtimeType}');
      return const (JobFailedEnd(TranslationFailure.server()), null);
    }
  }

  /// Failures a new try cannot fix: shown before a network or server one.
  bool _userMustAct(TranslationFailure failure) => switch (failure) {
    NeedsConfig() ||
    BadKey() ||
    Quota() ||
    RateLimited() ||
    TooLong() ||
    PluginGone() => true,
    _ => false,
  };

  /// Runs inside the gate: re-reads the plugin, so a switch since planning
  /// sends nothing, then sends the chunk.
  Future<ChunkResult> _send(
    JobState job,
    ServiceSnapshot planned,
    List<String> chunk,
  ) async {
    final snap = await services.snapshot(job.key.installId);
    if (!_wanted(job)) throw const TranslationSuperseded();
    if (snap == null) {
      return const ChunkFailed(TranslationFailure.pluginGone());
    }
    final chosen = job.request.installedAt;
    if (chosen != null && snap.installedAt != chosen) {
      throw const TranslationSuperseded();
    }
    if (snap.version != planned.version) {
      return const ChunkRequeue(RequeueReason.pluginChanged);
    }
    return runner.runChunk(
      installId: job.key.installId,
      lines: chunk,
      to: job.key.target,
      timeout: Duration(seconds: snap.spec.timeoutSec),
      song: job.request.song,
      allLines: job.request.lines,
      cancel: job.cancel,
      stillWanted: () => _wanted(job),
      version: snap.version,
      installedAt: chosen,
    );
  }

  /// Stores a finished chunk: merged into the row at once (a normal run), or
  /// kept in memory until the whole song is done (a forced run).
  Future<JobEnd?> _keep(
    JobState job,
    ServiceSnapshot snap,
    Map<String, String> texts,
  ) async {
    if (job.forced) {
      job.forcedLines.addAll(texts);
      return null;
    }
    if (keepSent) job.received.addAll(texts);
    final write = await cache.mergeChunk(
      job.cacheKey,
      keepSent ? job.received : texts,
      settingsJson: keepSent
          ? job.partialSettings ?? snap.settingsJson
          : snap.settingsJson,
      now: now(),
    );
    return _failureOf(write, snap);
  }

  /// All lines are there: complete the row (a forced run replaces it).
  Future<JobEnd> _finish(JobState job, ServiceSnapshot snap) async {
    final source = dominantSource(job.detected);
    if (job.forced) {
      if (job.cancelled) return const JobDropped();
      final write = await cache.replace(
        TranslationCacheRow(
          key: job.cacheKey,
          sourceLang: source,
          lines: Map.of(job.forcedLines),
          // A run that spanned a settings save reads as differing.
          settingsJson: job.partialSettings ?? snap.settingsJson,
          complete: true,
          createdAt: now(),
        ),
      );
      return _failureOf(write, snap) ?? const JobFinished();
    }
    final write = await cache.markComplete(job.cacheKey, sourceLang: source);
    return _failureOf(write, snap) ?? const JobFinished();
  }

  JobEnd? _failureOf(TranslationWrite write, ServiceSnapshot snap) =>
      switch (write) {
        TranslationWrite.stored => null,
        TranslationWrite.tooLarge => JobFailedEnd(
          const TranslationFailure.tooLong(),
          version: snap.version,
        ),
        TranslationWrite.missing || TranslationWrite.failed => JobFailedEnd(
          const TranslationFailure.server(),
          version: snap.version,
        ),
      };
}
