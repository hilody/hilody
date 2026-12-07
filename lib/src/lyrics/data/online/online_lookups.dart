import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:logging/logging.dart';

import '../../../library/domain/scan/artist_split.dart';
import '../../../media/domain/track_id.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/online/lookup_outcome.dart';
import '../../domain/online/lookup_target.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/online_cache_pick.dart';
import '../../domain/online/online_resolution_skips.dart';
import '../../domain/online/online_rows.dart';
import '../../domain/online/open_sources.dart';
import '../../domain/online/playing_run.dart';
import '../lyrics_parse_jobs.dart';
import 'online_backoff.dart';
import 'online_cache_store.dart';
import '../../domain/online/lyrics_candidate.dart';
import 'online_row_mapper.dart';
import 'store_result.dart';
import 'reject_store.dart';
import 'run_online_lookup.dart';
import 'lyrics_run_client.dart';
import 'online_source_step.dart';
import 'own_source_store.dart';
import 'playing_source_runs.dart';
import 'source_run.dart';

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

enum _Gate { ask, stale, closed, failedMeanwhile }

class _Job {
  _Job(this.target);

  final LookupTarget target;

  /// Tracks that watch the job; their rejects all apply (two tracks of one
  /// key share the lookup and its cache row).
  final tracks = <TrackId, int>{};

  /// The tracks whose rejects the last walk read. A track outside it that
  /// starts watching changes what the walk should have known.
  final read = <TrackId>{};
  int watchers = 0;
  int epoch = 0;
  RunCancel cancel = RunCancel();
  Timer? start;
  bool running = false;

  /// A row or a reject changed under the running walk: it walks again from
  /// fresh rows when it ends, and records no end from the old ones.
  bool dirty = false;
}

ArtistSplitRules _defaultRules() => ArtistSplitRules.defaults;

bool _always(TrackId _) => true;

/// Runs the automatic lookups. Owns the jobs, their timers and the cache
/// writes; lives as long as the app and never touches a provider ref, so a
/// late answer cannot write through a disposed one.
///
/// One lookup per job key (`LookupTarget.jobKey`: the tag cache key, plus the
/// item key of a track's own source): watchers of the same key join it.
/// Sources are asked one at a time in the user's order and the first result
/// that shows wins. When the sources left could not give one, the end is
/// recorded in [outcomes] (never cached) with its wake time. The caller that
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

  final _jobs = <String, _Job>{};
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

  int _waiting = 0;

  /// Walks that wait for a tapped run of their own source now.
  @visibleForTesting
  int get waitingForTaps => _waiting;

  int get runningJobs => _jobs.values.where((j) => j.running).length;

  /// Starts (or joins) the lookup of [target]. The caller [LookupWatch.release]s
  /// it when the track is no longer playing.
  LookupWatch watch(LookupTarget target) {
    if (_disposed || (!target.searchable && target.item == null)) {
      return LookupWatch._(() {});
    }
    final key = target.jobKey;
    final existing = _jobs[key];
    final job = existing ?? _Job(target);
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
  void _recheckJob(String key, _Job job) {
    _outcomes.remove(key);
    if (job.running) job.dirty = true;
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
      (_, o) => o.wakeAt != null && !o.wakeAt!.isAfter(now),
    );
    _onOutcomes(Map.unmodifiable(_outcomes));
  }

  void _release(String key, _Job job, TrackId track) {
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

  void _schedule(String key, _Job job, Duration after) {
    job.start?.cancel();
    final epoch = job.epoch;
    void go() {
      job.start = null;
      unawaited(_run(key, job, epoch));
    }

    job.start = _timer(after, go);
  }

  bool _stale(_Job job, int epoch) =>
      _disposed || job.epoch != epoch || job.watchers == 0;

  Future<void> _run(String key, _Job job, int epoch) async {
    if (_stale(job, epoch)) return;
    job.running = true;
    // A recorded end that is over: this lookup replaces it.
    if (_outcomes.remove(key) != null) _publishSoon();
    while (true) {
      job.dirty = false;
      Object? failure;
      try {
        await _lookup(key, job, epoch);
      } on Object catch (e) {
        // A database failure: nothing is cached; the end is recorded as a
        // failure so the track does not spin.
        _log.warning('Online lyrics lookup failed: ${e.runtimeType}');
        failure = e;
      }
      // Whatever way the walk left (end, early return, failure) the next
      // lines never await: a change lands either in the walk (`dirty`) or on
      // the idle job (the next recompute starts it, see [startIfIdle]), never
      // between.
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
      }
      job.running = false;
      return;
    }
  }

  Future<void> _lookup(String key, _Job job, int epoch) async {
    final target = job.target;
    final cancel = job.cancel;
    job.read
      ..clear()
      ..addAll(job.tracks.keys);
    final rejected = await _rejectedOf(job);
    final entries = await _entriesOf(target);
    if (_stale(job, epoch)) return;
    final sources = _sources(target);
    final shown = lyricsFromCache(
      entries,
      sources,
      target.query.duration,
      rejected,
    );
    final o = openSources(
      sources: sources,
      cache: entries,
      now: _now(),
      duration: target.query.duration,
      rejected: rejected,
      searchable: target.searchable,
      shownAt: shownSourceIndex(shown, sources),
      started: job.tracks.keys.any(_started),
    );
    // Sources that failed or were skipped in this lookup.
    final transient = <String, SourceBackoff>{};
    final answered = <String>{};
    var refusedMiss = false;
    for (final source in o.open) {
      if (_stale(job, epoch)) return;
      if (!source.askable || backoff.of(source.id) != null) continue;
      PlayingTicket? ticket;
      final itemKey = source.item?.cacheKey;
      while (itemKey != null) {
        // One run per item: a tapped run that goes is waited for, then the
        // row is read again (the tap may have closed the source).
        final verdict = await _gateOwn(job, epoch, source, target, rejected);
        if (_stale(job, epoch)) return;
        switch (verdict) {
          case _Gate.stale:
            return;
          case _Gate.closed:
            // The rows changed under the walk: it walks again from fresh
            // rows, where the source no longer counts as open.
            job.dirty = true;
            return;
          case _Gate.failedMeanwhile:
            // The tapped run's own reason, as far as the lyrics area has
            // one: a network or rate-limit failure is a network wait, the
            // rest (needs configuration, no answer) is "not answered".
            final why = ownRuns.of(itemKey)?.failure;
            transient[source.id] = SourceBackoff(
              until: _now().add(skipRetry),
              network:
                  why == PlayingRunFailure.network ||
                  why == PlayingRunFailure.rateLimited,
            );
          case _Gate.ask:
            break;
        }
        if (verdict == _Gate.failedMeanwhile) break;
        // A tap that began since the check is waited for again; else the run
        // begins here, directly before the `try` that ends it.
        if (ownRuns.isRunning(itemKey)) continue;
        ticket = ownRuns.begin(itemKey);
        break;
      }
      if (itemKey != null && ticket == null) continue;
      try {
        final result = await askSource(
          client: client,
          source: source,
          target: target,
          rejected: rejected,
          cancel: cancel,
          artistRules: _artistRules(),
        );
        if (_stale(job, epoch)) return;
        final item = source.item;
        switch (result) {
          case LookupAbandoned():
            return;
          case LookupOwnBody(:final body):
            final stored = await storeOwnFound(
              cache,
              item!,
              body,
              now: _now().millisecondsSinceEpoch,
            );
            if (stored) {
              final shows = await _showsAfterStore(target, sources, rejected);
              // The row is written and was read once more (its watchers are
              // served before the spinner goes). The run ends here, before
              // the stale check: a walk that lost its watcher still answered.
              ownRuns.answered(ticket!);
              if (_stale(job, epoch)) return;
              if (shows) {
                return _afterFound(key, job, source, o, answered, transient);
              }
              // The track refuses this text: the row closes the source, the
              // walk goes on with the sources below.
              answered.add(source.id);
              continue;
            }
            if (_stale(job, epoch)) return;
            // No lyrics (or none storable): a miss that closes the row.
            await putOwnMiss(cache, item, now: _now().millisecondsSinceEpoch);
            await cache.readFresh(
              item.cacheKey,
              now: _now().millisecondsSinceEpoch,
            );
            ownRuns.answered(ticket!);
            if (_stale(job, epoch)) return;
            answered.add(source.id);
          case LookupFound(:final chosen):
            final stored = await _storeFound(
              target.cacheKey,
              source.id,
              chosen,
            );
            if (_stale(job, epoch)) return;
            final shows =
                stored && await _showsAfterStore(target, sources, rejected);
            if (_stale(job, epoch)) return;
            if (shows) {
              return _afterFound(key, job, source, o, answered, transient);
            }
            // Not storable, or stored but not shown: a miss that is not cached.
            transient[source.id] = SourceBackoff(
              until: _now().add(skipRetry),
              network: false,
            );
          case LookupMiss():
            // A found row of this source (shared with another track of the key,
            // which may use it) is never replaced by a miss of this track.
            if (entries.any((e) => e.providerId == source.id && e.found)) {
              refusedMiss = true;
            } else {
              await cache.putNotFound(
                target.cacheKey,
                source.id,
                now: _now().millisecondsSinceEpoch,
              );
            }
            answered.add(source.id);
          case LookupSourceFailed(:final kind, :final retryAfter):
            backoff.failed(
              source.id,
              network: kind != SourceFailKind.invalid,
              retryAfter: retryAfter,
            );
            if (ticket != null) {
              ownRuns.failed(ticket, failureOfKind(kind), source);
            }
          case LookupSourceSkipped(:final reason, :final until):
            transient[source.id] = skippedBackoff(
              reason,
              until,
              now: _now(),
              retry: skipRetry,
            );
            if (ticket != null) {
              ownRuns.failed(ticket, failureOfSkip(reason), source);
            }
        }
      } finally {
        // Whatever way the walk leaves (cancelled, released, reset, a
        // database error) the run is over; a run that gave an answer ended
        // already.
        if (ticket != null) ownRuns.abandoned(ticket);
      }
    }
    // A change landed under the walk: the next walk records the end.
    if (_stale(job, epoch) || job.dirty) return;
    final unanswered = [
      for (final s in o.open)
        if (!answered.contains(s.id)) s,
    ];
    _record(
      key,
      job,
      unanswered.isEmpty
          ? (refusedMiss ? const LookupNotFound() : null)
          : endOutcome(
              eligible: o.eligible,
              open: unanswered,
              backoff: {...backoff.snapshot(), ...transient},
              now: _now(),
            ),
    );
  }

  /// Before the own source is asked: waits for a run of its item that goes
  /// (a tap), leaving when the job goes stale or is cancelled, then reads the
  /// item's row again. A source the row closes by now is not asked; one whose
  /// tapped run failed waits a [skipRetry]; else the caller may ask, after one
  /// more look at the running runs directly before `begin`.
  Future<_Gate> _gateOwn(
    _Job job,
    int epoch,
    LyricsSource source,
    LookupTarget target,
    RejectedResults rejected,
  ) async {
    final key = source.item!.cacheKey;
    PlayingRunEnd? last;
    while (true) {
      final running = ownRuns.whenEnded(key);
      if (running != null) {
        last = await _waitFor(running, job.cancel);
        if (_stale(job, epoch) || last == null) {
          return _Gate.stale;
        }
        continue;
      }
      final entries = await _entriesOf(target);
      if (_stale(job, epoch)) return _Gate.stale;
      // A tap began while the row was read: wait for it too.
      if (ownRuns.isRunning(key)) continue;
      if (isPlayingSourceClosed(entries, source, _now(), rejected)) {
        return _Gate.closed;
      }
      if (last == PlayingRunEnd.failed) {
        return _Gate.failedMeanwhile;
      }
      return _Gate.ask;
    }
  }

  /// [end], or null when [cancel] fires first.
  Future<PlayingRunEnd?> _waitFor(Future<PlayingRunEnd> end, RunCancel cancel) {
    final done = Completer<PlayingRunEnd?>();
    final stop = cancel.listen(() {
      if (!done.isCompleted) done.complete(null);
    });
    unawaited(
      end.then((how) {
        if (!done.isCompleted) done.complete(how);
      }),
    );
    _waiting++;
    return done.future.whenComplete(() {
      _waiting--;
      stop();
    });
  }

  /// [found] stored lyrics. The cache stream shows them; the one thing left
  /// to record is a track's own source that sits above the shown result and
  /// could not be asked (failed, busy, paused): the resolution still has it
  /// open, so its end (and retry time) is kept instead of a bare clear.
  void _afterFound(
    String key,
    _Job job,
    LyricsSource found,
    OpenSources o,
    Set<String> answered,
    Map<String, SourceBackoff> transient,
  ) {
    if (job.dirty) return;
    final sources = _sources(job.target);
    final at = sources.indexWhere((s) => s.id == found.id);
    final above = [
      for (final s in o.open)
        if (s.item != null &&
            !answered.contains(s.id) &&
            sources.indexWhere((x) => x.id == s.id) < at)
          s,
    ];
    if (above.isEmpty) {
      if (_outcomes.remove(key) != null) _publish();
      return;
    }
    _record(
      key,
      job,
      endOutcome(
        eligible: above,
        open: above,
        backoff: {...backoff.snapshot(), ...transient},
        now: _now(),
      ),
    );
  }

  /// Records the end of a walk. An end whose time is already over (the walk
  /// took longer than the retry it waits for) is kept [minWake] longer:
  /// stored and pruned in one call it would leave the track searching with
  /// no job and no timer. The timer of the resolution then starts the walk.
  void _record(String key, _Job job, LookupOutcome? outcome) {
    if (outcome == null) return;
    final soon = _now().add(minWake);
    final wake = outcome.wakeAt;
    _outcomes[key] = wake != null && !wake.isAfter(soon)
        ? outcome.withWakeAt(soon)
        : outcome;
    _publish();
  }

  /// Whether the resolution shows lyrics from the rows now: a stored result
  /// the track refuses (its text, a duration that does not fit) shows
  /// nothing, and the walk must go on or record an end.
  Future<bool> _showsAfterStore(
    LookupTarget target,
    List<LyricsSource> sources,
    RejectedResults rejected,
  ) async =>
      lyricsFromCache(
        await _entriesOf(target),
        sources,
        target.query.duration,
        rejected,
      ) !=
      null;

  Future<List<OnlineCacheEntry>> _entriesOf(LookupTarget target) async {
    final now = _now().millisecondsSinceEpoch;
    final rows = [
      ...await cache.readFresh(target.cacheKey, now: now),
      if (target.item != null)
        ...await cache.readFresh(target.item!.cacheKey, now: now),
    ];
    return [for (final r in rows) await entryOfRow(r, _parse)];
  }

  Future<RejectedResults> _rejectedOf(_Job job) async {
    final refs = <({String providerId, String remoteId})>{};
    final hashes = <String>{};
    for (final track in job.tracks.keys.toList()) {
      final set = RejectedSet.of(await rejects.list(track));
      refs.addAll(set.refs);
      hashes.addAll(set.hashes);
    }
    return RejectedResults(refs: refs, hashes: hashes);
  }

  Future<bool> _storeFound(
    String key,
    String providerId,
    LyricsCandidate chosen,
  ) async {
    final body = chosen.body!;
    final stored = await cache.putFound(
      key,
      providerId,
      remoteId: chosen.remoteId,
      syncedText: body.syncedLrc,
      plainText: body.plain,
      instrumental: body.instrumental,
      remoteDurationMs: chosen.duration?.inMilliseconds,
      now: _now().millisecondsSinceEpoch,
    );
    return stored == StoreResult.stored;
  }
}
