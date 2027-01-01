import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_match_keys.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/online/online_commands_provider.dart';
import 'package:hilody/src/lyrics/state/online/online_lookup_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/plugins/state/plugin_run_info_provider.dart';

import '../../../online/proxy/support/scripted_network_cost.dart';
import '../../support/fake_plugin_runner.dart';
import '../../support/lyrics_harness.dart';

const _line = '[00:01.00]hello world';
const _worded = '[00:01.00]<00:01.00>hello <00:02.00>world<00:03.00>';

void main() {
  late LyricsHarness h;

  setUp(
    () => h = LyricsHarness(
      extra: [networkCostProvider.overrideWithValue(ScriptedCost())],
    ),
  );
  tearDown(() => h.dispose());

  String keyOf({int? seconds = 200}) => onlineLyricsCacheKey(
    LyricsQuery(
      title: 'Song',
      artist: 'Artist',
      duration: seconds == null ? null : Duration(seconds: seconds),
    ),
  );

  int now() => h.clock.millisecondsSinceEpoch;

  /// The saved line-timed lyrics of the song, from the plugin [id].
  Future<void> seed(
    String id, {
    String text = _line,
    Duration age = const Duration(days: 1),
    int? seconds = 200,
  }) => h.container
      .read(onlineCacheStoreProvider)
      .putFound(
        keyOf(seconds: seconds),
        id,
        remoteId: '1',
        syncedText: text,
        remoteDurationMs: seconds == null ? null : seconds * 1000,
        now: h.clock.subtract(age).millisecondsSinceEpoch,
        run: <R>(f) async => await f(),
      );

  /// A plugin with no word times, and one that declares and has them.
  Future<({TrackId t, String old, String w})> setUpSong({
    bool flag = true,
  }) async {
    final t = await h.addSongRow('a.flac');
    final old = await h.installLyrics('old');
    final w = await h.installLyrics('w', wordTimed: flag);
    h.runner.answer(
      w,
      'lyrics.search',
      searchAnswer([searchItem(lyrics: _worded)]),
    );
    return (t: t, old: old, w: w);
  }

  void Function() view(TrackId t) =>
      h.container.listen(trackLyricsProvider(t), (_, _) {}).close;

  Future<void> playOn(TrackId t) async {
    view(t);
    h.play(t);
    await h.advance(const Duration(seconds: 15));
  }

  Future<bool> written(String id) async =>
      (await h.db.select(h.db.onlineLyrics).get()).any(
        (r) => r.providerId == id && r.status == 'found',
      );

  Future<Set<String>> marks() =>
      h.container.read(onlineCacheStoreProvider).wordMarks(keyOf());

  test('saved line-timed lyrics are asked about once', () async {
    final s = await setUpSong();
    await seed(s.old);
    await playOn(s.t);
    await h.advance(const Duration(minutes: 1));
    expect(h.runner.callsOf(s.w, 'lyrics.search'), 1);
    expect(h.runner.callsOf(s.old), 0);
  });

  for (final (seconds, taken) in [(202, true), (200, false)]) {
    test('word times with no reading ${taken ? 'replace' : 'do not replace'} '
        'a reading of a $seconds s result', () async {
      final s = await setUpSong();
      final cache = h.container.read(onlineCacheStoreProvider);
      await cache.putFound(
        keyOf(),
        s.old,
        remoteId: '1',
        syncedText: _line,
        romanizedText: '[00:01.00]konnichiwa',
        romanizedLanguage: 'ja-Latn',
        remoteDurationMs: seconds * 1000,
        now: h.clock.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
        run: <R>(f) async => await f(),
      );
      // Already answered the automatic lookup: only the quiet pass asks it.
      await cache.putNotFound(keyOf(), s.w, now: now());
      final close = view(s.t);
      h.play(s.t);
      await h.advance(const Duration(seconds: 15));
      close();
      await h.advance(const Duration(seconds: 1));
      expect(h.runner.callsOf(s.w, 'lyrics.search'), 1);
      expect(await written(s.w), taken);
    });
  }

  group('the song is not asked about', () {
    test('when its lyrics were saved in this play', () async {
      final s = await setUpSong();
      h.runner.answer(
        s.w,
        'lyrics.search',
        searchAnswer([searchItem(lyrics: _line)]),
      );
      await playOn(s.t);
      // The one call is the automatic lookup that found them.
      expect(h.runner.callsOf(s.w, 'lyrics.search'), 1);
    });

    test('without a length', () async {
      final s = await setUpSong();
      await (h.db.update(h.db.tracks)..where((t) => t.id.equals(s.t.value)))
          .write(const TracksCompanion(durationMs: Value(null)));
      await seed(s.old, seconds: null);
      await playOn(s.t);
      expect(h.runner.callsOf(s.w), 0);
    });

    test('with the automatic search off', () async {
      final s = await setUpSong();
      await seed(s.old);
      await h.container.read(lyricsAutoSearchProvider.notifier).set(false);
      await playOn(s.t);
      expect(h.runner.callsOf(s.w), 0);
    });

    for (final open in [true, false]) {
      test('once the automatic search is turned off while waiting, the view '
          '${open ? 'open' : 'closed'}', () async {
        final s = await setUpSong();
        await seed(s.old);
        final close = view(s.t);
        h.play(s.t);
        await h.advance(const Duration(seconds: 5));
        if (!open) close();
        await h.container.read(lyricsAutoSearchProvider.notifier).set(false);
        await h.advance(const Duration(seconds: 15));
        expect(h.runner.callsOf(s.w), 0);
      });
    }

    test('the next plugin when the automatic search is turned off during a '
        'call', () async {
      final s = await setUpSong();
      final m = await h.installLyrics('m', wordTimed: true);
      final gate = Completer<void>();
      h.runner.on(s.w, 'lyrics.search', (_, _) async {
        await gate.future;
        return searchAnswer([]);
      });
      await seed(s.old);
      await playOn(s.t);
      expect(h.runner.callsOf(s.w, 'lyrics.search'), 1);
      await h.container.read(lyricsAutoSearchProvider.notifier).set(false);
      gate.complete();
      await h.advance(const Duration(seconds: 15));
      expect(h.runner.callsOf(m), 0);
    });

    test('before it really played', () async {
      final s = await setUpSong();
      await seed(s.old);
      view(s.t);
      h.play(s.t, playing: false);
      await h.advance(const Duration(seconds: 15));
      expect(h.runner.callsOf(s.w), 0);
    });

    test('when the lyrics have word times', () async {
      final s = await setUpSong();
      await seed(s.old, text: _worded);
      await playOn(s.t);
      expect(h.runner.callsOf(s.w), 0);
    });

    test('with a kept copy', () async {
      final s = await setUpSong();
      await seed(s.old);
      await h.container
          .read(pinStoreProvider)
          .put(
            s.t,
            providerId: s.old,
            providerName: 'old',
            remoteId: '1',
            syncedText: _line,
            remoteDurationMs: 200000,
            now: now(),
            run: <R>(f) async => await f(),
          );
      await playOn(s.t);
      expect(h.runner.callsOf(s.w), 0);
    });

    test('with a .lrc file', () async {
      final s = await setUpSong();
      await seed(s.old);
      await h.db
          .into(h.db.trackDetails)
          .insert(
            TrackDetailsCompanion.insert(
              trackId: Value(s.t.value),
              lrcLocator: const Value('a.lrc'),
            ),
          );
      h.reader.lrcs['/m/a.lrc'] = _line;
      await playOn(s.t);
      expect(h.runner.callsOf(s.w), 0);
    });
  });

  group('a plugin is not asked', () {
    test('without the wordTimed flag', () async {
      final s = await setUpSong(flag: false);
      await seed(s.old);
      await playOn(s.t);
      expect(h.runner.callsOf(s.w), 0);
    });

    test('while it rests', () async {
      final s = await setUpSong();
      await seed(s.old);
      h.container.read(onlineBackoffProvider).failed(s.w, network: true);
      await playOn(s.t);
      expect(h.runner.callsOf(s.w), 0);
    });

    test('with a mark for the song, however old', () async {
      final s = await setUpSong();
      await seed(s.old);
      await h.container
          .read(onlineCacheStoreProvider)
          .markWordsAsked(
            keyOf(),
            s.w,
            now: h.clock
                .subtract(const Duration(days: 30))
                .millisecondsSinceEpoch,
          );
      await playOn(s.t);
      expect(h.runner.callsOf(s.w), 0);
    });

    test('when it is the source that plays', () async {
      final old = await h.installLyrics('old');
      final w = await h.installLyrics('w', wordTimed: true);
      final src = await h.installStreamingSource('Tube', wordTimed: true);
      final t = await h.addRemoteSong(src, 'va');
      h.runner.answer(w, 'lyrics.search', searchAnswer([]));
      await seed(old);
      await playOn(t);
      expect(h.runner.callsOf(w, 'lyrics.search'), 1);
      expect(h.runner.callsOf(src), 0);
    });
  });

  test('a result and a mark change nothing on screen', () async {
    final s = await setUpSong();
    final m = await h.installLyrics('m', wordTimed: true);
    // `w` has nothing, so it is marked before `m` is asked and finds them.
    h.runner.answer(s.w, 'lyrics.search', searchAnswer([]));
    h.runner.answer(
      m,
      'lyrics.search',
      searchAnswer([searchItem(lyrics: _worded)]),
    );
    await seed(s.old);
    final seen = <TrackLyrics>[];
    h.container.listen(trackLyricsProvider(s.t), (_, v) => seen.add(v));
    h.play(s.t);
    await h.advance(const Duration(seconds: 3));
    final before = seen.length;
    await h.advance(const Duration(seconds: 15));
    expect(await marks(), {s.w});
    expect(h.runner.callsOf(m, 'lyrics.search'), 1);
    expect(seen, hasLength(before));
    expect(await written(m), isFalse);
  });

  group('the found text is written', () {
    late ({TrackId t, String old, String w}) s;
    late void Function() close;

    Future<void> found() async {
      s = await setUpSong();
      await seed(s.old);
      close = view(s.t);
      h.play(s.t);
      await h.advance(const Duration(seconds: 15));
      expect(h.runner.callsOf(s.w, 'lyrics.search'), 1);
      expect(await written(s.w), isFalse);
    }

    test('when another track loads', () async {
      await found();
      final next = await h.addSongRow('b.flac', title: 'Next');
      h.play(next, entryId: 2);
      await h.advance(const Duration(seconds: 1));
      expect(await written(s.w), isTrue);
    });

    test('when another entry of the same track loads', () async {
      await found();
      h.play(s.t, entryId: 2);
      await h.advance(const Duration(seconds: 1));
      expect(await written(s.w), isTrue);
    });

    test('when the last view closes, and shows at the next one', () async {
      await found();
      close();
      await h.advance(const Duration(seconds: 1));
      expect(await written(s.w), isTrue);
      view(s.t);
      await h.advance(const Duration(seconds: 1));
      final shown = h.container.read(trackLyricsProvider(s.t)) as LyricsShown;
      expect(shown.lyrics.lines.any((l) => l.words.isNotEmpty), isTrue);
    });

    test('at once when found after the view closed', () async {
      final song = await setUpSong();
      await seed(song.old);
      final closeView = view(song.t);
      h.play(song.t);
      await h.advance(const Duration(seconds: 3));
      closeView();
      await h.advance(const Duration(seconds: 15));
      expect(await written(song.w), isTrue);
    });

    test('not while the view is only covered', () async {
      final song = await setUpSong();
      await seed(song.old);
      final sub = h.container.listen(trackLyricsProvider(song.t), (_, _) {});
      h.play(song.t);
      await h.advance(const Duration(seconds: 15));
      sub.pause();
      await h.advance(const Duration(seconds: 2));
      expect(await written(song.w), isFalse);
    });
  });

  group('nothing comes back', () {
    test('when saved lyrics are cleared while a text is held', () async {
      final s = await setUpSong();
      await seed(s.old);
      // A delete of no row tells nobody.
      await seed(s.w, seconds: 90);
      await playOn(s.t);
      expect(h.runner.callsOf(s.w, 'lyrics.search'), 1);
      await h.container.read(pluginDataOpsProvider).clearSavedLyrics(s.w);
      h.play(await h.addSongRow('b.flac', title: 'Next'), entryId: 2);
      await h.advance(const Duration(seconds: 1));
      expect(await written(s.w), isFalse);
    });

    test(
      'when the lyrics are refused before the song is asked about',
      () async {
        final s = await setUpSong();
        await seed(s.old);
        view(s.t);
        h.play(s.t);
        await h.advance(const Duration(seconds: 3));
        await h.container.read(onlineLyricsCommandsProvider).reject(s.t);
        await h.advance(const Duration(seconds: 15));
        // The automatic lookup for the next candidate, not a second, quiet one.
        expect(h.runner.callsOf(s.w, 'lyrics.search'), 1);
      },
    );

    test('when a refusal deletes no row', () async {
      final s = await setUpSong();
      await seed(s.old);
      await playOn(s.t);
      expect(h.runner.callsOf(s.w, 'lyrics.search'), 1);
      h.container.read(onlineLyricsCommandsProvider).onRejected(s.t);
      h.play(await h.addSongRow('b.flac', title: 'Next'), entryId: 2);
      await h.advance(const Duration(seconds: 1));
      expect(await written(s.w), isFalse);
    });
  });

  test('a mark survives a new run of the app; a new plugin is asked and '
      'clearing a plugin drops its mark only', () async {
    final s = await setUpSong();
    h.runner.answer(s.w, 'lyrics.search', searchAnswer([]));
    await seed(s.old);
    final close = view(s.t);
    h.play(s.t);
    await h.advance(const Duration(seconds: 15));
    expect(await marks(), {s.w});
    close();

    h.clock = h.clock.add(const Duration(days: 30));
    final later = h.newContainer();
    addTearDown(later.dispose);
    later.listen(trackLyricsProvider(s.t), (_, _) {});
    await h.advance(const Duration(seconds: 15));
    expect(h.runner.callsOf(s.w, 'lyrics.search'), 1);

    final n = await h.installLyrics('n', wordTimed: true);
    h.runner.answer(n, 'lyrics.search', searchAnswer([]));
    h.play(s.t, entryId: 2);
    await h.advance(const Duration(seconds: 15));
    expect(h.runner.callsOf(n, 'lyrics.search'), 1);
    expect(h.runner.callsOf(s.w, 'lyrics.search'), 1);
    expect(await marks(), {s.w, n});

    await later.read(pluginDataOpsProvider).clearSavedLyrics(s.w);
    expect(await marks(), {n});
    h.play(s.t, entryId: 3);
    await h.advance(const Duration(seconds: 15));
    expect(h.runner.callsOf(s.w, 'lyrics.search'), 2);
    expect(h.runner.callsOf(n, 'lyrics.search'), 1);
  });
}
