import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_status.dart';
import 'package:kanaru/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:kanaru/src/lyrics/state/track_lyrics_providers.dart';
import 'package:kanaru/src/lyrics/ui/lyrics_card.dart';
import 'package:kanaru/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:kanaru/src/lyrics/ui/translation/translation_placeholder.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/ui/flight_source.dart';
import 'package:kanaru/src/playback/ui/sound/now_playing_sound_bar.dart';
import 'package:kanaru/src/playback/ui/play_pause_button.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/now_playing_button_row.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/queue_sheet.dart';
import 'package:kanaru/src/screens/now_playing/ui/now_playing_page.dart';
import 'package:kanaru/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart' show plainLyrics, syncedLyrics;
import '../../../lyrics/ui/translation/translation_ui_host.dart';
import '../../../playback/support/ui_host.dart';
import '../../../support/async_settle.dart';
import '../support/lyrics_block.dart';

/// The lyrics of the playing song, set by the test.
class _SongLyrics extends Notifier<TrackLyrics> {
  @override
  TrackLyrics build() => LyricsShown(syncedLyrics(40));

  void set(TrackLyrics lyrics) => state = lyrics;
}

final _songLyrics = NotifierProvider<_SongLyrics, TrackLyrics>(_SongLyrics.new);

/// Now Playing in a window of [size] with system bars of [bars] (top,
/// bottom).
Future<UiHost> _open(
  WidgetTester tester, {
  required Size size,
  (double, double) bars = (0, 0),
  double textScale = 1,
  List<Override> extra = const [],
}) async {
  tester.view.padding = FakeViewPadding(top: bars.$1, bottom: bars.$2);
  tester.view.viewPadding = FakeViewPadding(top: bars.$1, bottom: bars.$2);
  addTearDown(tester.view.resetViewPadding);
  final host = await pumpWithPlayer(
    tester,
    const Center(child: Text('home page')),
    overrides: [
      playingLyricsProvider.overrideWith(
        (ref) => PlayingLyrics(
          entryId: 1,
          trackId: const TrackId(1),
          lyrics: ref.watch(_songLyrics),
        ),
      ),
      trackLyricsProvider.overrideWith((ref, id) => ref.watch(_songLyrics)),
      ...extra,
    ],
    routes: [
      GoRoute(
        path: '/now-playing',
        builder: (context, state) => const NowPlayingPage(),
      ),
    ],
    size: size,
    textScale: textScale,
  );
  host.router!.push('/now-playing');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await settleIo(tester);
  // To the end of the page transition: the rects below are compared exactly.
  await tester.pump(const Duration(seconds: 1));
  return host;
}

Rect _cover(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: find.byType(NowPlayingCoverBox),
        matching: find.byType(ClipRRect),
      )
      .first,
);

ScrollPosition _page(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

/// One window of each mode.
const _line = Size(390, 844);
const _card = Size(360, 640);

void _checkFold(WidgetTester tester, double bottom) {
  final tiles = tester.getRect(find.byType(NowPlayingButtonRow));
  expect(
    tester.getRect(find.byType(NowPlayingSoundBar)).bottom,
    lessThanOrEqualTo(bottom),
  );
  expect(tiles.top, lessThanOrEqualTo(bottom - 8 + .000001));
  final cut = tiles.bottom - bottom;
  final extent = _page(tester).maxScrollExtent;
  if (cut < .999999) {
    expect(extent, 0);
  } else {
    expect(extent, closeTo(cut + 16, .000001));
  }
}

void main() {
  for (final (size, bars, scale, line, side) in [
    (const Size(412, 915), (24.0, 24.0), 1.0, true, 348.0),
    (const Size(360, 800), (24.0, 24.0), 1.0, true, 256.0),
    (const Size(390, 844), (47.0, 34.0), 1.0, true, 267.0),
    (const Size(375, 667), (20.0, 0.0), 1.0, false, 183.0),
    (const Size(360, 640), (24.0, 24.0), 1.0, false, 140.0),
    (const Size(393, 873), (24.0, 24.0), 1.0, true, 329.0),
    (const Size(412, 915), (24.0, 24.0), 2.0, true, 204.0),
    (const Size(393, 873), (24.0, 24.0), 2.0, false, 282.0),
    (const Size(393, 873), (24.0, 13.5), 2.0, false, 293.0),
    (const Size(360, 800), (24.0, 24.0), 2.0, false, 209.0),
    (const Size(360, 640), (24.0, 24.0), 2.0, false, 140.0),
    (const Size(600, 960), (24.0, 24.0), 1.0, true, 416.0),
    (const Size(800, 1280), (24.0, 24.0), 1.0, true, 420.0),
    (const Size(900, 700), (0.0, 0.0), 1.0, true, 204.0),
    (const Size(800, 360), (24.0, 0.0), 1.0, false, 140.0),
  ]) {
    testWidgets('${size.width} x ${size.height}, bars $bars, text ×$scale: '
        '${line ? 'line' : 'card'}, cover $side', (tester) async {
      await _open(tester, size: size, bars: bars, textScale: scale);
      expect(tester.takeException(), isNull);
      expect(
        find.byType(NowPlayingLyricLine),
        line ? findsOneWidget : findsNothing,
      );
      expect(find.byType(LyricsCard), line ? findsNothing : findsOneWidget);
      expect(_cover(tester).width, closeTo(side, 1));
      expect(_cover(tester).height, closeTo(_cover(tester).width, 0.001));
      if (line) {
        _checkFold(tester, size.height - bars.$2);
        final page = _page(tester);
        if (page.maxScrollExtent > 0) {
          page.jumpTo(page.maxScrollExtent);
          await tester.pump();
          expect(_cover(tester).top, greaterThanOrEqualTo(bars.$1 - 0.001));
          page.jumpTo(0);
          await tester.pump();
        }
      } else {
        expect(_page(tester).maxScrollExtent, greaterThan(0));
      }
    });
  }

  testWidgets('a body drag exposes the tiles, a cover swipe keeps the offset '
      'and reopening starts at the top', (tester) async {
    final semantics = tester.ensureSemantics();
    final host = await _open(
      tester,
      size: const Size(360, 800),
      bars: (24, 24),
    );
    final tiles = find.byType(KActionTile);
    expect(
      [for (var i = 0; i < 4; i++) tester.getSemantics(tiles.at(i)).label],
      [
        'Queue, song 1 of 6',
        'Ask AI · Coming soon',
        'Sleep timer',
        'Add to playlist',
      ],
    );
    semantics.dispose();
    await tester.drag(find.byType(NowPlayingLyricLine), const Offset(0, -120));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    final offset = _page(tester).pixels;
    expect(offset, greaterThan(0));
    await tester.runAsync(() async {
      await tester.timedDrag(
        find.byType(NowPlayingCoverBox),
        const Offset(-200, 0),
        const Duration(milliseconds: 400),
      );
      await host.h.settle();
    });
    await tester.pump(const Duration(seconds: 1));
    await settleIo(tester);
    expect(host.h.c.queueState.current, 1);
    expect(_page(tester).pixels, offset);
    host.router!.pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(MobileNowPlaying), findsNothing);
    host.router!.push('/now-playing');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await settleIo(tester);
    expect(_page(tester).pixels, 0);
  });

  testWidgets('a keyboard opened over the page does not resize it', (
    tester,
  ) async {
    await _open(tester, size: const Size(393, 873), bars: (24, 24));
    final cover = _cover(tester);
    final title = tester.getRect(find.byType(KMarqueeText).first);
    final controls = tester.getRect(find.byType(PlayPauseButton));
    expect(find.byType(NowPlayingLyricLine), findsOneWidget);
    // What Android reports with a 300 dp keyboard: the insets take the
    // navigation bar's place in `padding`, `viewPadding` keeps it.
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    tester.view.padding = const FakeViewPadding(top: 24);
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(tester.view.resetViewInsets);
    addTearDown(tester.view.resetViewPadding);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(NowPlayingLyricLine), findsOneWidget);
    expect(find.byType(LyricsCard), findsNothing);
    expect(_cover(tester), cover);
    expect(tester.getRect(find.byType(KMarqueeText).first), title);
    expect(tester.getRect(find.byType(PlayPauseButton)), controls);
    expect(tester.takeException(), isNull);
  });

  for (final width in [360.0, 393.0]) {
    for (final scale in [1.0, 1.1, 1.15, 1.3, 1.5, 2.0]) {
      // The scroll page's own test goes through every half dp; here the real
      // blocks must be as high as the page says they are.
      testWidgets(
        'the line leaves the sound bar and at least 8 of the tiles visible: $width wide, '
        'text ×$scale',
        (tester) async {
          await _open(tester, size: Size(width, 560), textScale: scale);
          var lines = 0;
          var cards = 0;
          // Steps of 10.5 end in .0 or .5; steps of 10.2 in every even tenth:
          // leftovers with and without a fraction.
          for (final step in [10.5, 10.2]) {
            for (var height = 560.0; height <= 1000; height += step) {
              tester.view.physicalSize = Size(width, height);
              await tester.pump();
              if (find.byType(NowPlayingLyricLine).evaluate().isEmpty) {
                cards++;
                continue;
              }
              lines++;
              _checkFold(tester, height);
            }
          }
          expect(lines, greaterThan(0));
          expect(cards, greaterThan(0));
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final (mode, size) in [('line', _line), ('card', _card)]) {
    group('with the $mode', () {
      Map<String, Rect> rects(WidgetTester tester) => {
        'cover': _cover(tester),
        for (final (name, finder) in [
          ('title', find.byType(KMarqueeText).first),
          ('seek', find.byType(NowPlayingSeekSlot)),
          ('controls', find.byType(PlayPauseButton)),
          ('tiles', find.byType(NowPlayingButtonRow)),
        ])
          name: tester.getRect(finder),
        'lyrics': mode == 'line'
            ? tester.getRect(lyricsBlock())
            : tester.getTopLeft(lyricsBlock()) & Size.zero,
      };

      testWidgets('songs with every kind of lyrics keep every block in place', (
        tester,
      ) async {
        final host = await _open(tester, size: size);
        final first = rects(tester);
        for (final (name, lyrics) in <(String, TrackLyrics)>[
          ('plain', LyricsShown(plainLyrics(5))),
          ('none', const LyricsNone()),
          ('off', const LyricsOff(null)),
          ('searching', const LyricsSearching(1)),
          ('loading', const LyricsLoading()),
          ('synced', LyricsShown(syncedLyrics(40, text: (i) => 'Other $i'))),
        ]) {
          host.container.read(_songLyrics.notifier).set(lyrics);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(rects(tester), first, reason: name);
          expect(tester.takeException(), isNull, reason: name);
        }
      });

      testWidgets('a translation that is turned on, awaited and shown keeps '
          'every block in place', (tester) async {
        final host = await _open(
          tester,
          size: size,
          extra: [
            playingLyricsLineProvider.overrideWithValue(3),
            ...translationOverrides(target: 'vi'),
          ],
        );
        final first = rects(tester);
        expect(find.text('Dòng 3'), findsNothing);
        host.container.read(viewBox.notifier).set(pendingView);
        await tester.runAsync(() => turnTranslationOn(host.container));
        await tester.pump();
        expect(find.byKey(translationPlaceholderKey), findsWidgets);
        expect(rects(tester), first, reason: 'awaited');
        host.container
            .read(viewBox.notifier)
            .set(readyView({'Line 3': 'Dòng 3'}));
        await tester.pump();
        expect(find.text('Dòng 3'), findsOneWidget);
        expect(rects(tester), first, reason: 'shown');
        expect(tester.takeException(), isNull);
      });

      for (final (name, lyrics) in <(String, TrackLyrics)>[
        ('synced lyrics', LyricsShown(syncedLyrics(40))),
        ('plain lyrics', LyricsShown(plainLyrics(5))),
        ('searching', const LyricsSearching(1)),
        ('paused sources', LyricsLookupPaused(DateTime(2030, 1, 1, 21, 5))),
        ('no lyrics', const LyricsNone(reason: LyricsNoneReason.notSearchable)),
      ]) {
        testWidgets('$name: a tap opens the lyrics screen', (tester) async {
          final host = await _open(tester, size: size);
          host.container.read(_songLyrics.notifier).set(lyrics);
          await tester.pump();
          expect(find.byType(LyricsScreen), findsNothing);
          await tapLyrics(tester);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.byType(LyricsScreen), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }

      for (final scrolled in [false, true]) {
        testWidgets(
          'the queue flight returns to the cover, scrolled $scrolled',
          (tester) async {
            await _open(
              tester,
              size: !scrolled && mode == 'line' ? const Size(390, 900) : size,
            );
            final row = find.byType(NowPlayingButtonRow);
            if (scrolled) {
              await tester.ensureVisible(row);
            } else {
              await Scrollable.ensureVisible(
                tester.element(row),
                alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
              );
            }
            await tester.pump();
            expect(_page(tester).pixels, scrolled ? greaterThan(0) : isZero);
            final cover = _cover(tester);
            final flight = tester
                .widget<MobileNowPlaying>(find.byType(MobileNowPlaying))
                .flight;
            expect(flight.rectOf(FlightPiece.cover), cover);
            await tester.tap(
              find.descendant(
                of: find.byType(NowPlayingButtonRow),
                matching: find.byIcon(KIcons.queueMusic),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 600));
            expect(find.byType(QueueSheetPage), findsOneWidget);
            expect(flight.hidden.value, isTrue);
            expect(flight.rectOf(FlightPiece.cover), cover);
            await tester.binding.handlePopRoute();
            for (var i = 0; i < 12; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
            expect(find.byType(QueueSheetPage), findsNothing);
            expect(flight.hidden.value, isFalse);
            expect(_cover(tester), cover);
          },
        );
      }
    });
  }

  testWidgets('turning the phone swaps line and card without an error', (
    tester,
  ) async {
    await _open(tester, size: _line);
    expect(find.byType(NowPlayingLyricLine), findsOneWidget);
    tester.view.physicalSize = const Size(844, 390);
    await tester.pump();
    expect(find.byType(NowPlayingLyricLine), findsNothing);
    expect(find.byType(LyricsCard), findsOneWidget);
    tester.view.physicalSize = _line;
    await tester.pump();
    expect(find.byType(NowPlayingLyricLine), findsOneWidget);
    expect(find.byType(LyricsCard), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
