import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:logging/logging.dart';

import '../../../library/domain/scan/artist_split.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/online/lookup_outcome.dart';
import '../../domain/online/lookup_target.dart';
import '../../domain/online/lyrics_source.dart';
import '../lyrics_parse_jobs.dart';
import '../../../plugins/data/run/run_cancel.dart';
import 'lookup_job.dart';
import 'lookup_walk.dart';
import 'online_backoff.dart';
import 'online_cache_store.dart';
import 'reject_store.dart';
import 'lyrics_run_client.dart';
import 'playing_source_runs.dart';

final _log = Logger('online_lookups');

/// Starts a timer; tests replace it to fire timers by hand.
typedef TimerFactory = Timer Function(Duration after, void Function() run);

Timer _realTimer(Duration after, void Function() run) => Timer(after, run);

/// A watcher's claim on one lookup; [release] when the track is no longer
/// wanted. Releasing twice is harmless.
class LookupWatch {
  LookupWatch._(this._release);

  final void Function() _release;
  bool _released = false;

  void release() {
    if (_released) return;
    _released = true;
    _release();
  }
}

ArtistSplitRules _defaultRules() => ArtistSplitRules.defaults;

bool _always(TrackId _) => true;

/// Runs the automatic lookups. Owns the jobs, their timers and the cache
/// writes; lives as long as the app and never touches a provider ref, so a
/// late answer cannot write through a disposed one.
///
/// One lookup per job key (`LookupTarget.jobKey`: the tag cache key, plus the
/// item key of a track's own source): watchers of the same key join it.
/// Sources are asked in the user's order, a few at a time, the rule asked anew
/// at every step: a plain result stays while the sources left are asked for a
/// synced one, a synced one of this recording ends the search. When the sources
/// left could not give one, the end is recorded in [outcomes] (never cached)
/// with its wake time and the end of any rest. The caller that
/// shows the end owns the wake-up: it watches again at that time (the lookup
/// service keeps no clock of its own, so a retry cannot depend on a job that
/// has already gone). A change under a running walk (a reject, a deleted row,
/// the started gate) goes through [recheck].
///
/// The one rule: when the resolution asks for a source, a job for that key is
/// running or scheduled. [startIfIdle], called after every watch of the
/// driver, enforces it; nothing else restarts an idle job (a covered view, an
/// end that ran out and a lost walk all end there).
class OnlineLookups {
  OnlineLookups({
    required this.client,
    required this.cache,
    required this.rejects,
    required this.backoff,
    required this.ownRuns,
    required this._now,
    required this._sources,
    this._started = _always,
    required this._onOutcomes,
    this._artistRules = _defaultRules,
    this.debounce = Duration.zero,
    this.skipRetry = const Duration(seconds: 30),
    this._timer = _realTimer,
    this._parse = runInIsolate,
  });

  final LyricsRunClient client;
  final OnlineCacheStore cache;
  final RejectStore rejects;
  final OnlineBackoff backoff;

  /// Which runs of the track's own source go now, and how the last failed.
  final PlayingSourceRuns ownRuns;
  final DateTime Function() _now;
  final List<LyricsSource> Function(LookupTarget) _sources;

  /// Whether playback of the track has started (read at run time).
  final bool Function(TrackId) _started;
  final void Function(Map<String, LookupOutcome>) _onOutcomes;
  final ArtistSplitRules Function() _artistRules;
  final TimerFactory _timer;
  final IsolateRunner _parse;

  /// How long a track stays watched before its lookup starts, so skipping
  /// through a queue sends nothing.
  final Duration debounce;

  /// When a source left unasked without a failure (busy, being switched) is
  /// tried again.
  final Duration skipRetry;

  final _jobs = <String, LookupJob>{};
  final _outcomes = <String, LookupOutcome>{};
  bool _disposed = false;

  /// The recorded ends of lookups by job key.
  Map<String, LookupOutcome> get outcomes => Map.unmodifiable(_outcomes);

  /// Whether the job of [jobKey] exists, is watched and neither walks nor
  /// waits to start: it will do nothing more until something wakes it.
  bool isIdle(String jobKey) {
    final job = _jobs[jobKey];
    return job != null && job.watchers > 0 && !job.running && job.start == null;
  }

  /// Walks that wait for a tapped run of their own source now.
  @visibleForTesting
  int get waitingForTaps => _walk.waiting;

  int get runningJobs => _jobs.values.where((j) => j.running).length;

  /// Starts (or joins) the lookup of [target]. The caller [LookupWatch.release]s
  /// it when the track is no longer playing.
  LookupWatch watch(LookupTarget target) {
    if (_disposed || (!target.searchable && target.item == null)) {
      return LookupWatch._(() {});
    }
    final key = target.jobKey;
    final existing = _jobs[key];
    final job = existing ?? LookupJob(target);
    final newTrack = existing != null && !job.read.contains(target.trackId);
    _jobs[key] = job;
    job.watchers++;
    job.tracks.update(target.trackId, (n) => n + 1, ifAbsent: () => 1);
    if (existing == null) {
      _schedule(key, job, debounce);
    } else if (newTrack) {
      // Its rejects were not read by a walk that is going or done: that walk
      // goes again, and the end it recorded no longer holds.
      final had = _outcomes.containsKey(key);
      _recheckJob(key, job);
      if (had) _publishSoon();
    }
    return LookupWatch._(() => _release(key, job, target.trackId));
  }

  /// Drops every recorded end and restarts the running lookups: the sources
  /// (by value), `lyrics.auto_search` or the loaded flag changed.
  void reset() {
    if (_disposed) return;
    final had = _outcomes.isNotEmpty;
    _outcomes.clear();
    for (final entry in _jobs.entries) {
      final job = entry.value;
      if (job.running) {
        job.epoch++;
        job.cancel.cancel();
        job.cancel = RunCancel();
        _schedule(entry.key, job, Duration.zero);
      } else if (job.start == null) {
        _schedule(entry.key, job, Duration.zero);
      }
    }
    if (had) _publish();
  }

  /// "Thử lại": lifts every backoff, then [reset].
  void retryAll() {
    backoff.clear();
    reset();
  }

  /// A row of the lookup cache was deleted or a result was refused: the
  /// recorded end of [jobKey] (every job when null) no longer holds. A
  /// running job walks again when it ends; an idle one is not started here
  /// (the rows or rejects behind the call make the resolution recompute, and
  /// [startIfIdle] starts it); one waiting to start reads fresh rows anyway.
  void recheck([String? jobKey]) => _recheck(jobKey, itemsOnly: false);

  /// Playback of a track began: only the lookups of a track with its own
  /// source are looked at again (the started gate changed for them). Other
  /// tracks keep their recorded end.
  void recheckOwnSources() => _recheck(null, itemsOnly: true);

  void _recheck(String? jobKey, {required bool itemsOnly}) {
    if (_disposed) return;
    bool wanted(String key) =>
        (jobKey == null || key == jobKey) &&
        (!itemsOnly || LookupTarget.isItemJobKey(key));
    // An end outlives its job (the track may have been left), so the ends go
    // whether or not a job still exists.
    final before = _outcomes.length;
    _outcomes.removeWhere((key, _) => wanted(key));
    final dropped = _outcomes.length != before;
    for (final entry in _jobs.entries.toList()) {
      if (wanted(entry.key)) _recheckJob(entry.key, entry.value);
    }
    if (dropped) _publish();
  }

  /// A running job walks again when it ends; the recorded end of the job is
  /// dropped. An idle job is not started here: the rows, rejects or gate that
  /// changed make the resolution recompute, and it starts the job by the rule
  /// of [startIfIdle].
  void _recheckJob(String key, LookupJob job) {
    _outcomes.remove(key);
    if (!job.running) return;
    job.dirty = true;
    // A source may be free to ask now (playback began, a pause ended).
    job.wake?.call();
  }

  /// The rule the resolution relies on: when it asks for a source, a job for
  /// that key is running or scheduled. Called after every watch of the driver
  /// (so after every recompute); an idle job (it ended, and then the end ran
  /// out, a row went, or the view was covered while it ended) is scheduled
  /// again after [minWake]. The delay lets a recompute that comes before the
  /// cache stream shows the row the walk just wrote let go of the driver
  /// first (which cancels the timer). A disagreement between the resolution
  /// and the job costs one walk per recompute, and at most one a second; with
  /// no recompute there is no second walk. It only sets a timer, so it is
  /// safe inside a provider build.
  void startIfIdle(String jobKey) {
    final job = _jobs[jobKey];
    if (_disposed || job == null || !isIdle(jobKey)) return;
    _schedule(jobKey, job, minWake);
  }

  void dispose() {
    _disposed = true;
    for (final job in _jobs.values) {
      job.start?.cancel();
      job.cancel.cancel();
    }
    _jobs.clear();
    _outcomes.clear();
  }

  /// Publishes after the current call: [watch] runs inside the build of a
  /// provider, which must not write another one.
  void _publishSoon() => scheduleMicrotask(() {
    if (!_disposed) _publish();
  });

  void _publish() {
    if (_disposed) return;
    // Ends whose time has passed are dead weight (the resolution ignores
    // them): drop them so the map does not grow over a session.
    final now = _now();
    _outcomes.removeWhere(
      (_, o) => o.liveUntil != null && !o.liveUntil!.isAfter(now),
    );
    _onOutcomes(Map.unmodifiable(_outcomes));
  }

  void _release(String key, LookupJob job, TrackId track) {
    if (_disposed || job.watchers == 0) return;
    job.watchers--;
    final left = job.tracks[track]! - 1;
    left == 0 ? job.tracks.remove(track) : job.tracks[track] = left;
    if (job.watchers > 0) return;
    // A rebuild of the watcher releases and watches in one go: the job is
    // only cancelled when nobody came back by the next microtask.
    scheduleMicrotask(() {
      if (_disposed || job.watchers > 0 || _jobs[key] != job) return;
      _jobs.remove(key);
      job.epoch++;
      job.start?.cancel();
      job.cancel.cancel();
    });
  }

  void _schedule(String key, LookupJob job, Duration after) {
    job.start?.cancel();
    final epoch = job.epoch;
    void go() {
      job.start = null;
      unawaited(_run(key, job, epoch));
    }

    job.start = _timer(after, go);
  }

  bool _stale(LookupJob job, int epoch) => _disposed || job.outdated(epoch);

  late final _walk = LookupWalk(
    client: client,
    cache: cache,
    rejects: rejects,
    backoff: backoff,
    ownRuns: ownRuns,
    clock: _now,
    sourcesOf: _sources,
    started: _started,
    artistRules: _artistRules,
    skipRetry: skipRetry,
    parse: _parse,
    disposed: () => _disposed,
  );

  Future<void> _run(String key, LookupJob job, int epoch) async {
    if (_stale(job, epoch)) return;
    job.running = true;
    // A recorded end that is over: this lookup replaces it.
    if (_outcomes.remove(key) != null) _publishSoon();
    while (true) {
      job.dirty = false;
      Object? failure;
      WalkResult? result;
      try {
        result = await _walk.walk(job, epoch);
      } on Object catch (e) {
        // A database failure: nothing is cached; the end is recorded as a
        // failure so the track does not spin.
        _log.warning('Online lyrics lookup failed: ${e.runtimeType}');
        failure = e;
      }
      // Whatever way the walk left (end, early return, failure) the next
      // lines never await: from the moment the walk returns there is no await
      // before the dirty check, the record and `running = false`. A change
      // lands either before them (`dirty`: nothing is recorded and the job
      // walks again) or on the idle job (the next recompute starts it, see
      // [startIfIdle]), never between. After `reset()` (another epoch) nothing
      // is recorded.
      if (job.epoch != epoch) return; // reset() restarted it
      final stale = _stale(job, epoch);
      if (job.dirty && !stale) continue;
      if (failure != null && !stale) {
        _record(
          key,
          job,
          LookupFailed(
            reason: LookupFailReason.noAnswer,
            asked: 0,
            retryAt: _now().add(skipRetry),
          ),
        );
      } else if (result is WalkEnded && !stale) {
        final end = result.outcome;
        if (end != null) {
          _record(key, job, end);
        } else if (_outcomes.remove(key) != null) {
          // Nothing to record and an old end is still there: it no longer holds.
          _publish();
        }
      }
      job.running = false;
      return;
    }
  }

  /// Records the end of a walk. An end whose time is already over (the walk
  /// took longer than the retry or the rest it waits for) is kept [minWake]
  /// longer: stored and pruned in one call it would leave the track searching
  /// with no job and no timer. The timer of the resolution then starts the
  /// walk (only [LookupOutcome.wakeAt] arms a timer).
  void _record(String key, LookupJob job, LookupOutcome? outcome) {
    if (outcome == null) return;
    final soon = _now().add(minWake);
    var end = outcome;
    final wake = end.wakeAt;
    if (wake != null && !wake.isAfter(soon)) end = end.withWakeAt(soon);
    final rest = end.restEnd;
    if (rest != null && !rest.isAfter(soon)) end = end.withRestEnd(soon);
    _outcomes[key] = end;
    _publish();
  }
}
