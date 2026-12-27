import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/lyrics/data/online/online_cache_store.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/playing_source_row.dart';
import 'package:hilody/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:hilody/src/lyrics/state/online/online_lookup_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';
import '../support/online_lookup_rig.dart' show songTarget;

/// The track's own source stands first in the list, LRCLIB (a lyrics plugin)
/// after it.
void main() {
  late LyricsHarness h;
  late String lrclib;
  late String src;
  late TrackId track;

  setUp(() async {
    h = LyricsHarness();
    lrclib = await h.installLyrics('lrclib');
    src = await h.installStreamingSource('Tube');
    track = await h.addRemoteSong(src, 'vid1');
  });
  tearDown(() => h.dispose());

  String? from(TrackLyrics s) => switch (s) {
    LyricsShown(:final lyrics) =>
      '${lyrics.online?.providerId == src ? 'own' : 'lrclib'}:'
          '${lyrics.synced ? 'synced' : 'plain'}',
    _ => null,
  };

  Future<void> cached(String provider, String id, {required String synced}) =>
      OnlineCacheStore(h.db).putFound(
        provider == src ? 'item:$src' : songTarget(id: track.value).cacheKey,
        provider,
        remoteId: id,
        syncedText: synced,
        now: h.clock.millisecondsSinceEpoch,
      );

  test('own plain, LRCLIB synced: the own lyrics show, LRCLIB is asked, one '
      'swap; a replay asks nothing', () async {
    h.sourceLyrics.answer(src, lyricsAnswer(plain: 'own words'));
    final gate = Completer<RunOutcome>();
    h.runner.on(lrclib, 'search', (_, _) => gate.future);
    final seen = <String?>[];
    h.container.listen(trackLyricsProvider(track), (_, s) {
      seen.add(from(s));
    });
    h.play(track);
    await h.until(() => seen.contains('own:plain'));
    gate.complete(
      searchAnswer([searchItem(lyrics: '[00:01.00] lrclib words')]),
    );
    await h.advance(const Duration(seconds: 5));
    final shown = seen.whereType<String>().toList();
    expect(shown, ['own:plain', 'lrclib:synced']);
    final c = h.newContainer();
    final sub = c.listen(trackLyricsProvider(track), (_, _) {});
    await h.advance(const Duration(seconds: 5));
    expect(from(sub.read()), 'lrclib:synced');
    expect(h.sourceLyrics.callsOf(src), 1);
    expect(h.runner.callsOf(lrclib, 'search'), 1);
  });

  test('LRCLIB synced already cached: it stays, the own source is asked once '
      'and its plain answer is cached only', () async {
    await cached(lrclib, 'x', synced: '[00:01.00] lrclib words');
    h.sourceLyrics.answer(src, lyricsAnswer(plain: 'own words'));
    final sub = h.container.listen(trackLyricsProvider(track), (_, _) {});
    h.play(track);
    await h.advance(const Duration(seconds: 5));
    expect(from(sub.read()), 'lrclib:synced');
    expect(h.sourceLyrics.callsOf(src), 1);
    await h.advance(const Duration(minutes: 10));
    expect(h.sourceLyrics.callsOf(src), 1);
    expect(h.runner.callsOf(lrclib), 0);
  });

  test('paused, then played: the own source waits for playback to start, then '
      'its synced lyrics swap in', () async {
    h.runner.answer(
      lrclib,
      'search',
      searchAnswer([searchItem(lyrics: 'lrclib words')]),
    );
    h.sourceLyrics.answerLyrics(src, '[00:01.00] own words');
    final sub = h.container.listen(trackLyricsProvider(track), (_, _) {});
    h.play(track, playing: false);
    await h.advance(const Duration(seconds: 5));
    expect(from(sub.read()), 'lrclib:plain');
    expect(h.sourceLyrics.callsOf(src), 0);
    h.play(track);
    await h.advance(const Duration(seconds: 5));
    expect(h.sourceLyrics.callsOf(src), 1);
    expect(from(sub.read()), 'own:synced');
  });

  test('the own source below plain LRCLIB: its synced lyrics swap in, and only '
      'after playback started', () async {
    await h.container.read(lyricsSourceActionsProvider).reorder([
      lrclib,
      playingSourceId,
    ]);
    h.runner.answer(
      lrclib,
      'search',
      searchAnswer([searchItem(lyrics: 'lrclib words')]),
    );
    h.sourceLyrics.answerLyrics(src, '[00:01.00] own words');
    final seen = <String?>[];
    final sub = h.container.listen(trackLyricsProvider(track), (_, s) {
      seen.add(from(s));
    });
    h.play(track, playing: false);
    await h.advance(const Duration(seconds: 5));
    expect(from(sub.read()), 'lrclib:plain');
    expect(h.sourceLyrics.callsOf(src), 0);
    h.play(track);
    await h.advance(const Duration(seconds: 5));
    expect(h.sourceLyrics.callsOf(src), 1);
    expect(from(sub.read()), 'own:synced');
    // A state may repeat (the search ending); the screen never goes back.
    final shown = seen.whereType<String>().toList();
    expect(
      [
        for (final (i, s) in shown.indexed)
          if (i == 0 || s != shown[i - 1]) s,
      ],
      ['lrclib:plain', 'own:synced'],
    );
    await h.advance(const Duration(minutes: 10));
    expect(h.sourceLyrics.callsOf(src), 1);
    expect(h.runner.callsOf(lrclib, 'search'), 1);
  });

  test('tags that cannot be searched, own plain: it shows, no plugin is asked '
      'and nothing is left to ask', () async {
    await (h.db.update(h.db.tracks)..where((t) => t.id.equals(track.value)))
        .write(const TracksCompanion(durationMs: Value(null)));
    h.runner.answer(
      lrclib,
      'search',
      searchAnswer([searchItem(lyrics: '[00:01.00] lrclib words')]),
    );
    h.sourceLyrics.answer(src, lyricsAnswer(plain: 'own words'));
    final sub = h.container.listen(trackLyricsProvider(track), (_, _) {});
    h.play(track);
    await h.advance(const Duration(seconds: 5));
    expect(from(sub.read()), 'own:plain');
    await h.advance(const Duration(minutes: 10));
    expect(from(sub.read()), 'own:plain');
    expect(h.sourceLyrics.callsOf(src), 1);
    expect(h.runner.callsOf(lrclib), 0);
    final lookups = h.container.read(onlineLookupsProvider);
    expect(lookups.runningJobs, 0);
    expect(h.wakeTimers.where((t) => t.isActive), isEmpty);
    expect(h.lookupTimers.where((t) => t.isActive), isEmpty);
  });
}
