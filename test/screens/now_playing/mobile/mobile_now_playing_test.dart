import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/lyrics_hidden_provider.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:hilody/src/media/domain/cover_colors.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/playback_settings_providers.dart';
import 'package:hilody/src/playback/state/playing_cover_colors.dart';
import 'package:hilody/src/playback/state/sleep_timer_provider.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/playback/ui/flight_source.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:hilody/src/playback/ui/playback_time_label.dart';
import 'package:hilody/src/playback/ui/sound/now_playing_sound_bar.dart';
import 'package:hilody/src/playback/ui/transport_buttons.dart';
import 'package:hilody/src/screens/now_playing/ui/favorite_button.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swiper.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_title_row.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_controls.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody/src/screens/settings/state/app_color_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/k_marquee_text_loop.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../playback/ui/sleep_timer/sleep_timer_modal_host.dart';
import '../../../support/async_settle.dart';
import '../../../support/app_color_tint.dart';
import '../support/lyrics_block.dart';
import '../support/song_with_lyrics.dart';
import '../../../library/ui/menus/menu_fakes.dart' show FakeFileManager;
import '../../../support/icon_button_finders.dart';

/// A window where the lyric line shows under the cover, and one so low that
/// the lyrics card shows under the buttons.
const _modes = [('line', Size(390, 844)), ('card', Size(360, 584))];

/// The smallest cover, with the deck scrolled: a page with something to
/// scroll.
const _lowWindow = Size(360, 470);

final _routes = <RouteBase>[
  GoRoute(
    path: '/library/albums/:key',
    builder: (context, state) =>
        Center(child: Text('album:${state.pathParameters['key']}')),
  ),
];

/// A host whose home page is a stand-in, with Now Playing opened in the panel.
Future<UiHost> _open(
  WidgetTester tester, {
  Size? size,
  double textScale = 1,
  List<Override> overrides = const [],
  bool settle = true,
}) async {
  final host = await pumpPlayerPanel(
    tester,
    shellBody: const Center(child: Text('home page')),
    overrides: overrides,
    shellRoutes: _routes,
    size: size ?? const Size(390, 844),
    textScale: textScale,
  );
  if (!settle) {
    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    return host;
  }
  await openNowPlaying(tester);
  return host;
}

/// The scrolling loop of the Now Playing line showing [text] (none when the
/// text fits).
Finder _labelOf(String text) =>
    find.byWidgetPredicate((w) => w is KMarqueeText && w.text == text);

/// The smallest side the cover takes; under it the page scrolls.
const double _smallestCover = NowPlayingCoverBox.minSide;

Finder _loopOf(String text) =>
    find.descendant(of: _labelOf(text), matching: find.byType(KMarqueeLoop));

bool _loopActive(WidgetTester tester, String text) =>
    tester.widget<KMarqueeLoop>(_loopOf(text)).active;

/// Loads a 240 s duration for the playing entry, so the seek bar seeks.
Future<void> _loadDuration(WidgetTester tester, UiHost host) async {
  await host.run(
    tester,
    () async => host.h.engine.emit(
      EngineLoaded(host.h.loadedToken, const Duration(seconds: 240)),
    ),
  );
  await settleIo(tester);
}

/// The elapsed time label of the page.
String _elapsed(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: find.byWidgetPredicate((w) => w is PlaybackTimeLabel && !w.total),
        matching: find.byType(Text),
      ),
    )
    .data!;

Iterable<String> _seeks(UiHost host) =>
    host.h.engine.commands.where((c) => c.startsWith('seek:'));

/// Lets go in the real zone, so a seek reaches the engine before checking.
/// Real time runs once more after the frames, so what the release started in
/// the real zone finishes before the test ends.
Future<void> _release(WidgetTester tester, UiHost host, TestGesture g) async {
  await tester.runAsync(() async {
    await g.up();
    await host.h.settle();
  });
  await tester.pumpAndSettle();
  await settleIo(tester);
}

/// What the page shows for the playing track, whatever its id. [shape]
/// can change mid-test; invalidate [trackInfoProvider] to show the new one.
/// A null result is a track without info (its row is gone). [stream], when
/// set, replaces the shape (a read still loading, or one that failed).
class _SwitchableInfo {
  TrackInfo? Function(TrackInfo base) shape = _full;
  Stream<TrackInfo?> Function()? stream;

  Override get override => trackInfoProvider.overrideWith(
    (ref, id) =>
        stream?.call() ??
        Stream.value(
          shape(
            TrackInfo(
              id: id,
              title: 'Song',
              status: TrackAvailability.present,
              relPath: 'song.flac',
            ),
          ),
        ),
  );
}

final _longTitle = '${'A very long song title ' * 4}end';
final _longArtist = '${'Artist ' * 20}end';

/// A full tag set with a 200-character album.
TrackInfo _full(TrackInfo b) => TrackInfo(
  id: b.id,
  title: _longTitle,
  status: b.status,
  relPath: b.relPath,
  artist: _longArtist,
  album: 'A' * 200,
  format: 'FLAC',
  sampleRate: 44100,
  bitrate: 900,
  playCount: 12,
);

/// Info without artist, album or format.
TrackInfo _bare(TrackInfo b) => b;

/// Only an artist.
TrackInfo _artistOnly(TrackInfo b) => TrackInfo(
  id: b.id,
  title: b.title,
  status: b.status,
  relPath: b.relPath,
  artist: 'Art',
);

/// Only an album.
TrackInfo _albumOnly(TrackInfo b) => TrackInfo(
  id: b.id,
  title: b.title,
  status: b.status,
  relPath: b.relPath,
  album: 'Alb',
);

String _location(UiHost host) =>
    host.router!.routerDelegate.currentConfiguration.last.matchedLocation;

/// [text] in the title row: the deck may name the same song.
Finder _inTitleRow(String text) => find.descendant(
  of: find.byType(NowPlayingTitleRow),
  matching: find.text(text),
);

/// 24 from both sides like the title, at most 640 wide and centred.
void _expectDeckInColumn(WidgetTester tester, double width) {
  // The card itself: the widget around it takes the width it is given.
  final deck = tester.getRect(
    find
        .descendant(of: find.byType(KBottomDeck), matching: find.byType(Column))
        .first,
  );
  final side = math.max(KSpace.x6, (width - KLayout.sheet) / 2);
  expect(deck.left, side);
  expect(deck.right, width - side);
}

Offset _coverCentre(WidgetTester tester) =>
    tester.getCenter(find.byType(NowPlayingCover));

void main() {
  final plain = trackLyricsProvider.overrideWith(
    (ref, id) => const LyricsShown(
      Lyrics(
        lines: [LyricLine(Duration.zero, 'Words')],
        synced: false,
        origin: LyricsOrigin.tag,
      ),
    ),
  );

  testWidgets(
    'Hide collapses the line and Show again restores the lyrics screen entry',
    (tester) async {
      await _open(tester, size: const Size(390, 844), overrides: [plain]);
      final cover = find.byType(NowPlayingCoverBox);
      final before = tester.getSize(cover);
      final next = find.byType(NextButton);
      final y = tester.getCenter(next).dy;
      await tester.tap(find.text('Hide'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(lyricsBlock(), findsNothing);
      expect(tester.getSize(cover), before);
      expect(tester.getCenter(next).dy, y - 96);
      await tester.tap(find.text('Show again'));
      await tester.pump();
      expect(lyricsBlock(), findsOneWidget);
      expect(tester.getCenter(next).dy, y);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tapAt(tester.getCenter(find.text('Show all')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LyricsScreen), findsOneWidget);
    },
  );

  testWidgets(
    'Hide without a queue entry leaves lyrics visible and shows no notice',
    (tester) async {
      final host = await _open(
        tester,
        overrides: [
          playingLyricsProvider.overrideWithValue(
            const PlayingLyrics(trackId: TrackId(1), lyrics: LyricsOff(null)),
          ),
        ],
      );
      await tester.tap(find.text('Hide'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(host.container.read(lyricsHiddenProvider), isNull);
      expect(find.text('Hide'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    },
  );

  for (final hold in [true, false]) {
    testWidgets(
      'reopening waits for the ${hold ? "pointer release" : "Next double tap window"}',
      (tester) async {
        final host = await _open(tester, overrides: [plain]);
        await tester.tap(find.text('Hide'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final next = find.byType(NextButton);
        final y = tester.getCenter(next).dy;
        final finger = hold
            ? await tester.startGesture(const Offset(10, 300))
            : null;
        final before = host.container.read(playingLyricsProvider).entryId;
        expect(before, isNotNull);
        // Queue writes need real I/O, but pump must control the double-tap
        // window so we can check the last millisecond before it expires.
        final clock = Zone.current;
        await host.run(
          tester,
          () => runZoned(
            () => tester.tap(byIconButton('Next')),
            zoneSpecification: ZoneSpecification(
              createTimer: (self, parent, zone, duration, callback) =>
                  duration == kDoubleTapTimeout
                  ? clock.createTimer(duration, callback)
                  : parent.createTimer(zone, duration, callback),
            ),
          ),
        );
        await pumpUntil(tester, () {
          final current = host.container.read(playingLyricsProvider).entryId;
          return current != null && current != before;
        }, what: 'Next loads a different queue entry');
        await settleIo(tester);
        await tester.pump(
          hold
              ? kDoubleTapTimeout
              : kDoubleTapTimeout - const Duration(milliseconds: 1),
        );
        expect(lyricsBlock(), findsNothing);
        expect(tester.getCenter(next).dy, y);
        await finger?.cancel();
        await tester.pump(const Duration(milliseconds: 1));
        expect(lyricsBlock(), findsOneWidget);
        expect(tester.getCenter(next).dy, y + 96);
      },
    );
  }

  testWidgets('the tint takes the playing cover palette', (tester) async {
    await _open(
      tester,
      overrides: [
        playingCoverColorsProvider.overrideWithValue(
          const PlayingCoverColorsFound(
            CoverColors(seed: 1, palette: [0xFFFF0000, 0xFF0000FF]),
          ),
        ),
      ],
    );
    final tint = tester.widget<CoverTintBackground>(
      find.byType(CoverTintBackground),
    );
    expect(tint.palette, const [Color(0xFFFF0000), Color(0xFF0000FF)]);
    expect(tint.loading, isFalse);
  });

  for (final kind in [AppColorKind.wallpaper, AppColorKind.custom]) {
    testWidgets('the tint takes the app colours on ${kind.name}', (
      tester,
    ) async {
      await _open(tester, overrides: appColorWithoutCover(kind));
      expectAppColorTint(tester, find.byType(CoverTintBackground));
    });
  }

  testWidgets('a pending cover leaves the tint loading, not faded out', (
    tester,
  ) async {
    await _open(
      tester,
      overrides: [
        playingCoverColorsProvider.overrideWithValue(
          const PlayingCoverColorsPending(),
        ),
      ],
    );
    final tint = tester.widget<CoverTintBackground>(
      find.byType(CoverTintBackground),
    );
    expect(tint.palette, isNull);
    expect(tint.loading, isTrue);
  });

  for (final (size, scale) in [
    (const Size(360, 640), 1.0),
    (const Size(360, 640), 1.3),
    (const Size(320, 568), 1.3),
    (const Size(360, 584), 1.3),
    (const Size(360, 640), 1.5),
  ]) {
    testWidgets('lays out without overflow at $size, text ×$scale', (
      tester,
    ) async {
      await _open(tester, size: size, textScale: scale);
      expect(tester.takeException(), isNull);
      // A page that scrolls reaches its end without an error either. On one
      // that fits, the same drag would open the queue.
      final page = tester.state<ScrollableState>(find.byType(Scrollable).first);
      if (page.position.maxScrollExtent > 0) {
        await tester.drag(
          find.byType(Scrollable).first,
          const Offset(0, -2000),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('opens at the top of the page', (tester) async {
    await _open(tester);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    expect(scroll.position.pixels, 0);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
  });

  group('seek bar on the page', () {
    double scrolled(WidgetTester tester) => tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;

    testWidgets('drag right then up 60: no seek, the page stays put', (
      tester,
    ) async {
      final host = await _open(tester);
      await _loadDuration(tester, host);
      final bar = tester.getRect(
        find.descendant(
          of: find.byType(KWaveformSeekBar),
          matching: find.byType(KSeekGestureArea),
        ),
      );
      final g = await tester.startGesture(Offset(bar.left + 40, bar.center.dy));
      await g.moveBy(const Offset(80, 0));
      await tester.pump();
      await g.moveBy(const Offset(0, -30));
      await g.moveBy(const Offset(0, -30));
      await tester.pump();
      expect(find.text('Release to cancel'), findsOneWidget);
      expect(scrolled(tester), 0);
      await _release(tester, host, g);
      expect(_seeks(host), isEmpty);
      expect(scrolled(tester), 0);
      expect(find.byType(MobileNowPlaying), findsOneWidget);
      expect(panelState(tester).stage, 1);

      // The same drag without going up seeks once.
      final again = await tester.startGesture(
        Offset(bar.left + 40, bar.center.dy),
      );
      await again.moveBy(const Offset(80, 0));
      await tester.pump();
      await _release(tester, host, again);
      expect(_seeks(host), hasLength(1));
    });

    for (final size in [_lowWindow, const Size(360, 460)]) {
      testWidgets(
        'a hold then straight up scrolls the page, no seek at $size',
        (tester) async {
          final host = await _open(tester, size: size);
          await _loadDuration(tester, host);
          // Without room to scroll there is no vertical ancestor and the bar's
          // own drag would take the move.
          final page = tester.state<ScrollableState>(
            find.byType(Scrollable).first,
          );
          expect(page.position.maxScrollExtent, greaterThan(0));
          final bar = tester.getRect(
            find.descendant(
              of: find.byType(KWaveformSeekBar),
              matching: find.byType(KSeekGestureArea),
            ),
          );
          final g = await tester.startGesture(bar.center);
          await tester.pump(const Duration(milliseconds: 200));
          // The middle of a 240 s bar, as the elapsed time (and in the bubble).
          expect(_elapsed(tester), '2:00');
          await g.moveBy(const Offset(0, -30));
          await g.moveBy(const Offset(0, -30));
          await tester.pump();
          // The page has little to scroll at this size; any scroll shows that
          // the drag went to it.
          expect(scrolled(tester), greaterThan(0));
          expect(find.text('2:00'), findsNothing);
          expect(_elapsed(tester), '0:00');
          expect(find.text('Release to cancel'), findsNothing);
          await _release(tester, host, g);
          expect(_seeks(host), isEmpty);
          expect(find.byType(MobileNowPlaying), findsOneWidget);
        },
      );
    }
  });

  testWidgets('no album line under the title', (tester) async {
    final host = await _open(tester);
    await host.run(tester, () async {
      await host.h.db.customUpdate(
        "UPDATE tracks SET album = 'HeaderAlb' WHERE title = 'T0'",
        updates: {host.h.db.tracks},
      );
    });
    await settleIo(tester);
    expect(
      find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.text('HeaderAlb'),
      ),
      findsNothing,
    );
  });

  // Only a low page has something to scroll.
  for (final (mode, size) in const [
    ('card', _lowWindow),
    ('low card', Size(640, 400)),
  ]) {
    testWidgets(
      'the cover scrolls with the $mode and a drag from a scrolled page goes '
      'on into the panel at the top',
      (tester) async {
        await pumpPlayerPanel(tester, size: size);
        await openNowPlaying(tester);
        final handle = find.byType(NowPlayingCover);
        final page = Scrollable.of(tester.element(handle)).position;
        final start = tester.getRect(handle);
        final cover = tester.getRect(find.byType(NowPlayingCoverBox));
        expect(page.pixels, 0);
        page.jumpTo(20);
        await tester.pump();
        expect(tester.getRect(handle), start.translate(0, -20));
        expect(
          tester.getRect(find.byType(NowPlayingCoverBox)),
          cover.translate(0, -20),
        );

        await tester.dragFrom(_coverCentre(tester), const Offset(0, -80));
        await tester.pumpAndSettle();
        expect(page.pixels, greaterThan(20));
        expect(
          tester.getRect(handle).top,
          closeTo(start.top - page.pixels, 1e-4),
        );
        page.jumpTo(20);
        await tester.pump();

        // Finger down 20 + commitDistance - 1: scrolls to top, pulls short of
        // commitDistance, returns to open with pixels at 0.
        final shortDrag = await tester.startGesture(_coverCentre(tester));
        final shortTotal = 20 + KPanelFeel.commitDistance - 1;
        for (var i = 1; i <= 6; i++) {
          await shortDrag.moveBy(
            Offset(0, shortTotal / 6),
            timeStamp: Duration(milliseconds: i * 100),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        await shortDrag.up(timeStamp: const Duration(milliseconds: 650));
        await settlePanel(tester);
        expect(find.byType(MobileNowPlaying), findsOneWidget);
        expect(page.pixels, 0);

        // Finger down 20 + commitDistance + 1 from offset 20: closes the panel.
        page.jumpTo(20);
        await tester.pump();
        final closeDrag = await tester.startGesture(_coverCentre(tester));
        final closeTotal = 20 + KPanelFeel.commitDistance + 1;
        for (var i = 1; i <= 6; i++) {
          await closeDrag.moveBy(
            Offset(0, closeTotal / 6),
            timeStamp: Duration(milliseconds: i * 100),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        await closeDrag.up(timeStamp: const Duration(milliseconds: 650));
        await settlePanel(tester);
        expect(find.byType(MobileNowPlaying), findsNothing);
      },
      // A phone this low shows the sideways page.
      variant: size.width > size.height
          ? TargetPlatformVariant.only(TargetPlatform.linux)
          : const DefaultTestVariant(),
    );
  }

  testWidgets('at the top a swipe up on the cover scrolls the page', (
    tester,
  ) async {
    await pumpPlayerPanel(tester, size: _lowWindow);
    await openNowPlaying(tester);
    final page = Scrollable.of(tester.element(find.byType(NowPlayingCover)))
        .position;
    expect(page.pixels, 0);
    expect(page.maxScrollExtent, greaterThan(0));

    await tester.dragFrom(_coverCentre(tester), const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(page.pixels, greaterThan(0));
    expect(panelState(tester).stage, 1);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
  });

  testWidgets('a screen reader collapses the page from the cover', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final host = await _open(tester);
    final node = tester.getSemantics(find.bySemanticsLabel('Minimise'));
    expect(node, isSemantics(isButton: true, hasTapAction: true));
    tester.semantics.tap(find.semantics.byLabel('Minimise'));
    await tester.pump();
    await settlePanel(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(_location(host), '/shell');
    await tester.pump(const Duration(seconds: 1));
    semantics.dispose();
  });

  // Where the page fits, the scroll view hands the drag over by itself; where
  // it scrolls, only the cover's own pull does.
  for (final (size, scrolls) in [
    (const Size(390, 844), false),
    (_lowWindow, true),
  ]) {
    testWidgets('a mouse pull from the cover closes the page at $size', (
      tester,
    ) async {
      await pumpPlayerPanel(tester, size: size);
      await openNowPlaying(tester);
      final page = Scrollable.of(tester.element(find.byType(NowPlayingCover)))
          .position;
      expect(page.maxScrollExtent, scrolls ? greaterThan(0) : 0);
      final g = await tester.startGesture(
        _coverCentre(tester),
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 1; i <= 6; i++) {
        await g.moveBy(
          Offset(0, (KPanelFeel.commitDistance + 30) / 6),
          timeStamp: Duration(milliseconds: i * 100),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up(timeStamp: const Duration(milliseconds: 650));
      await settlePanel(tester);
      expect(find.byType(MobileNowPlaying), findsNothing);
    });
  }

  testWidgets('system back closes the page', (tester) async {
    final host = await _open(tester);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await settlePanel(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(_location(host), '/shell');
    await tester.pump(const Duration(seconds: 1));
  });

  for (final offset in [-.5, .0000001]) {
    testWidgets('a cover pull closes while settling at offset $offset', (
      tester,
    ) async {
      await pumpPlayerPanel(tester, size: const Size(390, 844));
      await openNowPlaying(tester);
      final page = Scrollable.of(tester.element(find.byType(NowPlayingCover)))
          .position;
      page.jumpTo(offset);
      // Touch before the next frame of the bounce.
      expect(page.pixels, offset);
      final g = await tester.startGesture(_coverCentre(tester));
      for (var i = 1; i <= 6; i++) {
        await g.moveBy(
          Offset(0, (KPanelFeel.commitDistance + 50) / 6),
          timeStamp: Duration(milliseconds: i * 100),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up(timeStamp: const Duration(milliseconds: 650));
      await settlePanel(tester);
      expect(find.byType(MobileNowPlaying), findsNothing);
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
  }

  testWidgets('a pull past commitDistance on the cover closes, short returns', (
    tester,
  ) async {
    await pumpPlayerPanel(tester, size: const Size(390, 844));
    await openNowPlaying(tester);

    final atRest = tester.getTopLeft(find.byType(NowPlayingCover)).dy;
    final short = await tester.startGesture(_coverCentre(tester));
    for (var i = 1; i <= 6; i++) {
      await short.moveBy(
        Offset(0, (KPanelFeel.commitDistance - 1) / 6),
        timeStamp: Duration(milliseconds: i * 100),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await short.up(timeStamp: const Duration(milliseconds: 650));
    await settlePanel(tester);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    // Back at rest: the cover starts where it did.
    expect(
      tester.getTopLeft(find.byType(NowPlayingCover)).dy,
      closeTo(atRest, 0.5),
    );

    final commit = await tester.startGesture(_coverCentre(tester));
    for (var i = 1; i <= 6; i++) {
      await commit.moveBy(
        Offset(0, (KPanelFeel.commitDistance + 1) / 6),
        timeStamp: Duration(milliseconds: i * 100),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await commit.up(timeStamp: const Duration(milliseconds: 650));
    await settlePanel(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
  });

  for (final (width, height, line, side, deck) in [
    (360.0, 900.0, true, 296.0, 156.0),
    (390.0, 900.0, true, 326.0, 126.0),
    (800.0, 900.0, true, 411.0, 73.0),
    (360.0, 584.0, false, 191.0, 73.0),
  ]) {
    testWidgets('layout order and sizes at ${width.toInt()} x '
        '${height.toInt()}', (tester) async {
      await _open(tester, size: Size(width, height));
      double y(Finder f) => tester.getTopLeft(f.first).dy;
      final order = [
        y(find.byType(CoverSwiper)),
        if (line) y(find.byType(NowPlayingLyricLine)),
        y(find.text('T0')),
        y(find.byType(NowPlayingSeekSlot)),
        y(find.byType(KTimeRow)),
        y(find.byType(PlayPauseButton)),
        y(find.byType(NowPlayingDeck)),
      ];
      expect(order, [...order]..sort());
      // One of them, never both.
      expect(lyricsBlock(), findsOneWidget);
      final cover = tester.getSize(
        find
            .descendant(
              of: find.byType(NowPlayingCoverBox),
              matching: find.byType(SizedBox),
            )
            .first,
      );
      expect(cover.width, side);
      expect(cover.height, cover.width);
      expect(tester.getSize(find.byType(NowPlayingSeekSlot)).height, 72);
      expect(tester.getSize(find.byType(NowPlayingDeck)).height, deck);
      expect(tester.getSize(find.byType(PlayPauseButton)).width, 72);
      // Band, time row (16 high) with the 8 of the format button under it,
      // controls 72, the sound bar with its 8 above and below; the deck is
      // pinned at the bottom.
      final seek = tester.getRect(find.byType(NowPlayingSeekSlot));
      final time = tester.getRect(find.byType(KTimeRow));
      final play = tester.getRect(find.byType(PlayPauseButton));
      expect(time.top, seek.bottom);
      expect(time.height, closeTo(24, 0.01));
      expect(play.top, time.bottom);
      final bar = tester.getRect(find.byType(NowPlayingSoundBar));
      expect(bar.top, closeTo(play.bottom + NowPlayingSoundBar.gap, 0.001));
      expect(bar.height, closeTo(NowPlayingSoundBar.height, 0.001));
      expect(tester.getRect(find.byType(NowPlayingDeck)).bottom, height);
      _expectDeckInColumn(tester, width);
      // 12 outside the 24 column of the page on both sides.
      final tiles = tester.getRect(find.byType(NowPlayingSeekControls));
      expect(
        bar.left,
        closeTo(tiles.left - NowPlayingSoundBar.overhang, 0.001),
      );
      expect(
        bar.right,
        closeTo(tiles.right + NowPlayingSoundBar.overhang, 0.001),
      );
      // The lyric line: 24 under the cover, 8 above the title block.
      if (line) {
        final block = tester.getRect(find.byType(NowPlayingLyricLine));
        expect(
          block.top,
          closeTo(
            tester.getBottomLeft(find.byType(NowPlayingCoverBox)).dy + 24,
            0.01,
          ),
        );
        expect(block.height, closeTo(88, 0.01));
        expect(block.width, closeTo(width - 48, 0.01));
      }
    });
  }

  testWidgets('Previous and Next are onSurface at rest, Shuffle and Repeat '
      'onSurfaceVariant', (tester) async {
    await _open(tester);
    final scheme = Theme.of(tester.element(find.byType(MobileNowPlaying)))
        .colorScheme;
    expect(glyphColorOf(tester, byIconButton('Previous')), scheme.onSurface);
    expect(glyphColorOf(tester, byIconButton('Next')), scheme.onSurface);
    expect(
      glyphColorOf(tester, byIconButton('Shuffle')),
      scheme.onSurfaceVariant,
    );
    expect(
      glyphColorOf(
        tester,
        find.descendant(
          of: find.byType(RepeatButton),
          matching: find.byType(KIconButton),
        ),
      ),
      scheme.onSurfaceVariant,
    );
  });

  group('nothing moves between songs', () {
    Map<String, Offset> positions(WidgetTester tester) {
      Offset at(Finder f) => tester.getTopLeft(f.first);
      return {
        'cover': at(find.byType(CoverSwiper)),
        'title': at(find.byType(KMarqueeText).first),
        'heart': at(find.byType(FavoriteButton)),
        'seek': at(find.byType(NowPlayingSeekSlot)),
        'time row': at(find.byType(KTimeRow)),
        'controls': at(find.byType(PlayPauseButton)),
        'previous': at(find.byType(PreviousButton)),
        'next': at(find.byType(NextButton)),
        'shuffle': at(find.byType(ShuffleButton)),
        'repeat': at(find.byType(RepeatButton)),
        'buttons': at(find.byType(NowPlayingDeck)),
        'lyrics': at(lyricsBlock()),
        'lyrics end': tester.getBottomLeft(lyricsBlock()),
      };
    }

    for (final (mode, size, scale) in [
      for (final (mode, size) in _modes)
        for (final scale in [1.0, 2.0]) (mode, size, scale),
    ]) {
      testWidgets('tags, missing parts and unknown info at text ×$scale, '
          'window of the $mode', (tester) async {
        final info = _SwitchableInfo();
        final host = await _open(
          tester,
          size: size,
          textScale: scale,
          overrides: [info.override],
        );
        expect(tester.takeException(), isNull);
        final full = positions(tester);
        // Title and artist are one scrolling line each, not a wrapped block.
        for (final long in [_longTitle, _longArtist]) {
          expect(_loopOf(long), findsOneWidget);
        }
        // The album is not on the page.
        expect(
          find.descendant(
            of: find.byType(CustomScrollView),
            matching: find.text('A' * 200),
          ),
          findsNothing,
        );
        final cases = <String, TrackInfo? Function(TrackInfo)>{
          'no info (track row gone)': (_) => null,
          'no artist, album or format': _bare,
          'artist only': _artistOnly,
          'album only': _albumOnly,
          'full tags again': _full,
        };
        for (final MapEntry(key: name, value: shape) in cases.entries) {
          info.shape = shape;
          host.container.invalidate(trackInfoProvider);
          await tester.pump();
          await settleIo(tester);
          expect(tester.takeException(), isNull, reason: name);
          // The new shape is on screen, not the first one.
          expect(
            _labelOf(_longTitle),
            shape == _full ? findsOneWidget : findsNothing,
          );
          expect(
            find.descendant(
              of: find.byType(CustomScrollView),
              matching: find.text('Alb'),
            ),
            findsNothing,
          );
          expect(positions(tester), full, reason: name);
        }
        expect(tester.getSize(find.byType(NowPlayingSeekSlot)).height, 72);
      });
    }
  });

  for (final (width, height, scale) in [
    (412.0, 915.0, 1.0),
    (360.0, 915.0, 1.0),
    (360.0, 915.0, 2.0),
    (360.0, 640.0, 1.0),
    (360.0, 640.0, 2.0),
  ]) {
    testWidgets('a sleep timer in every mode moves nothing at '
        '${width.toInt()} x ${height.toInt()}, text ×$scale', (tester) async {
      final host = await _open(
        tester,
        size: Size(width, height),
        textScale: scale,
        overrides: [
          sleepTimerProvider.overrideWith(FakeSleepTimer.new),
          ...sleepEstimates(),
        ],
      );
      final timer =
          host.container.read(sleepTimerProvider.notifier) as FakeSleepTimer;
      Map<String, Rect> rects() => {
        for (final (name, type) in [
          ('cover', CoverSwiper),
          ('seek', NowPlayingSeekSlot),
          ('time row', KTimeRow),
          ('controls', NowPlayingSeekControls),
          ('buttons', NowPlayingDeck),
        ])
          name: tester.getRect(find.byType(type).first),
        'lyrics': tester.getRect(lyricsBlock()),
      };
      final off = rects();
      for (final state in [
        runningMinutes(),
        runningMinutes(held: true),
        runningMinutes(remaining: const Duration(hours: 12)),
        runningTracks(),
        runningEndOf(SleepTimerMode.endOfAlbum),
        const SleepTimerState.off(),
      ]) {
        timer.set(state);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(rects(), off);
      }
    });
  }

  group('the title and artist scroll', () {
    testWidgets('long lines are marquee labels that run once settled', (
      tester,
    ) async {
      await _open(tester, overrides: [_SwitchableInfo().override]);
      await tester.pump(const Duration(milliseconds: 500));
      expect(_labelOf(_longTitle), findsOneWidget);
      expect(_labelOf(_longArtist), findsOneWidget);
      expect(_loopActive(tester, _longTitle), isTrue);
      expect(_loopActive(tester, _longArtist), isTrue);
    });

    testWidgets('they hold still while the queue sheet moves the text', (
      tester,
    ) async {
      await _open(tester, overrides: [_SwitchableInfo().override]);
      await tester.pump(const Duration(milliseconds: 500));
      final flight = tester
          .widget<MobileNowPlaying>(find.byType(MobileNowPlaying))
          .flight;
      flight.hidden.value = true;
      await tester.pump();
      expect(_loopActive(tester, _longTitle), isFalse);
      expect(_loopActive(tester, _longArtist), isFalse);
      flight.hidden.value = false;
      await tester.pump();
      expect(_loopActive(tester, _longTitle), isTrue);
    });

    testWidgets('they hold still until the page has finished opening', (
      tester,
    ) async {
      await _open(
        tester,
        overrides: [_SwitchableInfo().override],
        settle: false,
      );
      expect(_loopActive(tester, _longTitle), isFalse);
      await tester.pump(const Duration(milliseconds: 500));
      expect(_loopActive(tester, _longTitle), isTrue);
    });
  });

  group('the queue flight text starts on the title', () {
    Rect flightText(WidgetTester tester) => tester
        .widget<MobileNowPlaying>(find.byType(MobileNowPlaying))
        .flight
        .rectOf(FlightPiece.text)!;

    testWidgets('a song without an artist: the title line only', (
      tester,
    ) async {
      final info = _SwitchableInfo()..shape = _bare;
      await _open(tester, overrides: [info.override]);
      final title = tester.getRect(_inTitleRow('Song'));
      final rect = flightText(tester);
      // The flying text centres the title alone in this rect, so its y at
      // t = 0 is the page title's y.
      expect(rect.top, closeTo(title.top, 0.5));
      expect(rect.center.dy, closeTo(title.center.dy, 0.5));
      expect(
        rect.right,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(FavoriteButton)).dx),
      );
    });

    testWidgets('a song with an artist: title and artist lines', (
      tester,
    ) async {
      final info = _SwitchableInfo()..shape = _artistOnly;
      await _open(tester, overrides: [info.override]);
      final title = tester.getRect(_inTitleRow('Song'));
      final artist = tester.getRect(_inTitleRow('Art'));
      final rect = flightText(tester);
      expect(rect.top, closeTo(title.top, 0.5));
      expect(rect.bottom, closeTo(artist.bottom, 0.5));
    });
  });

  group('the title block', () {
    testWidgets('is two lines: title and artist, the second kept when empty', (
      tester,
    ) async {
      final info = _SwitchableInfo()..shape = _artistOnly;
      final host = await _open(tester, overrides: [info.override]);
      Rect block() => tester.getRect(
        find.ancestor(
          of: _inTitleRow('Song'),
          matching: find.byType(KPressDim),
        ),
      );
      final two = block();
      expect(two.top, closeTo(tester.getRect(_inTitleRow('Song')).top, 0.5));
      // The row is as high as the ⋮ target, 0.8 more than the two lines.
      expect(two.height, 48);
      expect(two.bottom, closeTo(tester.getRect(_inTitleRow('Art')).bottom, 1));
      expect(find.byIcon(KIcons.artists), findsNothing);
      info.shape = _bare;
      host.container.invalidate(trackInfoProvider);
      await settleIo(tester);
      expect(block(), two);
    });

    for (final (name, shape, scale, titleText) in [
      ('both lines', _full, 1.0, _longTitle),
      ('a short title', _artistOnly, 1.0, 'Song'),
      ('text x2.0', _full, 2.0, _longTitle),
    ]) {
      testWidgets(
        'the heart is centred on the title block and never sets the height '
        '($name)',
        (tester) async {
          final info = _SwitchableInfo()..shape = shape;
          await _open(tester, textScale: scale, overrides: [info.override]);
          final block = tester.getRect(
            find.ancestor(
              of: _labelOf(titleText),
              matching: find.byType(KPressDim),
            ),
          );
          final heart = tester.getRect(find.byType(FavoriteButton));
          expect(heart.center.dy, closeTo(block.center.dy, 0.5));
          expect(heart.left, greaterThanOrEqualTo(block.right));
          expect(heart.height, lessThanOrEqualTo(block.height));
        },
      );
    }
  });

  testWidgets(
    'the heart stays painted with page opacity while the queue flies the text',
    (tester) async {
      await _open(tester);
      final heart = find.descendant(
        of: find.byType(MobileNowPlaying),
        matching: find.byType(FavoriteButton),
      );
      final titleText = find.descendant(
        of: find.byType(MobileNowPlaying),
        matching: find.text('T0'),
      );
      expect(heart, findsOneWidget);
      expect(
        find.ancestor(of: heart, matching: find.byType(FlightPieceHost)),
        findsNothing,
      );
      final alphaBefore = _effectiveOpacityOf(tester, heart);
      expect(alphaBefore, 1.0);
      expect(_effectiveOpacityOf(tester, titleText), 1.0);

      await tester.tap(byQueueCard());
      await tester.pump();
      final panel = panelState(tester);
      final page = find.byType(MobileNowPlaying);
      final flight = tester.widget<MobileNowPlaying>(page).flight;
      final line = find.byType(NowPlayingLyricLine);
      Future<void> checkFlight() async {
        var sawPartial = false;
        var sawTransparent = false;
        for (var i = 0; i < 60 && !panel.settled.value; i++) {
          await tester.pump(const Duration(milliseconds: 8));
          if (panel.settled.value || panel.value <= 1) continue;
          expect(flight.hidden.value, isTrue);
          expect(_effectiveOpacityOf(tester, titleText), 0.0);
          // The title flies, but the heart follows the page detail fade.
          final expected = KPanelFeel.windowOpacity(
            panel.value,
            fadeInStart: KPanelFeel.detailFadeInStart,
          );
          final painted = _effectiveOpacityOf(tester, heart);
          expect(painted, closeTo(expected, 1 / 255));
          final lyricOpacity = KPanelFeel.windowOpacity(
            panel.value,
            fadeInStart: KPanelFeel.detailFadeInStart,
            fadeOutEnd: KPanelFeel.queueLyricFadeOutEnd,
          );
          expect(
            _effectiveOpacityOf(tester, line),
            closeTo(lyricOpacity, 1 / 255),
          );
          sawPartial |= painted > 0 && painted < 1;
          sawTransparent |= painted == 0;
        }
        expect(sawPartial, isTrue);
        expect(sawTransparent, isTrue);
        expect(panel.settled.value, isTrue);
      }

      await checkFlight();
      expect(panel.value, 2);
      expect(page, findsNothing);
      expect(
        find.byType(MobileNowPlaying, skipOffstage: false),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await checkFlight();
      expect(panel.value, 1);
      expect(flight.hidden.value, isFalse);
      expect(find.byType(MobileNowPlaying), findsOneWidget);
      final alphaAfter = _effectiveOpacityOf(tester, heart);
      expect(alphaAfter, alphaBefore);
      expect(_effectiveOpacityOf(tester, titleText), 1.0);
    },
  );

  testWidgets('title is 22 bold with the heart on the right', (tester) async {
    await _open(tester);
    final title = tester.widget<Text>(find.text('T0'));
    expect(title.style?.fontSize, 22);
    expect(title.style?.fontWeight, FontWeight.w700);
    expect(
      tester.getTopLeft(find.byType(FavoriteButton)).dx,
      greaterThan(tester.getTopRight(find.text('T0')).dx - 1),
    );
  });

  testWidgets('the heart is as large as Next', (tester) async {
    await _open(tester);
    final heart = tester.widget<KIconButton>(
      find.descendant(
        of: find.byType(FavoriteButton),
        matching: find.byType(KIconButton),
      ),
    );
    final next = tester.widget<KIconButton>(byIconButton('Next'));
    expect(heart.size, KIconSize.lg);
    expect(heart.size, next.size);
  });

  testWidgets('the heart and ⋮ are at the end of the title row', (
    tester,
  ) async {
    await _open(tester);
    // Row(Expanded(title), heart, ⋮): ⋮ ends at the page padding.
    final more = tester.getRect(byIconButton('More').last);
    expect(more.right, 390 - KSpace.x6);
    expect(tester.getTopRight(find.byType(FavoriteButton)).dx, more.left);
  });

  testWidgets('controls: shuffle, previous, play, next, repeat in one row, '
      'sized as the page says', (tester) async {
    await _open(tester);
    final parts = [
      find.byType(ShuffleButton),
      find.byType(PreviousButton),
      find.byType(PlayPauseButton),
      find.byType(NextButton),
      find.byType(RepeatButton),
    ];
    expect({for (final t in parts) tester.getCenter(t).dy}.length, 1);
    final xs = [for (final t in parts) tester.getCenter(t).dx];
    expect(xs, [...xs]..sort());
    final width = tester.getSize(find.byType(NowPlayingSeekControls)).width;
    final left = tester.getRect(find.byType(NowPlayingSeekControls)).left;
    // The cluster is centred on the page column.
    expect(
      (tester.getRect(parts[1]).left + tester.getRect(parts[3]).right) / 2,
      closeTo(left + width / 2, 0.01),
    );
    // Previous and Next 32 dp glyphs, Play a 72 dp disc, the sides 24 dp.
    final glyph = {
      for (final t in [parts[0], parts[1], parts[3], parts[4]])
        t: tester
            .getSize(find.descendant(of: t, matching: find.byType(Icon)).first)
            .width,
    };
    expect([for (final t in parts.sublist(0, 2)) glyph[t]], [24, 32]);
    expect([for (final t in parts.sublist(3)) glyph[t]], [32, 24]);
    expect(tester.getSize(parts[2]).width, 72);
    // The gap between the three is 12.
    expect(tester.getRect(parts[2]).left - tester.getRect(parts[1]).right, 12);
    expect(tester.getRect(parts[3]).left - tester.getRect(parts[2]).right, 12);
    // Shuffle and Repeat sit between the column edge and the outer glyph.
    final previous = tester.getCenter(parts[1]).dx;
    expect(
      tester.getCenter(parts[0]).dx,
      closeTo((left + (previous - 16)) / 2, 0.01),
    );
  });

  for (final width in [360.0, 412.0]) {
    testWidgets('at ${width.toInt()} dp the side buttons stay clear of the '
        'cluster', (tester) async {
      await _open(tester, size: Size(width, 915));
      final shuffle = tester.getRect(find.byType(ShuffleButton));
      final repeat = tester.getRect(find.byType(RepeatButton));
      final previous = tester.getRect(find.byType(PreviousButton));
      final next = tester.getRect(find.byType(NextButton));
      expect(shuffle.right, lessThanOrEqualTo(previous.left));
      expect(repeat.left, greaterThanOrEqualTo(next.right));
      expect(shuffle.left, greaterThanOrEqualTo(24));
      expect(repeat.right, lessThanOrEqualTo(width - 24));
    });
  }

  testWidgets('the time row names the format of the playing file', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final host = await _open(tester, size: const Size(390, 1400));
    await host.run(tester, () async {
      await host.h.db.customUpdate(
        "UPDATE tracks SET codec = 'FLAC', sample_rate = 44100, "
        "bitrate = 900 WHERE title = 'T0'",
        updates: {host.h.db.tracks},
      );
    });
    await settleIo(tester);
    // What is drawn depends on the room; the spoken text is always whole.
    expect(
      find.descendant(
        of: find.byType(KTimeRow),
        matching: find.bySemanticsLabel(
          'FLAC · 44.1 kHz · 900 kbps Open song info',
        ),
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a hold on the repeat button opens its menu above the button, '
      '16 from the screen edge', (tester) async {
    final host = await _open(tester, size: const Size(412, 915));
    final button = find.byType(RepeatButton);
    // A hold opens the menu (a tap steps the mode).
    final gesture = await tester.startGesture(tester.getCenter(button));
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(SelectionRow), findsNWidgets(5));
    expect(find.text('Repeat the whole queue'), findsOneWidget);
    final menu = tester.getRect(find.byType(SelectionRow).first);
    expect(
      tester.getRect(find.byType(SelectionRow).last).bottom,
      lessThanOrEqualTo(tester.getTopLeft(button).dy),
      reason: 'the menu ends above the button',
    );
    expect(menu.right, lessThanOrEqualTo(412 - 16));
    await host.tap(tester, find.text('Repeat the whole queue'));
    await tester.pumpAndSettle();
    expect(host.container.read(repeatSettingProvider), RepeatMode.all);
    expect(find.byType(SelectionRow), findsNothing);
    expect(
      find.descendant(
        of: button,
        matching: find.byKey(KToggleIconButton.dotKey),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the deck: Thông tin opens the song info, Bài tiếp the queue', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(byQueueCard());
    await tester.pump();
    await settlePanel(tester);
    expect(panelState(tester).stage, 2);
    await tester.binding.handlePopRoute();
    await settlePanel(tester);
    await tester.drag(find.byType(KBottomDeck), const Offset(120, 0));
    await tester.pumpAndSettle();
    await tester.tap(byQueueCard());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(SongInfoView), findsOneWidget);
  });

  group('the song info asked for before the song is read', () {
    const gone = 'This is no longer in your library.';
    const failed = 'Could not read the song info';
    Future<void> thongTin(WidgetTester tester) => tester.tap(byQueueCard());
    Future<void> title(WidgetTester tester) => tester.tapAt(
      tester.getTopLeft(find.byType(NowPlayingTitleRow)) + const Offset(20, 12),
    );
    Future<void> toThongTin(WidgetTester tester) async {
      await tester.drag(find.byType(KBottomDeck), const Offset(120, 0));
      await tester.pumpAndSettle();
    }

    for (final (entry, prepare, tap) in [
      ('Thông tin', toThongTin, thongTin),
      ('the title', (WidgetTester _) async {}, title),
    ]) {
      for (final (state, stream, toast) in [
        ('loading', () => StreamController<TrackInfo?>().stream, failed),
        ('missing', () => Stream<TrackInfo?>.value(null), gone),
        ('failed', () => Stream<TrackInfo?>.error(StateError('x')), failed),
      ]) {
        testWidgets('$entry on a $state song says so', (tester) async {
          final info = _SwitchableInfo()..stream = stream;
          await _open(tester, overrides: [info.override]);
          await prepare(tester);
          await tap(tester);
          await tester.pump(const Duration(seconds: 1));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.text(toast), findsOneWidget);
          expect(find.byType(SongInfoView), findsNothing);
          await tester.pump(const Duration(minutes: 1));
        });
      }

      testWidgets('$entry opens one page when the song arrives', (
        tester,
      ) async {
        final reads = StreamController<TrackInfo?>();
        final info = _SwitchableInfo()..stream = () => reads.stream;
        final host = await _open(tester, overrides: [info.override]);
        await prepare(tester);
        await tap(tester);
        await tester.pump(const Duration(milliseconds: 100));
        await tap(tester);
        reads.add(
          TrackInfo(
            id: host.container.read(nowPlayingProvider).value!.trackId!,
            title: 'Song',
            status: TrackAvailability.present,
            relPath: 'song.flac',
          ),
        );
        await settleIo(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(SongInfoView), findsOneWidget);
        Navigator.of(tester.element(find.byType(SongInfoView))).pop();
        await tester.pumpAndSettle();
        expect(find.byType(SongInfoView), findsNothing);
        await tester.pump(const Duration(minutes: 1));
      });
    }

    testWidgets('a second tap during the wait adds no second message', (
      tester,
    ) async {
      final info = _SwitchableInfo()
        ..stream = () => StreamController<TrackInfo?>().stream;
      await _open(tester, overrides: [info.override]);
      await title(tester);
      await tester.pump(const Duration(milliseconds: 500));
      await title(tester);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(failed), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(NowPlayingTitleRow)))
          .removeCurrentSnackBar();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(failed), findsNothing);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('a song that ends during the wait says nothing', (
      tester,
    ) async {
      final info = _SwitchableInfo()
        ..stream = () => StreamController<TrackInfo?>().stream;
      final host = await _open(tester, overrides: [info.override]);
      final id = host.container.read(nowPlayingProvider).value!.trackId!;
      await title(tester);
      await tester.pump(const Duration(milliseconds: 100));
      await host.run(tester, () => tester.tap(byIconButton('Next')));
      await settleIo(tester);
      expect(host.container.read(nowPlayingProvider).value!.trackId, isNot(id));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(failed), findsNothing);
      expect(find.byType(SongInfoView), findsNothing);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('a player collapsed during the wait opens nothing', (
      tester,
    ) async {
      final reads = StreamController<TrackInfo?>();
      final info = _SwitchableInfo()..stream = () => reads.stream;
      final host = await _open(tester, overrides: [info.override]);
      final id = host.container.read(nowPlayingProvider).value!.trackId!;
      await toThongTin(tester);
      await thongTin(tester);
      await tester.pump();
      // Still on its way down when the song arrives.
      panelState(tester).goTo(0);
      await tester.pump();
      reads.add(
        TrackInfo(
          id: id,
          title: 'Song',
          status: TrackAvailability.present,
          relPath: 'song.flac',
        ),
      );
      await settleIo(tester);
      await settlePanel(tester);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(SongInfoView), findsNothing);
      expect(find.text(failed), findsNothing);
      await tester.pump(const Duration(minutes: 1));
    });
  });

  testWidgets('turning the phone and back keeps the deck on its page', (
    tester,
  ) async {
    await _open(tester, size: const Size(393, 873));
    String shown() => tester.widget<KBottomDeck>(find.byType(KBottomDeck)).page;
    await tester.drag(find.byType(KBottomDeck), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(shown(), 'info');
    for (final size in const [Size(873, 393), Size(393, 873)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      await settleIo(tester);
    }
    expect(shown(), 'info');
  });

  testWidgets('playback ticks rebuild nothing in the deck', (tester) async {
    final host = await _open(tester);
    await _loadDuration(tester, host);
    final deck = find.byType(NowPlayingDeck);
    final inDeck = <Element>{
      tester.element(deck),
      ...find
          .descendant(of: deck, matching: find.byWidgetPredicate((_) => true))
          .evaluate(),
    };
    final rebuilt = <Element>[];
    final before = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, _) {
      if (inDeck.contains(element)) rebuilt.add(element);
    };
    try {
      for (var ms = 1000; ms <= 3000; ms += 1000) {
        await host.run(
          tester,
          () async => host.h.engine.tickPosition(Duration(milliseconds: ms)),
        );
        await tester.pump();
      }
    } finally {
      debugOnRebuildDirtyWidget = before;
    }
    expect(rebuilt, isEmpty);
  });

  for (final (mode, size) in _modes) {
    testWidgets('the lyric $mode is a live button that opens the lyrics '
        'screen', (tester) async {
      await _open(tester, size: size, overrides: songWithLyrics());
      expect(find.text('Coming soon'), findsNothing);
      expect(find.byType(LyricsScreen), findsNothing);
      await tapLyrics(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LyricsScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('without a track the page leaves', (tester) async {
    final host = await _open(tester);
    final ids = {for (final i in host.h.c.queueState.items) i.entryId};
    await host.run(tester, () async => host.h.c.remove(ids));
    await settleIo(tester);
    await settlePanel(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(_location(host), '/shell');
    await tester.pump(const Duration(seconds: 1));
  });

  group('the cover swipe at the last entry', () {
    Future<UiHost> openAtLast(WidgetTester tester, RepeatMode repeat) async {
      final host = await _open(tester);
      await host.run(tester, () async {
        await host.h.c.setRepeat(repeat);
        // Jump to the last of the six entries.
        for (var i = 0; i < 5; i++) {
          await host.h.c.next();
        }
      });
      await settleIo(tester);
      return host;
    }

    Future<void> swipeNext(WidgetTester tester, UiHost host) async {
      await tester.runAsync(() async {
        await tester.timedDrag(
          find.byType(CoverSwiper),
          const Offset(-200, 0),
          const Duration(milliseconds: 400),
        );
        await host.h.settle();
      });
      await tester.pump(const Duration(seconds: 1));
      await settleIo(tester);
    }

    testWidgets('repeat all: a left swipe wraps to the first entry', (
      tester,
    ) async {
      final host = await openAtLast(tester, RepeatMode.all);
      expect(host.h.c.queueState.current, 5);
      await swipeNext(tester, host);
      expect(host.h.c.queueState.current, 0);
    });

    testWidgets('repeat all reshuffled: a left swipe starts a new pass', (
      tester,
    ) async {
      final host = await openAtLast(tester, RepeatMode.allShuffled);
      final lastId = host.h.c.queueState.currentItem!.entryId;
      await swipeNext(tester, host);
      final q = host.h.c.queueState;
      expect(q.current, 0);
      expect(q.shuffled, isTrue);
      expect(q.items.first.entryId, isNot(lastId));
    });

    testWidgets('repeat off: a left swipe at the last entry bounces back', (
      tester,
    ) async {
      final host = await openAtLast(tester, RepeatMode.off);
      await swipeNext(tester, host);
      expect(host.h.c.queueState.current, 5);
    });
  });

  group('the cover swipe at the first entry', () {
    Future<UiHost> openAtFirst(WidgetTester tester, RepeatMode repeat) async {
      final host = await _open(tester);
      await host.run(tester, () => host.h.c.setRepeat(repeat));
      await settleIo(tester);
      return host;
    }

    Future<void> swipePrevious(WidgetTester tester, UiHost host) async {
      await tester.runAsync(() async {
        await tester.timedDrag(
          find.byType(CoverSwiper),
          const Offset(200, 0),
          const Duration(milliseconds: 400),
        );
        await host.h.settle();
      });
      await tester.pump(const Duration(seconds: 1));
      await settleIo(tester);
    }

    testWidgets('repeat all: a right swipe goes to the last entry', (
      tester,
    ) async {
      final host = await openAtFirst(tester, RepeatMode.all);
      expect(host.h.c.queueState.current, 0);
      await swipePrevious(tester, host);
      expect(host.h.c.queueState.current, 5);
    });

    testWidgets('repeat all reshuffled: a right swipe bounces back', (
      tester,
    ) async {
      final host = await openAtFirst(tester, RepeatMode.allShuffled);
      await swipePrevious(tester, host);
      expect(host.h.c.queueState.current, 0);
    });
  });

  testWidgets('dragging the bar shows the finger time as elapsed, the '
      'release the real one', (tester) async {
    final host = await _open(tester);
    await _loadDuration(tester, host);
    String shown() => _elapsed(tester);
    expect(shown(), '0:00');
    final bar = tester.getRect(
      find.descendant(
        of: find.byType(KWaveformSeekBar),
        matching: find.byType(KSeekGestureArea),
      ),
    );
    final g = await tester.startGesture(Offset(bar.left + 40, bar.center.dy));
    await g.moveTo(
      Offset(bar.left + 6 + (bar.width - 12) * 65.5 / 240, bar.center.dy),
    );
    await tester.pump();
    expect(shown(), '1:05');
    await g.moveBy(const Offset(0, -60));
    await tester.pump();
    expect(shown(), '0:00');
    await _release(tester, host, g);
    expect(_seeks(host), isEmpty);
    expect(shown(), '0:00');
  });

  Size coverOf(WidgetTester tester) => tester.getSize(
    find
        .descendant(
          of: find.byType(NowPlayingCoverBox),
          matching: find.byType(SizedBox),
        )
        .first,
  );

  group('short screen', () {
    testWidgets('360 x 584, text x1: the cover follows the formula', (
      tester,
    ) async {
      await _open(tester, size: const Size(360, 584));
      // 584 - 8 - 24 - 288 (title to sound bar) - 73 (deck): a card page.
      expect(coverOf(tester).width, 191);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(PlayPauseButton)).width, 72);
      expect(tester.getSize(find.byType(NowPlayingSeekSlot)).height, 72);
      expect(
        tester.getRect(find.byType(NowPlayingDeck)).bottom,
        lessThanOrEqualTo(584),
      );
    });

    testWidgets('a screen too short for the smallest cover scrolls', (
      tester,
    ) async {
      await _open(tester, size: const Size(360, 520), textScale: 2);
      expect(tester.takeException(), isNull);
      expect(coverOf(tester).width, _smallestCover);
      expect(tester.getSize(find.byType(PlayPauseButton)).width, 72);
      expect(tester.getSize(find.byType(NowPlayingSeekSlot)).height, 72);
      expect(tester.getSize(find.byType(NowPlayingDeck)).height, 73);
      final before = tester.getTopLeft(find.byType(NowPlayingSeekSlot)).dy;
      await tester.drag(
        find.byType(NowPlayingScrollPage),
        const Offset(0, -120),
      );
      await tester.pump();
      expect(
        tester.getTopLeft(find.byType(NowPlayingSeekSlot)).dy,
        lessThan(before),
      );
    });

    testWidgets('a scrolled deck stands in the page column too', (
      tester,
    ) async {
      await _open(tester, size: const Size(390, 420));
      await tester.scrollUntilVisible(
        find.byType(NowPlayingDeck),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      _expectDeckInColumn(tester, 390);
    });

    testWidgets('a tall screen keeps the cover at its cap', (tester) async {
      await _open(tester, size: const Size(390, 900));
      expect(coverOf(tester).width, NowPlayingCoverBox.sideFor(390));
    });
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('the seek block has a fixed size that its content fills, text '
        'x$scale', (tester) async {
      await _open(tester, textScale: scale);
      final block = find.byType(NowPlayingSeekControls);
      // Tight constraints keep the layout of a playback tick inside the block.
      expect(tester.renderObject<RenderBox>(block).constraints.isTight, isTrue);
      final content = find.descendant(of: block, matching: find.byType(Column));
      expect(
        tester.getSize(content.first).height,
        moreOrLessEquals(tester.getSize(block).height),
      );
      expect(tester.takeException(), isNull);
    });
  }

  // Synced lyrics. The second line starts inside the first second: a tick to
  // it changes the lyrics card and not the elapsed time.
  final syncedLyrics = playingLyricsProvider.overrideWith((ref) {
    final now = ref.watch(nowPlayingProvider).value;
    return PlayingLyrics(
      entryId: now?.entryId,
      trackId: now?.trackId,
      lyrics: const LyricsShown(
        Lyrics(
          lines: [
            LyricLine(Duration.zero, 'First line'),
            LyricLine(Duration(milliseconds: 600), 'Second line'),
            LyricLine(Duration(seconds: 60), 'Third line'),
          ],
          synced: true,
          origin: LyricsOrigin.tag,
        ),
      ),
    );
  });

  for (final (size, scale, synced) in [
    (const Size(320, 470), 2.0, false),
    (const Size(844, 390), 1.0, false),
    (const Size(640, 260), 2.0, true),
  ]) {
    testWidgets(
      'a screen reader finds the lyrics page below the fold at '
      '$size, text x$scale${synced ? ', synced lyrics' : ''}',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await _open(
          tester,
          size: size,
          textScale: scale,
          overrides: [if (synced) syncedLyrics],
        );
        expect(find.text('First line'), synced ? findsOne : findsNothing);
        final card = tester.getRect(lyricsDeck());
        final viewport = tester.getRect(find.byType(CustomScrollView));
        expect(card.top, greaterThan(viewport.bottom));
        // Out of the reach a scroll view has by itself.
        if (scale == 2 && synced) {
          expect(card.top, greaterThan(size.height + 250));
        }
        expect(
          find.semantics.byPredicate(
            (node) =>
                node.label.startsWith('Lyrics') &&
                node.flagsCollection.isButton,
          ),
          findsOne,
        );
        semantics.dispose();
        // The line timer of the playing song ends within a second.
        await tester.pump(const Duration(seconds: 1));
      },
      variant: size.width > size.height
          ? TargetPlatformVariant.only(TargetPlatform.linux)
          : const DefaultTestVariant(),
    );
  }

  testWidgets(
    'a screen reader meets the line between the cover and the title',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await _open(tester, overrides: [syncedLyrics]);
      final line = tester.getSemantics(find.byType(NowPlayingLyricLine));
      expect(
        line,
        isSemantics(
          label: 'Lyrics',
          isButton: true,
          hasTapAction: true,
          onTapHint: 'Open the lyrics screen',
        ),
      );
      expect(
        tester.getTopLeft(find.byType(NowPlayingLyricLine)).dy,
        lessThan(tester.getTopLeft(find.text('T0')).dy),
      );
      semantics.dispose();
      // The line timer of the playing song ends within a second.
      await tester.pump(const Duration(seconds: 1));
    },
  );

  group('pulled past an edge on iOS while the song goes on', () {
    // Use a short window by default so the card can be pulled past either edge.
    // Pumps MobileNowPlaying directly (standard ScrollController) to verify
    // iOS BouncingScrollPhysics does not jump during playback updates.
    Future<UiHost> open(
      WidgetTester tester,
      int startMs, {
      Size size = _lowWindow,
    }) async {
      final flight = FlightSource();
      addTearDown(flight.dispose);
      final host = await pumpWithPlayer(
        tester,
        MobileNowPlaying(onClose: () {}, flight: flight),
        size: size,
        overrides: [syncedLyrics],
      );
      await _loadDuration(tester, host);
      await host.run(
        tester,
        () async => host.h.engine.tickPosition(Duration(milliseconds: startMs)),
      );
      await tester.pumpAndSettle();
      return host;
    }

    ScrollPosition page(WidgetTester tester) =>
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;

    Future<TestGesture> hold(WidgetTester tester, double dy) async {
      final g = await tester.startGesture(
        tester.getCenter(find.byType(NowPlayingScrollPage)) -
            const Offset(0, 120),
      );
      for (var i = 0; i < 6; i++) {
        await g.moveBy(Offset(0, dy / 6));
        await tester.pump(const Duration(milliseconds: 16));
      }
      return g;
    }

    void tick(UiHost host, int ms) =>
        host.h.engine.tickPosition(Duration(milliseconds: ms));

    final changes =
        <(String, int, Future<void> Function(UiHost), bool Function())>[
          (
            'the seek bar moves',
            100,
            (host) async => tick(host, 300),
            () => find
                .byWidgetPredicate(
                  (w) =>
                      w is KWaveformSeekBar &&
                      w.position == const Duration(milliseconds: 300),
                )
                .evaluate()
                .isNotEmpty,
          ),
          (
            'the elapsed time goes on',
            // Already on the second line: only the time changes.
            700,
            (host) async => tick(host, 1100),
            () => find.text('0:01').evaluate().isNotEmpty,
          ),
          (
            'the next lyrics line is sung',
            100,
            (host) async => tick(host, 700),
            () => find.text('Second line').evaluate().isNotEmpty,
          ),
          (
            'a scan reads new tags of the song',
            100,
            (host) async => host.h.db.customUpdate(
              "UPDATE tracks SET artist = 'Divide' WHERE title = 'T0'",
              updates: {host.h.db.tracks},
            ),
            () => find.text('Divide').evaluate().isNotEmpty,
          ),
        ];

    for (final (what, startMs, change, shown) in changes) {
      testWidgets(
        'with a fitting line page, pulled both ways: $what, nothing moves',
        (tester) async {
          final host = await open(tester, startMs, size: const Size(390, 900));
          expect(find.byType(NowPlayingLyricLine), findsOneWidget);
          expect(shown(), isFalse);
          final drawn = tester.getRect(find.byType(NowPlayingSoundBar));
          final g = await hold(tester, 150);
          await host.run(tester, () => change(host));
          await settleIo(tester);
          expect(shown(), isTrue);
          for (final dy in [0.0, -300.0]) {
            await g.moveBy(Offset(0, dy));
            await tester.pump();
            expect(page(tester).pixels, 0);
            expect(tester.getRect(find.byType(NowPlayingSoundBar)), drawn);
          }
          await _release(tester, host, g);
          expect(page(tester).pixels, 0);
          // The line timer of the playing song ends within a second.
          await tester.pump(const Duration(seconds: 1));
        },
        variant: const TargetPlatformVariant({TargetPlatform.iOS}),
      );

      for (final (edge, dy) in [('top', 150.0), ('bottom', -150.0)]) {
        testWidgets('held past the $edge: $what, the page stays put', (
          tester,
        ) async {
          final host = await open(tester, startMs);
          if (dy < 0) {
            page(tester).jumpTo(page(tester).maxScrollExtent);
            await tester.pump();
          }
          final g = await hold(tester, dy);
          final pixels = page(tester).pixels;
          final drawn = tester.getRect(find.byType(NowPlayingSoundBar));
          expect(page(tester).outOfRange, isTrue);

          await host.run(tester, () => change(host));
          await settleIo(tester);
          expect(shown(), isTrue);
          expect(page(tester).pixels, pixels);
          expect(tester.getRect(find.byType(NowPlayingSoundBar)), drawn);
          await _release(tester, host, g);
          expect(page(tester).outOfRange, isFalse);
        }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
      }

      testWidgets('bouncing back: $what, no jump', (tester) async {
        final host = await open(tester, startMs);
        final g = await hold(tester, 200);
        await tester.pump(const Duration(milliseconds: 200));
        await g.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 48));
        final pixels = page(tester).pixels;
        expect(pixels, lessThan(-20));

        // Frames without time: only a layout can move the page.
        await host.run(tester, () => change(host));
        await settleIo(tester);
        expect(shown(), isTrue);
        expect(page(tester).pixels, pixels);
        await tester.pumpAndSettle();
        expect(page(tester).pixels, 0);
      }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
    }
  });

  Future<void> closeInfo(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(KOverlayPageScope),
        matching: byIconButton('Close'),
      ),
    );
    await tester.pumpAndSettle();
    // Drift closes the released info query on a zero-duration timer.
    await tester.pump(Duration.zero);
  }

  group('the format line', () {
    // What the song info page reads besides the database.
    List<Override> infoOverrides() => [
      fileManagerProvider.overrideWithValue(FakeFileManager()),
    ];

    Finder format() => find.descendant(
      of: find.byType(KTimeRow),
      matching: find.textContaining('FLAC'),
    );

    Future<UiHost> openWithFormat(WidgetTester tester) async {
      final host = await _open(tester, overrides: infoOverrides());
      await _loadDuration(tester, host);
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

    Future<void> tapAt(WidgetTester tester, UiHost host, Offset at) async {
      host.h.engine.commands.clear();
      await tester.runAsync(() async {
        await tester.tapAt(at);
        await host.h.settle();
      });
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> settleInfo(WidgetTester tester) async {
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('opens the song info straight; ⌄ returns to Now Playing', (
      tester,
    ) async {
      final host = await openWithFormat(tester);
      await tapAt(tester, host, tester.getCenter(format()));
      await settleInfo(tester);
      expect(find.byType(SongInfoView), findsOneWidget);
      expect(
        find.byType(MobileNowPlaying, skipOffstage: false),
        findsOneWidget,
      );
      // Straight: ⌄ and ⋮ in its header.
      expect(
        find.descendant(
          of: find.byType(KOverlayPageScope),
          matching: byIconButton('Close'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(KOverlayPageScope),
          matching: byIconButton('More options'),
        ),
        findsOneWidget,
      );
      await closeInfo(tester);
      expect(find.byType(SongInfoView), findsNothing);
      expect(find.byType(MobileNowPlaying), findsOneWidget);
    });

    testWidgets('two quick taps open one info', (tester) async {
      final host = await openWithFormat(tester);
      final at = tester.getCenter(format());
      await tester.runAsync(() async {
        await tester.tapAt(at);
        await tester.tapAt(at);
        await host.h.settle();
      });
      await settleInfo(tester);
      expect(find.byType(KOverlayPageScope), findsOneWidget);
      await closeInfo(tester);
      expect(find.byType(KOverlayPageScope), findsNothing);
    });

    testWidgets('the row has a tap area of the row plus 8, no play strip', (
      tester,
    ) async {
      await openWithFormat(tester);
      expect(find.byKey(NowPlayingSeekControls.stripKey), findsNothing);
      final row = tester.getRect(find.byType(KTimeRow));
      expect(
        row.height,
        KTimeRow.heightFor(tester.element(find.byType(KTimeRow))) + 8,
      );
      final disc = tester.getRect(find.byType(PlayPauseButton));
      expect(row.bottom, disc.top, reason: 'the tail ends at the controls');
    });

    testWidgets('a tap in the band seeks; the times do nothing', (
      tester,
    ) async {
      final host = await openWithFormat(tester);
      final band = tester.getRect(find.byType(NowPlayingSeekSlot));
      final row = tester.getRect(find.byType(KTimeRow));
      await tapAt(tester, host, Offset(band.center.dx, band.bottom - 1));
      expect(_seeks(host), isNotEmpty);
      expect(find.byType(SongInfoView), findsNothing);
      for (final at in [
        Offset(row.left + 4, row.center.dy),
        Offset(row.right - 4, row.center.dy),
      ]) {
        await tapAt(tester, host, at);
        expect(_seeks(host), isEmpty);
        expect(
          host.h.engine.commands.where((c) => c == 'play' || c == 'pause'),
          isEmpty,
        );
        expect(find.byType(SongInfoView), findsNothing);
      }
    });
  });

  group('the title block opens song info', () {
    List<Override> infoOverrides() => [
      fileManagerProvider.overrideWithValue(FakeFileManager()),
    ];

    Future<void> tapAt(WidgetTester tester, UiHost host, Offset at) async {
      await tester.runAsync(() async {
        await tester.tapAt(at);
        await host.h.settle();
      });
      await settleIo(tester);
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('tapping title, artist or an empty line opens one song info '
        'from the top; ⌄ returns to Now Playing', (tester) async {
      final host = await _open(tester, overrides: infoOverrides());
      await host.run(
        tester,
        () async => host.h.db.customUpdate(
          "UPDATE tracks SET artist = 'Art', album = 'Alb' "
          "WHERE title = 'T0'",
          updates: {host.h.db.tracks},
        ),
      );
      await settleIo(tester);

      for (final label in ['T0', 'Art']) {
        await tapAt(tester, host, tester.getCenter(find.text(label)));
        expect(
          find.byType(SongInfoView),
          findsOneWidget,
          reason: 'tapping $label opens song info',
        );
        expect(
          tester.widget<SongInfoView>(find.byType(SongInfoView)).group,
          isNull,
          reason: 'opens from the top of the page, not a specific group',
        );
        await closeInfo(tester);
        expect(find.byType(SongInfoView), findsNothing);
        expect(find.byType(MobileNowPlaying), findsOneWidget);
      }

      // The empty artist line still belongs to the tap block.
      await host.run(
        tester,
        () async => host.h.db.customUpdate(
          "UPDATE tracks SET artist = NULL, album = NULL WHERE title = 'T0'",
          updates: {host.h.db.tracks},
        ),
      );
      await settleIo(tester);
      final block = tester.getRect(
        find.ancestor(of: find.text('T0'), matching: find.byType(KPressDim)),
      );
      await tapAt(tester, host, Offset(block.center.dx, block.bottom - 2));
      expect(find.byType(SongInfoView), findsOneWidget);
      await closeInfo(tester);
      expect(find.byType(SongInfoView), findsNothing);
    });

    testWidgets('tapping the heart does not open song info', (tester) async {
      final host = await _open(tester, overrides: infoOverrides());
      await tapAt(tester, host, tester.getCenter(find.byType(FavoriteButton)));
      expect(find.byType(SongInfoView), findsNothing);
      expect(find.byType(MobileNowPlaying), findsOneWidget);
    });

    testWidgets('when track info is null, tapping the block does nothing', (
      tester,
    ) async {
      final host = await _open(
        tester,
        overrides: [
          ...infoOverrides(),
          trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
        ],
      );
      final heart = tester.getRect(find.byType(FavoriteButton));
      await tapAt(tester, host, Offset(heart.left - 40, heart.center.dy));
      expect(find.byType(SongInfoView), findsNothing);
    });

    testWidgets(
      'a vertical drag starting on the title block scrolls the page and '
      'opens nothing',
      (tester) async {
        await _open(tester, size: _lowWindow, overrides: infoOverrides());
        final scroll = find.descendant(
          of: find.byType(NowPlayingScrollPage),
          matching: find.byType(Scrollable),
        );
        final before = tester.state<ScrollableState>(scroll).position.pixels;
        await tester.drag(find.text('T0'), const Offset(0, -120));
        await tester.pumpAndSettle();
        final after = tester.state<ScrollableState>(scroll).position.pixels;
        expect(after, greaterThan(before));
        expect(find.byType(SongInfoView), findsNothing);
      },
    );

    testWidgets(
      'a link inside song info closes both song info and Now Playing',
      (tester) async {
        final host = await _open(tester, overrides: infoOverrides());
        await host.run(
          tester,
          () async => host.h.db.customUpdate(
            "UPDATE tracks SET artist = 'Art', album = 'Alb', "
            "album_title_key = 'alb', album_artist_key = 'art' "
            "WHERE title = 'T0'",
            updates: {host.h.db.tracks},
          ),
        );
        await settleIo(tester);

        await tapAt(tester, host, tester.getCenter(find.text('T0')));
        expect(find.byType(SongInfoView), findsOneWidget);

        final albumLink = find.descendant(
          of: find.byType(SongInfoView),
          matching: find.text('Alb'),
        );
        await tapAt(tester, host, tester.getCenter(albumLink));
        await tester.pumpAndSettle();
        await settleIo(tester);

        expect(find.byType(SongInfoView), findsNothing);
        expect(find.byType(MobileNowPlaying), findsNothing);
        expect(find.textContaining('album:'), findsOneWidget);
      },
    );

    testWidgets(
      'screen reader sees the two-line block as one button naming title and '
      'artist',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final host = await _open(tester, overrides: infoOverrides());
          await host.run(
            tester,
            () async => host.h.db.customUpdate(
              "UPDATE tracks SET artist = 'Art', album = 'Alb' "
              "WHERE title = 'T0'",
              updates: {host.h.db.tracks},
            ),
          );
          await settleIo(tester);

          final block = find.ancestor(
            of: find.text('T0'),
            matching: find.byType(KPressDim),
          );
          expect(
            tester.getSemantics(block),
            matchesSemantics(
              isButton: true,
              isEnabled: true,
              hasEnabledState: true,
              isFocusable: true,
              hasTapAction: true,
              label: 'T0, Art',
              onTapHint: 'Open song info',
            ),
          );
        } finally {
          semantics.dispose();
        }
      },
    );
  });
}

/// Product of every [Opacity], [AnimatedOpacity] and [FadeTransition] ancestor
/// of [target] inside [MobileNowPlaying].
double _effectiveOpacityOf(WidgetTester tester, Finder target) {
  final root = tester.element(find.byType(MobileNowPlaying));
  var opacity = 1.0;
  tester.element(target).visitAncestorElements((e) {
    if (e == root) return false;
    final w = e.widget;
    // A fade and its repaint boundary expose the same painted alpha.
    // Count it once, at the widget that owns it.
    final fadeOpacity = w is KPanelFade
        ? KPanelFade.opacityOfRenderObject(e.renderObject)
        : null;
    if (fadeOpacity != null) {
      opacity *= fadeOpacity;
    } else if (w is Opacity) {
      opacity *= w.opacity;
    } else if (w is AnimatedOpacity) {
      opacity *= w.opacity;
    } else if (w is FadeTransition) {
      opacity *= w.opacity.value;
    }
    return true;
  });
  return opacity;
}
