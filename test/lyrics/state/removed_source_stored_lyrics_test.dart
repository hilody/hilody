import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/data/online/online_cache_store.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_status.dart';
import 'package:kanaru/src/lyrics/domain/online/source_item.dart';
import 'package:kanaru/src/lyrics/domain/online/playing_source_row.dart'
    show playingSourceId;
import 'package:kanaru/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:kanaru/src/lyrics/state/online/streaming_lyrics_sources_provider.dart';
import 'package:kanaru/src/lyrics/state/stored_track_lyrics_provider.dart';
import 'package:kanaru/src/lyrics/state/track_lyrics_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/domain/playable.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';

import '../../plugins/data/store_test_support.dart';
import '../../plugins/domain/plugin_test_support.dart';
import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';
import '../support/online_lookup_rig.dart' show songTarget;

const _text = '[00:01.00] from the source\n[00:05.00] second line';

/// The stored lyrics (song info) of a track of a streaming plugin that has
/// been removed: the plugin's own lyrics cached before stay readable.
void main() {
  late LyricsHarness h;
  late String lrclib;
  late String src;
  late TrackId track;

  setUp(() async {
    h = LyricsHarness();
    lrclib = await h.installLyrics('lrclib');
    src = await h.installStreamingSource('ZingMP3');
    track = await h.addRemoteSong(src, 'vid1');
  });
  tearDown(() => h.dispose());

  Future<void> cacheOwn() => OnlineCacheStore(h.db).putFound(
    _ownKey(src),
    src,
    remoteId: 'vid1',
    syncedText: _text,
    now: h.clock.millisecondsSinceEpoch,
  );

  /// What the app resolves for a track whose plugin was removed.
  Future<void> removePlugin() async {
    h.container.listen(streamingLyricsSourcesProvider, (_, _) {});
    await h.container.read(pluginRowsProvider).remove(src);
    h.resolver.answers[track] = const Unplayable(
      UnplayableReason.sourceRemoved,
    );
  }

  ProviderSubscription<TrackLyrics> stored() =>
      h.container.listen(storedTrackLyricsProvider(track), (_, _) {});

  test(
    'installed own source: its cached lyrics show, named by the plugin',
    () async {
      await cacheOwn();
      final sub = stored();
      await h.until(() => sub.read() is LyricsShown);
      final online = (sub.read() as LyricsShown).lyrics.online!;
      expect((online.providerName, online.fromPlaying), ('ZingMP3', true));
    },
  );

  test('removed own source: its cached lyrics still show', () async {
    await cacheOwn();
    await removePlugin();
    final sub = stored();
    await h.until(() => sub.read() is! LyricsLoading);
    for (var i = 0; i < 5; i++) {
      await pumpEventQueue();
    }
    final state = sub.read();
    expect(state, isA<LyricsShown>(), reason: '$state');
    final online = (state as LyricsShown).lyrics.online!;
    expect(
      (online.providerId, online.providerName, online.fromPlaying),
      (src, 'ZingMP3', true),
    );
    expect(state.lyrics.lines, hasLength(2));
  });

  test('removed own source with nothing saved: no lyrics yet', () async {
    await removePlugin();
    final sub = stored();
    await h.until(() => sub.read() is! LyricsLoading);
    for (var i = 0; i < 5; i++) {
      await pumpEventQueue();
    }
    expect(sub.read(), const LyricsNone(reason: LyricsNoneReason.notPlaying));
  });

  test('Now Playing of a removed own source stays unavailable and asks no '
      'source', () async {
    h.runner.answer(
      lrclib,
      'search',
      searchAnswer([searchItem(id: 'x', lyrics: '[00:01.00] from lrclib')]),
    );
    h.sourceLyrics.answerLyrics(src, _text);
    await cacheOwn();
    await removePlugin();
    h.play(track);
    final sub = h.container.listen(trackLyricsProvider(track), (_, _) {});
    await h.until(() => sub.read() is! LyricsLoading);
    for (var i = 0; i < 5; i++) {
      await pumpEventQueue();
    }
    expect(sub.read(), const LyricsUnavailable(UnplayableReason.sourceRemoved));
    expect(h.sourceLyrics.calls, isEmpty);
    expect(h.runner.calls, isEmpty);
  });

  group("the place in the user's source order", () {
    Future<String?> shownBy({
      required bool removed,
      required bool lrclibFirst,
    }) async {
      await cacheOwn();
      await OnlineCacheStore(h.db).putFound(
        songTarget().cacheKey,
        lrclib,
        remoteId: 'x',
        syncedText: '[00:01.00] from lrclib',
        now: h.clock.millisecondsSinceEpoch,
      );
      h.container.listen(lyricsSourceListProvider, (_, _) {});
      await h.until(() => h.container.read(lyricsSourcesLoadedProvider));
      await h.container
          .read(lyricsSourceActionsProvider)
          .reorder(
            lrclibFirst ? [lrclib, playingSourceId] : [playingSourceId, lrclib],
          );
      if (removed) await removePlugin();
      final sub = stored();
      await h.until(() => sub.read() is LyricsShown);
      return (sub.read() as LyricsShown).lyrics.online!.providerId;
    }

    Future<void> freshHarness() async {
      await h.dispose();
      h = LyricsHarness();
      lrclib = await h.installLyrics('lrclib');
      src = await h.installStreamingSource('ZingMP3');
      track = await h.addRemoteSong(src, 'vid1');
    }

    test('lrclib above the row: lrclib before and after the removal', () async {
      expect(await shownBy(removed: false, lrclibFirst: true), lrclib);
      await freshHarness();
      expect(await shownBy(removed: true, lrclibFirst: true), lrclib);
    });

    test('the row above lrclib: the source before and after', () async {
      expect(await shownBy(removed: false, lrclibFirst: false), src);
      await freshHarness();
      expect(await shownBy(removed: true, lrclibFirst: false), src);
    });
  });

  test('a saved instrumental result of a removed own source shows', () async {
    await OnlineCacheStore(h.db).putFound(
      _ownKey(src),
      src,
      remoteId: 'vid1',
      instrumental: true,
      now: h.clock.millisecondsSinceEpoch,
    );
    await removePlugin();
    final sub = stored();
    await h.until(() => sub.read() is LyricsInstrumental);
    expect((sub.read() as LyricsInstrumental).ref.providerName, 'ZingMP3');
  });

  test('a local track with an unreadable file stays unavailable', () async {
    final local = await h.addSongRow('l.flac');
    h.resolver.answers[local] = const Unplayable(UnplayableReason.missing);
    final sub = h.container.listen(storedTrackLyricsProvider(local), (_, _) {});
    await h.until(() => sub.read() is! LyricsLoading);
    expect(sub.read(), isA<LyricsUnavailable>());
  });

  test('reinstalled: the own source is back, named as before', () async {
    await cacheOwn();
    await removePlugin();
    final sub = stored();
    await h.until(() => sub.read() is LyricsShown);
    // The same install id comes back (a repository install revives its row).
    final manifest = streamingManifest(
      script: {
        'search': 'search.js',
        'stream': 'stream.js',
        'lyrics': 'lyrics.js',
      },
    );
    (manifest['metadata']! as Map<String, Object?>)['name'] = 'ZingMP3';
    await h.container
        .read(pluginRowsProvider)
        .installOrRevive(
          src,
          draftOf(packageOf(manifest, const {'src/stream.js': 'x'})),
          PluginSource.repo('https://r.example.com/p.json', 'repo2'),
        );
    h.resolver.answers[track] = const Unplayable(UnplayableReason.remote);
    h.container.invalidate(localLyricsReadProvider(track));
    await h.until(() => sub.read() is LyricsShown);
    final shown = (sub.read() as LyricsShown).lyrics;
    expect(shown.online!.fromPlaying, isTrue);
    expect(h.sourceLyrics.calls, isEmpty);
  });
}

String _ownKey(String install) =>
    SourceItem(installId: install, account: null, itemId: 'vid1').cacheKey;
