import 'dart:async';

import '../../../library/domain/scan/artist_split.dart';
import '../../../media/domain/track_id.dart';
import '../../../plugins/domain/sources/sources_at_once.dart';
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
import 'lookup_runs.dart';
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

/// One pass over the sources of a lookup: asks them in the user's order,
/// [sourcesAtOnce] at a time, writes what they answer to the cache and returns
/// its end. It never records an end; `OnlineLookups` does, so that the dirty
/// check, the record and `running = false` stay one synchronous step.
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
  /// One loop is the only reader, judge and writer; only the questions go at
  /// once. Every step reads the rows and rejects, picks what shows and asks
  /// [openSources]; drops the questions to sources no longer open; writes one
  /// answer and starts over; else fills the free places with open sources
  /// that can be asked, are not in backoff and were not asked in this walk,
  /// and waits. None going and none to wait for: the end is built from that
  /// same [OpenSources]. So a result, a rest, a row a tap wrote and the
  /// started gate all count at the next step, and nothing is asked twice in a
  /// walk.
  Future<WalkResult> walk(LookupJob job, int epoch) async {
    final runs = LookupRuns(ownRuns, (change) => _waiting += change);
    // At once, not at the next step: the plugin runs stop with the walk.
    final stop = job.cancel.listen(
      () => runs
        ..keepOnly(const {})
        ..wake(),
    );
    final wake = job.wake = runs.wake;
    try {
      return await _steps(job, epoch, runs);
    } finally {
      // A newer walk of the job may have set its own.
      if (job.wake == wake) job.wake = null;
      stop();
      runs.close();
    }
  }

  Future<WalkResult> _steps(LookupJob job, int epoch, LookupRuns runs) async {
    final target = job.target;
    final song = target.jobKey;
    job.read
      ..clear()
      ..addAll(job.tracks.keys);
    // Sources that failed or were skipped in this lookup.
    final transient = <String, SourceBackoff>{};
    // Sources that gave a result (a row, a miss, a refused text).
    final answered = <String>{};
    // Sources asked in this walk (or whose tapped run failed). One in its
    // backoff is not added on purpose: it may be asked later in the walk.
    final tried = <String>{};
    while (true) {
      runs.arm();
      final rejected = await _rejectedOf(job);
      if (_stale(job, epoch)) return const WalkLeft();
      // Read last: from here to `ownRuns.begin` nothing is awaited, so no tap
      // can write a row unseen.
      final entries = await _entriesOf(target);
      if (_stale(job, epoch)) return const WalkLeft();
      final sources = sourcesOf(target);
      final shown = lyricsFromCache(
        entries,
        sources,
        target.query.duration,
        rejected,
      );
      final rests = backoff.restingOf(song);
      final o = openSources(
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
      runs.keepOnly({for (final s in o.open) s.id});
      final question = runs.take();
      if (question != null) {
        final left = !await _write(
          job,
          epoch,
          question,
          entries,
          transient,
          answered,
        );
        if (left) return const WalkLeft();
        continue;
      }
      for (final source in o.open) {
        if (runs.going >= sourcesAtOnce) break;
        if (!source.askable ||
            backoff.of(source.id) != null ||
            tried.contains(source.id)) {
          continue;
        }
        PlayingTicket? ticket;
        final itemKey = source.item?.cacheKey;
        if (itemKey != null) {
          // One run per item: a tapped run that goes is waited for, without
          // taking a place.
          final tapped = ownRuns.whenEnded(itemKey);
          if (runs.waitsForTap || tapped != null) {
            if (tapped != null) {
              runs.awaitTap(tapped, () {
                // The tapped run's own reason, as far as the lyrics area has
                // one: a network or rate-limit failure is a network wait, the
                // rest (needs configuration, no answer) is "not answered". A
                // failed tap is not counted towards a rest.
                final why = ownRuns.of(itemKey)?.failure;
                tried.add(source.id);
                transient[source.id] = SourceBackoff(
                  until: clock().add(skipRetry),
                  network:
                      why == PlayingRunFailure.network ||
                      why == PlayingRunFailure.rateLimited,
                );
              });
            }
            continue;
          }
          ticket = ownRuns.begin(itemKey);
          // Its listeners may have reset or disposed the lookups.
          if (_stale(job, epoch)) {
            ownRuns.abandoned(ticket);
            return const WalkLeft();
          }
        }
        tried.add(source.id);
        runs.ask(
          SourceQuestion(source, overLyrics: shown != null, ticket: ticket),
          (cancel) async => askSource(
            client: client,
            source: source,
            target: target,
            rejected: rejected,
            cancel: cancel,
            artistRules: artistRules(),
          ),
        );
      }
      if (runs.going == 0 && !runs.waitsForTap) {
        // A change landed under the walk: the next walk records the end.
        if (job.dirty) return const WalkLeft();
        return WalkEnded(
          _endOf(o, answered, transient, rests)?.withOverLyrics(shown != null),
        );
      }
      await runs.woken;
      if (_stale(job, epoch)) return const WalkLeft();
    }
  }

  /// Writes what one source answered; [entries] are the rows of this step.
  /// False: the walk is over.
  Future<bool> _write(
    LookupJob job,
    int epoch,
    SourceQuestion question,
    List<OnlineCacheEntry> entries,
    Map<String, SourceBackoff> transient,
    Set<String> answered,
  ) async {
    final target = job.target;
    final source = question.source;
    final ticket = question.ticket;
    // Failures count towards a rest only for a question asked while lyrics
    // were on screen.
    void countFailure() {
      // The count expires [songRest] after the source could be asked again,
      // not after the failure.
      if (question.overLyrics) {
        backoff.failedOver(
          target.jobKey,
          source.id,
          until: (transient[source.id] ?? backoff.of(source.id))?.until,
        );
      }
    }

    void skipped(SourceSkip reason, DateTime? until) {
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

    try {
      switch (question.answer) {
        case LookupOwnBody(:final body):
          final item = source.item!;
          final stored = await storeOwnFound(
            cache,
            item,
            body,
            now: clock().millisecondsSinceEpoch,
            run: parse,
          );
          if (!stored) {
            if (_stale(job, epoch)) return false;
            // No lyrics (or none storable): a miss that closes the row.
            await putOwnMiss(cache, item, now: clock().millisecondsSinceEpoch);
          }
          // The row is written and read once more (its watchers are served
          // before the spinner goes). The run ends here, before the stale
          // check: a walk that lost its watcher still answered.
          await _entriesOf(target);
          ownRuns.answered(ticket!);
          if (_stale(job, epoch)) return false;
          answered.add(source.id);
        case LookupFound(:final chosen):
          final stored = await _storeFound(target.cacheKey, source.id, chosen);
          if (_stale(job, epoch)) return false;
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
          // A found row of this source (shared with another track of the key,
          // which may use it) is never replaced by a miss of this track.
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
          skipped(reason, until);
        case LookupAbandoned():
          // Not cancelled by this walk: as a busy source.
          skipped(SourceSkip.busy, null);
      }
    } on Object {
      // An error while the answer is handled (a database write) is a failure
      // of this source too.
      countFailure();
      rethrow;
    } finally {
      // A run that gave an answer ended already.
      if (ticket != null) ownRuns.abandoned(ticket);
    }
    return true;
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
