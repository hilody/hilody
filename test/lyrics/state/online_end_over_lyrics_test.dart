import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';

/// A walk that finds plain lyrics and has nothing else to ask ends at once,
/// before the view has the row. Over that gap the area keeps searching: the
/// end of the sources left over never shows on an empty screen.
void main() {
  late LyricsHarness h;

  // The end is recorded in the turn the walk ends, a few turns before the
  // cache stream shows the row it wrote.
  setUp(() => h = LyricsHarness());
  tearDown(() => h.dispose());

  /// Every state from the start: searching (or loading) first, then shown.
  List<TrackLyrics> record(TrackId t) {
    final seen = <TrackLyrics>[];
    h.container.listen(trackLyricsProvider(t), (_, s) => seen.add(s));
    return seen;
  }

  void expectSearchingThenShown(List<TrackLyrics> seen) {
    final names = [for (final s in seen) s.runtimeType];
    expect(seen.last, isA<LyricsShown>(), reason: '$names');
    final from = seen.indexWhere((s) => s is LyricsShown);
    expect(
      seen.skip(from).every((s) => s is LyricsShown),
      isTrue,
      reason: '$names',
    );
    expect(
      seen.take(from).every((s) => s is LyricsSearching || s is LyricsLoading),
      isTrue,
      reason: '$names',
    );
  }

  test('another plugin needs configuration', () async {
    final t = await h.addSongRow('a.flac');
    final a = await h.installLyrics('a');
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
    h.runner.answer(
      a,
      'lyrics.search',
      searchAnswer([searchItem(lyrics: 'words')]),
    );
    final seen = record(t);
    h.play(t);
    await h.advance(const Duration(seconds: 10));
    expectSearchingThenShown(seen);
  });

  test('another plugin is in its backoff', () async {
    final t = await h.addSongRow('a.flac');
    final other = await h.addSongRow('u.flac', title: 'Other');
    final a = await h.installLyrics('a');
    final b = await h.installLyrics('b');
    h.runner.answer(b, 'lyrics.search', const RunFailed(RunFailReason.timeout));
    h.runner.answer(a, 'lyrics.search', searchAnswer([]));
    h.container.listen(trackLyricsProvider(other), (_, _) {});
    h.play(other);
    await h.advance(const Duration(seconds: 10));
    h.runner.answer(
      a,
      'lyrics.search',
      searchAnswer([searchItem(lyrics: 'words')]),
    );
    final seen = record(t);
    h.play(t, entryId: 2);
    await h.advance(const Duration(seconds: 10));
    expectSearchingThenShown(seen);
  });

  // Guard only. The source really is in its backoff and the walk records
  // `LookupNotFound(overLyrics)` for it, but in this setup the row reaches the
  // view before that end does (checked: states are searching, shown, even with
  // the end rule switched off), so the case cannot be red here. It pins the
  // full sequence.
  test('the own source is in its backoff', () async {
    final lrclib = await h.installLyrics('lrclib');
    final src = await h.installStreamingSource('Tube');
    final a = await h.addRemoteSong(src, 'va');
    final b = await h.addRemoteSong(src, 'vb', title: 'Other');
    h.sourceLyrics.on(
      src,
      (item) => item == 'va'
          ? const RunFailed(RunFailReason.timeout)
          : lyricsAnswer(synced: '[00:01.00] own'),
    );
    h.runner.answer(lrclib, 'lyrics.search', searchAnswer([]));
    h.container.listen(trackLyricsProvider(a), (_, _) {});
    h.play(a);
    await h.advance(const Duration(seconds: 10));
    h.runner.answer(
      lrclib,
      'lyrics.search',
      searchAnswer([searchItem(title: 'Other', lyrics: 'plain words')]),
    );
    final seen = record(b);
    h.play(b, entryId: 2);
    await h.advance(const Duration(seconds: 10));
    expectSearchingThenShown(seen);
  });
}
