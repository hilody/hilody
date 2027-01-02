import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/data/playlists/playlist_repository.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/actions/online_copy_link.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/online/state/detail/detail_state.dart';
import 'package:hilody/src/online/ui/menus/online_card_menu_present.dart';
import 'package:hilody/src/online/ui/menus/online_page_menu.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import '../../match/song_matcher.dart';
import '../../match/view_only_env.dart';
import '../../state/browse/browse_test_support.dart' show testScripts;
import '../../state/detail/detail_support.dart'
    show FakeDetailBrowse, detailOk, header, song;
import '../../tracks/tracks_test_support.dart' show track;

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

const _album = OnlineCard(
  kind: OnlineCardKind.album,
  id: 'after-hours',
  title: 'After Hours',
);

void main() {
  late ViewOnlyEnv env;
  late SongMatcher matcher;
  late FakeDetailBrowse client;

  /// The versions of songs `s0` and `s2`; `s1` has none.
  late List<TrackId> versions;

  /// The songs the page has loaded.
  var songs = ['s0', 's1', 's2'];
  setUp(() => songs = ['s0', 's1', 's2']);

  Future<void> pump(
    WidgetTester tester,
    Future<void> Function(BuildContext context) open,
  ) async {
    env = (await tester.runAsync(ViewOnlyEnv.open))!;
    addTearDown(env.db.close);
    versions = (await tester.runAsync(
      () => env.writer.upsertCards(env.yt, [track('v0'), track('v2')]),
    ))!;
    matcher = SongMatcher(
      (id) => switch (id) {
        's0' => Matched(versions[0]),
        's2' => Matched(versions[1]),
        _ => const NotFound(),
      },
    );
    client = FakeDetailBrowse();
    tester.view.physicalSize = const Size(412, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        ...env.overridesWith(matcher),
        onlineBrowseClientProvider.overrideWithValue(client),
        onlineSourceScriptsProvider(env.info)
            .overrideWith((ref) => ref.watch(testScripts)),
        copyableLinkProvider.overrideWith((ref, key) async => false),
        nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(open(context)),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await settleIo(tester, rounds: 6, andSettle: true);
  }

  Future<void> fromPage(BuildContext context) => openOnlinePageMenu(
    context,
    detailKey: (
      browse: (installId: env.info, installedAt: 1000, packageSha256: 'x'),
      kind: OnlineCardKind.album,
      id: 'after-hours',
    ),
    loaded: DetailLoaded(
      header: header,
      rows: [for (final id in songs) song(id)],
      sections: const [],
      next: null,
    ),
    sourceName: 'Apple Music',
    onShuffle: () {},
  );

  Future<void> fromCard(BuildContext context) =>
      openOnlineCardMenu(context, card: _album, installId: env.info);

  /// Presses the bar's [action]; a card first has its page answered.
  Future<void> press(WidgetTester tester, String action) async {
    await tester.tap(byMenuAction(action));
    await settleIo(tester, rounds: 6);
    if (client.details.isNotEmpty) {
      client.details.single.answer(detailOk(tracks: ['s0', 's1', 's2']));
    }
    await settleIo(tester, rounds: 10, andSettle: true);
  }

  testWidgets('queueing over 200 songs takes 200 and says so', (tester) async {
    songs = [for (var i = 0; i < 201; i++) 's$i'];
    await pump(tester, fromPage);
    matcher.answer = (_) => Matched(versions[0]);
    await press(tester, _en.libraryMenuAddToQueueEnd);

    expect(env.commands.calls.single.tracks, hasLength(200));
    expect(
      find.text('${_en.libraryMenuQueued}. ${_en.onlineMatchCapped(200)}'),
      findsOneWidget,
    );
  });

  for (final (from, open) in [('page', fromPage), ('card', fromCard)]) {
    for (final next in [true, false]) {
      testWidgets('from the $from, ${next ? 'play next' : 'add to queue'} '
          'takes the versions in order and says how many are left out', (
        tester,
      ) async {
        await pump(tester, open);
        await press(
          tester,
          next ? _en.libraryMenuPlayNext : _en.libraryMenuAddToQueueEnd,
        );

        final call = env.commands.calls.single;
        expect(call, next ? isA<PlayNextCall>() : isA<EnqueueCall>());
        expect(call.tracks, versions);
        expect(matcher.ids, ['s0', 's1', 's2']);
        final done = next ? _en.libraryMenuPlayingNext : _en.libraryMenuQueued;
        expect(
          find.text('$done. ${_en.onlineMatchSkipped(1)}'),
          findsOneWidget,
        );
        expect(await tester.runAsync(env.infoTracks), 0);
      });
    }

    testWidgets('from the $from, add to playlist takes the versions', (
      tester,
    ) async {
      await pump(tester, open);
      final playlists = PlaylistRepository(env.db);
      await tester.runAsync(() => playlists.createPlaylist(name: 'Mix'));
      await press(tester, _en.libraryMenuAddToPlaylist);

      await tester.tap(find.text('Mix'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.playlistPickerAdd));
      await settleIo(tester, rounds: 10, andSettle: true);

      final entries = await tester.runAsync(
        () => env.db
            .customSelect(
              'SELECT track_id FROM playlist_entries ORDER BY sort_key',
            )
            .get(),
      );
      expect([
        for (final e in entries!) TrackId(e.read<int>('track_id')),
      ], versions);
      expect(find.textContaining(_en.onlineMatchSkipped(1)), findsOneWidget);
    });
  }
}
