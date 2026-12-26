import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_content_hash.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/online_text.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:hilody/src/lyrics/state/online/online_commands_provider.dart';
import 'package:hilody/src/lyrics/state/online/online_lookup_providers.dart';
import 'package:hilody/src/lyrics/state/online/playing_source_provider.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';
import '../support/online_lookup_rig.dart' show songTarget;

/// Plain lyrics show at once, every other source is asked for a synced
/// version, a synced result swaps in and ends the search.
void main() {
  late LyricsHarness h;
  late TrackId t;
  late String a;
  late String b;
  setUp(() async {
    h = LyricsHarness();
    t = await h.addSongRow('a.flac');
    a = await h.installLyrics('a');
    b = await h.installLyrics('b');
  });
  tearDown(() => h.dispose());

  const plainText = 'hello world';
  const syncedText = '[00:01.00] hello world';

  void answerWith(String id, String lyrics) =>
      h.runner.answer(id, 'search', searchAnswer([searchItem(lyrics: lyrics)]));

  /// The states one listener sees, as `kind:provider`.
  List<String> record(ProviderContainer c, [TrackId? track]) {
    final seen = <String>[];
    c.listen(trackLyricsProvider(track ?? t), (_, s) {
      seen.add(_kind(s));
    }, fireImmediately: true);
    return seen;
  }

  /// The driver of the playing track is watched and its job does nothing.
  bool wantedIdle(ProviderContainer c) {
    final facts = c.read(lyricsFactsProvider(t)).value;
    if (facts == null) return false;
    final target = lookupTargetOf(facts, c.read(playingSourceProvider(t)));
    return c.read(lookupDriverProvider(target).exists) &&
        c.read(onlineLookupsProvider).isIdle(target.jobKey);
  }

  Future<void> cache(
    String provider, {
    String? synced,
    String? plain,
    bool instrumental = false,
    int durationMs = 200000,
  }) async {
    final target = songTarget(id: t.value);
    await h.container
        .read(onlineCacheStoreProvider)
        .putFound(
          target.cacheKey,
          provider,
          remoteId: 'r-$provider',
          syncedText: synced,
          plainText: plain,
          instrumental: instrumental,
          remoteDurationMs: durationMs,
          now: h.clock.millisecondsSinceEpoch,
        );
  }

  test('plain first, then synced from the next source: one swap, no job left, '
      'a replay asks nothing', () async {
    answerWith(a, plainText);
    answerWith(b, syncedText);
    final seen = record(h.container);
    h.play(t);
    await h.advance(const Duration(seconds: 5));
    final plainAt = seen.indexOf('plain:$a');
    expect(plainAt, isNonNegative);
    expect(seen.indexOf('synced:$b'), greaterThan(plainAt));
    // From the first plain result on, the area never shows a spinner or a gap.
    expect(
      seen.skip(plainAt).toSet().difference({'plain:$a', 'synced:$b'}),
      isEmpty,
    );
    expect(seen.where((s) => s == 'synced:$b'), hasLength(1));
    expect(wantedIdle(h.container), isFalse);
    expect(h.runner.callsOf(a, 'search'), 1);
    expect(h.runner.callsOf(b, 'search'), 1);

    final c = h.newContainer();
    final again = record(c);
    await h.advance(const Duration(seconds: 5));
    expect(again.last, 'synced:$b');
    expect(h.runner.callsOf(a, 'search'), 1);
    expect(h.runner.callsOf(b, 'search'), 1);
  });

  test('only plain answers: the first in list order stays, every source has '
      'a row, a replay asks nothing', () async {
    answerWith(a, plainText);
    answerWith(b, 'other words');
    final seen = record(h.container);
    h.play(t);
    await h.advance(const Duration(seconds: 5));
    expect(seen.last, 'plain:$a');
    final c = h.newContainer();
    final again = record(c);
    await h.advance(const Duration(seconds: 5));
    expect(again.last, 'plain:$a');
    expect(h.runner.callsOf(a, 'search'), 1);
    expect(h.runner.callsOf(b, 'search'), 1);
  });

  test('a higher source that failed first and answers plain later does not '
      'take the place of the plain one on screen', () async {
    var firstTry = true;
    h.runner.on(a, 'search', (_, _) {
      if (firstTry) {
        firstTry = false;
        return const RunFailed(RunFailReason.timeout);
      }
      return searchAnswer([searchItem(lyrics: plainText)]);
    });
    answerWith(b, 'lower words');
    final seen = record(h.container);
    h.play(t);
    await h.advance(const Duration(seconds: 5));
    expect(seen.last, 'plain:$b');
    await h.advance(const Duration(seconds: 90));
    expect(h.runner.callsOf(a, 'search'), 2);
    expect(seen.last, 'plain:$b');
  });

  test('plain, then synced of another length, then synced of this recording: '
      'each takes the screen once and the last ends the search', () async {
    answerWith(a, plainText);
    h.runner.answer(
      b,
      'search',
      searchAnswer([searchItem(lyrics: syncedText, durationMs: 202000)]),
    );
    final c = await h.installLyrics('c');
    answerWith(c, syncedText);
    final d = await h.installLyrics('d');
    answerWith(d, syncedText);
    final seen = record(h.container);
    h.play(t);
    await h.advance(const Duration(seconds: 5));
    expect(seen.where((s) => s.contains(':')).toSet().toList(), [
      'plain:$a',
      'synced:$b',
      'synced:$c',
    ]);
    expect(seen.last, 'synced:$c');
    expect(h.runner.callsOf(d), 0);
    expect(wantedIdle(h.container), isFalse);
  });

  test('while a better result is looked for the lyrics say so', () async {
    answerWith(a, plainText);
    answerWith(b, syncedText);
    final searching = <bool>[];
    h.container.listen(trackLyricsProvider(t), (_, s) {
      if (s is LyricsShown) searching.add(s.searching);
    });
    h.play(t);
    await h.advance(const Duration(seconds: 5));
    expect(searching.first, isTrue);
    expect(searching.last, isFalse);
  });

  test('over synced lyrics of another length a "not found" older than 14 days '
      'is not asked again', () async {
    await cache(a, synced: syncedText, durationMs: 202000);
    final target = songTarget(id: t.value);
    await h.container
        .read(onlineCacheStoreProvider)
        .putNotFound(
          target.cacheKey,
          b,
          now: h.clock
              .subtract(const Duration(days: 15))
              .millisecondsSinceEpoch,
        );
    final last = await h.installLyrics('c');
    h.runner.answer(last, 'search', searchAnswer([]));
    record(h.container);
    h.play(t);
    await h.advance(const Duration(seconds: 5));
    expect(h.runner.callsOf(last, 'search'), 1);
    expect(h.runner.callsOf(b), 0);
  });

  test('an instrumental result first ends the search', () async {
    h.runner.answer(a, 'search', searchAnswer([searchItem()]));
    h.runner.answer(a, 'lyrics', lyricsAnswer(instrumental: true));
    h.runner.blockUntilCancelled(b, 'search');
    final seen = record(h.container);
    h.play(t);
    await h.advance(const Duration(seconds: 5));
    expect(seen.last, 'instrumental:$a');
    expect(h.runner.cancelled.single.installId, b);
  });

  test('an instrumental result after plain lyrics changes nothing and closes '
      'that source, the search goes on', () async {
    answerWith(a, plainText);
    h.runner.answer(b, 'search', searchAnswer([searchItem()]));
    h.runner.answer(b, 'lyrics', lyricsAnswer(instrumental: true));
    final c = await h.installLyrics('c');
    answerWith(c, syncedText);
    final seen = record(h.container);
    h.play(t);
    await h.advance(const Duration(seconds: 5));
    expect(seen.last, 'synced:$c');
    expect(h.runner.callsOf(b, 'search'), 1);
    expect(wantedIdle(h.container), isFalse);
  });

  test('plain lyrics cached before: the sources without a row are asked '
      'once, their answers close them', () async {
    await cache(a, plain: plainText);
    h.runner.answer(b, 'search', searchAnswer([]));
    final seen = record(h.container);
    h.play(t);
    await h.advance(const Duration(seconds: 5));
    expect(seen.last, 'plain:$a');
    expect(h.runner.callsOf(a), 0);
    expect(h.runner.callsOf(b, 'search'), 1);
    final c = h.newContainer();
    record(c);
    await h.advance(const Duration(seconds: 5));
    expect(h.runner.callsOf(b, 'search'), 1, reason: 'a miss closes it');
  });

  test(
    '"Tự tìm lời" off: no run, cached synced lyrics beat cached plain',
    () async {
      await h.container.read(lyricsAutoSearchProvider.notifier).set(false);
      await cache(a, plain: plainText);
      await cache(b, synced: syncedText);
      final seen = record(h.container);
      h.play(t);
      await h.advance(const Duration(seconds: 5));
      expect(seen.last, 'synced:$b');
      expect(h.runner.calls, isEmpty);
    },
  );

  test('cached lyrics of a switched-off source show by the same order and '
      'are never asked; the others are asked over its plain text', () async {
    await cache(a, plain: plainText);
    await h.container.read(lyricsSourceActionsProvider).setEnabled(a, false);
    answerWith(b, syncedText);
    final seen = record(h.container);
    h.play(t);
    await h.advance(const Duration(seconds: 5));
    expect(seen.last, 'synced:$b');
    expect(h.runner.callsOf(a), 0);
    expect(h.runner.callsOf(b, 'search'), 1);
  });

  test('"Giữ bản này" while a source is still asked: the copy shown at the '
      'tap is kept, the run is cancelled, nothing swaps in', () async {
    answerWith(a, plainText);
    final gate = Completer<RunOutcome>();
    h.runner.on(b, 'search', (_, _) => gate.future);
    final seen = record(h.container);
    h.play(t);
    await h.until(() => seen.contains('plain:$a') && h.runner.callsOf(b) == 1);
    await h.container.read(onlineLyricsCommandsProvider).keepAuto(t);
    await h.advance(const Duration(seconds: 2));
    expect(h.runner.cancelled.where((r) => r.installId == b), hasLength(1));
    gate.complete(searchAnswer([searchItem(lyrics: syncedText)]));
    await h.advance(const Duration(seconds: 5));
    final last = h.container.read(trackLyricsProvider(t)) as LyricsShown;
    expect(last.lyrics.synced, isFalse);
    expect(last.lyrics.online!.providerId, a);
    expect(wantedIdle(h.container), isFalse);
  });

  test(
    '"Không đúng bài" while a source is still asked: a new walk with the '
    'new rejects; the same words from another source are refused too',
    () async {
      answerWith(a, plainText);
      final gate = Completer<RunOutcome>();
      h.runner.on(b, 'search', (_, _) => gate.future);
      final seen = record(h.container);
      h.play(t);
      await h.until(
        () => seen.contains('plain:$a') && h.runner.callsOf(b) == 1,
      );
      await h.container.read(onlineLyricsCommandsProvider).reject(t);
      gate.complete(
        searchAnswer([searchItem(lyrics: '[00:01.00] $plainText')]),
      );
      await h.advance(const Duration(seconds: 10));
      final state = h.container.read(trackLyricsProvider(t));
      expect(state, isNot(isA<LyricsShown>()), reason: 'the words are refused');
      expect(state, isNot(isA<LyricsSearching>()));
      expect(wantedIdle(h.container), isFalse);
      expect(
        parseOnlineText(plain: plainText)!.lines.length,
        1,
        reason: 'the refused text is one line',
      );
      expect(
        lyricsContentHash(parseOnlineText(synced: syncedText)!.lines),
        lyricsContentHash(parseOnlineText(plain: plainText)!.lines),
      );
    },
  );
}

String _kind(TrackLyrics s) => switch (s) {
  LyricsShown(:final lyrics) =>
    '${lyrics.synced ? 'synced' : 'plain'}:${lyrics.online?.providerId}',
  LyricsInstrumental(:final ref) => 'instrumental:${ref.providerId}',
  LyricsSearching() => 'searching',
  LyricsNone() => 'none',
  LyricsNotFound() => 'notfound',
  _ => s.runtimeType.toString(),
};
