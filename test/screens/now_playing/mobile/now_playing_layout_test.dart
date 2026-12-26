import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:hilody/src/lyrics/ui/translation/translation_placeholder.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/ui/flight_source.dart';
import 'package:hilody/src/playback/ui/sound/now_playing_sound_bar.dart';
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_stage.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart' show plainLyrics, syncedLyrics;
import '../../../lyrics/ui/translation/translation_ui_host.dart';
import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/icon_button_finders.dart';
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

  /// Lyrics on the card of the deck, not a line under the cover.
  bool card = false,
}) async {
  tester.view.padding = FakeViewPadding(top: bars.$1, bottom: bars.$2);
  tester.view.viewPadding = FakeViewPadding(top: bars.$1, bottom: bars.$2);
  addTearDown(tester.view.resetViewPadding);
  final host = await pumpPlayerPanel(
    tester,
    shellBody: const Center(child: Text('home page')),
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
    size: size,
    textScale: textScale,
  );
  if (card) {
    await host.container
        .read(lyricsNowPlayingPlaceProvider.notifier)
        .set(LyricsNowPlayingPlace.card);
  }
  await openNowPlaying(tester);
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
const _line = Size(390, 788);
const _card = Size(360, 584);

/// The line page fits over the pinned deck, which runs to the screen edge.
void _checkFold(WidgetTester tester, double height, [double bottom = 0]) {
  final deck = tester.getRect(find.byType(NowPlayingDeck));
  expect(deck.bottom, height);
  // What is painted is what the layout reserved for the row.
  final row = tester.widget<KBottomDeck>(find.byType(KBottomDeck)).row!;
  expect(deck.height, closeTo(27 + row + bottom, .001));
  expect(
    tester.getRect(find.byType(NowPlayingSoundBar)).bottom,
    lessThanOrEqualTo(deck.top + .000001),
  );
  expect(_page(tester).maxScrollExtent, closeTo(0, .000001));
}

void main() {
  for (final (size, bars, scale, line, side) in [
    (const Size(412, 915), (24.0, 24.0), 1.0, true, 326.0),
    (const Size(360, 800), (24.0, 24.0), 1.0, true, 263.0),
    (const Size(390, 844), (47.0, 34.0), 1.0, true, 274.0),
    (const Size(375, 667), (20.0, 0.0), 1.0, false, 254.0),
    (const Size(360, 640), (24.0, 24.0), 1.0, false, 199.0),
    (const Size(393, 873), (24.0, 24.0), 1.0, true, 289.0),
    (const Size(412, 915), (24.0, 24.0), 2.0, true, 224.0),
    (const Size(393, 873), (24.0, 24.0), 2.0, false, 307.0),
    (const Size(393, 873), (24.0, 13.5), 2.0, true, 193.0),
    (const Size(360, 800), (24.0, 24.0), 2.0, false, 293.0),
    (const Size(360, 640), (24.0, 24.0), 2.0, false, 140.0),
    (const Size(600, 960), (24.0, 24.0), 1.0, true, 380.0),
    (const Size(800, 1280), (24.0, 24.0), 1.0, true, 420.0),
    (const Size(900, 700), (0.0, 0.0), 1.0, true, 211.0),
    (const Size(800, 360), (24.0, 0.0), 1.0, false, 140.0),
  ]) {
    testWidgets(
      '${size.width} x ${size.height}, bars $bars, text ×$scale: '
      '${line ? 'line' : 'card'}, cover $side',
      (tester) async {
        await _open(tester, size: size, bars: bars, textScale: scale);
        expect(tester.takeException(), isNull);
        expect(
          find.byType(NowPlayingLyricLine),
          line ? findsOneWidget : findsNothing,
        );
        expect(lyricsDeck(), line ? findsNothing : findsOneWidget);
        expect(_cover(tester).width, closeTo(side, 1));
        expect(_cover(tester).height, closeTo(_cover(tester).width, 0.001));
        // Under 480 high the deck scrolls with the page; at the smallest cover
        // the page may be a little longer than the window.
        if (size.height < 480) {
          expect(_page(tester).maxScrollExtent, greaterThan(0));
        } else if (side > 140) {
          _checkFold(tester, size.height, bars.$2);
        } else {
          // The deck stays pinned and the sound bar scrolls up to above it.
          final deck = tester.getRect(find.byType(KBottomDeck));
          expect(deck.bottom, closeTo(size.height, 0.001));
          expect(_page(tester).maxScrollExtent, greaterThan(0));
          _page(tester).jumpTo(_page(tester).maxScrollExtent);
          await tester.pump();
          expect(tester.getRect(find.byType(KBottomDeck)), deck);
          expect(
            tester.getRect(find.byType(NowPlayingSoundBar)).bottom,
            lessThanOrEqualTo(deck.top + 0.001),
          );
        }
      },
      variant: size.width > size.height && size.height < 500
          // A phone this low shows the sideways page.
          ? TargetPlatformVariant.only(TargetPlatform.linux)
          : const DefaultTestVariant(),
    );
  }

  // The row of the card at large text, over each height of the system bar.
  // 49 is the row of one line; 89 stands only with the gap over the cover
  // given up to 8.
  for (final (size, top, rows) in [
    (const Size(360, 640), 24.0, [49.0, 49.0, 49.0, 49.0]),
    (const Size(360, 800), 24.0, [92.0, 49.0, 49.0, 49.0]),
    (const Size(393, 852), 40.0, [92.0, 89.0, 49.0, 49.0]),
    (const Size(393, 873), 24.0, [92.0, 92.0, 92.0, 92.0]),
    (const Size(412, 915), 24.0, [101.0, 92.0, 92.0, 92.0]),
  ]) {
    for (final (i, bottom) in [0.0, 24.0, 34.0, 48.0].indexed) {
      testWidgets('${size.width.toInt()} x ${size.height.toInt()}, bar '
          '$bottom, text ×2: the row is ${rows[i]}', (tester) async {
        await _open(
          tester,
          size: size,
          bars: (top, bottom),
          textScale: 2,
          card: true,
        );
        final deck = find.byType(KBottomDeck);
        expect(tester.widget<KBottomDeck>(deck).row ?? 49, rows[i]);
      });
    }
  }

  testWidgets('a body drag scrolls a low page, a cover swipe keeps the '
      'offset and reopening starts at the top', (tester) async {
    final host = await _open(
      tester,
      size: const Size(360, 470),
      bars: (24, 24),
    );
    await tester.drag(find.byType(NowPlayingCoverBox), const Offset(0, -40));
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
    panelState(tester).goTo(0);
    await tester.pump();
    await settlePanel(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
    await openNowPlaying(tester);
    expect(_page(tester).pixels, 0);
  });

  testWidgets('a keyboard opened over the page does not resize it', (
    tester,
  ) async {
    await _open(tester, size: const Size(360, 800), bars: (24, 24));
    // Height-limited here: a cover that lost the bottom bar would grow.
    final cover = _cover(tester);
    expect(cover.width, closeTo(263, 1));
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
    expect(lyricsDeck(), findsNothing);
    expect(_cover(tester), cover);
    expect(tester.getRect(find.byType(KMarqueeText).first), title);
    expect(tester.getRect(find.byType(PlayPauseButton)), controls);
    expect(tester.takeException(), isNull);
  });

  for (final width in [360.0, 393.0]) {
    for (final scale in [1.0, 1.1, 1.15, 1.3, 1.5, 2.0]) {
      // The scroll page's own test goes through every half dp; here the real
      // blocks must be as high as the page says they are.
      testWidgets('the line page fits over the deck: $width wide, '
          'text ×$scale', (tester) async {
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
        // A row that shrank let go of its queries: their zero timers.
        await tester.pump(const Duration(milliseconds: 1));
        expect(lines, greaterThan(0));
        expect(cards, greaterThan(0));
        expect(tester.takeException(), isNull);
      });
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
          ('deck', find.byType(NowPlayingDeck)),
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

      // The deck's lyrics page shows no translation.
      if (mode == 'line') {
        testWidgets('a translation that is turned on, awaited '
            'and shown keeps every block in place', (tester) async {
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
      }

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

      testWidgets('the queue flight returns to the cover', (tester) async {
        await _open(tester, size: size);
        if (mode == 'card') await showNextPage(tester);
        final cover = _cover(tester);
        final flight = tester
            .widget<MobileNowPlaying>(find.byType(MobileNowPlaying))
            .flight;
        expect(flight.rectOf(FlightPiece.cover), cover);
        await tester.tap(byQueueCard());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byType(QueueStage), findsOneWidget);
        expect(flight.hidden.value, isTrue);
        expect(flight.rectOf(FlightPiece.cover), cover);
        await tester.binding.handlePopRoute();
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(QueueStage), findsNothing);
        expect(flight.hidden.value, isFalse);
        expect(_cover(tester), cover);
      });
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
    expect(lyricsDeck(), findsOneWidget);
    tester.view.physicalSize = _line;
    await tester.pump();
    expect(find.byType(NowPlayingLyricLine), findsOneWidget);
    expect(lyricsDeck(), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
