import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_content_hash.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/online_text.dart';
import 'package:hilody/src/lyrics/state/online/online_lookup_providers.dart';
import 'package:hilody/src/lyrics/state/online/playing_source_provider.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';
import '../support/online_lookup_rig.dart' show songTarget;

/// Sources that fail over shown lyrics rest for the song; nothing waits for
/// the end of a rest and no failure turns the area into a spinner. A later
/// source is asked four times: once beside the first, while nothing shows yet
/// (not counted), then three times over its lyrics.
void main() {
  late LyricsHarness h;
  late TrackId t;
  setUp(() async {
    h = LyricsHarness();
    t = await h.addSongRow('a.flac');
  });
  tearDown(() => h.dispose());

  bool wantedIdle() {
    final target = lookupTargetOf(
      h.container.read(lyricsFactsProvider(t)).value!,
      h.container.read(playingSourceProvider(t)),
    );
    return h.container.read(lookupDriverProvider(target).exists) &&
        h.container.read(onlineLookupsProvider).isIdle(target.jobKey);
  }

  void plain(String id, String text) => h.runner.answer(
    id,
    'lyrics.search',
    searchAnswer([searchItem(lyrics: text)]),
  );

  /// The answer lands after the recomputes of the start, as on a network.
  void late(String id, RunOutcome outcome) =>
      h.runner.on(id, 'lyrics.search', (_, _) async {
        await pumpEventQueue();
        return outcome;
      });

  test('a later source that fails keeps the plain lyrics, shows no spinner '
      'and rests after three failures', () async {
    final a = await h.installLyrics('a');
    final b = await h.installLyrics('b');
    plain(a, 'words');
    late(b, const RunFailed(RunFailReason.timeout));
    final states = <TrackLyrics>[];
    h.container.listen(trackLyricsProvider(t), (_, s) => states.add(s));
    h.play(t);
    await h.advance(const Duration(minutes: 10));
    expect(h.runner.callsOf(b, 'lyrics.search'), 4);
    expect(wantedIdle(), isFalse);
    final from = states.indexWhere((s) => s is LyricsShown);
    expect(from, isNonNegative);
    expect(states.skip(from).every((s) => s is LyricsShown), isTrue);
    // Hours later nothing wakes it: still 4.
    h.clock = h.clock.add(const Duration(hours: 3));
    await h.advance(const Duration(seconds: 30));
    expect(h.runner.callsOf(b, 'lyrics.search'), 4);
  });

  test('a result over the size limit counts: asked three times over plain '
      'lyrics, then it rests', () async {
    final a = await h.installLyrics('a');
    final b = await h.installLyrics('b');
    plain(a, 'words');
    // Over 1 MiB: the plugin output reader refuses it, which counts as an
    // invalid answer (the store never sees it).
    plain(b, 'some words here\n' * 90000);
    h.container.listen(trackLyricsProvider(t), (_, _) {});
    h.play(t);
    await h.advance(const Duration(minutes: 10));
    expect(h.runner.callsOf(b, 'lyrics.search'), 4);
    expect(wantedIdle(), isFalse);
    h.clock = h.clock.add(const Duration(hours: 3));
    await h.advance(const Duration(seconds: 30));
    expect(h.runner.callsOf(b, 'lyrics.search'), 4);
  });

  test('a database error while the answer is written counts: asked three '
      'times over plain lyrics, then it rests', () async {
    final a = await h.installLyrics('a');
    final b = await h.installLyrics('b');
    plain(a, 'words');
    plain(b, '[00:01.00] better words');
    await h.db.customStatement(
      'CREATE TRIGGER fail_write BEFORE INSERT ON online_lyrics '
      "WHEN NEW.provider_id = '$b' "
      "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
    );
    h.container.listen(trackLyricsProvider(t), (_, _) {});
    h.play(t);
    await h.advance(const Duration(minutes: 10));
    expect(h.runner.callsOf(b, 'lyrics.search'), 4);
    h.clock = h.clock.add(const Duration(hours: 3));
    await h.advance(const Duration(seconds: 30));
    expect(h.runner.callsOf(b, 'lyrics.search'), 4);
  });

  test('a source that asks for a wait longer than 15 minutes rests after '
      'three asks, not never', () async {
    final a = await h.installLyrics('a');
    final b = await h.installLyrics('b');
    plain(a, 'words');
    h.runner.on(
      b,
      'lyrics.search',
      (_, _) async => RunPaused(h.clock.add(const Duration(minutes: 20))),
    );
    h.container.listen(trackLyricsProvider(t), (_, _) {});
    h.play(t);
    await h.advanceFar(const Duration(minutes: 100));
    expect(h.runner.callsOf(b, 'lyrics.search'), 4);
  });

  test(
    'a source with a 15-minute Retry-After rests after three asks',
    () async {
      final a = await h.installLyrics('a');
      final b = await h.installLyrics('b');
      plain(a, 'words');
      h.runner.answer(
        b,
        'lyrics.search',
        const RunScriptError(
          RunErrorKind.rateLimited,
          'rate limited',
          retryAfter: Duration(minutes: 15),
        ),
      );
      h.container.listen(trackLyricsProvider(t), (_, _) {});
      h.play(t);
      await h.advanceFar(const Duration(minutes: 100));
      expect(h.runner.callsOf(b, 'lyrics.search'), 4);
    },
  );

  test('a source that needs configuration next to a rested one: the rested '
      'one is asked at a replay 20 minutes later', () async {
    final a = await h.installLyrics('a');
    final b = await h.installLyrics('b');
    await h.installLyrics(
      'c',
      config: {
        'key': {
          'title': 'K',
          'format': 'text',
          'mode': 'input',
          'required': true,
        },
      },
    );
    plain(a, 'words');
    late(b, const RunFailed(RunFailReason.timeout));
    final other = await h.addSongRow('u.flac', title: 'Other');
    var sub = h.container.listen(trackLyricsProvider(t), (_, _) {});
    h.play(t);
    await h.advance(const Duration(minutes: 6));
    expect(h.runner.callsOf(b, 'lyrics.search'), 4);
    sub.close();
    h.play(other, entryId: 2);
    await h.advance(const Duration(minutes: 20));
    plain(b, '[00:01.00] words');
    final before = h.runner.callsOf(b, 'lyrics.search');
    sub = h.container.listen(trackLyricsProvider(t), (_, _) {});
    h.play(t, entryId: 3);
    await h.advance(const Duration(minutes: 3));
    expect(h.runner.callsOf(b, 'lyrics.search') - before, 1);
    expect((sub.read() as LyricsShown).lyrics.synced, isTrue);
  });

  test('a text the track refused is not asked again by later plays, also in '
      'a new container', () async {
    final a = await h.installLyrics('a');
    final b = await h.installLyrics('b');
    plain(a, 'good');
    plain(b, 'bad words');
    h.container.listen(trackLyricsProvider(t), (_, _) {});
    h.play(t);
    await h.advance(const Duration(seconds: 5));
    await h.container
        .read(rejectStoreProvider)
        .add(
          t,
          providerId: 'z',
          remoteId: 'z',
          contentHash: lyricsContentHash(
            parseOnlineText(plain: 'bad words')!.lines,
          ),
          now: h.clock.millisecondsSinceEpoch,
        );
    await h.advance(const Duration(seconds: 5));
    for (var i = 0; i < 3; i++) {
      final before = h.runner.callsOf(b, 'lyrics.search');
      final c = h.newContainer();
      final sub = c.listen(trackLyricsProvider(t), (_, _) {});
      await h.advance(const Duration(seconds: 5));
      sub.close();
      c.dispose();
      expect(
        h.runner.callsOf(b, 'lyrics.search') - before,
        0,
        reason: 'play $i',
      );
    }
  });

  test('the song starts offline: failures from before any lyrics do not '
      'rest the others, the synced version is still asked', () async {
    final a = await h.installLyrics('a');
    final b = await h.installLyrics('b');
    var online = false;
    h.runner.on(
      a,
      'lyrics.search',
      (_, _) async => online
          ? searchAnswer([searchItem(lyrics: 'words')])
          : const RunFailed(RunFailReason.timeout),
    );
    // b times out 10 s after it is asked: its wait ends after a's.
    final slow = <(Completer<RunOutcome>, DateTime)>[];
    h.runner.on(b, 'lyrics.search', (_, _) {
      if (online) {
        return Future.value(
          searchAnswer([searchItem(lyrics: '[00:01.00] words')]),
        );
      }
      final c = Completer<RunOutcome>();
      slow.add((c, h.clock.add(const Duration(seconds: 10))));
      return c.future;
    });
    final sub = h.container.listen(trackLyricsProvider(t), (_, _) {});
    h.play(t);
    while (slow.length < 3 || slow.any((e) => !e.$1.isCompleted)) {
      await h.advance(const Duration(seconds: 1));
      for (final (c, at) in slow) {
        if (!c.isCompleted && !at.isAfter(h.clock)) {
          c.complete(const RunFailed(RunFailReason.timeout));
        }
      }
    }
    online = true;
    final before = h.runner.callsOf(b, 'lyrics.search');
    await h.advance(const Duration(minutes: 5));
    expect(h.runner.callsOf(b, 'lyrics.search') - before, greaterThan(0));
    expect((sub.read() as LyricsShown).lyrics.synced, isTrue);
  });

  test('the same song title elsewhere keeps its own rests', () async {
    final a = await h.installLyrics('a');
    final b = await h.installLyrics('b');
    plain(a, 'words');
    late(b, const RunFailed(RunFailReason.timeout));
    h.container.listen(trackLyricsProvider(t), (_, _) {});
    h.play(t);
    await h.advance(const Duration(minutes: 6));
    final backoff = h.container.read(onlineBackoffProvider);
    expect(backoff.restingOf(songTarget(id: t.value).jobKey).keys, {b});
    expect(backoff.restingOf('another song'), isEmpty);
  });
}
