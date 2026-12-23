import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/ask_ai_target.dart';
import 'package:hilody/src/library/ui/menus/ask_ai_entry.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/lyrics_cover_side_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:hilody/src/playback/domain/now_playing_cover.dart';
import 'package:hilody/src/playback/state/sleep_timer_provider.dart';
import 'package:hilody/src/playback/ui/playback_waveform_seek_bar.dart';
import 'package:hilody/src/screens/now_playing/ui/favorite_button.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swiper.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_arc_column.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover_sides.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_title_row.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart' show syncedLyrics;
import '../../../playback/support/ui_host.dart';
import '../../../playback/ui/sleep_timer/sleep_timer_modal_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';

const _top = 24.0;
const _bottom = 24.0;

class _Ask implements AskAiEntry {
  int asked = 0;

  @override
  Future<void> ask(BuildContext context, AskAiTarget target) async => asked++;
}

Future<UiHost> _open(
  WidgetTester tester, {
  Size size = const Size(393, 873),
  double textScale = 1,
  bool reduceMotion = false,
  NowPlayingCoverKind kind = NowPlayingCoverKind.arc,
  LyricsNowPlayingPlace place = LyricsNowPlayingPlace.under,
  TrackLyrics? lyrics,
  List<Override> overrides = const [],
}) async {
  tester.view.padding = const FakeViewPadding(top: _top, bottom: _bottom);
  tester.view.viewPadding = const FakeViewPadding(top: _top, bottom: _bottom);
  addTearDown(tester.view.reset);
  final host = await pumpPlayerPanel(
    tester,
    size: size,
    textScale: textScale,
    reduceMotion: reduceMotion,
    shellBody: const Center(child: Text('home page')),
    overrides: [
      playingLyricsLineProvider.overrideWithValue(3),
      playingLyricsProvider.overrideWithValue(
        PlayingLyrics(lyrics: lyrics ?? LyricsShown(syncedLyrics(40))),
      ),
      ...overrides,
    ],
  );
  await host.run(tester, () async {
    await host.container.read(nowPlayingCoverProvider.notifier).set(kind);
    await host.container
        .read(lyricsNowPlayingPlaceProvider.notifier)
        .set(place);
  });
  await openNowPlaying(tester);
  await settleIo(tester);
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
  return host;
}

/// A playing bar never settles: a fixed number of frames instead.
Future<void> _frames(WidgetTester tester, [int ms = 800]) async {
  for (var t = 0; t < ms; t += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

final _bar = find.byType(PlaybackWaveformSeekBar);

ArcGeometry? _arc(WidgetTester tester) => _bar.evaluate().isEmpty
    ? null
    : tester.widget<PlaybackWaveformSeekBar>(_bar).arc;

Rect _title(WidgetTester tester) =>
    tester.getRect(find.byType(NowPlayingTitleRow));

void main() {
  for (final size in const [Size(393, 873), Size(360, 800)]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets('is drawn at $size, text $scale', (tester) async {
        await _open(tester, size: size, textScale: scale);
        expect(tester.takeException(), isNull);
        final arc = _arc(tester)!;
        final column = tester.getRect(find.byType(NowPlayingArcColumn));
        final play = tester.getRect(find.byType(KTransportRow));
        expect(column.bottom, lessThanOrEqualTo(play.top - 12));
        expect(column.right, size.width - 16);
        expect(column.top, greaterThanOrEqualTo(arc.edgeAt(size.width - 64)));
        // Room for the bar that comes out under the text.
        final format = tester.getRect(find.byType(KTimeRow));
        expect(format.bottom + 34 + 12, lessThanOrEqualTo(play.top + 0.5));
        expect(_title(tester).right, lessThanOrEqualTo(column.left - 12));
      });
    }
  }

  testWidgets('the picture runs from the top edge, the bar lies on it', (
    tester,
  ) async {
    await _open(tester);
    final arc = _arc(tester)!;
    expect(arc.width, 393);
    final picture = tester.getRect(find.byType(CoverSwiper));
    expect((picture.left, picture.top), (0, 0));
    expect(picture.height, arc.coverHeight);
    expect(tester.getRect(_bar).top, 0);
    expect(tester.getRect(_bar).height, arc.barHeight);
    expect(find.byType(KGroundFade), findsNothing);
    expect(find.byType(KStatusScrim), findsOneWidget);
    expect(find.byType(NowPlayingLyricLine), findsOneWidget);
    expect(find.byIcon(KIcons.moreVert), findsOneWidget);
    expect(find.byType(FavoriteButton), findsOneWidget);
  });

  for (final (name, size, scale) in const [
    ('a short window', Size(360, 640), 1.0),
    ('large text', Size(360, 700), 2.0),
  ]) {
    testWidgets('gives way to the full bleed in $name', (tester) async {
      await _open(tester, size: size, textScale: scale);
      expect(tester.takeException(), isNull);
      expect(_arc(tester), isNull);
      expect(find.byType(NowPlayingArcColumn), findsNothing);
      expect(find.byType(KGroundFade), findsOneWidget);
    });
  }

  testWidgets('a window wider than high draws the square', (tester) async {
    await _open(tester, size: const Size(873, 393));
    expect(_arc(tester), isNull);
    expect(find.byType(KGroundFade), findsNothing);
    expect(find.byType(KStatusScrim), findsNothing);
  });

  testWidgets('the other kinds draw no arc', (tester) async {
    await _open(tester, kind: NowPlayingCoverKind.bleed);
    expect(_arc(tester), isNull);
    expect(find.byType(NowPlayingArcColumn), findsNothing);
  });

  testWidgets('lyrics on the card take the block away', (tester) async {
    await _open(tester, place: LyricsNowPlayingPlace.card);
    expect(_arc(tester), isNotNull);
    expect(find.byType(NowPlayingLyricLine), findsNothing);
    expect(
      tester.widget<NowPlayingDeck>(find.byType(NowPlayingDeck)).lyricsPage,
      isTrue,
    );
  });

  testWidgets('the column: Ask AI only with a chat, its place kept', (
    tester,
  ) async {
    await _open(tester);
    expect(find.byIcon(KIcons.ai), findsNothing);
    final timer = tester.getCenter(find.byIcon(KIcons.sleepTimer));
    final ask = _Ask();
    await tester.pumpWidget(const SizedBox());
    await _open(tester, overrides: [askAiEntryProvider.overrideWithValue(ask)]);
    expect(tester.getCenter(find.byIcon(KIcons.sleepTimer)), timer);
    for (final icon in [KIcons.ai, KIcons.sleepTimer, KIcons.moreVert]) {
      final button = find.ancestor(
        of: find.byIcon(icon),
        matching: find.byType(KIconButton),
      );
      expect(tester.getSize(button), const Size(48, 48));
    }
    await tester.tap(find.byIcon(KIcons.ai));
    await tester.pump();
    expect(ask.asked, 1);
  });

  testWidgets('a running sleep timer is marked and named', (tester) async {
    final host = await _open(
      tester,
      overrides: [sleepTimerProvider.overrideWith(FakeSleepTimer.new)],
    );
    KIconButton button() => tester.widget(
      find.ancestor(
        of: find.byIcon(KIcons.sleepTimer),
        matching: find.byType(KIconButton),
      ),
    );
    expect(button().badgeDot, isFalse);
    final off = button().tooltip;
    (host.container.read(sleepTimerProvider.notifier) as FakeSleepTimer).set(
      runningMinutes(),
    );
    await tester.pump();
    expect(button().badgeDot, isTrue);
    expect(button().tooltip, isNot(off));
  });

  testWidgets('the text moves down with the bar and back', (tester) async {
    await _open(tester);
    final rest = _title(tester).top;
    final column = tester.getRect(find.byType(NowPlayingArcColumn));
    final track = _arc(tester)!.track(0);
    await tester.tapAt(track.point(0.5));
    await _frames(tester);
    expect(_title(tester).top, rest + 34);
    expect(tester.getRect(find.byType(NowPlayingArcColumn)), column);
    await tester.pump(const Duration(seconds: 2));
    await _frames(tester);
    expect(_title(tester).top, rest);
  });

  testWidgets('reduced motion keeps the text where it is', (tester) async {
    await _open(tester, reduceMotion: true);
    final rest = _title(tester).top;
    await tester.tapAt(_arc(tester)!.track(0).point(0.5));
    await _frames(tester);
    expect(_title(tester).top, rest);
    // It already leaves the room of the bar that comes out.
    final arc = _arc(tester)!;
    expect(rest, greaterThanOrEqualTo(arc.lowestOver(24, 293) + 16 + 34));
  });

  testWidgets('a hold on the bar never opens the lyrics of the cover', (
    tester,
  ) async {
    final host = await _open(tester, place: LyricsNowPlayingPlace.cover);
    host.container.read(lyricsCoverSideProvider.notifier).turn();
    await _frames(tester);
    final arc = _arc(tester)!;
    final sides = tester.widget<NowPlayingCoverSides>(
      find.byType(NowPlayingCoverSides),
    );
    expect(sides.onOpenLyrics, isNotNull);
    final list = tester.getRect(
      find.descendant(
        of: find.byType(NowPlayingCoverSides),
        matching: find.byType(Scrollable),
      ),
    );
    expect(list.bottom, lessThanOrEqualTo(nowPlayingArcCoverRoom(arc)));
    expect(list.top, greaterThanOrEqualTo(_top));
    await tester.longPressAt(arc.track(0).point(0.5));
    await _frames(tester);
    expect(find.byType(NowPlayingCoverSides), findsOneWidget);
    expect(host.container.read(lyricsCoverSideProvider), isTrue);
  });

  testWidgets('a tap on the bar does not turn the cover', (tester) async {
    final host = await _open(tester, place: LyricsNowPlayingPlace.cover);
    final spot = _arc(tester)!.track(0).point(0.5);
    for (final up in [false, true]) {
      if (up) host.container.read(lyricsCoverSideProvider.notifier).turn();
      await _frames(tester);
      await tester.tapAt(spot);
      await _frames(tester);
      expect(host.container.read(lyricsCoverSideProvider), up);
    }
    // Under the lyrics and off the band, a tap still turns it.
    await tester.tapAt(const Offset(60, 320));
    await _frames(tester);
    expect(host.container.read(lyricsCoverSideProvider), isFalse);
  });

  testWidgets('the flight starts and ends on the round edge', (tester) async {
    await _open(tester);
    final look = nowPlayingFlightLook(
      Theme.of(tester.element(_bar)).textTheme,
      arc: _arc(tester),
    );
    expect(look.coverArc, _arc(tester));
    expect(look.coverRadius, BorderRadius.zero);
    final arc = _arc(tester)!;
    final box = Size(arc.width, arc.coverHeight);
    final round = arcFlightPath(arc, box, 0, BorderRadius.zero);
    for (final x in [1.0, 100.0, 250.0, 392.0]) {
      expect(round.contains(Offset(x, arc.edgeAt(x) - 1.5)), isTrue);
      expect(round.contains(Offset(x, arc.edgeAt(x) + 1.5)), isFalse);
    }
    const radius = BorderRadius.all(Radius.circular(8));
    final flat = arcFlightPath(arc, box, 1, radius);
    expect(flat.getBounds(), Offset.zero & box);
    expect(flat.contains(Offset(200, box.height - 1)), isTrue);
    expect(flat.contains(const Offset(1, 1)), isFalse);
  });

  testWidgets('a flight takes the shade, rim and shadow with the cover', (
    tester,
  ) async {
    await _open(tester);
    expect(find.byType(KStatusScrim), findsOneWidget);
    expect(find.byType(CustomPaint, skipOffstage: false), findsWidgets);
    final drag = await tester.startGesture(const Offset(200, 560));
    for (var i = 0; i < 6; i++) {
      await drag.moveBy(const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // The flying cover draws its own.
    final page = find.descendant(
      of: find.byType(NowPlayingScrollPage),
      matching: find.byType(KStatusScrim),
    );
    expect(page, findsNothing);
    await drag.cancel();
    await _frames(tester);
  });
}
