import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/online/online_lookups.dart';
import 'package:hilody/src/lyrics/data/online/online_row_mapper.dart';
import 'package:hilody/src/lyrics/data/online/reject_store.dart';
import 'package:hilody/src/lyrics/domain/lyrics_content_hash.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/online_text.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_target.dart';
import 'package:hilody/src/lyrics/domain/online/online_rows.dart';
import 'package:hilody/src/lyrics/domain/online/open_sources.dart';
import 'package:hilody/src/lyrics/domain/online/online_cache_pick.dart';
import 'package:hilody/src/lyrics/domain/online/online_resolution.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../../database/support/test_db.dart';
import '../../support/fake_plugin_runner.dart';
import '../../support/online_lookup_rig.dart';

/// How many random worlds the property is checked on; each seed is a test of
/// its own, so a failure names the seed to replay.
const _seeds = 200;
const _steps = 14;

/// Runs of sources one world may make; more means the lookup loops.
const _maxRuns = 250;

void main() {
  for (var seed = 0; seed < _seeds; seed++) {
    test(
      'seed $seed: the lookup settles, no idle job while sources are left',
      () => _World(seed).run(),
    );
  }
}

/// One random world: sources, scripted answers and a stream of changes that
/// land between any two steps of the walk (rejects, row deletes, the started
/// gate, the clock). The real [OnlineLookups] runs under the real
/// resolution over an in-memory database.
class _World {
  _World(this.seed) : rnd = Random(seed);

  final int seed;
  final Random rnd;
  final log = <String>[];
  late final LookupRig r;
  late final LookupTarget target;
  final pending = <(Completer<RunOutcome>, bool)>[];
  LookupWatch? watching;

  /// A second track of the same song that joins and leaves the job.
  LookupWatch? joined;
  final track = const TrackId(1);

  Never _fail(String why) =>
      fail('seed $seed: $why\n  steps: ${log.join(' | ')}');

  Future<void> run() async {
    r = LookupRig();
    addTearDown(r.dispose);
    final source = await addSource(r.db);
    await addTrack(r.db, source, locator: 'a.flac');
    await addTrack(r.db, source, locator: 'b.flac');
    target = songTarget(item: ownItem);
    _buildSources();
    // Texts the track refused before the run: they match what sources say.
    for (var k = 0; k < 3; k++) {
      if (rnd.nextBool()) await _refuseText(k);
    }
    for (var i = 0; i < _steps; i++) {
      await pumpEventQueue(times: 4);
      await _reconcile();
      await _act();
    }
    for (var i = 0; i < 40; i++) {
      _completeAll();
      await r.settle();
      await _reconcile();
      await r.settle();
      if (pending.isEmpty) break;
    }
    final res = await _resolve();
    if (res.needsLookup &&
        watching != null &&
        r.lookups.isIdle(target.jobKey)) {
      _fail('idle watched job but ${res.sourcesToAsk} are left (${res.state})');
    }
    if (pending.isNotEmpty) _fail('answers left pending');
    // No job asks any more: no run of the own source stays marked running.
    if (r.lookups.runningJobs == 0 &&
        r.runsNow.values.any((run) => run.running)) {
      _fail('a run is marked running while no job asks');
    }
    await _checkEnds();
    await _checkBestCached();
    final runs = r.runner.calls.length + r.sourceLyrics.calls.length;
    if (runs > _maxRuns) _fail('$runs runs: the lookup keeps asking');
  }

  /// What shows is the best usable cached result by the order of the plan,
  /// worked out here from the rows: the first synced text in list order, else
  /// the first text, else the first instrumental. A refused result is not
  /// usable.
  Future<void> _checkBestCached() async {
    final set = RejectedSet.of(await r.rejects.list(track));
    final rejected = RejectedResults(refs: set.refs, hashes: set.hashes);
    final usable = [
      for (final s in r.sources)
        for (final e in await _entries())
          if (e.providerId == s.id && e.hasResult && !rejected.refuses(e)) e,
    ];
    String? expected;
    for (final e in usable) {
      if (e.text?.synced ?? false) {
        expected = '${e.providerId}:synced';
        break;
      }
    }
    for (final e in usable) {
      if (expected == null && e.text != null) {
        expected = '${e.providerId}:plain';
      }
    }
    for (final e in usable) {
      if (expected == null && e.instrumental) {
        expected = '${e.providerId}:instrumental';
      }
    }
    final state = (await _resolve()).state;
    final got = switch (state) {
      LyricsShown(:final lyrics) =>
        '${lyrics.online!.providerId}:${lyrics.synced ? 'synced' : 'plain'}',
      LyricsInstrumental(:final ref) => '${ref.providerId}:instrumental',
      _ => null,
    };
    if (got != expected) _fail('shows $got, the best cached is $expected');
  }

  /// An end that is live while a source that can be asked has no running wait
  /// must have a wake time, or it never expires.
  Future<void> _checkEnds() async {
    final end = r.outcomes[target.jobKey];
    if (end == null || end.liveUntil != null) return;
    final set = RejectedSet.of(await r.rejects.list(track));
    final rejected = RejectedResults(refs: set.refs, hashes: set.hashes);
    final cached = await _entries();
    final o = openSources(
      sources: r.sources,
      cache: cached,
      now: r.clock,
      rejected: rejected,
      searchable: true,
      shown: lyricsFromCache(
        cached,
        r.sources,
        const Duration(seconds: 200),
        rejected,
      ),
      trackDuration: const Duration(seconds: 200),
      resting: r.backoff.restingOf(target.jobKey).keys.toSet(),
      started: r.started,
    );
    final backoff = r.backoff.snapshot();
    final entries = await _entries();
    // A source whose found row the track refuses is "not found" until a
    // change: no write closes it, so that end has no time by design.
    final askable = [
      for (final s in o.open)
        if (s.askable &&
            backoff[s.id] == null &&
            !entries.any((e) => e.providerId == s.id && e.found))
          s.id,
    ];
    if (askable.isNotEmpty) {
      _fail('an end without a wake time while $askable can be asked');
    }
  }

  void _buildSources() {
    final plugins = [
      for (var i = 0; i < rnd.nextInt(3); i++)
        fakeSource('p$i', enabled: rnd.nextInt(5) != 0),
    ];
    final own = rnd.nextInt(5) != 0
        ? ownSource(enabled: rnd.nextInt(6) != 0)
        : null;
    final list = [...plugins];
    if (own != null) list.insert(rnd.nextInt(list.length + 1), own);
    // One world in three is the shape where a refused text of the source
    // leaves lyrics plugins below it open.
    if (rnd.nextInt(3) == 0) {
      list
        ..clear()
        ..addAll([ownSource(), fakeSource('p0')]);
      plugins.clear();
      plugins.add(fakeSource('p0'));
    }
    r.sources = list;
    r.started =
        list.any((s) => s.item != null && s.id == 'own') && rnd.nextInt(3) == 0
        ? true
        : rnd.nextBool();
    log.add(
      'sources=${[for (final s in list) '${s.id}${s.enabled ? '' : '-off'}']} '
      'started=${r.started}',
    );
    for (final p in plugins) {
      r.runner.on(p.id, 'lyrics.search', (_, _) => _pend(plugin: true));
      // A result without inline lyrics is fetched: an instrumental song.
      r.runner.answer(p.id, 'lyrics.get', lyricsAnswer(instrumental: true));
    }
    r.sourceLyrics.on('own', (_) => _pend(plugin: false));
  }

  Future<RunOutcome> _pend({required bool plugin}) {
    final c = Completer<RunOutcome>();
    pending.add((c, plugin));
    return c.future;
  }

  RunOutcome _answer(bool plugin) {
    final kind = rnd.nextInt(9);
    final words = rnd.nextInt(3);
    if (plugin) {
      return switch (kind) {
        0 => searchAnswer([]),
        1 || 2 => searchAnswer([
          searchItem(id: 'r', lyrics: '[00:01.00] words $words'),
        ]),
        3 || 4 => searchAnswer([searchItem(id: 'r', lyrics: 'words $words')]),
        5 => searchAnswer([searchItem(id: 'r')]),
        6 || 7 => const RunFailed(RunFailReason.timeout),
        _ => const RunBusy(),
      };
    }
    return switch (kind) {
      0 => lyricsAnswer(),
      1 || 2 => lyricsAnswer(synced: '[00:01.00] words $words'),
      3 => lyricsAnswer(plain: 'words $words'),
      4 => lyricsAnswer(instrumental: true),
      5 || 6 => const RunFailed(RunFailReason.timeout),
      7 => RunPaused(r.clock.add(const Duration(minutes: 2))),
      _ => const RunBusy(),
    };
  }

  void _completeAll() {
    for (final (c, plugin) in pending.toList()) {
      if (!c.isCompleted) c.complete(_answer(plugin));
    }
    pending.clear();
  }

  Future<List<OnlineCacheEntry>> _entries() async {
    final rows = [
      ...await r.cache.readFresh(target.cacheKey, now: r.nowMs),
      ...await r.cache.readFresh(ownItem.cacheKey, now: r.nowMs),
    ];
    return [for (final row in rows) await entryOfRow(row, <R>(f) async => f())];
  }

  Future<LyricsResolution> _resolve() async {
    final set = RejectedSet.of(await r.rejects.list(track));
    return resolveTrackLyrics(
      choice: null,
      pin: null,
      local: null,
      cache: await _entries(),
      sources: r.sources,
      autoOn: true,
      autoSearchable: true,
      now: r.clock,
      started: r.started,
      trackDuration: const Duration(seconds: 200),
      backoff: r.backoff.snapshot(),
      lookup: r.outcomes[target.jobKey],
      rejected: RejectedResults(refs: set.refs, hashes: set.hashes),
    );
  }

  /// What the driver provider does: watch while the resolution wants a
  /// lookup, let go when it does not.
  Future<void> _reconcile() async {
    final res = await _resolve();
    if (res.needsLookup) {
      watching ??= r.lookups.watch(target);
      // The rule of the resolution: an idle job is started again.
      r.lookups.startIfIdle(target.jobKey);
      for (final t in r.timers.where((t) => t.isActive).toList()) {
        t.fire();
      }
    } else if (watching != null || joined != null) {
      // Every driver lets go when the resolution wants no lookup.
      watching?.release();
      joined?.release();
      watching = null;
      joined = null;
      await pumpEventQueue(times: 3);
    }
    await _checkEnds();
  }

  Future<void> _act() async {
    switch (rnd.nextInt(14)) {
      case 0:
      case 1:
        if (pending.isNotEmpty) {
          final (c, plugin) = pending.removeAt(rnd.nextInt(pending.length));
          log.add('answer');
          c.complete(_answer(plugin));
        }
      case 2:
        log.add('answerAll');
        _completeAll();
      case 3:
        await _rejectShown();
      case 4:
        await _deleteRow();
      case 6:
        // A refusal by text that lands under a running walk.
        await _refuseText(rnd.nextInt(3));
        r.lookups.recheck(target.jobKey);
      case 5:
        r.started = !r.started;
        log.add('started=${r.started}');
        if (r.started) r.lookups.recheck();
      case 7:
      case 8:
        // Time passes, often while an answer is still pending.
        _tick();
      case 9:
        log.add('reset');
        r.lookups.reset();
      case 10:
        if (joined == null) {
          log.add('second track joins');
          joined = r.lookups.watch(songTarget(id: 2, item: ownItem));
        } else {
          log.add('second track leaves');
          joined!.release();
          joined = null;
        }
      case 11:
      case 12:
        // The walk takes long: time passes, then the answers come.
        _tick();
        if (pending.isNotEmpty) {
          final (c, plugin) = pending.removeAt(rnd.nextInt(pending.length));
          c.complete(_answer(plugin));
        }
      default:
        _tick();
    }
  }

  void _tick() {
    final by = Duration(seconds: 10 + rnd.nextInt(600));
    r.clock = r.clock.add(by);
    log.add('clock+${by.inSeconds}s');
  }

  /// "Không đúng bài" on what shows: the reject and the delete land in one
  /// commit; the signal of the delete and the direct call arrive in either
  /// order.
  Future<void> _rejectShown() async {
    final state = (await _resolve()).state;
    final ref = switch (state) {
      LyricsShown(:final lyrics) => lyrics.online,
      LyricsInstrumental(:final ref) => ref,
      _ => null,
    };
    if (ref == null) return;
    log.add('reject ${ref.providerId}');
    final first = rnd.nextBool();
    await r.rejects.add(
      track,
      providerId: ref.providerId,
      remoteId: ref.remoteId,
      now: r.nowMs,
    );
    if (first) r.lookups.recheck(target.jobKey);
    if (!ref.fromPlaying) {
      await r.cache.deleteRow(target.cacheKey, ref.providerId);
      r.lookups.recheck();
    }
    if (!first) r.lookups.recheck(target.jobKey);
  }

  /// The track refuses the text the scripts answer with as `words [k]`.
  Future<void> _refuseText(int k) async {
    log.add('refuse words $k');
    await r.rejects.add(
      track,
      providerId: 'z$k',
      remoteId: 'z',
      contentHash: lyricsContentHash(
        parseOnlineText(synced: '[00:01.00] words $k')!.lines,
      ),
      now: r.nowMs,
    );
  }

  Future<void> _deleteRow() async {
    final rows = [
      for (final key in [target.cacheKey, ownItem.cacheKey])
        for (final row in await r.cache.readFresh(key, now: r.nowMs))
          (key, row.providerId),
    ];
    if (rows.isEmpty) return;
    final (key, provider) = rows[rnd.nextInt(rows.length)];
    log.add('delete $provider');
    await r.cache.deleteRow(key, provider);
    r.lookups.recheck(); // the listener on deletes of the cache table
  }
}
