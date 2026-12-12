import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/data/online/pin_store.dart';
import 'package:kanaru/src/lyrics/domain/lyrics.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_status.dart';
import 'package:kanaru/src/lyrics/state/lyrics_choice_commands.dart';
import 'package:kanaru/src/lyrics/state/lyrics_settings.dart';
import 'package:kanaru/src/lyrics/state/online/search_once_provider.dart';
import 'package:kanaru/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:kanaru/src/lyrics/state/stored_track_lyrics_provider.dart';
import 'package:kanaru/src/lyrics/state/track_lyrics_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';

const _autoOff = LyricsNone();

void main() {
  late LyricsHarness h;
  late String source;
  late TrackId song;

  setUp(() async {
    h = LyricsHarness();
    source = await h.installLyrics('lrclib');
    song = await h.addSongRow('a.mp3', title: 'Shape of You');
    await h.container.read(lyricsAutoSearchProvider.notifier).set(false);
    h.container.listen(playingLyricsProvider, (_, _) {});
  });
  tearDown(() => h.dispose());

  TrackLyrics shown() => h.container.read(playingLyricsProvider).lyrics;

  Future<void> playUntilOff(
    TrackId id, {
    int entryId = 1,
    LyricsHarness? on,
  }) async {
    final harness = on ?? h;
    harness.play(id, entryId: entryId);
    // Nothing loaded also reads as "no lyrics": wait for the song itself.
    await harness.until(() {
      final now = harness.container.read(playingLyricsProvider);
      return now.trackId == id && now.lyrics == _autoOff;
    });
  }

  void searchOnce(TrackId id) =>
      h.container.read(lyricsSearchOnceProvider.notifier).add(id);

  test('it searches this song only and leaves the setting off', () async {
    h.runner.answer(
      source,
      'search',
      searchAnswer([
        searchItem(title: 'Shape of You', lyrics: '[00:01.00] hello'),
      ]),
    );
    final next = await h.addSongRow('b.mp3', title: 'Blinding Lights');
    await playUntilOff(song);
    expect(h.runner.calls, isEmpty);

    searchOnce(song);
    // At once, so the row answers the tap in the next frame.
    expect(shown(), isA<LyricsSearching>());
    await h.until(() => shown() is LyricsShown);
    expect((shown() as LyricsShown).lyrics.origin, LyricsOrigin.online);
    expect(h.container.read(lyricsAutoSearchProvider), isFalse);

    final asked = h.runner.calls.length;
    await playUntilOff(next, entryId: 2);
    await h.advance(const Duration(seconds: 5));
    expect(shown(), _autoOff);
    expect(h.runner.calls, hasLength(asked));
  });

  test('what it found stays when the app no longer knows the tap', () async {
    h.runner.answer(
      source,
      'search',
      searchAnswer([
        searchItem(title: 'Shape of You', lyrics: '[00:01.00] hello'),
      ]),
    );
    await playUntilOff(song);
    searchOnce(song);
    await h.until(() => shown() is LyricsShown);
    h.container.invalidate(lyricsSearchOnceProvider);
    await h.advance(const Duration(seconds: 2));
    expect(shown(), isA<LyricsShown>());
  });

  test('nothing found, then a remembered miss: no source is asked', () async {
    h.runner.answer(source, 'search', searchAnswer([]));
    await playUntilOff(song);
    searchOnce(song);
    await h.until(() => shown() is LyricsNotFound);
    expect((shown() as LyricsNotFound).asked, 1);
    final asked = h.runner.calls.length;

    h.container.invalidate(lyricsSearchOnceProvider);
    await h.until(() => shown() == _autoOff);
    searchOnce(song);
    expect(shown(), isA<LyricsNotFound>());
    await h.advance(const Duration(seconds: 5));
    expect(h.runner.calls, hasLength(asked));
  });

  test('a search that fails says so, and can be tried again', () async {
    h.runner.answer(source, 'search', const RunFailed(RunFailReason.timeout));
    await playUntilOff(song);
    searchOnce(song);
    await h.until(() => shown() is LyricsLookupFailed);

    h.runner.answer(source, 'search', searchAnswer([]));
    h.container.read(lyricsRetryProvider)(song);
    await h.until(() => shown() is LyricsNotFound);
  });

  test('the stored view of the song does not know about it', () async {
    await playUntilOff(song);
    h.container.listen(storedTrackLyricsProvider(song), (_, _) {});
    await h.until(
      () => h.container.read(storedTrackLyricsProvider(song)) == _autoOff,
    );
    h.runner.blockUntilCancelled(source, 'search');
    searchOnce(song);
    expect(shown(), isA<LyricsSearching>());
    expect(h.container.read(storedTrackLyricsProvider(song)), _autoOff);
  });

  test('every source off: it says so, and asks none', () async {
    final off = LyricsHarness();
    addTearDown(off.dispose);
    // A plugin installed from a file starts switched off.
    await off.installLyrics('lrclib', fromRepo: false);
    final id = await off.addSongRow('a.mp3');
    await off.container.read(lyricsAutoSearchProvider.notifier).set(false);
    off.container.listen(playingLyricsProvider, (_, _) {});
    TrackLyrics now() => off.container.read(playingLyricsProvider).lyrics;
    await playUntilOff(id, on: off);
    off.container.read(lyricsSearchOnceProvider.notifier).add(id);
    expect(now(), const LyricsNotFound(asked: 0, off: 1));
    expect(off.runner.calls, isEmpty);
  });

  test('a song whose file could not be read stays as it was', () async {
    final broken = LyricsHarness(
      extra: [
        localLyricsReadProvider.overrideWith(
          (ref, id) async => throw StateError('unreadable'),
        ),
      ],
    );
    addTearDown(broken.dispose);
    await broken.installLyrics('lrclib');
    final id = await broken.addSongRow('a.mp3');
    await broken.container.read(lyricsAutoSearchProvider.notifier).set(false);
    broken.container.listen(playingLyricsProvider, (_, _) {});
    TrackLyrics now() => broken.container.read(playingLyricsProvider).lyrics;
    await playUntilOff(id, on: broken);
    broken.container.read(lyricsSearchOnceProvider.notifier).add(id);
    expect(now(), _autoOff);
    expect(broken.runner.calls, isEmpty);
  });

  test(
    'turning the lyrics on again brings back the kept online copy',
    () async {
      await PinStore(h.db).put(
        song,
        providerId: source,
        providerName: 'lrclib',
        remoteId: 'r1',
        syncedText: '[00:01.00] kept',
        now: 1,
      );
      final choices = h.container.read(lyricsChoiceCommandsProvider);
      await choices.setOff(song);
      h.play(song);
      await h.until(() => shown() is LyricsOff);
      await choices.clear(song);
      await h.until(() => shown() is LyricsShown);
      expect((shown() as LyricsShown).lyrics.online?.remoteId, 'r1');
    },
  );
}
