import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/lyrics/data/online/online_cache_store.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';
import '../support/online_lookup_rig.dart' show songTarget;

const _bText = '[00:01.00] words of B';

/// "Not found" is never followed by "searching" when only the track's own
/// source is asked next: song B after the source failed on song A.
void main() {
  late LyricsHarness h;
  late String lrclib;
  late String src;
  late TrackId a;
  late TrackId b;

  setUp(() async {
    h = LyricsHarness();
    lrclib = await h.installLyrics('lrclib');
    src = await h.installStreamingSource('Tube');
    a = await h.addRemoteSong(src, 'va');
    b = await h.addRemoteSong(src, 'vb', title: 'Other');
    h.runner.answer(lrclib, 'lyrics.search', searchAnswer([]));
  });
  tearDown(() => h.dispose());

  /// The source fails on song A, then goes on to song B while it is still in
  /// its wait; it has lyrics for B.
  Future<List<TrackLyrics>> playBAfterFailureOnA({
    Future<RunOutcome>? ownForB,
  }) async {
    h.sourceLyrics.on(
      src,
      (item) => item == 'va'
          ? const RunFailed(RunFailReason.timeout)
          : ownForB ?? lyricsAnswer(synced: _bText),
    );
    h.container.listen(trackLyricsProvider(a), (_, _) {});
    h.play(a);
    await h.advance(const Duration(seconds: 50));
    final seen = <TrackLyrics>[];
    h.container.listen(trackLyricsProvider(b), (_, s) => seen.add(s));
    return seen;
  }

  void expectNoFlip(List<TrackLyrics> seen) {
    final names = [for (final s in seen) s.runtimeType.toString()];
    for (var i = 1; i < seen.length; i++) {
      expect(
        seen[i - 1] is LyricsNotFound && seen[i] is LyricsSearching,
        isFalse,
        reason: 'not found, then searching: $names',
      );
    }
  }

  test('LRCLIB answers a miss for B while the source waits', () async {
    final seen = await playBAfterFailureOnA();
    final gate = Completer<RunOutcome>();
    h.runner.on(lrclib, 'lyrics.search', (_, _) => gate.future);
    h.play(b, entryId: 2);
    await h.advance(const Duration(seconds: 5));
    gate.complete(searchAnswer([]));
    await h.advance(const Duration(minutes: 3));
    expect(seen.whereType<LyricsNotFound>(), isNotEmpty);
    expectNoFlip(seen);
  });

  test('the miss of LRCLIB for B is cached already', () async {
    final seen = await playBAfterFailureOnA();
    await OnlineCacheStore(h.db).putNotFound(
      songTarget(id: b.value).cacheKey,
      lrclib,
      now: h.clock.millisecondsSinceEpoch,
    );
    h.play(b, entryId: 2);
    await h.advance(const Duration(minutes: 3));
    expect(seen.whereType<LyricsNotFound>(), isNotEmpty);
    expectNoFlip(seen);
  });

  test('the wait ends while LRCLIB runs', () async {
    final own = Completer<RunOutcome>();
    final seen = await playBAfterFailureOnA(ownForB: own.future);
    final gate = Completer<RunOutcome>();
    h.runner.on(lrclib, 'lyrics.search', (_, _) => gate.future);
    h.play(b, entryId: 2);
    await h.advance(const Duration(seconds: 15));
    gate.complete(searchAnswer([]));
    await h.advance(const Duration(seconds: 30));
    // The wait is over by the time LRCLIB has answered: the source is asked
    // in the same walk.
    expect(h.sourceLyrics.callsOf(src), 2);
    own.complete(lyricsAnswer(synced: _bText));
    await h.advance(const Duration(seconds: 5));
    expectNoFlip(seen);
    expect(seen.last, isA<LyricsShown>());
  });

  test('then the source has lyrics: they show', () async {
    final seen = await playBAfterFailureOnA();
    h.play(b, entryId: 2);
    await h.advance(const Duration(minutes: 3));
    expectNoFlip(seen);
    expect(seen.whereType<LyricsNotFound>(), isNotEmpty);
    final last = seen.last;
    expect(last, isA<LyricsShown>());
    expect((last as LyricsShown).lyrics.online?.providerId, src);
  });

  test('after its lyrics showed and the row is gone, the source is asked '
      'again under "searching", not "not found"', () async {
    final seen = await playBAfterFailureOnA();
    h.play(b, entryId: 2);
    await h.advance(const Duration(minutes: 3));
    expect(seen.whereType<LyricsNotFound>(), isNotEmpty);
    expect(seen.last, isA<LyricsShown>());
    // The source will not answer at once the second time.
    final gate = Completer<RunOutcome>();
    h.sourceLyrics.on(src, (_) => gate.future);
    final before = seen.length;
    await (h.db.delete(
      h.db.onlineLyrics,
    )..where((t) => t.providerId.equals(src))).go();
    await h.advance(const Duration(seconds: 5));
    final after = seen.skip(before).toList();
    expect(after.whereType<LyricsSearching>(), isNotEmpty, reason: '$after');
    expect(after.whereType<LyricsNotFound>(), isEmpty, reason: '$after');
  });

  test('a song whose source was never passed over searches at its first '
      'ask', () async {
    await OnlineCacheStore(h.db).putNotFound(
      songTarget(id: b.value).cacheKey,
      lrclib,
      now: h.clock.millisecondsSinceEpoch,
    );
    h.sourceLyrics.on(src, (_) => lyricsAnswer(synced: _bText));
    final seen = <TrackLyrics>[];
    h.container.listen(trackLyricsProvider(b), (_, s) => seen.add(s));
    h.play(b);
    await h.advance(const Duration(seconds: 10));
    expect(seen.whereType<LyricsSearching>(), isNotEmpty);
    expect(seen.whereType<LyricsNotFound>(), isEmpty);
    expect(seen.last, isA<LyricsShown>());
  });

  test('a source whose value changed searches once', () async {
    final seen = await playBAfterFailureOnA();
    final gate = Completer<RunOutcome>();
    h.sourceLyrics.on(src, (_) => gate.future);
    h.play(b, entryId: 2);
    await h.until(() => seen.whereType<LyricsNotFound>().isNotEmpty);
    // The wait ends and the source is asked: "not found" stays on screen.
    await h.advance(const Duration(seconds: 30));
    expect(h.sourceLyrics.callsOf(src), 2);
    expect(seen.last, isA<LyricsNotFound>());
    final before = seen.length;
    // A new version of the source plugin: another value.
    await (h.db.update(h.db.plugins)..where((t) => t.installId.equals(src)))
        .write(PluginsCompanion(version: const Value(2)));
    await h.advance(const Duration(seconds: 3));
    gate.complete(lyricsAnswer(synced: _bText));
    await h.advance(const Duration(seconds: 3));
    final after = seen.skip(before).toList();
    expect(after.whereType<LyricsSearching>(), hasLength(1), reason: '$after');
    expect(after.last, isA<LyricsShown>());
  });
}
