import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderSubscription;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:hilody/src/lyrics/state/online/streaming_lyrics_sources_provider.dart';
import 'package:hilody/src/lyrics/state/stored_track_lyrics_provider.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/playback/data/media_kit_engine.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/audio_engine_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:media_kit/media_kit.dart' hide Playable;
import 'package:material_ui/material_ui.dart' show Brightness;

import '../test/lyrics/support/fake_plugin_runner.dart';
import '../test/online/tracks/tracks_test_support.dart' show track;
import 'support/harness.dart';
import 'support/online_proxy_fixture.dart';
import 'support/online_search_shots.dart';

/// Lyrics of online (plugin) tracks, on the real app (Linux): a hermetic
/// streaming plugin plays two remote tracks through the loopback proxy and a
/// scripted lyrics plugin answers the automatic lookup. Asserts state
/// (providers), never pixels; screenshots go to `$SHOT_DIR/desktop/` when it
/// is set.
///
/// Steps: 1 a playing remote track is looked up with its tags and shows the
/// lyrics, credited to the lyrics plugin, cached; 2 a video-style title is
/// searched cleaned; 3 a remote track that is not playing is "not playing",
/// never unavailable, and starts no lookup.
///
/// Run: `it-prepare.sh <ref> linux online_track_lyrics_selfcheck_test.dart`,
/// then `it-run.sh <artifact>`.

const _lyricsPlugin = 'fake-lrclib';

Map<String, Object?> _item(String id, String title, String artist) => {
  'id': id,
  'title': title,
  'artist': artist,
  'lyrics': '[00:00.50]First line of $title',
};

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'online tracks get lyrics by themselves',
    _onlineTrackLyrics,
    skip: !Platform.isLinux,
  );
}

Future<void> _onlineTrackLyrics(WidgetTester tester) async {
  // Disposed in the body: a handle left to a tear-down fails the end check.
  final semantics = tester.ensureSemantics();
  try {
    await _run(tester);
  } finally {
    semantics.dispose();
  }
}

Future<void> _run(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1400, 900);
  addTearDown(tester.view.reset);

  final world = await OnlineWorld.start();
  addTearDown(world.close);
  // The lyrics plugin: the automatic `search` carries the track's tags.
  world.runner.on(_lyricsPlugin, 'lyrics.search', (request, _) {
    final input = request.input! as Map;
    final title = input['title']! as String;
    final artist = input['artist']! as String;
    return searchAnswer([_item('r-$title', title, artist)]);
  });

  final app = await startHilody(
    tester,
    overrides: [
      ...world.overrides(
        limits: const ProxyLimits(
          chunkBytes: 256 * 1024,
          minChunkProgress: 64 * 1024,
          headKeep: Duration(seconds: 5),
        ),
      ),
      pluginRunnerProvider.overrideWithValue(world.runner),
      lyricsSourcesLoadedProvider.overrideWithValue(true),
      streamingLyricsSourcesProvider.overrideWithValue(const {}),
      lyricsSourcesProvider.overrideWithValue(const [
        LyricsSource(
          id: _lyricsPlugin,
          name: 'LRCLIB',
          version: 1,
          origin: LyricsSourceOrigin.repo,
          enabled: true,
        ),
      ]),
      audioEngineFactoryProvider.overrideWith((ref) {
        final remote = ref.read(remotePlaybackProvider);
        return () {
          final player = Player(
            configuration: const PlayerConfiguration(
              logLevel: MPVLogLevel.warn,
            ),
          );
          final engine = MediaKitEngine(player: player, remote: remote);
          // No sound in the desktop session.
          unawaited(
            engine.set('ao', 'null').then<void>((_) {}, onError: (_) {}),
          );
          return engine;
        };
      }),
    ],
  );
  final container = app.container;
  container.read(lyricsAutoSearchProvider.notifier).set(true);

  final install = await world.installStreamingPlugin(container, 'main');
  final writer = container.read(onlineTrackWriterProvider);
  Future<TrackId> remote(String id, String title, String artist) async =>
      (await writer.upsertCards(install, [
        track(id, title: title, artist: artist, duration: mainBodyLength),
      ])).single;
  final plain = await remote('a', 'Shape of You', 'Ed Sheeran');
  final video = await remote(
    'b',
    'Ed Sheeran - Blinding Lights (Official Video)',
    'Ed Sheeran',
  );
  final credit = await remote(
    'd',
    'Ed Sheeran ft. Stormzy - Take Me Back',
    'Ed Sheeran',
  );
  final idle = await remote('c', 'Perfect', 'Ed Sheeran');

  // The Now Playing card watches the playing track's lyrics; the library page
  // shown here watches nothing, so a listener stands in for it.
  ProviderSubscription<TrackLyrics> watchLyrics(TrackId id) =>
      container.listen(trackLyricsProvider(id), (_, _) {});
  final commands = container.read(playbackCommandsProvider);
  const songs = PlayContext(PlayContextKind.songs);
  String? searched(String title) => [
    for (final c in world.runner.calls)
      if (c.installId == _lyricsPlugin && c.script == 'lyrics.search')
        (c.input! as Map)['title']! as String,
  ].where((t) => t == title).firstOrNull;

  // ---- 1. a playing remote track: looked up, shown, credited, cached ----
  final first = watchLyrics(plain);
  addTearDown(first.close);
  await commands.playTracks([plain], context: songs);
  await app.pumpUntil(
    () => first.read() is LyricsShown,
    what: 'lyrics of the playing remote track',
    timeout: const Duration(seconds: 30),
  );
  final shown = (first.read() as LyricsShown).lyrics;
  expect(shown.online?.providerId, _lyricsPlugin);
  expect(shown.online?.providerName, 'LRCLIB');
  expect(searched('Shape of You'), 'Shape of You');
  // Now Playing shows the lyrics line on screen.
  container.read(nowPlayingPanelProvider.notifier).open();
  await app.pumpUntil(
    () => find.byType(DesktopNowPlaying).evaluate().isNotEmpty,
    what: 'desktop Now Playing',
    timeout: const Duration(seconds: 15),
  );
  await app.pumpUntil(
    () => find.text('First line of Shape of You').evaluate().isNotEmpty,
    what: 'the lyric line on screen',
    timeout: const Duration(seconds: 15),
  );
  await saveShot(tester, desktopShell, Brightness.light, 'online-track-lyrics');

  // ---- 2. a video-style title is searched cleaned ----
  final second = watchLyrics(video);
  addTearDown(second.close);
  await commands.playTracks([video], context: songs);
  await app.pumpUntil(
    () => second.read() is LyricsShown,
    what: 'lyrics of the video-style remote track',
    timeout: const Duration(seconds: 30),
  );
  expect(searched('Blinding Lights'), 'Blinding Lights');
  expect(
    searched('Ed Sheeran - Blinding Lights (Official Video)'),
    isNull,
    reason: 'the raw title is never sent',
  );

  // ---- 2b. "Artist ft. X - Title" keeps its title ----
  final third = watchLyrics(credit);
  addTearDown(third.close);
  await commands.playTracks([credit], context: songs);
  await app.pumpUntil(
    () => third.read() is LyricsShown,
    what: 'lyrics of the credited remote track',
    timeout: const Duration(seconds: 30),
  );
  expect(searched('Take Me Back'), 'Take Me Back');

  // ---- 3. a remote track that is not playing ----
  final stored = container.listen(storedTrackLyricsProvider(idle), (_, _) {});
  addTearDown(stored.close);
  await app.pumpUntil(
    () => stored.read() is! LyricsLoading,
    what: 'stored lyrics of the idle remote track',
  );
  expect(
    stored.read(),
    const LyricsNone(reason: LyricsNoneReason.notPlaying),
    reason: 'not unavailable: the group is drawn in song info',
  );
  expect(
    searched('Perfect'),
    isNull,
    reason: 'only the playing track is asked',
  );
}
