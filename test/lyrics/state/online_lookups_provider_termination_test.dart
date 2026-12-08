import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_status.dart';
import 'package:kanaru/src/lyrics/state/online/online_lookup_providers.dart';
import 'package:kanaru/src/lyrics/state/online/playing_source_provider.dart';
import 'package:kanaru/src/lyrics/state/track_lyrics_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';

/// Each seed is a test of its own, so a failure names the seed to replay.
const _seeds = 12;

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

  /// A result or "no match": one question is enough.
  bool get answers => index <= _Answer.miss.index;
}

void main() {
  for (var seed = 0; seed < _seeds; seed++) {
    test(
      'seed $seed: every source answers once, a failing one rests, the end '
      'is quiet',
      () => _World(seed).run(),
    );
  }
}

/// One world over the real providers: each source gives one fixed answer
/// after the event queue ran, hours pass on the simulated clock and every
/// timer fires as in the app. At the end nothing runs, no timer waits and no
/// driver is watched with an idle job; a later play in a new container asks
/// no source that answered.
class _World {
  _World(this.seed) : rnd = Random(seed);

  final int seed;
  final Random rnd;
  final log = <String>[];
  late final LyricsHarness h;
  late final TrackId track;
  final answers = <String, _Answer>{};

  /// Every question: the source and whether lyrics showed at that moment.
  final asks = <(String, bool)>[];
  String? src;

  Never _fail(String why) =>
      fail('seed $seed: $why\n  world: ${log.join(' | ')}');

  Future<void> run() async {
    h = LyricsHarness();
    addTearDown(h.dispose);
    final plugins = [
      for (var i = 0; i < 1 + rnd.nextInt(3); i++) await h.installLyrics('p$i'),
    ];
    final withOwn = rnd.nextBool();
    if (withOwn) src = await h.installStreamingSource('Tube');
    track = withOwn
        ? await h.addRemoteSong(src!, 'v1')
        : await h.addSongRow('a.flac');
    for (final id in plugins) {
      final answer = _Answer.values[rnd.nextInt(_Answer.values.length)];
      answers[id] = answer;
      h.runner.on(id, 'search', (_, _) => _answer(id, answer, plugin: true));
      h.runner.answer(id, 'lyrics', lyricsAnswer(instrumental: true));
    }
    if (src != null) {
      final answer = _Answer.values[rnd.nextInt(_Answer.values.length)];
      answers[src!] = answer;
      h.sourceLyrics.on(src!, (_) => _answer(src!, answer, plugin: false));
    }
    log.add(
      [
        for (final e in answers.entries)
          '${e.key.substring(e.key.length - 2)}=${e.value.name}',
      ].join(' '),
    );

    final sub = h.container.listen(trackLyricsProvider(track), (_, _) {});
    h.play(track);
    // Long enough for waits of 20 minutes to come round more than 3 times.
    await h.advanceFar(const Duration(minutes: 100));
    final shown = _isShown(sub.read());
    _checkCounts();
    if (shown) await _checkQuiet();

    // A later play in a new container: nothing of the memory is left.
    final before = _counts();
    sub.close();
    final c = h.newContainer();
    c.listen(trackLyricsProvider(track), (_, _) {});
    await h.advance(const Duration(minutes: 2));
    for (final e in answers.entries) {
      if (e.value.answers && (before[e.key] ?? 0) > 0) {
        if (_counts()[e.key] != before[e.key]) {
          _fail('${e.key} answered and was asked again in a new container');
        }
      }
    }
  }

  bool _isShown(TrackLyrics s) => s is LyricsShown || s is LyricsInstrumental;

  Future<RunOutcome> _answer(
    String id,
    _Answer answer, {
    required bool plugin,
  }) async {
    asks.add((id, _isShown(h.container.read(trackLyricsProvider(track)))));
    // The answer lands after the recomputes that the question caused.
    await pumpEventQueue();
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
      _Answer.paused => RunPaused(h.clock.add(const Duration(minutes: 2))),
      // Waits of 15 minutes or more: a count must outlive the wait.
      _Answer.pausedLong => RunPaused(h.clock.add(const Duration(minutes: 20))),
      _Answer.retryAfterLong => const RunFailed(
        RunFailReason.timeout,
        fetchFailure: FetchFailureInfo(
          kind: FetchFailureKind.rateLimited,
          retryAfter: Duration(minutes: 15),
        ),
      ),
      _Answer.needsConfig => const RunNeedsConfig(['key']),
      _Answer.unavailable => const RunUnavailable(
        RunUnavailableReason.packageUnreadable,
      ),
    };
  }

  Map<String, int> _counts() {
    final counts = <String, int>{};
    for (final (id, _) in asks) {
      counts[id] = (counts[id] ?? 0) + 1;
    }
    return counts;
  }

  void _checkCounts() {
    final counts = _counts();
    for (final e in answers.entries) {
      final n = counts[e.key] ?? 0;
      if (e.value.answers && n > 1) {
        _fail('${e.key} answers and was asked $n times');
      }
      final over = asks.where((a) => a.$1 == e.key && a.$2).length;
      if (!e.value.answers && over > 3) {
        _fail('${e.key} fails over lyrics and was asked $over times');
      }
    }
  }

  /// With lyrics on screen the lookup comes to rest: nothing runs, no timer
  /// waits, no driver is watched with an idle job, and hours without an event
  /// ask nothing more.
  Future<void> _checkQuiet() async {
    final lookups = h.container.read(onlineLookupsProvider);
    if (lookups.runningJobs != 0) _fail('a job runs at the end');
    if (h.lookupTimers.any((t) => t.isActive)) _fail('a lookup timer waits');
    if (h.wakeTimers.any((t) => t.isActive)) _fail('a wake timer waits');
    final facts = h.container.read(lyricsFactsProvider(track)).value!;
    final target = lookupTargetOf(
      facts,
      h.container.read(playingSourceProvider(track)),
    );
    if (h.container.read(lookupDriverProvider(target).exists) &&
        lookups.isIdle(target.jobKey)) {
      _fail('a driver is watched and its job is idle');
    }
    final before = asks.length;
    h.clock = h.clock.add(const Duration(hours: 3));
    await h.advance(const Duration(seconds: 30));
    if (asks.length != before) _fail('a source was asked after hours of calm');
  }
}
