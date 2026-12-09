import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/extension/state/extension_providers.dart';
import 'package:kanaru/src/extension/state/extension_registry.dart';
import 'package:kanaru/src/library/ui/menus/online_song_entry.dart';
import 'package:kanaru/src/media/domain/remote_sources.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/state/sleep_timer_provider.dart';
import 'package:kanaru/src/playback/state/track_info_providers.dart';
import 'package:kanaru/src/plugins/state/remote_sources_provider.dart';
import 'package:kanaru/src/screens/now_playing/ui/now_playing_song_menu.dart';
import 'package:kanaru/src/library/ui/menus/song_lyrics_entry.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_status.dart';
import 'package:kanaru/src/lyrics/state/track_lyrics_providers.dart';
import 'package:kanaru/src/lyrics/ui/song_lyrics_entry_impl.dart';
import 'package:material_ui/material_ui.dart';

import '../../lyrics/ui/lyrics_ui_host.dart' show syncedLyrics;
import '../../playback/support/fake_remote_playback.dart';
import '../../playback/support/ui_host.dart';
import '../../playback/ui/sleep_timer/sleep_timer_modal_host.dart';
import '../../support/async_settle.dart';
import 'support/song_menu_pump.dart';

const _links = OnlineSongLinks(
  artists: [
    OnlineTextPiece(
      'The Weeknd',
      place: OnlinePlace(location: '/online/artists/a1', name: 'The Weeknd'),
    ),
  ],
);

class _Entry implements OnlineSongEntry {
  @override
  ProviderListenable<OnlineSongLinks> linksOf(OnlineSongKey song) =>
      Provider((_) => _links);

  @override
  Future<OnlineSongLinks> readLinks(
    ProviderContainer container,
    OnlineSongKey song,
  ) async => _links;
}

void main() {
  testWidgets(
    'an online "Go to artist" closes Now Playing, then opens the page',
    (tester) async {
      final host = await pumpWithPlayer(
        tester,
        const Text('home'),
        routes: [
          GoRoute(
            path: '/online/artists/:id',
            builder: (_, s) => Scaffold(body: Text('online artist ${s.extra}')),
          ),
        ],
        play: false,
        remoteTracks: 1,
        remote: FakeRemotePlayback(),
        overrides: [
          extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
          sleepTimerProvider.overrideWith(FakeSleepTimer.new),
          ...sleepEstimates(),
          songLyricsEntryProvider.overrideWithValue(const LyricsSongEntry()),
          trackLyricsProvider.overrideWith(
            (ref, id) => LyricsShown(syncedLyrics(2)),
          ),
          onlineSongEntryProvider.overrideWithValue(_Entry()),
          remoteSourcesProvider.overrideWithValue(
            RemoteSources({
              'inst-1': const RemoteSourceEntry(
                name: 'Audius',
                live: true,
                account: null,
                locked: false,
              ),
            }),
          ),
        ],
      );
      await host.run(tester, host.h.play);
      // The page that opens this menu watches the playing song.
      final watch = host.container.listen(nowPlayingProvider, (_, _) {});
      addTearDown(watch.close);
      await tester.pump();
      await settleIo(tester);
      final id = host.container.read(nowPlayingProvider).value!.trackId!;
      final info = host.container.listen(trackInfoProvider(id), (_, _) {});
      addTearDown(info.close);
      await tester.pump();
      await settleIo(tester);
      final order = <String>[];
      unawaited(
        openNowPlayingSongMenu(
          tester.element(find.text('home', skipOffstage: false)),
          closeNowPlaying: () => order.add(
            host
                .router!
                .routerDelegate
                .currentConfiguration
                .last
                .matchedLocation,
          ),
        ),
      );
      await menuLoads(tester, until: find.text('Go to artist: The Weeknd'));
      await tester.tap(find.text('Go to artist: The Weeknd'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      // Now Playing was closed while the old page was still the top one.
      expect(order, ['/']);
      expect(find.text('online artist The Weeknd'), findsOneWidget);
      await settleIo(tester);
    },
  );
}
