import 'dart:async';

import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/lyrics/data/online/lyrics_run_client.dart';
import 'package:kanaru/src/lyrics/data/online/online_backoff.dart';
import 'package:kanaru/src/lyrics/data/online/online_cache_store.dart';
import 'package:kanaru/src/lyrics/data/online/online_lookups.dart';
import 'package:kanaru/src/lyrics/data/online/playing_source_runs.dart';
import 'package:kanaru/src/lyrics/domain/online/playing_run.dart';
import 'package:kanaru/src/lyrics/data/online/reject_store.dart';
import 'package:kanaru/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:kanaru/src/lyrics/domain/online/lookup_target.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_source.dart';
import 'package:kanaru/src/lyrics/domain/online/source_item.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

import 'package:flutter_test/flutter_test.dart' show pumpEventQueue;
import 'package:kanaru/src/lyrics/data/online/online_row_mapper.dart';
import 'package:kanaru/src/lyrics/domain/online/online_cache_pick.dart';
import 'package:kanaru/src/lyrics/domain/online/online_resolution.dart';

import '../../database/support/test_db.dart';
import 'fake_plugin_runner.dart';
import 'fake_source_lyrics.dart';

/// A timer the test fires by hand.
class ManualTimer implements Timer {
  ManualTimer(this.after, this._run);

  final Duration after;
  final void Function() _run;
  bool _active = true;
  bool fired = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => fired ? 1 : 0;

  @override
  void cancel() => _active = false;

  void fire() {
    if (!_active) return;
    _active = false;
    fired = true;
    _run();
  }
}

/// The item of the track's own source in the tests.
const ownItem = SourceItem(installId: 'own', account: null, itemId: 'item-1');

/// The track's own source: a streaming plugin `own` with its item.
LyricsSource ownSource({
  bool enabled = true,
  SourceProblem? problem,
  DateTime? pausedUntil,
}) => LyricsSource(
  id: ownItem.installId,
  name: 'Own',
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: enabled,
  problem: problem,
  pausedUntil: pausedUntil,
  item: ownItem,
);

LyricsSource fakeSource(
  String id, {
  bool enabled = true,
  SourceProblem? problem,
  DateTime? pausedUntil,
}) => LyricsSource(
  id: id,
  name: id,
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: enabled,
  problem: problem,
  pausedUntil: pausedUntil,
);

/// The song `Song` by `Artist`, 200 s, as the track [id].
LookupTarget songTarget({
  int id = 1,
  String title = 'Song',
  SourceItem? item,
  Duration duration = const Duration(seconds: 200),
}) => LookupTarget(
  item: item,
  trackId: TrackId(id),
  query: LyricsQuery(title: title, artist: 'Artist', duration: duration),
  artists: const ['Artist'],
);

const inlineLyrics = '[00:01.00] hello';

/// A database, a fake runner and the lookups service over them, with a clock
/// and the long timers (retry) under the test's hand. Debounce-free: a zero
/// timer is a real one.
class LookupRig {
  LookupRig({int? slots, Duration debounce = Duration.zero})
    : runner = FakePluginRunner(slots: slots) {
    db = openTestDb();
    cache = OnlineCacheStore(db);
    rejects = RejectStore(db);
    backoff = OnlineBackoff(now: () => clock, random: () => 0);
    ownRuns = PlayingSourceRuns(
      onChanged: (m) {
        runsNow = m;
        runsHook?.call(m);
      },
    );
    lookups = OnlineLookups(
      client: LyricsRunClient(
        runner,
        run: <R>(f) async => await f(),
        sourceLyrics: sourceLyrics,
      ),
      cache: cache,
      rejects: rejects,
      backoff: backoff,
      ownRuns: ownRuns,
      now: () => clock,
      debounce: debounce,
      sources: (_) => sources,
      started: (_) => started,
      onOutcomes: (m) {
        outcomes = m;
        outcomeLog.add(m);
        onPublish?.call();
      },
      timer: (after, run) {
        if (after == Duration.zero) return Timer(after, run);
        final t = ManualTimer(after, run);
        timers.add(t);
        return t;
      },
    );
  }

  final FakePluginRunner runner;
  final sourceLyrics = FakeSourceLyrics();

  /// Whether playback of the track has started (the job reads it per walk).
  bool started = true;
  late final AppDatabase db;
  late final OnlineCacheStore cache;
  late final RejectStore rejects;
  late final OnlineBackoff backoff;
  late final PlayingSourceRuns ownRuns;

  /// The runs of the own source as last published.
  Map<String, PlayingRun> runsNow = {};

  /// Called at every publish of the runs, before the test looks.
  void Function(Map<String, PlayingRun>)? runsHook;
  late final OnlineLookups lookups;
  DateTime clock = DateTime.utc(2026, 11, 23, 12);
  List<LyricsSource> sources = [];
  Map<String, LookupOutcome> outcomes = {};

  /// Called at every publish of the recorded ends, as the resolution that
  /// watches them recomputes.
  void Function()? onPublish;

  /// Every publish of the recorded ends, in order.
  final outcomeLog = <Map<String, LookupOutcome>>[];
  final timers = <ManualTimer>[];

  Future<void> dispose() async {
    lookups.dispose();
    await db.close();
  }

  int get nowMs => clock.millisecondsSinceEpoch;

  Future<void> settle() => pumpEventQueue(times: 30);

  /// What the resolution does after a recompute that still wants a source: it
  /// starts an idle job again (`startIfIdle`, after `minWake`); the test fires
  /// that timer.
  Future<void> restartIfIdle(LookupTarget target) async {
    // The rule applies only while the resolution asks for a source.
    if ((await resolve(target)).needsLookup) {
      lookups.startIfIdle(target.jobKey);
    }
    for (final t in timers.where((t) => t.isActive).toList()) {
      t.fire();
    }
    await settle();
  }

  /// What the resolution says for [target] now, from the rows, rejects, ends
  /// and sources of the rig (the part of the app that reads the lookup).
  Future<LyricsResolution> resolve(LookupTarget target) async {
    final rows = [
      ...await cache.readFresh(target.cacheKey, now: nowMs),
      if (target.item != null)
        ...await cache.readFresh(target.item!.cacheKey, now: nowMs),
    ];
    final set = RejectedSet.of(await rejects.list(target.trackId));
    return resolveTrackLyrics(
      choice: null,
      pin: null,
      local: null,
      cache: [
        for (final row in rows) await entryOfRow(row, <R>(f) async => f()),
      ],
      sources: sources,
      autoOn: true,
      autoSearchable: target.searchable,
      now: clock,
      started: started,
      trackDuration: target.query.duration,
      backoff: backoff.snapshot(),
      resting: backoff.restingOf(target.jobKey).keys.toSet(),
      lookup: outcomes[target.jobKey],
      rejected: RejectedResults(refs: set.refs, hashes: set.hashes),
      ownAskedBefore:
          target.item != null &&
          ownRuns.of(target.item!.cacheKey)?.failure != null,
    );
  }

  /// The endless spinner: the resolution still wants a lookup, a job is
  /// watched, and it will do nothing until something wakes it.
  Future<bool> isStuck(LookupTarget target) async =>
      (await resolve(target)).needsLookup && lookups.isIdle(target.jobKey);
}
