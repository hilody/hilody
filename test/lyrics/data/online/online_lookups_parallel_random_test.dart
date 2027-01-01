import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/lyrics/data/online/online_lookups.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/online_cache_pick.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../../database/support/test_db.dart';
import '../../support/fake_plugin_runner.dart';
import '../../support/online_lookup_rig.dart';

/// Each seed is a test of its own, so a failure names the seed to replay.
const _seeds = 100;
const _steps = 16;

/// Runs one world may make; more means the lookup loops.
const _maxRuns = 200;

void main() {
  for (var seed = 0; seed < _seeds; seed++) {
    test(
      'seed $seed: it settles, what shows only gets better, late answers of '
      'dropped questions count for nothing',
      () => _World(seed).run(),
    );
  }
}

/// Up to six sources whose answers (of this recording, of another or an
/// unknown length) come in any order, also long after their question was
/// cancelled. No refusal and no deleted row: the rank on screen never drops.
class _World {
  _World(this.seed) : rnd = Random(seed);

  final int seed;
  final Random rnd;
  final log = <String>[];
  late final LookupRig r;
  final target = songTarget(item: ownItem);
  final pending = <(Completer<RunOutcome>, CancelToken, bool)>[];
  LookupWatch? watching;

  /// Words of answers that came after their question was cancelled.
  final late_ = <String>[];
  var _answers = 0;
  var _rank = 0;
  String? _provider;

  Never _fail(String why) =>
      fail('seed $seed: $why\n  steps: ${log.join(' | ')}');

  Future<void> run() async {
    r = LookupRig();
    addTearDown(r.dispose);
    await addTrack(r.db, await addSource(r.db), locator: 'a.flac');
    r.runner.ignoresCancel = true;
    r.sourceLyrics.ignoresCancel = true;
    final ids = [for (var i = 0; i < 1 + rnd.nextInt(6); i++) 'p$i'];
    r.sources = [for (final id in ids) fakeSource(id)];
    if (rnd.nextBool()) {
      r.sources.insert(rnd.nextInt(r.sources.length + 1), ownSource());
      r.sourceLyrics.on(
        'own',
        (_) => _pend(r.sourceLyrics.tokens.last!, plugin: false),
      );
    }
    for (final id in ids) {
      r.runner.on(
        id,
        'lyrics.search',
        (_, cancel) => _pend(cancel!, plugin: true),
      );
    }
    for (var i = 0; i < _steps; i++) {
      await _reconcile();
      await _act();
      await r.settle();
      await _check();
    }
    for (var i = 0; i < 40; i++) {
      while (pending.isNotEmpty) {
        _completeOne();
      }
      await r.settle();
      await _reconcile();
      await r.settle();
      await _check();
      if (pending.isEmpty) break;
    }
    if (pending.isNotEmpty) _fail('answers left pending');
    if (await r.isStuck(target)) _fail('stuck searching');
    if (r.lookups.runningJobs != 0) {
      _fail('a job runs with nothing to wait for');
    }
    if (r.runsNow.values.any((run) => run.running)) {
      _fail('a run is marked running');
    }
    final runs = r.runner.calls.length + r.sourceLyrics.calls.length;
    if (runs > _maxRuns) _fail('$runs runs: the lookup keeps asking');
  }

  Future<RunOutcome> _pend(CancelToken cancel, {required bool plugin}) {
    final answer = Completer<RunOutcome>();
    pending.add((answer, cancel, plugin));
    final going = pending.where((p) => !p.$2.isCancelled).length;
    if (going > 3) _fail('$going questions at once');
    return answer.future;
  }

  RunOutcome _answer(bool plugin, String words) {
    final synced = '[00:01.00] $words';
    final kind = rnd.nextInt(8);
    final length = [200000, 202000, null][rnd.nextInt(3)];
    return switch (kind) {
      0 => plugin ? searchAnswer([]) : lyricsAnswer(),
      1 || 2 || 3 =>
        plugin
            ? searchAnswer([
                searchItem(id: words, lyrics: synced, durationMs: length),
              ])
            : lyricsAnswer(synced: synced),
      4 =>
        plugin
            ? searchAnswer([searchItem(id: words, lyrics: words)])
            : lyricsAnswer(plain: words),
      5 => const RunFailed(RunFailReason.timeout),
      6 => RunPaused(r.clock.add(const Duration(minutes: 2))),
      _ => const RunBusy(),
    };
  }

  void _completeOne() {
    final (answer, cancel, plugin) = pending.removeAt(
      rnd.nextInt(pending.length),
    );
    final words = 'words${_answers++}';
    if (cancel.isCancelled) late_.add(words);
    log.add(cancel.isCancelled ? 'late $words' : 'answer $words');
    // Ages apart, so that of two results of one rank the first stays.
    r.clock = r.clock.add(const Duration(seconds: 1));
    answer.complete(_answer(plugin, words));
  }

  Future<void> _reconcile() async {
    if ((await r.resolve(target)).needsLookup) {
      watching ??= r.lookups.watch(target);
      r.lookups.startIfIdle(target.jobKey);
      for (final t in r.timers.where((t) => t.isActive).toList()) {
        t.fire();
      }
    } else if (watching != null) {
      watching!.release();
      watching = null;
    }
    await r.settle();
  }

  Future<void> _act() async {
    switch (rnd.nextInt(10)) {
      case 0:
        log.add('reset');
        r.lookups.reset();
      case 1:
        log.add('left');
        watching?.release();
        watching = null;
      case 2:
        log.add('recheck');
        r.lookups.recheck();
      case 3:
        log.add('clock+10m');
        r.clock = r.clock.add(const Duration(minutes: 10));
      default:
        if (pending.isNotEmpty) _completeOne();
    }
  }

  Future<void> _check() async {
    final state = (await r.resolve(target)).state;
    final (rank, provider) = switch (state) {
      LyricsShown(:final lyrics) => (
        !lyrics.synced
            ? 1
            : sameRecording(lyrics.online!, const Duration(seconds: 200))
            ? 3
            : 2,
        lyrics.online!.providerId,
      ),
      _ => (0, null),
    };
    if (rank < _rank) _fail('rank fell from $_rank to $rank');
    if (rank == _rank && rank > 0 && provider != _provider) {
      _fail('$provider took the place of $_provider at rank $rank');
    }
    _rank = rank;
    _provider = provider;
    for (final row in [
      ...await r.cache.readFresh(target.cacheKey, now: r.nowMs),
      ...await r.cache.readFresh(ownItem.cacheKey, now: r.nowMs),
    ]) {
      final text = row.syncedText ?? row.plainText ?? '';
      for (final words in late_) {
        if (text.split(' ').last == words) {
          _fail('a dropped question wrote $words');
        }
      }
    }
  }
}
