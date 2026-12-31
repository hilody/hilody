import 'package:hilody/src/library/state/track_search_provider.dart';

import '../../support/blocks_all_ai_source_filter.dart';

import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show Provider, ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/registry_entries.dart'
    show KeepRow, LocalCopiesUi;
import 'package:hilody/src/screens/settings/ui/appearance/now_playing_settings_page.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/lyrics_cover_side_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_hidden_provider.dart';
import 'package:hilody/src/playback/state/cloud_account_resolver.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/library/domain/ask_ai_target.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/ui/menus/ask_ai_entry.dart';
import 'package:hilody/src/library/ui/menus/menu_header.dart';
import 'package:hilody/src/library/ui/menus/menu_page_presenter.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/state/music_folders_providers.dart';
import 'package:hilody/src/library/ui/menus/song_lyrics_entry.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/lyrics_for_track_body.dart';
import 'package:hilody/src/lyrics/ui/lyrics_settings_link.dart';
import 'package:hilody/src/lyrics/ui/song_lyrics_entry_impl.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/sleep_estimates.dart';
import 'package:hilody/src/playback/state/sleep_timer_provider.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing_header.dart';
import 'package:hilody/src/screens/now_playing/ui/favorite_button.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_title_row.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_song_menu.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/lyrics_block.dart';
import '../../lyrics/ui/lyrics_ui_host.dart' show syncedLyrics;
import '../../lyrics/ui/translation/translation_ui_host.dart'
    show translationOverrides;
import '../../playback/support/ui_host.dart';
import '../../playback/ui/sleep_timer/sleep_timer_modal_host.dart';
import '../../library/ui/info/song_info_harness.dart' show link;
import '../../shell/support/desktop_now_playing_host.dart';
import '../../shell/support/player_panel_harness.dart';
import '../../support/async_settle.dart';
import '../../support/icon_button_finders.dart';
import 'support/song_menu_pump.dart';

class _ObservedTimer extends FakeSleepTimer {
  bool listening = false;

  @override
  SleepTimerState build() {
    ref.onCancel(() => listening = false);
    ref.onResume(() => listening = true);
    listening = true;
    return super.build();
  }
}

class _Ask implements AskAiEntry {
  final targets = <AskAiTarget>[];

  @override
  Future<void> ask(BuildContext context, AskAiTarget target) async =>
      targets.add(target);
}

/// A lyrics entry whose label arrives when the test says, counting watches.
class _SlowEntry implements SongLyricsEntry {
  final gate = Completer<String?>();
  int watches = 0;
  int stops = 0;

  @override
  Future<String?> label(_, _, _, _) => gate.future;

  @override
  VoidCallback watchLabel(_, _, _, _, _) {
    watches++;
    return () => stops++;
  }

  @override
  Future<bool> open(
    BuildContext context,
    TrackId id, {
    VoidCallback? beforeNavigate,
  }) async => false;
}

/// A plugin source that never says where its song links to.
class _StuckLinks implements OnlineSongEntry {
  @override
  ProviderListenable<OnlineSongLinks> linksOf(OnlineSongKey song) =>
      Provider((_) => const OnlineSongLinks());

  @override
  Future<OnlineSongLinks> readLinks(
    ProviderContainer container,
    OnlineSongKey song,
  ) => Completer<OnlineSongLinks>().future;
}

const _plugin = RemoteTrackInfo(sourceId: 1, installId: 'audius', locator: 'x');

/// The playing song read as a song of another kind.
Override _infoAs({RemoteTrackInfo? remote, String? cloudSourceUid}) =>
    trackInfoProvider.overrideWith(
      (ref, id) => Stream.value(
        TrackInfo(
          id: id,
          title: 'T0',
          status: TrackAvailability.remote,
          relPath: 'x.mp3',
          remote: remote,
          cloudSourceUid: cloudSourceUid,
        ),
      ),
    );

final _routes = <RouteBase>[
  GoRoute(
    path: '/library/albums/:id',
    builder: (context, state) => const Scaffold(body: Text('album page')),
  ),
  GoRoute(
    path: '/library/artists/:id',
    builder: (context, state) => const Scaffold(body: Text('artist page')),
  ),
  GoRoute(
    path: lyricsSettingsLocation,
    builder: (context, state) =>
        const Scaffold(body: Text('lyrics settings page')),
  ),
];

/// Mobile Now Playing over a playing, tagged song; [open] taps ⋮.
Future<UiHost> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 1100),
  bool tagged = true,
  bool off = false,
  bool open = true,
  bool inLibrary = true,
  FakeSleepTimer Function()? timer,
  bool loadFails = false,
  bool loadHangs = false,
  SongLyricsEntry lyrics = const LyricsSongEntry(),
  List<Override> extra = const [],
}) async {
  final host = await pumpPlayerPanel(
    tester,
    shellBody: const Text('home'),
    shellRoutes: _routes,
    size: size,
    play: false,
    overrides: [
      sleepTimerProvider.overrideWith(timer ?? FakeSleepTimer.new),
      ...sleepEstimates(),
      ...translationOverrides(),
      songLyricsEntryProvider.overrideWithValue(lyrics),
      if (!inLibrary)
        trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
      if (loadHangs)
        trackInfoProvider.overrideWith(
          (ref, id) => StreamController<TrackInfo?>().stream,
        ),
      if (loadFails)
        trackInfoProvider.overrideWith(
          (ref, id) => Stream.error(StateError('read failed')),
        ),
      trackLyricsProvider.overrideWith(
        (ref, id) => off ? const LyricsOff(null) : LyricsShown(syncedLyrics(2)),
      ),
      ...extra,
    ],
  );
  await host.run(tester, () async {
    if (tagged) {
      await host.h.db.customStatement(
        "UPDATE tracks SET album = 'Alb', artist = 'Art One', "
        "album_title_key = 'alb', album_artist_key = 'art one' "
        "WHERE title = 'T0'",
      );
      await host.h.db.customStatement(
        'INSERT INTO track_artists (track_id, artist_key, artist_name, '
        "position) VALUES (${host.h.tracks[0].value}, 'art one', 'Art One', 0)",
      );
    }
    await host.h.play();
  });
  await tester.pump();
  await settleIo(tester);
  await openNowPlaying(tester);
  if (open) await _openMenu(tester);
  return host;
}

Future<void> _openMenu(WidgetTester tester, {Finder? until}) async {
  await tester.tap(byIconButton('More').first);
  await menuLoads(tester, until: until);
}

/// The menu without the song's facts: the sleep timer and nothing about a song.
void _expectFactless(WidgetTester tester) {
  expect(find.byType(BottomSheet), findsOneWidget);
  expect(find.text('Sleep timer'), findsOneWidget);
  expect(find.byType(MenuHeaderView), findsNothing);
  expect(find.text('Translate lyrics…'), findsNothing);
  expect(find.text('Playlist'), findsNothing);
  expect(find.text('Could not open the menu'), findsNothing);
  expect(find.text('This is no longer in your library.'), findsNothing);
}

FakeSleepTimer _timer(UiHost host) =>
    host.container.read(sleepTimerProvider.notifier) as FakeSleepTimer;

String _location(UiHost host) =>
    host.router!.routerDelegate.currentConfiguration.last.matchedLocation;

/// Whether the menu row titled [label] can be chosen, by its semantics.
bool _enabled(WidgetTester tester, String label) =>
    tester.getSemantics(find.text(label)).flagsCollection.isEnabled ==
    Tristate.isTrue;

/// The spoken label of the menu row titled [label].
String _spoken(WidgetTester tester, String label) =>
    tester.getSemantics(find.text(label)).label;

/// Unmounts the page and lets what its disposal schedules finish.
Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

double _y(WidgetTester tester, String label) =>
    tester.getTopLeft(find.text(label)).dy;

void main() {
  testWidgets(
    'Show lyrics follows Translate and precedes the tiles while hidden',
    (tester) async {
      await _pump(tester, open: false, off: true);
      await tester.tap(find.text('Hide'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Turn on'), findsNothing);
      await _openMenu(tester);
      expect(_y(tester, 'Show lyrics'), lessThan(_y(tester, 'Sleep')));
      expect(
        _y(tester, 'Show lyrics'),
        greaterThan(_y(tester, 'Translate lyrics…')),
      );
      await tester.tap(find.text('Show lyrics'));
      await tester.pumpAndSettle();
      expect(find.text('Turn on'), findsOneWidget);
      await _finish(tester);
    },
  );

  testWidgets('with the lyrics on the cover the row turns it, hidden lyrics '
      'or not', (tester) async {
    final host = await _pump(tester, open: false);
    // Hidden while the block stood under the cover.
    await _openMenu(tester);
    await tester.tap(find.text('Hide lyrics'));
    await tester.pumpAndSettle();
    await host.container
        .read(lyricsNowPlayingPlaceProvider.notifier)
        .set(LyricsNowPlayingPlace.cover);
    await tester.pumpAndSettle();
    await _openMenu(tester);
    await tester.tap(find.text('Show lyrics'));
    await tester.pumpAndSettle();
    expect(host.container.read(lyricsCoverSideProvider), isTrue);
    await _openMenu(tester);
    expect(find.text('Show lyrics'), findsNothing);
    await tester.tap(find.text('Hide lyrics'));
    await tester.pumpAndSettle();
    expect(host.container.read(lyricsCoverSideProvider), isFalse);
    await _finish(tester);
  });

  testWidgets(
    'scanned cloud song keeps five rows and places offline in Advanced',
    (tester) async {
      await _pump(
        tester,
        extra: [
          askAiEntryProvider.overrideWithValue(_Ask()),
          trackInfoProvider.overrideWith(
            (ref, id) => Stream.value(
              TrackInfo(
                id: id,
                title: 'T0',
                status: TrackAvailability.present,
                relPath: 'x.mp3',
                cloudSourceUid: 'cloud-1',
              ),
            ),
          ),
          localCopiesUiProvider.overrideWithValue(
            LocalCopiesUi(
              menuRows: (_, _) async => [
                KeepRow(
                  icon: KIcons.download,
                  title: 'Keep',
                  locked: false,
                  run: (_) async {},
                ),
              ],
            ),
          ),
        ],
      );
      final ys = [
        for (final label in [
          'Translate lyrics…',
          'Hide lyrics',
          'Ask AI',
          'Go to',
          'Edit song info',
        ])
          _y(tester, label),
      ];
      expect(ys, [...ys]..sort());
      expect(find.text('Keep'), findsNothing);
      await tester.tap(find.text('Advanced'));
      await tester.pumpAndSettle();
      expect(find.text('Keep'), findsOneWidget);
      expect(find.text('Lyrics in Now Playing…'), findsOneWidget);
      await _finish(tester);
    },
  );

  testWidgets('a cloud status that never answers does not hold the menu', (
    tester,
  ) async {
    await _pump(
      tester,
      extra: [
        _infoAs(cloudSourceUid: 'cloud-1'),
        cloudAccountResolverProvider.overrideWithValue((_, _) => null),
        cloudSourceBlockProvider.overrideWith((ref, kind) => null),
        cloudStatusProvider.overrideWith(
          (ref, uid) => StreamController<CloudSyncStatus>().stream,
        ),
      ],
      open: false,
    );
    await tester.tap(byIconButton('More').first);
    await settleIo(tester);
    // Past the wait for the status, short of the one for the whole menu.
    await tester.pump(const Duration(milliseconds: 600));
    await settleIo(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(MenuHeaderView), findsOneWidget);
    expect(find.text('Playlist'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('Hide lyrics hides synced lyrics too, and Show lyrics brings '
      'them back', (tester) async {
    final host = await _pump(tester, open: false);
    await _openMenu(tester);
    await tester.tap(find.text('Hide lyrics'));
    await tester.pumpAndSettle();
    expect(host.container.read(lyricsHiddenProvider)?.stays, isTrue);
    expect(lyricsBlock(), findsNothing);
    expect(
      find.text('Lyrics hidden until the next song. Reopen in ⋮.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Show again'));
    await tester.pumpAndSettle();
    expect(lyricsBlock(), findsOneWidget);
    await _openMenu(tester);
    await tester.tap(find.text('Hide lyrics'));
    await tester.pumpAndSettle();
    await _openMenu(tester);
    expect(find.text('Hide lyrics'), findsNothing);
    await tester.tap(find.text('Show lyrics'));
    await tester.pumpAndSettle();
    expect(host.container.read(lyricsHiddenProvider), isNull);
    expect(lyricsBlock(), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('Lyrics style follows Translate, names the style in use and '
      'opens its page over Now Playing', (tester) async {
    final host = await _pump(tester);
    tester.view.padding = const FakeViewPadding(top: 40);
    tester.view.viewPadding = const FakeViewPadding(top: 40);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    expect(find.text('Lyrics in Now Playing…'), findsNothing);
    await tester.tap(find.text('Advanced'));
    await tester.pumpAndSettle();
    expect(_y(tester, 'Lyrics in Now Playing…'), lessThan(_y(tester, 'Copy')));
    expect(find.text('Under the cover'), findsOneWidget);
    await tester.tap(find.text('Lyrics in Now Playing…'));
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingSettingsPage), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    // The page stands on a ground of its own, below the status bar.
    expect(
      find.ancestor(
        of: find.byType(NowPlayingSettingsPage),
        matching: find.byType(Scaffold),
      ),
      findsWidgets,
    );
    expect(
      tester.getTopLeft(find.byType(PageHeader).last).dy,
      greaterThanOrEqualTo(40),
    );
    await tester.tap(byIconButton('Back').first);
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingSettingsPage), findsNothing);
    expect(host.container.read(nowPlayingPanelProvider).open, isTrue);
    await _openMenu(tester);
    await tester.tap(find.text('Advanced'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lyrics in Now Playing…'));
    // Opened at the lyrics row: the window is too short to show that row
    // without scrolling to it.
    tester.view.physicalSize = const Size(390, 600);
    await tester.pumpAndSettle();
    final row = tester.getRect(find.text('Lyrics').last);
    expect(row.top, greaterThanOrEqualTo(40));
    expect(row.top, lessThan(200));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingSettingsPage), findsNothing);
    expect(host.container.read(nowPlayingPanelProvider).open, isTrue);
    await _finish(tester);
  });

  testWidgets('a failed read keeps Hide lyrics and Lyrics style', (
    tester,
  ) async {
    await _pump(tester, loadFails: true, open: false);
    await tester.tap(byIconButton('More').first);
    await tester.pump(const Duration(seconds: 1));
    await menuLoads(tester);
    _expectFactless(tester);
    expect(find.text('Hide lyrics'), findsOneWidget);
    expect(find.text('Lyrics in Now Playing…'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('More opens the song menu after scrolling back to the top', (
    tester,
  ) async {
    await _pump(tester, size: const Size(360, 470), open: false);
    final more = byIconButton('More').first;
    final page = Scrollable.of(tester.element(more)).position;
    expect(page.maxScrollExtent, greaterThan(56));
    page.jumpTo(page.maxScrollExtent);
    await tester.pump();
    // Scroll back to the top without dragging past commitDistance.
    await tester.dragFrom(
      const Offset(180, 300),
      Offset(0, page.maxScrollExtent + kDragSlopDefault),
    );
    await settlePanel(tester);
    await tester.pumpAndSettle();
    expect(page.pixels, 0);
    await _openMenu(tester);
    expect(find.text('Sleep'), findsOneWidget);
    expect(find.text('Show lyrics'), findsNothing);
    await _finish(tester);
  });

  testWidgets(
    'the playing song has a header heart and four ordered tiles without Select',
    (tester) async {
      await _pump(tester);
      final ys = [
        for (final label in [
          'Translate lyrics…',
          'Hide lyrics',
          'Go to',
          'Edit song info',
          'Playlist',
        ])
          _y(tester, label),
      ];
      expect(ys, [...ys]..sort());
      final xs = [
        for (final label in ['Playlist', 'Sleep', 'Lyrics', 'Advanced'])
          tester.getCenter(find.text(label)).dx,
      ];
      expect(xs, [...xs]..sort());
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: byIconButton('Add to favorites'),
        ),
        findsOneWidget,
      );
      expect(find.text('Copy'), findsNothing);
      expect(find.text('Select'), findsNothing);
      expect(find.text('Play next'), findsNothing);
      expect(find.text('Add to queue'), findsNothing);
      expect(find.text('Next'), findsNothing);
      // The header is the playing song's (artist on line 2, no album).
      expect(find.text('T0'), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(MenuHeaderView),
          matching: find.text('Art One'),
        ),
        findsOneWidget,
      );
      expect(find.text('Art One · Alb'), findsNothing);
    },
  );

  testWidgets('Ask AI is dimmed with its reason on a song kept from the AI', (
    tester,
  ) async {
    await _pump(
      tester,
      extra: [
        askAiEntryProvider.overrideWithValue(_Ask()),
        aiSourceFilterProvider.overrideWithValue(
          const BlocksAllAiSourceFilter(),
        ),
      ],
    );
    final handle = tester.ensureSemantics();
    expect(_enabled(tester, 'Ask AI'), isFalse);
    expect(_spoken(tester, 'Ask AI'), contains('does not allow'));
    handle.dispose();
    await _finish(tester);
  });

  testWidgets(
    'timer, lyrics and translation are live without placeholder effects',
    (tester) async {
      await _pump(tester);
      final handle = tester.ensureSemantics();
      expect(_enabled(tester, 'Sleep'), isTrue);
      expect(_enabled(tester, 'Lyrics'), isTrue);
      expect(_enabled(tester, 'Translate lyrics…'), isTrue);
      expect(
        _spoken(tester, 'Translate lyrics…'),
        isNot(contains('Coming soon')),
      );
      expect(find.text('Visual effects'), findsNothing);
      expect(find.byType(ProBadge), findsNothing);
      handle.dispose();
      await _finish(tester);
    },
  );

  testWidgets('the sleep timer label ticks while the menu is open', (
    tester,
  ) async {
    final host = await _pump(tester);
    final handle = tester.ensureSemantics();
    _timer(host).set(runningMinutes());
    await tester.pump();
    expect(_spoken(tester, '23:41'), 'Sleep timer · 23:41 left');
    _timer(
      host,
    ).set(runningMinutes(remaining: const Duration(minutes: 23, seconds: 40)));
    await tester.pump();
    expect(_spoken(tester, '23:40'), 'Sleep timer · 23:40 left');
    _timer(host).set(const SleepTimerState.off());
    await tester.pump();
    expect(find.text('Sleep'), findsOneWidget);
    handle.dispose();
  });

  testWidgets(
    '1b: sleep timer opens stacked over menu (receding parent, 1 scrim), Back returns to menu, picking a preset starts once and closes both',
    (tester) async {
      final host = await _pump(tester);
      final sheets = find.byType(BottomSheet);
      final menuBefore = tester.getRect(sheets.first);

      await tester.tap(find.text('Sleep'));
      await tester.pumpAndSettle();
      expect(find.text('Turn off timer'), findsNothing);
      expect(find.text('Tap an item to start right away.'), findsOneWidget);
      expect(sheets, findsNWidgets(2));
      expect(
        tester.getRect(sheets.first).width,
        closeTo(menuBefore.width * KModal.sheetRecedeScale, 0.5),
      );
      final dimBarriers = tester
          .widgetList<ModalBarrier>(find.byType(ModalBarrier))
          .where((b) => (b.color?.a ?? 0) > 0.01)
          .toList();
      expect(dimBarriers, hasLength(1));
      expect(tester.takeException(), isNull);

      // Back returns to the menu (un-receding it).
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Tap an item to start right away.'), findsNothing);
      expect(sheets, findsOneWidget);
      expect(
        tester.getRect(sheets.first).width,
        closeTo(menuBefore.width, 0.5),
      );

      // Reopen Sleep timer and pick the first preset (15 min): timer starts
      // once and BOTH sheets close.
      await tester.tap(find.text('Sleep'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(KStartTile).first);
      await tester.pumpAndSettle();
      expect(_timer(host).calls, ['startMinutes:15']);
      expect(sheets, findsNothing);
      expect(find.byType(MenuHeaderView), findsNothing);
      expect(find.byType(MobileNowPlaying), findsOneWidget);
      await _finish(tester);
    },
  );

  testWidgets(
    '1b: Translate lyrics opens stacked over menu (receding parent, 1 scrim), Back returns to menu, track change closes both',
    (tester) async {
      final host = await _pump(tester);
      final sheets = find.byType(BottomSheet);
      final menuBefore = tester.getRect(sheets.first);

      await tester.tap(find.text('Translate lyrics…'));
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(2));
      expect(
        tester.getRect(sheets.first).width,
        closeTo(menuBefore.width * KModal.sheetRecedeScale, 0.5),
      );
      final dimBarriers = tester
          .widgetList<ModalBarrier>(find.byType(ModalBarrier))
          .where((b) => (b.color?.a ?? 0) > 0.01)
          .toList();
      expect(dimBarriers, hasLength(1));
      expect(tester.takeException(), isNull);

      // Back closes only the translate sheet and returns to the menu.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheets, findsOneWidget);
      expect(
        tester.getRect(sheets.first).width,
        closeTo(menuBefore.width, 0.5),
      );

      // Reopen Translate lyrics, then change track: BOTH close to Now Playing.
      await tester.tap(find.text('Translate lyrics…'));
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(2));
      await host.run(tester, host.h.c.next);
      await tester.pumpAndSettle();
      expect(sheets, findsNothing);
      expect(find.byType(MenuHeaderView), findsNothing);
      expect(find.byType(MobileNowPlaying), findsOneWidget);
      await _finish(tester);
    },
  );

  testWidgets('the lyrics tile reads the playing track at tap time', (
    tester,
  ) async {
    final host = await _pump(tester);
    await host.run(tester, host.h.c.next);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lyrics'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<LyricsForTrackBody>(find.byType(LyricsForTrackBody))
          .trackId,
      host.h.tracks[1],
    );
    await _finish(tester);
  });

  testWidgets('the lyrics tile opens "Lyrics for this song" stacked over the '
      'menu (which recedes) and closes both when the song changes', (
    tester,
  ) async {
    final host = await _pump(tester);
    final sheets = find.byType(BottomSheet);
    final menuBefore = tester.getRect(sheets.first);
    await tester.tap(find.text('Lyrics'));
    await tester.pumpAndSettle();
    expect(find.byType(LyricsForTrackBody), findsOneWidget);
    expect(sheets, findsNWidgets(2));
    expect(
      tester.getRect(sheets.first).width,
      closeTo(menuBefore.width * KModal.sheetRecedeScale, 0.5),
    );
    expect(tester.takeException(), isNull);
    // It follows the playing song: the next one closes the lyrics sheet AND
    // the menu for the previous song so the user returns to Now Playing.
    await host.run(tester, host.h.c.next);
    await tester.pumpAndSettle();
    expect(find.byType(LyricsForTrackBody), findsNothing);
    expect(sheets, findsNothing);
    expect(find.byType(MenuHeaderView), findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('the lyrics modal stays open until Back returns to the menu '
      'when the song does not change', (tester) async {
    await _pump(tester);
    final sheets = find.byType(BottomSheet);
    final menuBefore = tester.getRect(sheets.first);
    await tester.tap(find.text('Lyrics'));
    await tester.pumpAndSettle();
    expect(find.byType(LyricsForTrackBody), findsOneWidget);
    expect(sheets, findsNWidgets(2));
    expect(
      tester.getRect(sheets.first).width,
      closeTo(menuBefore.width * KModal.sheetRecedeScale, 0.5),
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(LyricsForTrackBody), findsNothing);
    expect(sheets, findsOneWidget);
    expect(tester.getRect(sheets.first).width, closeTo(menuBefore.width, 0.5));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(sheets, findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('a slow read: the short menu after one second, and a second '
      'tap in the wait never opens another', (tester) async {
    await _pump(tester, loadHangs: true, open: false);
    await tester.tap(byIconButton('More').first);
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tap(byIconButton('More').first);
    await tester.pump(const Duration(milliseconds: 100));
    await menuLoads(tester);
    _expectFactless(tester);
    // Closed before the second tap's own wait would end.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    await _finish(tester);
  });

  testWidgets('Go to album closes Now Playing and opens the album', (
    tester,
  ) async {
    final host = await _pump(tester);
    await tester.tap(find.text('Go to'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alb').last);
    await tester.pump();
    await settlePanel(tester);
    await tester.pump(const Duration(milliseconds: 600));
    expect(_location(host), LibraryLocations.album(AlbumKey('art one', 'alb')));
    expect(find.text('album page'), findsOneWidget);
    expect(find.byType(MobileNowPlaying, skipOffstage: false), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('an info link opened with › closes Now Playing too', (
    tester,
  ) async {
    final host = await _pump(tester);
    await tester.tap(
      find.descendant(of: find.byType(BottomSheet), matching: find.text('T0')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(link('Alb').first);
    await tester.pump();
    await settlePanel(tester);
    await tester.pump(const Duration(milliseconds: 600));
    expect(_location(host), LibraryLocations.album(AlbumKey('art one', 'alb')));
    expect(find.byType(MobileNowPlaying, skipOffstage: false), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Go to artist opens the artist page', (tester) async {
    final host = await _pump(tester);
    await tester.tap(find.text('Go to'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Art One').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      _location(host),
      LibraryLocations.artist(ArtistKey(groupKey('Art One'))),
    );
    await tester.pump(const Duration(seconds: 1));
    await _finish(tester);
  });

  testWidgets(
    'a song without album or artist omits missing destinations when folder exists',
    (tester) async {
      await _pump(tester, tagged: false);
      expect(find.text('Go to album'), findsNothing);
      expect(find.text('Go to artist'), findsNothing);
      expect(find.text('Go to folder'), findsOneWidget);
    },
  );

  testWidgets('a song that is not in the library: the rows that need none, '
      'with the live timer', (tester) async {
    final host = await _pump(tester, inLibrary: false);
    _expectFactless(tester);
    _timer(host).set(runningMinutes());
    await tester.pump();
    expect(find.text('Sleep timer · 23:41 left'), findsOneWidget);
    _timer(
      host,
    ).set(runningMinutes(remaining: const Duration(minutes: 23, seconds: 40)));
    await tester.pump();
    expect(find.text('Sleep timer · 23:40 left'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('nothing playing opens the same short menu', (tester) async {
    final host = await pumpWithPlayer(
      tester,
      const Text('home'),
      routes: _routes,
      play: false,
      overrides: [
        sleepTimerProvider.overrideWith(FakeSleepTimer.new),
        ...sleepEstimates(),
      ],
    );
    unawaited(openNowPlayingSongMenu(tester.element(find.text('home'))));
    await menuLoads(tester);
    _expectFactless(tester);
    expect(find.text('Hide lyrics'), findsNothing);
    expect(find.text('Lyrics in Now Playing…'), findsOneWidget);
    expect(host.container.read(nowPlayingProvider).value?.trackId, isNull);
    await _finish(tester);
  });

  testWidgets('a failed read opens the short menu, with Show lyrics while '
      'the block is hidden', (tester) async {
    await _pump(tester, loadFails: true, off: true, open: false);
    await tester.tap(find.text('Hide'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(byIconButton('More').first);
    await tester.pump(const Duration(seconds: 1));
    await menuLoads(tester);
    _expectFactless(tester);
    expect(find.text('Show lyrics'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('the menu keeps the song it opened for when the queue moves on', (
    tester,
  ) async {
    final host = await _pump(tester);
    await host.run(tester, host.h.c.next);
    await tester.pump(const Duration(milliseconds: 300));
    // Header and rows are still the first song's.
    expect(
      find.descendant(
        of: find.byType(MenuHeaderView),
        matching: find.text('Art One'),
      ),
      findsOneWidget,
    );
    expect(find.text('Art One · Alb'), findsNothing);
    expect(find.text('T0'), findsWidgets);
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: byIconButton('Add to favorites'),
      ),
    );
    await settleIo(tester);
    expect(host.container.read(isFavoriteProvider(host.h.tracks[0])), isTrue);
    expect(host.container.read(isFavoriteProvider(host.h.tracks[1])), isFalse);
  });

  testWidgets('the menu heart is the Now Playing heart (one value)', (
    tester,
  ) async {
    final host = await _pump(tester, open: false);
    final id = host.h.tracks.first;
    expect(host.container.read(isFavoriteProvider(id)), isFalse);
    await tester.tap(find.byType(FavoriteButton).first);
    await settleIo(tester);
    expect(host.container.read(isFavoriteProvider(id)), isTrue);
    await _openMenu(tester);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: byIconButton('Remove from favorites'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: byIconButton('Add to favorites'),
      ),
      findsNothing,
    );
  });

  group('returnFocus', () {
    Future<(UiHost, FocusNode)> pumpFocus(
      WidgetTester tester, {
      Size size = const Size(390, 1100),
    }) async {
      final node = FocusNode(debugLabel: 'more');
      addTearDown(node.dispose);
      final host = await pumpPlayerPanel(
        tester,
        shellBody: Focus(focusNode: node, child: const Text('home')),
        shellRoutes: _routes,
        size: size,
        play: false,
        overrides: [
          sleepTimerProvider.overrideWith(FakeSleepTimer.new),
          ...sleepEstimates(),
          ...translationOverrides(),
          songLyricsEntryProvider.overrideWithValue(const LyricsSongEntry()),
          trackLyricsProvider.overrideWith(
            (ref, id) => LyricsShown(syncedLyrics(2)),
          ),
        ],
      );
      await host.run(tester, () async {
        await host.h.db.customStatement(
          "UPDATE tracks SET album = 'Alb', artist = 'Art One', "
          "album_title_key = 'alb', album_artist_key = 'art one' "
          "WHERE title = 'T0'",
        );
        await host.h.play();
      });
      await tester.pump();
      await settleIo(tester);
      await openNowPlaying(tester);
      return (host, node);
    }

    testWidgets('a dismissed menu gives focus back to the ⋮ button', (
      tester,
    ) async {
      await _pump(tester, open: false);
      final node = Focus.of(
        tester.element(
          find.descendant(
            of: byIconButton('More').first,
            matching: find.byType(Icon),
          ),
        ),
      );
      unawaited(
        openNowPlayingSongMenu(
          tester.element(find.byType(MobileNowPlaying)),
          returnFocus: node,
        ),
      );
      await menuLoads(tester);
      expect(node.hasFocus, isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(node.hasPrimaryFocus, isTrue);
    });

    testWidgets('Go to album does not request focus on the button', (
      tester,
    ) async {
      final (_, node) = await pumpFocus(tester);
      var closed = 0;
      unawaited(
        openNowPlayingSongMenu(
          tester.element(find.text('home', skipOffstage: false)),
          returnFocus: node,
          closeNowPlaying: () => closed++,
        ),
      );
      await menuLoads(tester);
      await tester.tap(find.text('Go to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alb').last);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(closed, 1);
      expect(node.hasFocus, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'M4 desktop: opening Settings from Translate over Now Playing ⋮ menu closes Translate, menu, and Now Playing without returning focus to ⋮',
      (tester) async {
        final (host, node) = await pumpFocus(
          tester,
          size: const Size(1400, 900),
        );
        var closed = 0;
        unawaited(
          openNowPlayingSongMenu(
            tester.element(find.text('home', skipOffstage: false)),
            returnFocus: node,
            closeNowPlaying: () => closed++,
          ),
        );
        await menuLoads(tester);

        await tester.tap(find.text('Translate lyrics…'));
        await tester.pumpAndSettle();
        expect(find.text('Translate lyrics'), findsOneWidget);

        await tester.tap(find.byIcon(KIcons.settings));
        await tester.pumpAndSettle();

        expect(find.text('Translate lyrics'), findsNothing);
        expect(find.text('Sleep'), findsNothing);
        expect(find.text('lyrics settings page'), findsOneWidget);
        expect(
          host.router!.routerDelegate.currentConfiguration.uri.toString(),
          lyricsTranslationSettingsLocation,
        );
        expect(closed, 1);
        expect(node.hasFocus, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  });
  group('from the format line', () {
    Future<UiHost> pumpWithFormat(WidgetTester tester) async {
      final host = await _pump(tester, open: false);
      await host.run(
        tester,
        () async => host.h.db.customUpdate(
          "UPDATE tracks SET codec = 'FLAC', sample_rate = 44100, "
          "bitrate = 900 WHERE title = 'T0'",
          updates: {host.h.db.tracks},
        ),
      );
      await settleIo(tester);
      return host;
    }

    Future<void> openInfo(WidgetTester tester, UiHost host) async {
      final at = tester.getCenter(
        find.descendant(
          of: find.byType(KTimeRow),
          matching: find.textContaining('FLAC'),
        ),
      );
      await tester.runAsync(() async {
        await tester.tapAt(at);
        await host.h.settle();
      });
      await tester.pump(const Duration(milliseconds: 400));
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SongInfoView), findsOneWidget);
    }

    void expectOnAlbumPage(UiHost host) {
      expect(
        _location(host),
        LibraryLocations.album(AlbumKey('art one', 'alb')),
      );
      expect(find.byType(SongInfoView), findsNothing);
      expect(find.byType(MobileNowPlaying), findsNothing);
      expect(find.text('album page'), findsOneWidget);
    }

    Future<void> backToHome(WidgetTester tester, UiHost host) async {
      expect(host.router!.canPop(), isTrue);
      host.router!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('home'), findsOneWidget);
      expect(host.router!.canPop(), isFalse);
    }

    testWidgets('an album link in the info closes both, one Back goes home', (
      tester,
    ) async {
      final host = await pumpWithFormat(tester);
      await openInfo(tester, host);
      // The page stands at Audio: the album link is above the fold.
      await tester.ensureVisible(link('Alb').first);
      await tester.pump();
      await tester.tap(link('Alb').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      // The link's destination is read from the database first.
      await settleIo(tester);
      await tester.pump(const Duration(seconds: 1));
      expectOnAlbumPage(host);
      await backToHome(tester, host);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('Go to album in the info menu closes both too', (tester) async {
      final host = await pumpWithFormat(tester);
      await openInfo(tester, host);
      await tester.tap(
        find.descendant(
          of: find.byType(KOverlayPageScope),
          matching: byIconButton('More options'),
        ),
      );
      await menuLoads(tester, until: find.text('Go to'));
      await tester.tap(find.text('Go to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alb').last);
      await tester.pump();
      await settlePanel(tester);
      await tester.pump(const Duration(milliseconds: 600));
      expectOnAlbumPage(host);
      await backToHome(tester, host);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets(
      'widening with the info open keeps info usable and nothing blank',
      (tester) async {
        final host = await pumpWithFormat(tester);
        await openInfo(tester, host);
        tester.view.physicalSize = const Size(1300, 900);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await settleIo(tester);
        expect(find.byType(SongInfoView), findsOneWidget);
        // This host is the mobile shell only: the desktop overlay after
        // widening is asserted in mobile_player_panel_links_test.
        expect(find.text('home', skipOffstage: false), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 1));
      },
    );

    testWidgets(
      'an emptied queue with the info open closes the panel and keeps info usable',
      (tester) async {
        final host = await pumpWithFormat(tester);
        await openInfo(tester, host);
        await host.run(tester, host.h.c.clearQueue);
        await settleIo(tester);
        await settlePanel(tester);
        expect(find.byType(SongInfoView), findsOneWidget);
        expect(find.byType(MobileNowPlaying), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 1));
      },
    );

    testWidgets('widening while the panel is on its way out keeps the app', (
      tester,
    ) async {
      await pumpWithFormat(tester);
      panelState(tester).goTo(0);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      tester.view.physicalSize = const Size(1300, 900);
      await tester.pump();
      await settlePanel(tester);
      expect(find.byType(MobileNowPlaying), findsNothing);
      expect(find.text('home'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('Ask AI in the mobile menu', () {
    for (final (name, kind, inLibrary) in <(String, Override?, bool)>[
      ('a library song', null, true),
      ('a plugin song', _infoAs(remote: _plugin), true),
      ('a cloud song', _infoAs(cloudSourceUid: 'cloud-1'), true),
      ('a song that is gone', null, false),
    ]) {
      testWidgets('$name has one row, about what is playing', (tester) async {
        final ask = _Ask();
        await _pump(
          tester,
          inLibrary: inLibrary,
          extra: [askAiEntryProvider.overrideWithValue(ask), ?kind],
        );
        // A plugin or cloud song outside the library keeps its full menu.
        if (inLibrary) {
          expect(find.byType(MenuHeaderView), findsOneWidget);
          expect(find.text('Playlist'), findsOneWidget);
        }
        expect(find.text('Ask AI'), findsOneWidget);
        expect(find.text('Ask AI about this song'), findsNothing);
        expect(
          _y(tester, 'Ask AI'),
          inLibrary
              ? lessThan(_y(tester, 'Sleep'))
              : greaterThan(_y(tester, 'Sleep timer')),
        );
        await tester.tap(find.text('Ask AI'));
        await tester.pumpAndSettle();
        expect(ask.targets.single, isA<AskAiNowPlaying>());
        expect(find.byType(BottomSheet), findsNothing);
        await _finish(tester);
      });
    }

    testWidgets('desktop keeps the song menu\'s own row only', (tester) async {
      final host = await pumpDesktopShell(
        tester,
        overrides: [askAiEntryProvider.overrideWithValue(_Ask())],
      );
      host.container.read(nowPlayingPanelProvider.notifier).open();
      await tester.pump();
      await settleSlide(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(DesktopNowPlayingHeader),
          matching: find.byIcon(KIcons.moreVert),
        ),
      );
      await menuLoads(tester);
      expect(find.text('Ask AI'), findsNothing);
      expect(find.text('Ask AI about this song'), findsOneWidget);
      expect(find.text('Hide lyrics'), findsNothing);
      expect(find.text('Lyrics in Now Playing…'), findsNothing);
    });
  });

  group('the song is known but its menu cannot load', () {
    final failing = favoriteTrackIdsProvider.overrideWith(
      (ref) => Stream.error(StateError('read failed')),
    );
    final hanging = favoriteTrackIdsProvider.overrideWith(
      (ref) => StreamController<Set<TrackId>>().stream,
    );

    testWidgets('a failing link read opens the short menu', (tester) async {
      final host = await _pump(tester, open: false);
      await host.run(
        tester,
        () => host.h.db.customStatement('DROP TABLE source_mounts'),
      );
      await tester.tap(byIconButton('More').first);
      await settleIo(tester);
      await tester.pump(const Duration(seconds: 1));
      await menuLoads(tester);
      _expectFactless(tester);
      await tester.pump(menuLoadLimit);
      await _finish(tester);
    });

    testWidgets('a hanging read: the short menu after one second, and one '
        'menu only', (tester) async {
      await _pump(tester, extra: [hanging], open: false);
      await tester.tap(byIconButton('More').first);
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.byType(BottomSheet), findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
      await menuLoads(tester);
      _expectFactless(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      // The abandoned load still holds its own longer limits.
      await tester.pump(menuLoadLimit);
      await _finish(tester);
    });

    testWidgets('a row just removed opens the short menu', (tester) async {
      final host = await _pump(tester, open: false);
      await host.run(
        tester,
        () => host.h.db.customStatement('UPDATE tracks SET dup_hidden = 1'),
      );
      await _openMenu(tester);
      _expectFactless(tester);
      await _finish(tester);
    });

    testWidgets('desktop opens it too', (tester) async {
      final host = await pumpDesktopShell(tester, overrides: [failing]);
      host.container.read(nowPlayingPanelProvider.notifier).open();
      await tester.pump();
      await settleSlide(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(DesktopNowPlayingHeader),
          matching: find.byIcon(KIcons.moreVert),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await menuLoads(tester);
      expect(find.text('Sleep timer'), findsOneWidget);
      expect(find.byType(MenuHeaderView), findsNothing);
      expect(find.text('Playlist'), findsNothing);
      expect(find.text('Could not open the menu'), findsNothing);
    });
  });

  group('a short menu gives up the load behind it', () {
    testWidgets('a lyrics label arriving later starts no watch, menu open or '
        'closed', (tester) async {
      for (final closeFirst in [false, true]) {
        final entry = _SlowEntry();
        await _pump(tester, lyrics: entry, open: false);
        await tester.tap(byIconButton('More').first);
        await settleIo(tester);
        await tester.pump(const Duration(seconds: 1));
        await menuLoads(tester);
        _expectFactless(tester);
        if (closeFirst) {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        entry.gate.complete('Lyrics');
        await settleIo(tester);
        expect(entry.watches, 0, reason: 'closed first: $closeFirst');
        expect(tester.takeException(), isNull);
        await tester.pump(menuLoadLimit);
        await _finish(tester);
      }
    });

    testWidgets('a watch already running stops with the fallback', (
      tester,
    ) async {
      final entry = _SlowEntry();
      await _pump(
        tester,
        lyrics: entry,
        open: false,
        extra: [
          _infoAs(remote: _plugin),
          onlineSongEntryProvider.overrideWithValue(_StuckLinks()),
        ],
      );
      await tester.tap(byIconButton('More').first);
      await settleIo(tester);
      // Late enough that the links read after it cannot end in time.
      await tester.pump(const Duration(milliseconds: 800));
      entry.gate.complete('Lyrics');
      await settleIo(tester);
      expect(entry.watches, 1);
      await tester.pump(const Duration(milliseconds: 200));
      await menuLoads(tester);
      _expectFactless(tester);
      expect(entry.stops, 1);
      await tester.pump(menuLoadLimit);
      await _finish(tester);
    });
  });

  group('collapsing the player before the menu is ready opens none', () {
    final slowFavorites = favoriteTrackIdsProvider.overrideWith(
      (ref) => StreamController<Set<TrackId>>().stream,
    );
    for (final (name, infoHangs) in [
      ('while the song info is read', true),
      ('while the menu data is read', false),
    ]) {
      testWidgets(name, (tester) async {
        await _pump(
          tester,
          loadHangs: infoHangs,
          extra: [if (!infoHangs) slowFavorites],
          open: false,
        );
        await tester.tap(byIconButton('More').first);
        await settleIo(tester);
        panelState(tester).goTo(0);
        await settlePanel(tester);
        await tester.pump(const Duration(seconds: 1));
        await settleIo(tester);
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        await tester.pump(menuLoadLimit);
        await _finish(tester);
      });
    }

    testWidgets('while the panel goes down and the song turns out gone', (
      tester,
    ) async {
      final reads = StreamController<TrackInfo?>();
      await _pump(
        tester,
        extra: [trackInfoProvider.overrideWith((ref, id) => reads.stream)],
        open: false,
      );
      await tester.tap(byIconButton('More').first);
      await tester.pump();
      panelState(tester).goTo(0);
      await tester.pump();
      reads.add(null);
      await settleIo(tester);
      await settlePanel(tester);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      await _finish(tester);
    });

    testWidgets('while the panel is still on its way down', (tester) async {
      final entry = _SlowEntry();
      await _pump(tester, lyrics: entry, open: false);
      await tester.tap(byIconButton('More').first);
      await settleIo(tester);
      panelState(tester).goTo(0);
      await tester.pump();
      entry.gate.complete('Lyrics');
      await settleIo(tester);
      await settlePanel(tester);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      await _finish(tester);
    });
  });

  group('slow optional reads leave the full menu', () {
    final stuckFolders = musicFoldersProvider.overrideWith(
      (ref) => StreamController<List<MusicFolder>>().stream,
    );

    testWidgets('music folders', (tester) async {
      await _pump(tester, extra: [stuckFolders], open: false);
      await tester.tap(byIconButton('More').first);
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 400));
      await menuLoads(tester);
      expect(find.byType(MenuHeaderView), findsOneWidget);
      expect(find.text('Playlist'), findsOneWidget);
      await tester.pump(menuLoadLimit);
      await _finish(tester);
    });

    testWidgets('music folders and plugin facts together', (tester) async {
      await _pump(
        tester,
        open: false,
        extra: [
          stuckFolders,
          _infoAs(remote: _plugin),
          onlineSongEntryProvider.overrideWithValue(_StuckLinks()),
        ],
      );
      await tester.tap(byIconButton('More').first);
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 400));
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 400));
      await menuLoads(tester);
      expect(find.byType(MenuHeaderView), findsOneWidget);
      expect(find.text('Playlist'), findsOneWidget);
      await tester.pump(menuLoadLimit);
      await _finish(tester);
    });
  });

  testWidgets('timer tile follows all modes and releases the queue listener', (
    tester,
  ) async {
    QueueEndShort? count;
    var listening = false;
    final timer = _ObservedTimer();
    final host = await _pump(
      tester,
      timer: () => timer,
      extra: [
        queueEndShortProvider.overrideWith((ref) {
          listening = true;
          ref.onCancel(() => listening = false);
          return count;
        }),
      ],
    );
    final bar = find.byType(KMenuActionBar);
    Finder tile(String label) =>
        find.descendant(of: bar, matching: find.text(label));
    final width = tester
        .getSize(
          find
              .ancestor(of: tile('Sleep'), matching: find.byType(Material))
              .first,
        )
        .width;
    void check(String label, String tooltip) {
      final text = tile(label);
      expect(tester.getSemantics(text).label, tooltip);
      expect(
        find.ancestor(
          of: text,
          matching: find.byWidgetPredicate(
            (widget) => widget is Tooltip && widget.message == tooltip,
          ),
        ),
        findsOneWidget,
      );
      final surface = find
          .ancestor(of: text, matching: find.byType(Material))
          .first;
      expect(tester.getSize(surface).width, width);
      final icon = tester.widget<Icon>(
        find.descendant(of: surface, matching: find.byType(Icon)),
      );
      expect(icon.color, Theme.of(tester.element(text)).colorScheme.primary);
    }

    for (final (state, label, tooltip) in [
      (runningMinutes(), '23:41', 'Sleep timer · 23:41 left'),
      (
        runningMinutes(remaining: const Duration(hours: 12)),
        '12:00:00',
        'Sleep timer · 12:00:00 left',
      ),
      (runningTracks(), '3 tracks', 'Sleep timer · 3 tracks left'),
      (
        runningEndOf(SleepTimerMode.endOfTrack),
        'Sleep',
        'Sleep timer · end of this track',
      ),
      (
        runningEndOf(SleepTimerMode.endOfAlbum),
        'Sleep',
        'Sleep timer · end of this album',
      ),
      (
        runningEndOf(SleepTimerMode.endOfQueue),
        'Sleep',
        'Sleep timer · end of the queue',
      ),
    ]) {
      _timer(host).set(state);
      await tester.pump();
      check(label, tooltip);
    }
    for (final left in [7, 6, null]) {
      count = (left: left, total: 7);
      host.container.invalidate(queueEndShortProvider);
      await tester.pumpAndSettle();
      check(
        left == null ? 'Sleep' : '$left tracks',
        left == null
            ? 'Sleep timer · end of the queue'
            : 'Sleep timer · end of the queue, $left tracks left',
      );
    }
    expect(listening, isTrue);
    expect(timer.listening, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(listening, isFalse);
    expect(timer.listening, isFalse);
    await _finish(tester);
  });

  testWidgets('a ⋮ with a 48 target beside the heart opens the same menu', (
    tester,
  ) async {
    await _pump(tester, open: false);
    final more = find.descendant(
      of: find.byType(NowPlayingTitleRow),
      matching: byIconButton('More'),
    );
    final heart = tester.getRect(find.byType(FavoriteButton));
    final target = tester.getRect(more);
    expect(target.size, const Size(48, 48));
    expect(target.left, greaterThanOrEqualTo(heart.right));
    expect(target.center.dy, closeTo(heart.center.dy, 0.5));
    final icon = tester.widget<Icon>(
      find.descendant(of: more, matching: find.byType(Icon)),
    );
    expect(icon.size, KIconSize.lg);
    await tester.tap(more);
    await menuLoads(tester);
    expect(find.text('Lyrics'), findsOneWidget);
    await _finish(tester);
  });
}
