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
import '../reading/ruby_json_codec.dart';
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

  /// Walks the sources of [job] once and returns how it ended. It records
  /// nothing and publishes nothing: the service does, in the same synchronous
  /// step as its dirty check.
  ///
  /// One loop, the rule asked anew before every question: read the rows, pick
  /// what shows, [openSources]; ask the first open source that can be asked,
  /// is not in backoff and was not tried in this walk; write its answer; go
  /// again. None left: the end is built from that same [OpenSources]. So a
  /// result, a rest, a row a tap wrote and the started gate all count at the
  /// next step, and nothing is asked twice in a walk.
  Future<WalkResult> walk(LookupJob job, int epoch) async {
    final target = job.target;
    final cancel = job.cancel;
    final song = target.jobKey;
    job.read
      ..clear()
      ..addAll(job.tracks.keys);
    final rejected = await _rejectedOf(job);
    // Sources that failed or were skipped in this lookup.
    final transient = <String, SourceBackoff>{};
    // Sources that gave a result (a row, a miss, a refused text).
    final answered = <String>{};
    // Sources picked in this walk (asked, or left by the gate). One in its
    // backoff is not added on purpose: it may be asked later in the walk.
    final tried = <String>{};
    late OpenSources o;
    // Whether lyrics were on screen at the last step.
    var overLyrics = false;
    var rests = const <String, DateTime>{};
    walkStep:
    while (true) {
      final entries = await _entriesOf(target);
      if (_stale(job, epoch)) return const WalkLeft();
      final sources = sourcesOf(target);
      final shown = lyricsFromCache(
        entries,
        sources,
        target.query.duration,
        rejected,
      );
      overLyrics = shown != null;
      rests = backoff.restingOf(song);
      o = openSources(
        sources: sources,
        cache: entries,
        now: clock(),
        rejected: rejected,
        searchable: target.searchable,
        shown: shown,
        trackDuration: target.query.duration,
        resting: rests.keys.toSet(),
        started: job.tracks.keys.any(started),
      );
      final source = o.open
          .where(
            (s) =>
                s.askable && backoff.of(s.id) == null && !tried.contains(s.id),
          )
          .firstOrNull;
      if (source == null) break;
      tried.add(source.id);
      // Failures count towards a rest only while lyrics are on screen.
      void countFailure() {
        // The count expires [songRest] after the source could be asked again,
        // not after the failure.
        if (shown != null) {
          backoff.failedOver(
            song,
            source.id,
            until: (transient[source.id] ?? backoff.of(source.id))?.until,
          );
        }
      }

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
            // The rows changed under the walk: the next step reads them.
            continue walkStep;
          case _Gate.failedMeanwhile:
            // The tapped run's own reason, as far as the lyrics area has
            // one: a network or rate-limit failure is a network wait, the
            // rest (needs configuration, no answer) is "not answered". A
            // failed tap is not counted towards a rest.
            final why = ownRuns.of(itemKey)?.failure;
            transient[source.id] = SourceBackoff(
              until: clock().add(skipRetry),
              network:
                  why == PlayingRunFailure.network ||
                  why == PlayingRunFailure.rateLimited,
            );
            continue walkStep;
          case _Gate.ask:
            break;
        }
        // A tap that began since the check is waited for again; else the run
        // begins here, directly before the `try` that ends it.
        if (ownRuns.isRunning(itemKey)) continue;
        ticket = ownRuns.begin(itemKey);
        break;
      }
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
              run: parse,
            );
            if (!stored) {
              if (_stale(job, epoch)) return const WalkLeft();
              // No lyrics (or none storable): a miss that closes the row.
              await putOwnMiss(
                cache,
                item,
                now: clock().millisecondsSinceEpoch,
              );
            }
            // The row is written and read once more (its watchers are served
            // before the spinner goes). The run ends here, before the stale
            // check: a walk that lost its watcher still answered.
            await _entriesOf(target);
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
            if (stored) {
              answered.add(source.id);
            } else {
              // Not storable: a miss that is not cached.
              transient[source.id] = SourceBackoff(
                until: clock().add(skipRetry),
                network: false,
              );
              countFailure();
            }
          case LookupMiss():
            // A found row of this source (shared with another track of the
            // key, which may use it) is never replaced by a miss of this
            // track.
            if (!entries.any((e) => e.providerId == source.id && e.found)) {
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
            countFailure();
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
            countFailure();
            if (ticket != null) {
              ownRuns.failed(ticket, failureOfSkip(reason), source);
            }
        }
      } on Object {
        // An error while the answer is handled (a database write) is a
        // failure of this source too.
        countFailure();
        rethrow;
      } finally {
        // Whatever way the walk leaves (cancelled, released, reset, a
        // database error) the run is over; a run that gave an answer ended
        // already.
        if (ticket != null) ownRuns.abandoned(ticket);
      }
    }
    // A change landed under the walk: the next walk records the end.
    if (_stale(job, epoch) || job.dirty) return const WalkLeft();
    return WalkEnded(
      _endOf(o, answered, transient, rests)?.withOverLyrics(overLyrics),
    );
  }

  /// The end of a walk, from the last [OpenSources] it saw. [answered]
  /// sources are not left; a rest that is still on is the end's [restEnd].
  LookupOutcome? _endOf(
    OpenSources o,
    Set<String> answered,
    Map<String, SourceBackoff> transient,
    Map<String, DateTime> rests,
  ) {
    DateTime? restEnd;
    for (final s in o.resting) {
      final until = rests[s.id];
      if (until != null && (restEnd == null || until.isBefore(restEnd))) {
        restEnd = until;
      }
    }
    final left = [
      for (final s in o.open)
        if (!answered.contains(s.id)) s,
    ];
    if (left.isNotEmpty) {
      final end = endOutcome(
        eligible: o.eligible,
        open: left,
        backoff: {...backoff.snapshot(), ...transient},
        now: clock(),
      );
      return restEnd == null ? end : end.withRestEnd(restEnd);
    }
    // A source that answered is still open (the track refuses its text): not
    // found, until a change. A rest with nothing else left must be recorded
    // too: a third failure writes no row, so nothing else would recompute.
    if (o.open.isNotEmpty || restEnd != null) {
      return LookupNotFound(restEnd: restEnd);
    }
    // A row was written, and that recomputes.
    return null;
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

  /// Every row, old misses too: [openSources] judges their age, as for what
  /// the screen reads.
  Future<List<OnlineCacheEntry>> _entriesOf(LookupTarget target) async {
    final rows = [
      ...await cache.readAll(target.cacheKey),
      if (target.item != null) ...await cache.readAll(target.item!.cacheKey),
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
      romanizedText: body.romanizedText,
      romanizedLanguage: body.romanizedLanguage,
      rubyJson: encodeReadingRubyJson(body.reading),
      now: clock().millisecondsSinceEpoch,
      run: parse,
    );
    return stored == StoreResult.stored;
  }
}
