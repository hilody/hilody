import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/online/online_lookups.dart';
import 'package:hilody/src/lyrics/data/online/online_row_mapper.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_target.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/domain/online/online_cache_pick.dart';
import 'package:hilody/src/lyrics/domain/online/online_rows.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../../database/support/test_db.dart';
import '../../support/fake_plugin_runner.dart';
import '../../support/online_lookup_rig.dart';

/// Each seed is a test of its own, so a failure names the seed to replay.
const _seeds = 48;

/// How long a world that has nothing to show may keep retrying its failing
/// sources before the run stops looking at it.
const _horizon = Duration(minutes: 30);

/// The horizon while lyrics are on screen: long waits (a 20-minute pause) must
/// come round more than three times for a missing rest to show.
const _horizonOverLyrics = Duration(hours: 3);

/// What a source answers to every question it is asked.
enum _Answer {
  synced,
  plain,
  instrumental,
  miss,
  timeout,
  busy,
  paused,
  pausedLong,
  retryAfterLong,
  needsConfig,
  unavailable;

  /// The source gives a result or says "no match": one question is enough.
  bool get answers => index <= _Answer.miss.index;
}

void main() {
  for (var seed = 0; seed < _seeds; seed++) {
    test(
      'seed $seed: every source answers once, a failing one rests, then it is quiet',
      () => _World(seed).run(),
    );
  }
}

/// One world: sources that each give one fixed answer, a resolution that
/// recomputes when something it reads changes (a recorded end, a row, the wake
/// time it asked for) and nothing else, and hours of simulated time. The
/// answers come after the event queue ran, as on a network.
class _World {
  _World(this.seed) : rnd = Random(seed);

  final int seed;
  final Random rnd;
  final log = <String>[];
  late final LookupRig r;
  late final LookupTarget target;
  final answers = <String, _Answer>{};

  /// Every question: the source and whether lyrics were on screen then.
  final asks = <(String, bool)>[];
  LookupWatch? watching;

  Never _fail(String why) =>
      fail('seed $seed: $why\n  world: ${log.join(' | ')}');

  Future<void> run() async {
    r = LookupRig();
    addTearDown(r.dispose);
    final source = await addSource(r.db);
    await addTrack(r.db, source, locator: 'a.flac');
    target = songTarget(item: ownItem);
    _build();
    await _session('first play');
    await _check(firstSession: true);
    // A later play in a new container: nothing of the memory is left, the
    // rows stay. Sources that answered are not asked again.
    watching?.release();
    watching = null;
    await r.settle();
    final before = _asked();
    r.backoff.clear();
    r.lookups.reset();
    asks.clear();
    await _session('second play');
    for (final id in answers.keys) {
      if (answers[id]!.answers &&
          (before[id] ?? 0) > 0 &&
          _asked()[id] != null) {
        _fail('$id answered in the first play and was asked again');
      }
    }
    await _check(firstSession: false);
  }

  void _build() {
    final plugins = [for (var i = 0; i < 1 + rnd.nextInt(4); i++) 'p$i'];
    final list = [for (final id in plugins) fakeSource(id)];
    final hasOwn = rnd.nextInt(3) != 0;
    if (hasOwn) list.insert(rnd.nextInt(list.length + 1), ownSource());
    r.sources = list;
    r.started = true;
    for (final s in list) {
      final answer = _Answer.values[rnd.nextInt(_Answer.values.length)];
      answers[s.id] = answer;
      if (s.item != null) {
        r.sourceLyrics.on(s.id, (_) => _answer(s.id, answer, plugin: false));
      } else {
        r.runner.on(
          s.id,
          'lyrics.search',
          (_, _) => _answer(s.id, answer, plugin: true),
        );
        r.runner.answer(s.id, 'lyrics.get', lyricsAnswer(instrumental: true));
      }
    }
    log.add([for (final s in list) '${s.id}=${answers[s.id]!.name}'].join(' '));
  }

  Future<RunOutcome> _answer(
    String id,
    _Answer answer, {
    required bool plugin,
  }) async {
    asks.add((id, await _shown() != null));
    // The answer lands after the recomputes that the question caused, and the
    // resolution recomputes again a few turns after the rows it wrote.
    await pumpEventQueue();
    final rows = (await _entries()).length;
    unawaited(
      Future(() async {
        await pumpEventQueue(times: 6);
        // A failure writes no row: nothing the resolution reads changed.
        if ((await _entries()).length != rows) await _recompute();
      }),
    );
    final words = 'words $id';
    return switch (answer) {
      _Answer.synced =>
        plugin
            ? searchAnswer([searchItem(id: 'r', lyrics: '[00:01.00] $words')])
            : lyricsAnswer(synced: '[00:01.00] $words'),
      _Answer.plain =>
        plugin
            ? searchAnswer([searchItem(id: 'r', lyrics: words)])
            : lyricsAnswer(plain: words),
      _Answer.instrumental =>
        plugin
            ? searchAnswer([searchItem(id: 'r')])
            : lyricsAnswer(instrumental: true),
      _Answer.miss => plugin ? searchAnswer([]) : lyricsAnswer(),
      _Answer.timeout => const RunFailed(RunFailReason.timeout),
      _Answer.busy => const RunBusy(),
      _Answer.paused => RunPaused(r.clock.add(const Duration(minutes: 2))),
      // Waits of 15 minutes or more: a count must outlive the wait.
      _Answer.pausedLong => RunPaused(r.clock.add(const Duration(minutes: 20))),
      _Answer.retryAfterLong => const RunScriptError(
        RunErrorKind.rateLimited,
        'rate limited',
        retryAfter: Duration(minutes: 15),
      ),
      _Answer.needsConfig => const RunNeedsConfig(['key']),
      _Answer.unavailable => const RunUnavailable(
        RunUnavailableReason.packageUnreadable,
      ),
    };
  }

  Future<List<dynamic>> _entries() async {
    final rows = [
      ...await r.cache.readFresh(target.cacheKey, now: r.nowMs),
      ...await r.cache.readFresh(ownItem.cacheKey, now: r.nowMs),
    ];
    return [for (final row in rows) await entryOfRow(row, <R>(f) async => f())];
  }

  Future<Object?> _shown() async => lyricsFromCache(
    [for (final e in await _entries()) e as OnlineCacheEntry],
    r.sources,
    const Duration(seconds: 200),
    const RejectedResults(),
  );

  var _recomputing = false;
  var _again = false;
  DateTime? _wake;

  /// What the resolution of the playing track does when it recomputes: it
  /// watches the lookup while it wants a source (and starts an idle job),
  /// lets go when it does not, and notes the time it wants to wake at.
  Future<void> _recompute() async {
    if (_recomputing) {
      _again = true;
      return;
    }
    _recomputing = true;
    do {
      _again = false;
      final res = await r.resolve(target);
      _wake = res.wakeAt;
      if (res.needsLookup) {
        watching ??= r.lookups.watch(target);
        r.lookups.startIfIdle(target.jobKey);
        for (final t in r.timers.where((t) => t.isActive).toList()) {
          t.fire();
        }
      } else if (watching != null) {
        watching!.release();
        watching = null;
      }
    } while (_again);
    _recomputing = false;
  }

  /// A recompute follows what the resolution reads: a recorded end, and the
  /// rows a source's answer wrote (a few turns after the answer). Between
  /// those events and the wake time it asked for, nothing recomputes.
  Future<void> _session(String name) async {
    final start = r.clock;
    r.onPublish = () => unawaited(_recompute());
    unawaited(_recompute());
    var quiet = 0;
    var seen = -1;
    for (var i = 0; i < 4000; i++) {
      await pumpEventQueue();
      if (r.lookups.runningJobs > 0 || _recomputing || asks.length != seen) {
        seen = asks.length;
        quiet = 0;
        continue;
      }
      if (++quiet < 4) continue;
      final wake = _wake;
      if (wake == null) {
        log.add('$name: quiet after ${r.clock.difference(start).inSeconds} s');
        return;
      }
      final limit = await _shown() != null ? _horizonOverLyrics : _horizon;
      if (r.clock.difference(start) > limit) {
        log.add('$name: still retrying after the horizon');
        return;
      }
      r.clock = wake.isAfter(r.clock)
          ? wake.add(const Duration(milliseconds: 1))
          : r.clock.add(minWake);
      quiet = 0;
      unawaited(_recompute());
    }
    _fail('$name: does not settle');
  }

  Map<String, int> _asked() {
    final counts = <String, int>{};
    for (final (id, _) in asks) {
      counts[id] = (counts[id] ?? 0) + 1;
    }
    return counts;
  }

  Future<void> _check({required bool firstSession}) async {
    final counts = _asked();
    for (final entry in answers.entries) {
      final n = counts[entry.key] ?? 0;
      if (entry.value.answers && n > 1) {
        _fail('${entry.key} answers and was asked $n times');
      }
      final over = asks.where((a) => a.$1 == entry.key && a.$2).length;
      if (!entry.value.answers && over > 3) {
        _fail('${entry.key} fails over lyrics and was asked $over times');
      }
    }
    if (await _shown() == null) return; // retried as before: no end to judge
    // Hours pass with no event: nothing starts, nothing is left waiting.
    r.clock = r.clock.add(const Duration(hours: 3));
    await r.settle();
    if (r.lookups.runningJobs != 0) _fail('a job runs at the end');
    if (r.timers.any((t) => t.isActive)) _fail('a timer is still active');
    // The driver is let go only by a recompute: the last one saw no source
    // left, or the job must still run or wait.
    if (watching != null && r.lookups.isIdle(target.jobKey)) {
      _fail('a driver is watched and its job is idle');
    }
    if (await r.isStuck(target)) {
      _fail('the resolution wants a source and the job is idle');
    }
  }
}
