import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/library/state/menus/other_source_entry.dart';
import 'package:hilody/src/library/ui/menus/song_lyrics_entry.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/song_lyrics_entry_impl.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/source/playing_sources_provider.dart';
import 'package:hilody/src/online/ui/match/open_other_source.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/sleep_timer_provider.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_song_menu.dart';
import 'package:material_ui/material_ui.dart';

import '../../lyrics/ui/lyrics_ui_host.dart' show syncedLyrics;
import '../../online/match/match_fakes.dart' show playingRow;
import '../../plugins/data/store_test_support.dart' show testInstallId;
import '../../plugins/state/remote_sources_support.dart' show secondRepoSource;
import '../../online/tracks/tracks_test_support.dart'
    show installStreaming, streamingWith;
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

/// Reading the version writes nothing; the real writer needs the app's folders.
class _NoWriter implements OnlineTrackWriter {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
      await menuLoads(tester);
      // A long menu: the row is further down.
      await tester.scrollUntilVisible(
        find.text('Go to artist'),
        100,
        scrollable: find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go to artist'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      // Now Playing was closed while the old page was still the top one.
      expect(order, ['/']);
      expect(find.text('online artist The Weeknd'), findsOneWidget);
      await settleIo(tester);
    },
  );

  for (final viewOnly in [true, false]) {
    testWidgets(
      'the version of a song of a ${viewOnly ? 'view-only' : 'playing'} source '
      '${viewOnly ? 'has one row, "Change version"' : 'offers another source'}',
      (tester) async {
        final host = await pumpWithPlayer(
          tester,
          const Text('home'),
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
            otherSourceEntryProvider.overrideWithValue(
              const OtherSourceEntryImpl(),
            ),
            playingSourcesProvider.overrideWithValue(
              AsyncData([playingRow('yt')]),
            ),
            onlineTrackWriterProvider.overrideWithValue(_NoWriter()),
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
        final watch = host.container.listen(nowPlayingProvider, (_, _) {});
        addTearDown(watch.close);
        await tester.pump();
        await settleIo(tester);
        final id = host.container.read(nowPlayingProvider).value!.trackId!;
        // The playing song is the remembered version of a song of this source.
        await host.run(tester, () async {
          final db = host.h.db;
          final from = await installStreaming(
            PluginRows(db),
            manifest: streamingWith(
              name: 'Apple Music',
              script: viewOnly ? {'music.search': 'search.js'} : null,
            ),
          );
          await db.customStatement(
            'INSERT INTO play_matches '
            '(from_install, item_id, track_uid, target_install, updated_at) '
            "SELECT '${from.installId}', 'hello', uid, 'inst-1', 1 "
            'FROM tracks WHERE id = ${id.value}',
          );
          // A blocked song of a source that plays remembered the same version
          // later: it must not hide the view-only song.
          final blocked = await installStreaming(
            PluginRows(db),
            installId: testInstallId(7),
            source: secondRepoSource,
            manifest: streamingWith(name: 'Zing'),
          );
          await db.customStatement(
            'INSERT INTO play_matches (from_install, item_id, track_uid, '
            'target_install, chosen, updated_at) '
            "SELECT '${blocked.installId}', 'hi', uid, 'inst-1', 1, 2 "
            'FROM tracks WHERE id = ${id.value}',
          );
        });
        final info = host.container.listen(trackInfoProvider(id), (_, _) {});
        addTearDown(info.close);
        await tester.pump();
        await settleIo(tester);

        final menu = openNowPlayingSongMenu(
          tester.element(find.text('home', skipOffstage: false)),
          closeNowPlaying: () {},
        );
        await menuLoads(tester);
        expect(
          find.text('Apple Music · playing from Audius'),
          viewOnly ? findsOneWidget : findsNothing,
        );
        expect(find.text('Change version…'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Advanced'),
          100,
          scrollable: find
              .descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Advanced'));
        await tester.pumpAndSettle();
        expect(
          find.text('Change version…', skipOffstage: false),
          viewOnly ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Listen on another source…', skipOffstage: false),
          viewOnly ? findsNothing : findsOneWidget,
        );

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await menu;
        await settleIo(tester);
      },
    );
  }

  testWidgets(
    'un-favoriting an online song from the Now Playing body heart row closes the menu and opens confirmation',
    (tester) async {
      final host = await pumpWithPlayer(
        tester,
        const Text('home'),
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
      final watch = host.container.listen(nowPlayingProvider, (_, _) {});
      addTearDown(watch.close);
      await tester.pump();
      await settleIo(tester);
      final id = host.container.read(nowPlayingProvider).value!.trackId!;
      await host.run(
        tester,
        () => FavoritesRepository(host.h.db).setFavorite([id], true),
      );
      final info = host.container.listen(trackInfoProvider(id), (_, _) {});
      addTearDown(info.close);
      await tester.pump();
      await settleIo(tester);

      final menu = openNowPlayingSongMenu(
        tester.element(find.text('home', skipOffstage: false)),
        closeNowPlaying: () {},
      );
      await menuLoads(
        tester,
        until: find.bySemanticsLabel('Remove from favorites'),
      );
      expect(find.text('Sleep'), findsOneWidget);

      // Tapping the header heart on an online song closes the menu once before
      // opening the confirmation dialog.
      await tester.tap(find.bySemanticsLabel('Remove from favorites'));
      await tester.pump();
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Sleep'), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Remove from Favorites?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await menu;
      await settleIo(tester);
    },
  );
}
