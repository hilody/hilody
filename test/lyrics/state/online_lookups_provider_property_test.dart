import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart' show BooleanExpressionOperators;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/data/online/pin_store.dart';
import 'package:kanaru/src/lyrics/data/online/playing_source_fetch.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_content_hash.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_status.dart';
import 'package:kanaru/src/lyrics/domain/online/online_text.dart';
import 'package:kanaru/src/lyrics/domain/online/playing_source_row.dart';
import 'package:kanaru/src/lyrics/domain/online/source_item.dart';
import 'package:kanaru/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:kanaru/src/lyrics/state/online/online_commands_provider.dart';
import 'package:kanaru/src/lyrics/state/online/playing_source_fetch_provider.dart';
import 'package:kanaru/src/lyrics/state/online/online_lookup_providers.dart';
import 'package:kanaru/src/lyrics/state/online/playing_source_provider.dart';
import 'package:kanaru/src/lyrics/state/track_lyrics_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';

/// Each seed is a test of its own, so a failure names the seed to replay.
const _seeds = 24;
const _steps = 14;

/// Runs of sources one world may make in its simulated minutes.
const _maxRuns = 400;

void main() {
  for (var seed = 0; seed < _seeds; seed++) {
    test(
      'seed $seed: when the lyrics ask for a source, a job runs or waits',
      () => _World(seed).run(),
    );
  }
}

/// One random world over the real providers: the lyrics state of the playing
/// track, its driver, the source list, the started gate, a view that is
/// covered and comes back, and the timers of the lookups and of the wake-ups
/// fired by a simulated clock. At the end, with the view active again, the
/// rule holds: while the state is "searching", the job is not idle.
class _World {
  _World(this.seed) : rnd = Random(seed);

  final int seed;
  final Random rnd;
  final log = <String>[];
  late final LyricsHarness h;
  late final List<TrackId> tracks;
  final subs = <ProviderSubscription<TrackLyrics>?>[null, null];
  final pending = <(Completer<RunOutcome>, bool)>[];

  /// The taps on the row of the own source; none may stay unfinished.
  final taps = <Future<Object?>>[];

  /// Item keys of the taps that have not returned yet.
  final openTaps = <String>[];
  var playing = 0;
  var entry = 1;
  var started = true;

  /// Counts the steps that may write or drop a kept copy (a keep, a refusal),
  /// so a check of a pin can tell that the world did something else.
  var _pinTouches = 0;

  /// The first view is covered (its provider paused) until it is uncovered.
  var covered = false;
  late final String? src;
  late final List<String> plugins;

  Never _fail(String why) =>
      fail('seed $seed: $why\n  steps: ${log.join(' | ')}');

  Future<void> run() async {
    h = LyricsHarness();
    addTearDown(h.dispose);
    plugins = [
      for (var i = 0; i < rnd.nextInt(3); i++) await h.installLyrics('p$i'),
    ];
    final hasSource = plugins.isEmpty || rnd.nextBool();
    src = hasSource ? await h.installStreamingSource('Tube') : null;
    tracks = [
      for (final locator in ['a', 'b'])
        if (src != null)
          await h.addRemoteSong(src!, 'v$locator')
        else
          await h.addSongRow('$locator.flac'),
    ];
    for (final p in plugins) {
      h.runner.on(p, 'search', (_, _) => _pend(plugin: true));
      // A result without inline lyrics is fetched: an instrumental song.
      h.runner.answer(p, 'lyrics', lyricsAnswer(instrumental: true));
    }
    if (src != null) h.sourceLyrics.on(src!, (_) => _pend(plugin: false));
    started = rnd.nextBool();
    log.add('plugins=${plugins.length} source=${src != null} started=$started');
    for (var k = 0; k < 3; k++) {
      if (rnd.nextInt(3) == 0) await _refuseText(k);
    }
    _play();
    subs[0] = _listen(0);
    for (var i = 0; i < _steps; i++) {
      await pumpEventQueue(times: 4);
      _checkTaps('before step $i');
      await _act();
      if (!covered) {
        await h.advance(const Duration(seconds: 3));
        _check('after step $i');
      }
    }
    if (covered) _uncover();
    await _drain();
    await Future.wait(taps);
    await h.advance(const Duration(seconds: 2));
    _check('at the end');
    await _checkBestCached();
    if (h.sourceLyrics.maxInFlightPerItem > 1) {
      _fail('two runs of one item at once');
    }
    final running = h.container
        .read(playingRunsProvider)
        .entries
        .where((e) => e.value.running);
    if (running.isNotEmpty) _fail('still marked running: ${running.first.key}');
    final runs = h.runner.calls.length + h.sourceLyrics.calls.length;
    if (runs > _maxRuns) _fail('$runs runs: the lookup keeps asking');
  }

  ProviderSubscription<TrackLyrics> _listen(int i) =>
      h.container.listen(trackLyricsProvider(tracks[i]), (_, _) {});

  void _play() => h.play(tracks[playing], entryId: entry++, playing: started);

  Future<RunOutcome> _pend({required bool plugin}) {
    final c = Completer<RunOutcome>();
    pending.add((c, plugin));
    return c.future;
  }

  RunOutcome _answer(bool plugin) {
    final k = rnd.nextInt(9);
    final words = rnd.nextInt(3);
    if (plugin) {
      return switch (k) {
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
    return switch (k) {
      0 => lyricsAnswer(),
      1 || 2 => lyricsAnswer(synced: '[00:01.00] words $words'),
      3 => lyricsAnswer(plain: 'words $words'),
      4 => lyricsAnswer(instrumental: true),
      5 || 6 => const RunFailed(RunFailReason.timeout),
      7 => RunPaused(h.clock.add(const Duration(minutes: 2))),
      _ => const RunBusy(),
    };
  }

  void _answerAll() {
    for (final (c, plugin) in pending.toList()) {
      if (!c.isCompleted) c.complete(_answer(plugin));
    }
    pending.clear();
  }

  Future<void> _act() async {
    switch (rnd.nextInt(16)) {
      case 0:
      case 1:
        if (pending.isNotEmpty) {
          final (c, plugin) = pending.removeAt(rnd.nextInt(pending.length));
          log.add('answer');
          c.complete(_answer(plugin));
        }
      case 2:
        log.add('answerAll');
        _answerAll();
      case 3:
      case 4:
        final by = Duration(seconds: 1 + rnd.nextInt(90));
        log.add('time+${by.inSeconds}s');
        await h.advance(by);
      case 5:
        // A cover lasts over the next actions (a play, a reject, a swap).
        if (covered) {
          _uncover();
        } else {
          log.add('cover');
          subs[0]!.pause();
          covered = true;
        }
      case 6:
        playing = 1 - playing;
        log.add('play track $playing');
        subs[playing] ??= _listen(playing);
        _play();
      case 7:
        started = !started;
        log.add('started=$started');
        _play();
      case 8:
        await _rejectShown();
      case 9:
        await _deleteRow();
      case 10:
        await _refuseText(rnd.nextInt(3));
      case 11:
      case 12:
        // The user taps the row of the own source (a retry or a use).
        if (src != null) {
          log.add('tap');
          final itemKey = SourceItem(
            installId: src!,
            account: null,
            itemId: 'v${['a', 'b'][playing]}',
          ).cacheKey;
          openTaps.add(itemKey);
          final track = tracks[playing];
          taps.add(
            h.container.read(playingSourceFetchProvider).fetch(track).then((
              result,
            ) async {
              openTaps.remove(itemKey);
              if (result == PlayingFetchResult.used) await _checkPinned(track);
              return result;
            }),
          );
        }
      case 13:
        if (src != null) {
          log.add('keepPlaying');
          _pinTouches++;
          await h.container
              .read(onlineLyricsCommandsProvider)
              .keepPlaying(tracks[playing]);
        }
      default:
        final on = rnd.nextBool();
        log.add('row on=$on');
        await h.container
            .read(lyricsSourceActionsProvider)
            .setEnabled(playingSourceId, on);
    }
  }

  void _uncover() {
    log.add('uncover');
    subs[0]!.resume();
    covered = false;
  }

  Future<void> _rejectShown() async {
    final state = subs[playing]!.read();
    if (state is! LyricsShown || state.lyrics.online == null) return;
    log.add('reject');
    _pinTouches++;
    await h.container
        .read(onlineLyricsCommandsProvider)
        .reject(tracks[playing]);
  }

  Future<void> _deleteRow() async {
    final rows = await h.db.select(h.db.onlineLyrics).get();
    if (rows.isEmpty) return;
    final row = rows[rnd.nextInt(rows.length)];
    log.add('delete ${row.providerId}');
    await (h.db.delete(h.db.onlineLyrics)..where(
          (t) =>
              t.cacheKey.equals(row.cacheKey) &
              t.providerId.equals(row.providerId),
        ))
        .go();
  }

  Future<void> _refuseText(int k) async {
    log.add('refuse words $k');
    _pinTouches++;
    await h.container
        .read(rejectStoreProvider)
        .add(
          tracks[playing],
          providerId: 'z$k',
          remoteId: 'z',
          contentHash: lyricsContentHash(
            parseOnlineText(synced: '[00:01.00] words $k')!.lines,
          ),
          now: h.clock.millisecondsSinceEpoch,
        );
  }

  /// The view is active again, every answer comes, time passes until quiet.
  Future<void> _drain() async {
    for (var i = 0; i < 40; i++) {
      _answerAll();
      await h.advance(const Duration(seconds: 2));
      if (pending.isEmpty && i > 2) break;
    }
    await h.advance(const Duration(seconds: 2));
  }

  /// What shows is the best usable cached result, worked out here from the
  /// rows: the first synced text in list order, else the first text, else
  /// the first instrumental; a refused result is not usable.
  Future<void> _checkBestCached() async {
    final track = tracks[playing];
    final facts = h.container.read(lyricsFactsProvider(track)).value;
    if (facts == null) return;
    final rejected = h.container.read(lyricsRejectsProvider(track)).value;
    final target = lookupTargetOf(
      facts,
      h.container.read(playingSourceProvider(track)),
    );
    final rows = [
      ...await h.container.read(
        onlineCacheEntriesProvider(target.cacheKey).future,
      ),
      if (facts.item != null)
        ...await h.container.read(
          onlineCacheEntriesProvider(facts.item!.cacheKey).future,
        ),
    ];
    final order = [
      for (final s in sourcesForTrack(
        h.container.read(lyricsSourceListProvider),
        h.container.read(playingSourceProvider(track)),
      ))
        s.id,
    ];
    final usable = [
      for (final id in order)
        for (final e in rows)
          if (e.providerId == id &&
              e.hasResult &&
              !(rejected?.refuses(e) ?? false))
            e,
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
    final state = subs[playing]!.read();
    final got = switch (state) {
      LyricsShown(:final lyrics) when lyrics.online != null =>
        '${lyrics.online!.providerId}:${lyrics.synced ? 'synced' : 'plain'}',
      LyricsInstrumental(:final ref) => '${ref.providerId}:instrumental',
      _ => null,
    };
    if (expected != null && got != expected) {
      _fail('shows $got, the best cached is $expected');
    }
  }

  /// A tap whose result was `used` left the copy of the own source kept for
  /// its track. Read right after the tap returned; skipped when a step that
  /// may write or drop a copy ran in between.
  Future<void> _checkPinned(TrackId track) async {
    final touched = _pinTouches;
    final pin = await PinStore(h.db).read(track);
    if (touched != _pinTouches) return;
    if (pin?.providerId != src) {
      _fail('a tap was used but the kept copy is ${pin?.providerId}');
    }
  }

  /// A tap that has not returned is running its item (or the job runs it).
  void _checkTaps(String when) {
    final runs = h.container.read(playingRunsProvider);
    for (final key in openTaps) {
      if (runs[key]?.running != true) {
        _fail('$when: a tap is unfinished but its item is not running');
      }
    }
  }

  /// With the view active and a few seconds passed: when the driver of the
  /// playing track is watched (the resolution asks for a source, also with
  /// lyrics on screen), its job runs or waits.
  void _check(String when) {
    final facts = h.container.read(lyricsFactsProvider(tracks[playing])).value;
    if (facts == null) return;
    final target = lookupTargetOf(
      facts,
      h.container.read(playingSourceProvider(tracks[playing])),
    );
    if (h.container.read(lookupDriverProvider(target).exists) &&
        h.container.read(onlineLookupsProvider).isIdle(target.jobKey)) {
      _fail('$when: a source is wanted and the job is idle');
    }
  }
}
