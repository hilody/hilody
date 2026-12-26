import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/ui/lyrics_body.dart';
import 'package:hilody/src/lyrics/ui/lyrics_line.dart';
import 'package:hilody/src/lyrics/ui/now_playing_deck_lyrics.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_state.dart';
import 'package:hilody/src/lyrics/ui/style/route_look.dart';
import 'package:hilody/src/lyrics/ui/style/route_row.dart';
import 'package:hilody/src/lyrics/ui/style/route_train.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../lyric_playback.dart';
import '../lyrics_ui_host.dart';
import '../translation/translation_ui_host.dart';

/// Lines 4 s apart, the second long enough to wrap, a stretch of 10 s, then
/// more lines.
final _song = Lyrics(
  lines: [
    for (final (s, t) in [
      (0, 'Line 0'),
      (
        4,
        'Line 1 is a long line that has to wrap onto more rows than one does',
      ),
      (8, ''),
      (18, 'Line 3'),
      (22, 'Line 4'),
      (26, 'Line 5'),
    ])
      LyricLine(Duration(seconds: s), t),
  ],
  synced: true,
  origin: LyricsOrigin.tag,
);

/// A second without words between the first two lines: no row is shown for it.
final _shortStretch = Lyrics(
  lines: [
    for (final (s, t) in [(0, 'A'), (4, ''), (5, 'B'), (9, 'C')])
      LyricLine(Duration(seconds: s), t),
  ],
  synced: true,
  origin: LyricsOrigin.tag,
);

Finder _row(int i) =>
    find.byWidgetPredicate((w) => w is LyricsLine && w.index == i);

RouteTrainPainter _painter(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find.descendant(
                of: find.byKey(routeTrainKey),
                matching: find.byType(CustomPaint),
              ),
            )
            .painter!
        as RouteTrainPainter;

RouteStationPainter _station(WidgetTester tester, int i) =>
    tester
            .widget<CustomPaint>(
              find.descendant(
                of: _row(i),
                matching: find.byKey(routeStationKey),
              ),
            )
            .painter!
        as RouteStationPainter;

/// Where the train is, on the screen.
Offset? _train(WidgetTester tester) {
  final drawn = _painter(tester).train.drawn;
  if (drawn == null) return null;
  return tester.getTopLeft(find.byKey(routeTrainKey)) + drawn;
}

/// How far down row [i] the train is, from its station, as a share of the row.
double _share(WidgetTester tester, int i) {
  final rect = tester.getRect(_row(i));
  return (_train(tester)!.dy - rect.top - _painter(tester).station(i)) /
      rect.height;
}

/// The colour [text] is drawn in.
Color? _color(WidgetTester tester, String text) => tester
    .widget<RichText>(
      find.descendant(
        of: find.text(text, findRichText: true),
        matching: find.byType(RichText),
        matchRoot: true,
      ),
    )
    .text
    .style
    ?.color;

ColorScheme _scheme(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(LyricsBody))).colorScheme;

/// Readings for the lines of [_song]: furigana where [ruby], a reading line
/// where [text].
Override _readings({
  List<String> ruby = const [],
  List<String> text = const [],
}) => lyricsReadingProvider.overrideWith(
  (ref, key) => AsyncData(
    LyricsReading(
      source: const InlineReadingSource(),
      language: 'ja',
      byText: {
        for (final line in {...ruby, ...text})
          line: LineReading(
            ruby: [
              if (ruby.contains(line))
                const RubySpan(start: 0, end: 4, text: 'ruby'),
            ],
            text: text.contains(line) ? 'reading' : null,
          ),
      },
    ),
  ),
);

void main() {
  late LyricsUiHost host;
  late LyricPlayback playback;

  Future<void> open(
    WidgetTester tester, {
    Lyrics? lyrics,
    int line = 0,
    int at = 0,
    bool playing = false,
    LyricsAlign align = LyricsAlign.style,
    KLyricsSurface surface = KLyricsSurface.screen,
    Size size = const Size(400, 800),
    double textScale = 1,
    bool disableAnimations = false,
    bool translation = false,
    bool replace = false,
    List<Override> extra = const [],
  }) async {
    playback = LyricPlayback();
    addTearDown(playback.dispose);
    playback
      ..playing.value = playing
      ..report(at);
    host = LyricsUiHost(
      lyrics: LyricsShown(lyrics ?? _song),
      line: line,
      extra: [
        ...playback.overrides,
        ...extra,
        if (translation) ...translationOverrides(target: 'vi'),
      ],
    );
    final c = host.container;
    await c
        .read(lyricsStyleChoiceProvider.notifier)
        .set(BuiltinLyricsStyle(LyricsStyle.route));
    await c.read(lyricsAlignProvider.notifier).set(align);
    if (translation) await turnTranslationOn(c, replace: replace);
    await host.pump(
      tester,
      LyricsBody(surface: surface),
      size: size,
      textScale: textScale,
      disableAnimations: disableAnimations,
    );
    await settleScroll(tester);
  }

  Future<void> report(WidgetTester tester, int ms) async {
    playback.report(ms);
    await tester.pump(const Duration(milliseconds: 40));
  }

  for (final (name, line, start, end) in [
    ('a line of one row', 0, 0, 4000),
    ('a line that wraps', 1, 4000, 8000),
    ('a music-only stretch', 2, 8000, 18000),
  ]) {
    testWidgets('the train is at the start, middle and end of $name', (
      tester,
    ) async {
      await open(tester, line: line, at: start);
      expect(_share(tester, line), moreOrLessEquals(0, epsilon: .01));
      await report(tester, (start + end) ~/ 2);
      expect(_share(tester, line), moreOrLessEquals(.5, epsilon: .01));
      await report(tester, end);
      expect(_share(tester, line), moreOrLessEquals(1, epsilon: .01));
    });
  }

  for (final (name, ruby) in [
    ('the first and third lines', ['Line 0', 'Line 3']),
    ('the fourth line', ['Line 4']),
  ]) {
    testWidgets('the train ends on the next station, readings above $name', (
      tester,
    ) async {
      await open(tester, extra: [_readings(ruby: ruby)]);
      // Line 2 is the music-only stretch.
      for (final (line, end) in [
        (0, 4000),
        (1, 8000),
        (2, 18000),
        (3, 22000),
      ]) {
        host.setLine(line);
        await settleScroll(tester);
        await report(tester, end);
        final next =
            tester.getTopLeft(_row(line + 1)).dy +
            _painter(tester).station(line + 1);
        expect(_train(tester)!.dy, moreOrLessEquals(next, epsilon: .01));
        final rail = _station(tester, line);
        expect(rail.next, _painter(tester).station(line + 1));
      }
      // The track under the last station reached ends on the next one too.
      final row = find.descendant(
        of: _row(3),
        matching: find.byKey(routeStationKey),
      );
      final size = tester.getSize(row);
      final rail = _station(tester, 3);
      final x = rail.trackX(size.width);
      expect(
        row,
        paints..rect(
          rect: Rect.fromLTRB(
            x - 3,
            rail.station,
            x + 3,
            size.height + _painter(tester).station(4),
          ),
        ),
      );
    });
  }

  testWidgets('a line with only its own time moves the train as it plays', (
    tester,
  ) async {
    await open(tester, playing: true);
    await report(tester, 700);
    final before = _train(tester)!.dy;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(_train(tester)!.dy, greaterThan(before + 5));
    playback.playing.value = false;
    await tester.pump();
  });

  testWidgets('the last line has no track on and the train waits', (
    tester,
  ) async {
    await open(tester, line: 5, at: 30000);
    expect(_station(tester, 5).last, isTrue);
    expect(_station(tester, 4).last, isFalse);
    expect(_share(tester, 5), moreOrLessEquals(0, epsilon: .01));
  });

  testWidgets('a drag keeps the train on its row, gone once the row is', (
    tester,
  ) async {
    final lyrics = syncedLyrics(60);
    await open(tester, lyrics: lyrics, line: 10, at: 42000);
    final share = _share(tester, 10);
    await tester.drag(find.byType(LyricsBody), const Offset(0, -120));
    await tester.pump();
    expect(_share(tester, 10), moreOrLessEquals(share, epsilon: .01));
    await tester.drag(find.byType(LyricsBody), const Offset(0, -2000));
    await tester.pump();
    expect(_train(tester), isNull);
  });

  testWidgets('a translation arriving while paused moves the train with it', (
    tester,
  ) async {
    await open(tester, line: 1, at: 6000, translation: true);
    final height = tester.getSize(_row(1)).height;
    host.container
        .read(viewBox.notifier)
        .set(
          readyView({
            for (final line in _song.lines)
              if (!line.isGap) line.text: 'Một bản dịch đủ dài để thêm hàng',
          }),
        );
    await settleScroll(tester);
    expect(tester.getSize(_row(1)).height, greaterThan(height));
    expect(_share(tester, 1), moreOrLessEquals(.5, epsilon: .01));
  });

  for (final replace in [false, true]) {
    testWidgets(
      'rows added to the sung line keep onSurface, replace: $replace',
      (tester) async {
        final lyrics = Lyrics(
          lines: const [
            LyricLine(
              Duration.zero,
              'Line 0',
              words: [LyricWord(Duration.zero, Duration(seconds: 2), 0, 6)],
            ),
            LyricLine(Duration(seconds: 4), 'Line 1'),
          ],
          synced: true,
          origin: LyricsOrigin.tag,
        );
        for (final words in [false, true]) {
          await open(
            tester,
            lyrics: words ? lyrics : null,
            translation: true,
            replace: replace,
            extra: [
              _readings(ruby: ['Line 0'], text: ['Line 0']),
            ],
          );
          host.container
              .read(viewBox.notifier)
              .set(readyView({'Line 0': 'Dòng'}));
          await settleScroll(tester);
          final ink = _scheme(tester).onSurface;
          final faint = ink.withValues(alpha: .64);
          // Full once it is swept: a reading line without segments is not.
          final swept = words ? ink : faint;
          expect(_color(tester, 'reading'), faint);
          if (replace) {
            expect(_color(tester, 'Line 0'), swept);
            // The translation has taken the line's place and its colour.
            expect(_color(tester, 'Dòng'), _scheme(tester).primary);
          } else {
            expect(_color(tester, 'Dòng'), faint);
            expect(
              tester.widget<KRubyText>(find.byType(KRubyText)).rubyColor,
              swept,
            );
          }
          await tester.pumpWidget(const SizedBox());
        }
      },
    );
  }

  testWidgets('the sung name is in the accent colour', (tester) async {
    await open(tester);
    expect(_scheme(tester).primary, isNot(_scheme(tester).onSurface));
    expect(_color(tester, 'Line 0'), _scheme(tester).primary);
  });

  testWidgets('other names are as faint as the dim setting says', (
    tester,
  ) async {
    await open(tester);
    for (final (dim, alpha) in [
      (LyricsDim.light, .7),
      (LyricsDim.strong, .58),
      (LyricsDim.off, 1.0),
    ]) {
      await host.container.read(lyricsDimProvider.notifier).set(dim);
      await settleScroll(tester);
      expect(
        _color(tester, 'Line 3'),
        _scheme(tester).onSurface.withValues(alpha: alpha),
        reason: dim.name,
      );
    }
  });

  testWidgets('other names are drawn smaller than the room they have', (
    tester,
  ) async {
    await open(tester);
    double drawn(String text) {
      final name = find.text(text, findRichText: true);
      return tester.getRect(name).width / tester.getSize(name).width;
    }

    expect(drawn('Line 0'), moreOrLessEquals(1, epsilon: .001));
    expect(drawn('Line 3'), moreOrLessEquals(.8, epsilon: .001));
  });

  testWidgets('a smaller centred name keeps its top', (tester) async {
    await open(tester, align: LyricsAlign.center);
    double down(int i) =>
        tester.getTopLeft(find.text('Line $i', findRichText: true)).dy -
        tester.getTopLeft(_row(i)).dy;
    expect(down(3), moreOrLessEquals(down(0), epsilon: .01));
  });

  testWidgets('a stanza sung again says so and has a double station', (
    tester,
  ) async {
    await open(
      tester,
      lyrics: Lyrics(
        lines: [
          for (final (s, t) in [(0, 'La'), (4, ''), (6, 'La')])
            LyricLine(Duration(seconds: s), t),
        ],
        synced: true,
        origin: LyricsOrigin.tag,
      ),
    );
    expect(find.text(AppLocalizationsEn().lyricsRouteAgain(2)), findsOneWidget);
    expect(_station(tester, 0).hub, isFalse);
    expect(_station(tester, 2).hub, isTrue);
  });

  testWidgets('the track of a music-only stretch is dashed', (tester) async {
    await open(tester);
    final row = find.descendant(
      of: _row(2),
      matching: find.byKey(routeStationKey),
    );
    final rail = _station(tester, 2);
    final length = tester.getSize(row).height + rail.next - rail.station;
    expect(row, paintsExactlyCountTimes(#drawRect, (length / 14).ceil()));
  });

  testWidgets('a blank line ending the song keeps the train at the last name', (
    tester,
  ) async {
    await open(
      tester,
      lyrics: Lyrics(
        lines: [
          for (final (s, t) in [(0, 'A'), (4, 'B'), (8, '')])
            LyricLine(Duration(seconds: s), t),
        ],
        synced: true,
        origin: LyricsOrigin.tag,
      ),
      line: 1,
      at: 6000,
    );
    expect(_share(tester, 1), moreOrLessEquals(0, epsilon: .01));
  });

  testWidgets(
    'the train reaches the next station as its line starts, over a short stretch',
    (tester) async {
      await open(tester, lyrics: _shortStretch, at: 2500);
      expect(_share(tester, 0), moreOrLessEquals(.5, epsilon: .01));
      final sung = _color(tester, 'A');
      host.setLine(1);
      await report(tester, 4500);
      expect(_share(tester, 0), moreOrLessEquals(.9, epsilon: .01));
      expect(_color(tester, 'A'), sung);
      host.setLine(2);
      await report(tester, 5000);
      await settleScroll(tester);
      expect(_share(tester, 2), moreOrLessEquals(0, epsilon: .01));
    },
  );

  testWidgets('a mouse over another line brings its name up', (tester) async {
    await open(tester);
    final ink = _scheme(tester).onSurface;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    Future<void> over(Offset at) async {
      await mouse.moveTo(at);
      await settleScroll(tester);
    }

    await over(tester.getCenter(_row(3)));
    expect(_color(tester, 'Line 3'), ink);
    await over(Offset.zero);
    expect(_color(tester, 'Line 3'), ink.withValues(alpha: .7));
    final sung = _color(tester, 'Line 0');
    await over(tester.getCenter(_row(0)));
    expect(_color(tester, 'Line 0'), sung);
  });

  testWidgets('a seek back leaves the later stations not reached', (
    tester,
  ) async {
    await open(tester, line: 4);
    expect(_station(tester, 3).passed, isTrue);
    expect(_station(tester, 4).reached, isTrue);
    host.setLine(1);
    await settleScroll(tester);
    expect(_station(tester, 0).passed, isTrue);
    expect(_station(tester, 1).passed, isFalse);
    for (final i in [3, 4]) {
      expect(_station(tester, i).reached, isFalse, reason: 'row $i');
      expect(_station(tester, i).passed, isFalse, reason: 'row $i');
    }
  });

  testWidgets('sixty frames build no row and draw the train only per pixel', (
    tester,
  ) async {
    await open(tester, playing: true);
    await report(tester, 700);
    final rows = <int, Element>{
      for (var i = 0; i < 4; i++) i: tester.element(_row(i)),
    };
    var built = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (rows.containsValue(element) || element.widget is RouteRow) built++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    final train = _painter(tester).train;
    final paints = train.paints;
    final from = train.drawn!.dy;
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    debugOnRebuildDirtyWidget = null;
    expect(built, 0);
    expect(train.paints, greaterThan(paints));
    expect(
      train.paints - paints,
      lessThanOrEqualTo(((train.drawn!.dy - from) / train.pixel).ceil()),
    );
    playback.playing.value = false;
    await tester.pump();
  });

  testWidgets('paused: no frame is asked for', (tester) async {
    await open(tester, line: 1, at: 5000);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    final paints = _painter(tester).train.paints;
    await tester.pump(const Duration(seconds: 2));
    expect(_painter(tester).train.paints, paints);
  });

  testWidgets('reduced motion: the train waits at the station, no clock', (
    tester,
  ) async {
    await open(tester, at: 100, playing: true, disableAnimations: true);
    await report(tester, 2000);
    expect(_share(tester, 0), moreOrLessEquals(0, epsilon: .01));
    final paints = _painter(tester).train.paints;
    await tester.pump(const Duration(seconds: 1));
    expect(_painter(tester).train.paints, paints);
    expect(tester.binding.hasScheduledFrame, isFalse);
    // A timer left running fails the test on its own.
  });

  testWidgets('the next line leaves every row as tall as it was', (
    tester,
  ) async {
    await open(tester);
    final heights = [for (var i = 0; i < 4; i++) tester.getSize(_row(i))];
    host.setLine(1);
    await settleScroll(tester);
    expect([for (var i = 0; i < 4; i++) tester.getSize(_row(i))], heights);
  });

  Future<void> card(
    WidgetTester tester, {
    bool visible = true,
    bool disableAnimations = false,
    double textScale = 1,
    bool translation = false,
    Lyrics? song,
    int line = 0,
    int at = 0,
  }) async {
    playback = LyricPlayback();
    addTearDown(playback.dispose);
    playback
      ..playing.value = true
      ..report(at);
    final lyrics = LyricsShown(song ?? _song);
    host = LyricsUiHost(
      lyrics: lyrics,
      line: line,
      extra: [
        ...playback.overrides,
        if (translation) ...translationOverrides(target: 'vi'),
      ],
    );
    await host.container
        .read(lyricsStyleChoiceProvider.notifier)
        .set(BuiltinLyricsStyle(LyricsStyle.route));
    final playing = PlayingLyrics(
      entryId: 1,
      trackId: const TrackId(1),
      lyrics: lyrics,
    );
    await host.pump(
      tester,
      Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 312,
          height: 200,
          child: DeckLyrics(
            playing: playing,
            state: NowPlayingLyricState.of(AppLocalizationsEn(), playing),
            size: const Size(312, 200),
            visible: visible,
          ),
        ),
      ),
      textScale: textScale,
      disableAnimations: disableAnimations,
    );
    await tester.pump();
    if (translation) {
      host.container.read(viewBox.notifier).set(readyView({'Line 0': 'Dòng'}));
      await turnTranslationOn(host.container);
      await tester.pump();
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
  }

  RouteLegPainter leg(WidgetTester tester) =>
      tester.widget<CustomPaint>(find.byKey(deckLegKey)).painter!
          as RouteLegPainter;

  testWidgets('the card runs the train on a leg, over the next line', (
    tester,
  ) async {
    await card(tester);
    expect(find.text('0:04'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 900));
    expect(leg(tester).share, greaterThan(.15));
    playback.playing.value = false;
    await tester.pump();
  });

  testWidgets('the card waits on a last line that a blank one ends', (
    tester,
  ) async {
    await card(
      tester,
      song: Lyrics(
        lines: [
          for (final (s, t) in [(0, 'A'), (4, 'B'), (8, '')])
            LyricLine(Duration(seconds: s), t),
        ],
        synced: true,
        origin: LyricsOrigin.tag,
      ),
      line: 1,
      at: 6000,
    );
    await tester.pump(const Duration(milliseconds: 900));
    expect(leg(tester).share, 0);
    playback.playing.value = false;
    await tester.pump();
  });

  testWidgets('the card keeps the line and its leg over a short stretch', (
    tester,
  ) async {
    await card(tester, song: _shortStretch, line: 1, at: 4500);
    expect(find.text('A'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
    expect(leg(tester).line, _shortStretch.lines.first);
    expect(leg(tester).end, const Duration(seconds: 5));
    playback.playing.value = false;
    await tester.pump();
  });

  testWidgets('a hidden or still card asks for no frame', (tester) async {
    for (final still in [false, true]) {
      await card(tester, visible: still, disableAnimations: still);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(const Duration(seconds: 1));
      expect(leg(tester).share, 0);
      await tester.pumpWidget(const SizedBox());
    }
    // A timer left running fails the test on its own.
  });

  testWidgets('large text draws the words, without the leg', (tester) async {
    await card(tester, translation: true);
    expect(find.text('Dòng'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await card(tester, textScale: 2, translation: true);
    expect(find.text('Dòng'), findsOneWidget);
    expect(find.byKey(deckLegKey), findsNothing);
    expect(find.text('0:04'), findsNothing);
    playback.playing.value = false;
    await tester.pump();
  });

  testWidgets('the sung station stands 34 percent down', (tester) async {
    await open(tester, lyrics: syncedLyrics(60), line: 30);
    final view = tester.getRect(find.byType(LyricsBody));
    expect(
      tester.getRect(_row(30)).top - view.top,
      moreOrLessEquals(view.height * .34, epsilon: 1),
    );
  });

  testWidgets('a stretch counts its seconds, then leaves only the station', (
    tester,
  ) async {
    await open(tester, line: 2, at: 12000);
    expect(find.text('6 s'), findsOneWidget);
    expect(tester.getSize(_row(2)).height, greaterThanOrEqualTo(100));
    host.setLine(3);
    await settleScroll(tester);
    expect(find.text('6 s'), findsNothing);
    expect(find.text('10 s'), findsNothing);
    expect(find.textContaining('Nhạc dạo'), findsNothing);
  });

  testWidgets('the seconds of a stretch stand level with its station', (
    tester,
  ) async {
    await open(tester, line: 2, at: 12000);
    expect(
      tester.getCenter(find.text('6 s')).dy - tester.getTopLeft(_row(2)).dy,
      moreOrLessEquals(_station(tester, 2).station, epsilon: .5),
    );
  });

  testWidgets('centred, the seconds of a stretch stand under its station', (
    tester,
  ) async {
    await open(tester, line: 2, at: 12000, align: LyricsAlign.center);
    final text = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('6 s'),
        matching: find.byType(RichText),
        matchRoot: true,
      ),
    );
    final drawn = text
        .getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 3),
        )
        .map((box) => box.toRect())
        .reduce((a, b) => a.expandToInclude(b));
    expect(
      text.localToGlobal(drawn.center).dx,
      moreOrLessEquals(tester.getCenter(_row(2)).dx, epsilon: 1),
    );
  });

  testWidgets('semantics has the lines, not the track, train or times', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    expect(
      tester.getSemantics(
        find.descendant(of: _row(0), matching: find.byType(InkWell)),
      ),
      isSemantics(label: 'Line 0', isButton: true, isSelected: true),
    );
    expect(find.bySemanticsLabel(RegExp(r'\d:\d\d')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(routeTrainKey),
        matching: find.byType(Semantics),
      ),
      findsNothing,
    );
    handle.dispose();
  });

  testWidgets('the time column grows with the text, the track after it', (
    tester,
  ) async {
    await open(tester, textScale: 1.5);
    final column = find
        .ancestor(of: find.text('0:04'), matching: find.byType(SizedBox))
        .first;
    expect(tester.getSize(column).width, moreOrLessEquals(60, epsilon: .01));
    expect(
      _train(tester)!.dx - tester.getTopRight(column).dx,
      moreOrLessEquals(6 + 28 / 2, epsilon: .01),
    );
  });

  testWidgets('centred, 200 percent: the track goes on below the seconds', (
    tester,
  ) async {
    await open(
      tester,
      line: 2,
      at: 12000,
      align: LyricsAlign.center,
      textScale: 2,
    );
    final row = tester.getRect(_row(2));
    final rail = _station(tester, 2);
    final (top, _) = routeRail(
      height: row.height,
      station: rail.station,
      next: rail.next,
      centered: true,
      gap: true,
    ).last;
    expect(tester.getRect(find.text('6 s')).bottom, lessThan(row.top + top));
  });

  testWidgets('centred, 200 percent, 320 wide: nothing overflows or covers', (
    tester,
  ) async {
    await open(
      tester,
      line: 1,
      at: 5000,
      align: LyricsAlign.center,
      size: const Size(320, 800),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('0:04'), findsNothing);
    final words = tester.getRect(
      find.textContaining('Line 1 is a long', findRichText: true),
    );
    final station = tester.getRect(_row(1)).top + _painter(tester).station(1);
    expect(words.top, greaterThan(station + 8));
    expect(words.left, greaterThanOrEqualTo(0));
    expect(words.right, lessThanOrEqualTo(320));
    // Behind the name the train is not drawn.
    final layer = find.descendant(
      of: find.byKey(routeTrainKey),
      matching: find.byType(CustomPaint),
    );
    expect(layer, isNot(paints..rrect()));
    await report(tester, 4000);
    expect(layer, paints..rrect());
  });
}
