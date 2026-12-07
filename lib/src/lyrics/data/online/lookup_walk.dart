import 'dart:async';

import '../../../library/domain/scan/artist_split.dart';
import '../../../media/domain/track_id.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/online/lookup_outcome.dart';
import '../../domain/online/lookup_target.dart';
import '../../domain/online/lyrics_candidate.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/online_cache_pick.dart';
import '../../domain/online/online_resolution_skips.dart';
import '../../domain/online/online_rows.dart';
import '../../domain/online/open_sources.dart';
import '../../domain/online/playing_run.dart';
import '../lyrics_parse_jobs.dart';
import 'lookup_job.dart';
import 'online_backoff.dart';
import 'online_cache_store.dart';
import 'online_row_mapper.dart';
import 'playing_source_runs.dart';
import 'reject_store.dart';
import 'run_online_lookup.dart';
import 'lyrics_run_client.dart';
import 'online_source_step.dart';
import 'own_source_store.dart';
import 'source_run.dart';
import 'store_result.dart';

/// How a walk ended.
sealed class WalkResult {
  const WalkResult();
}

/// The walk was cut short (stale, dirty, cancelled, a row changed under it):
/// nothing is recorded.
class WalkLeft extends WalkResult {
  const WalkLeft();
}

/// The walk ran to its end. [outcome] is the end to record; null means there
/// is nothing to record (a recorded end still there for the key is dropped).
class WalkEnded extends WalkResult {
  const WalkEnded(this.outcome);

  final LookupOutcome? outcome;
}

enum _Gate { ask, stale, closed, failedMeanwhile }

/// One pass over the sources of a lookup: asks them one at a time in the
/// user's order, writes what they answer to the cache and returns its end.
/// It never records an end; `OnlineLookups` does, so that the dirty check, the
/// record and `running = false` stay one synchronous step.
class LookupWalk {
  LookupWalk({
    required this.client,
    required this.cache,
    required this.rejects,
    required this.backoff,
    required this.ownRuns,
    required this.clock,
    required this.sourcesOf,
    required this.started,
    required this.artistRules,
    required this.skipRetry,
    required this.parse,
    required this.disposed,
  });

  final LyricsRunClient client;
  final OnlineCacheStore cache;
  final RejectStore rejects;
  final OnlineBackoff backoff;
  final PlayingSourceRuns ownRuns;
  final DateTime Function() clock;
  final List<LyricsSource> Function(LookupTarget) sourcesOf;
  final bool Function(TrackId) started;
  final ArtistSplitRules Function() artistRules;
  final Duration skipRetry;
  final IsolateRunner parse;

  /// Whether the service was disposed.
  final bool Function() disposed;

  int _waiting = 0;

  /// Walks that wait for a tapped run of their own source now.
  int get waiting => _waiting;

  bool _stale(LookupJob job, int epoch) => disposed() || job.outdated(epoch);

  /// Walks the sources of [job] once, from fresh rows, and returns how it
  /// ended. It records nothing and publishes nothing: the service does, in the
  /// same synchronous step as its dirty check.
  Future<WalkResult> walk(LookupJob job, int epoch) async {
    final target = job.target;
    final cancel = job.cancel;
    job.read
      ..clear()
      ..addAll(job.tracks.keys);
    final rejected = await _rejectedOf(job);
    final entries = await _entriesOf(target);
    if (_stale(job, epoch)) return const WalkLeft();
    final sources = sourcesOf(target);
    final shown = lyricsFromCache(
      entries,
      sources,
      target.query.duration,
      rejected,
    );
    final o = openSources(
      sources: sources,
      cache: entries,
      now: clock(),
      duration: target.query.duration,
      rejected: rejected,
      searchable: target.searchable,
      shownAt: shownSourceIndex(shown, sources),
      started: job.tracks.keys.any(started),
    );
    // Sources that failed or were skipped in this lookup.
    final transient = <String, SourceBackoff>{};
    final answered = <String>{};
    var refusedMiss = false;
    for (final source in o.open) {
      if (_stale(job, epoch)) return const WalkLeft();
      if (!source.askable || backoff.of(source.id) != null) continue;
      PlayingTicket? ticket;
      final itemKey = source.item?.cacheKey;
      while (itemKey != null) {
        // One run per item: a tapped run that goes is waited for, then the
        // row is read again (the tap may have closed the source).
        final verdict = await _gateOwn(job, epoch, source, target, rejected);
        if (_stale(job, epoch)) return const WalkLeft();
        switch (verdict) {
          case _Gate.stale:
            return const WalkLeft();
          case _Gate.closed:
            // The rows changed under the walk: it walks again from fresh
            // rows, where the source no longer counts as open.
            job.dirty = true;
            return const WalkLeft();
          case _Gate.failedMeanwhile:
            // The tapped run's own reason, as far as the lyrics area has
            // one: a network or rate-limit failure is a network wait, the
            // rest (needs configuration, no answer) is "not answered".
            final why = ownRuns.of(itemKey)?.failure;
            transient[source.id] = SourceBackoff(
              until: clock().add(skipRetry),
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
          artistRules: artistRules(),
        );
        if (_stale(job, epoch)) return const WalkLeft();
        final item = source.item;
        switch (result) {
          case LookupAbandoned():
            return const WalkLeft();
          case LookupOwnBody(:final body):
            final stored = await storeOwnFound(
              cache,
              item!,
              body,
              now: clock().millisecondsSinceEpoch,
            );
            if (stored) {
              final shows = await _showsAfterStore(target, sources, rejected);
              // The row is written and was read once more (its watchers are
              // served before the spinner goes). The run ends here, before
              // the stale check: a walk that lost its watcher still answered.
              ownRuns.answered(ticket!);
              if (_stale(job, epoch)) return const WalkLeft();
              if (shows) {
                return _afterFound(job, source, o, answered, transient);
              }
              // The track refuses this text: the row closes the source, the
              // walk goes on with the sources below.
              answered.add(source.id);
              continue;
            }
            if (_stale(job, epoch)) return const WalkLeft();
            // No lyrics (or none storable): a miss that closes the row.
            await putOwnMiss(cache, item, now: clock().millisecondsSinceEpoch);
            await cache.readFresh(
              item.cacheKey,
              now: clock().millisecondsSinceEpoch,
            );
            ownRuns.answered(ticket!);
            if (_stale(job, epoch)) return const WalkLeft();
            answered.add(source.id);
          case LookupFound(:final chosen):
            final stored = await _storeFound(
              target.cacheKey,
              source.id,
              chosen,
            );
            if (_stale(job, epoch)) return const WalkLeft();
            final shows =
                stored && await _showsAfterStore(target, sources, rejected);
            if (_stale(job, epoch)) return const WalkLeft();
            if (shows) {
              return _afterFound(job, source, o, answered, transient);
            }
            // Not storable, or stored but not shown: a miss that is not cached.
            transient[source.id] = SourceBackoff(
              until: clock().add(skipRetry),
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
                now: clock().millisecondsSinceEpoch,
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
              now: clock(),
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
    if (_stale(job, epoch) || job.dirty) return const WalkLeft();
    final unanswered = [
      for (final s in o.open)
        if (!answered.contains(s.id)) s,
    ];
    return WalkEnded(
      unanswered.isEmpty
          ? (refusedMiss ? const LookupNotFound() : null)
          : endOutcome(
              eligible: o.eligible,
              open: unanswered,
              backoff: {...backoff.snapshot(), ...transient},
              now: clock(),
            ),
    );
  }

  /// Before the own source is asked: waits for a run of its item that goes
  /// (a tap), leaving when the job goes stale or is cancelled, then reads the
  /// item's row again. A source the row closes by now is not asked; one whose
  /// tapped run failed waits a [skipRetry]; else the caller may ask, after one
  /// more look at the running runs directly before `begin`.
  Future<_Gate> _gateOwn(
    LookupJob job,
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
      if (isPlayingSourceClosed(entries, source, clock(), rejected)) {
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
  WalkResult _afterFound(
    LookupJob job,
    LyricsSource found,
    OpenSources o,
    Set<String> answered,
    Map<String, SourceBackoff> transient,
  ) {
    if (job.dirty) return const WalkLeft();
    final sources = sourcesOf(job.target);
    final at = sources.indexWhere((s) => s.id == found.id);
    final above = [
      for (final s in o.open)
        if (s.item != null &&
            !answered.contains(s.id) &&
            sources.indexWhere((x) => x.id == s.id) < at)
          s,
    ];
    if (above.isEmpty) return const WalkEnded(null);
    return WalkEnded(
      endOutcome(
        eligible: above,
        open: above,
        backoff: {...backoff.snapshot(), ...transient},
        now: clock(),
      ),
    );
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
    final now = clock().millisecondsSinceEpoch;
    final rows = [
      ...await cache.readFresh(target.cacheKey, now: now),
      if (target.item != null)
        ...await cache.readFresh(target.item!.cacheKey, now: now),
    ];
    return [for (final r in rows) await entryOfRow(r, parse)];
  }

  Future<RejectedResults> _rejectedOf(LookupJob job) async {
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
      now: clock().millisecondsSinceEpoch,
    );
    return stored == StoreResult.stored;
  }
}
