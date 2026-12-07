import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_models.dart';
import 'package:kanaru/src/library/state/playlists/playlist_providers.dart';
import 'package:kanaru/src/library/ui/browse/play_actions.dart';
import 'package:kanaru/src/library/ui/menus/menu_action_runner.dart';
import 'package:kanaru/src/library/ui/menus/menu_model.dart';
import 'package:kanaru/src/library/ui/playlists/list/playlist_play.dart';
import 'package:kanaru/src/library/ui/saved_queues/saved_queue_play.dart';
import 'package:kanaru/src/playback/domain/play_intent.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';

import '../support/controller_harness.dart' show ctx;
import '../support/start_guard_world.dart';

/// What a screen's own play buttons call, run on the real player with a list
/// of online songs whose plugin is gone. A play that is refused leaves the
/// running queue, its place and its play state alone.
void main() {
  late StartGuardWorld w;
  late WidgetRef ref;
  late BuildContext context;

  /// Mounts a host that hands out a ref and a context, then loads the world.
  Future<void> open(WidgetTester tester, {required bool removed}) async {
    w = StartGuardWorld();
    await tester.runAsync(() async {
      await w.open();
      await w.load(removed: removed);
      w.player;
    });
    addTearDown(() => tester.runAsync(w.close));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: w.container,
        child: MaterialApp(
          locale: const Locale('vi'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (c, r, _) {
                ref = r;
                context = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await w.container
          .read(playbackCommandsProvider)
          .playTracks(w.files, startIndex: 1, context: ctx);
      await w.settle();
    });
  }

  final entries = <String, Future<void> Function(StartGuardWorld w)>{
    'a row tap': (w) => playFrom(ref, context, w.online, 1, ctx),
    'a hero ▶': (w) => playAll(ref, context, w.online, ctx),
    'a hero ⤮': (w) => shuffleAll(ref, context, w.online, ctx),
    'a ▶ that reads its scope': (w) =>
        playScope(ref, context, const SongScope.all(), BrowseList.songs, ctx),
    'a playlist row ▶': (w) async {
      final store = w.container.read(playlistStoreProvider);
      final uid = await store.createPlaylist(name: 'Road', tracks: w.online);
      final summary = (await store.loadPlaylist(uid))!.summary;
      await playPlaylist(ref, context, summary);
    },
    'a saved queue ▶': (w) => playSavedQueue(context, 'q'),
    'a saved queue ⤮': (w) => playSavedQueue(context, 'q', shuffle: true),
    'a menu Play': (w) => MenuActionRunner(
      w.container,
      context,
    ).run(PlayAction(w.online, shuffle: false, context: ctx)),
    'a menu Shuffle': (w) => MenuActionRunner(
      w.container,
      context,
    ).run(PlayAction(w.online, shuffle: true, context: ctx)),
  };

  for (final entry in entries.entries) {
    testWidgets('${entry.key} keeps the running queue', (tester) async {
      await open(tester, removed: true);
      await tester.runAsync(() async {
        final before = w.player.queueState;
        final refusals = w.refusals;
        await entry.value(w);
        await w.settle();
        expect(
          w.player.queueState.items.map((i) => i.trackId),
          w.files,
          reason: 'the running queue stays',
        );
        expect(w.player.queueState.current, before.current);
        expect(w.player.intent, PlayIntent.playing);
        expect(w.refusals, refusals + 1, reason: 'one notice says why');
      });
      await tester.pump();
    });
  }

  testWidgets('reinstalled, then ▶ from a playlist row plays the list', (
    tester,
  ) async {
    await open(tester, removed: true);
    late PlaylistSummary summary;
    await tester.runAsync(() async {
      final store = w.container.read(playlistStoreProvider);
      final uid = await store.createPlaylist(name: 'Road', tracks: w.online);
      summary = (await store.loadPlaylist(uid))!.summary;
      await playPlaylist(ref, context, summary);
      await w.settle();
      expect(w.player.queueState.items.map((i) => i.trackId), w.files);

      await w.install(startGuardInstall);
      await w.settle();
      await playPlaylist(ref, context, summary);
      await w.settle();
      expect(w.player.queueState.items.map((i) => i.trackId), w.online);
    });
    await tester.pump();
  });
}
