import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderParagraph;

import 'package:flutter/services.dart' show Uint8List;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/state/lyrics_scene_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/state/resolved_lyrics_style_provider.dart';
import 'package:hilody/src/lyrics/ui/lyrics_body.dart';
import 'package:hilody/src/lyrics/ui/lyrics_gap_mark.dart';
import 'package:hilody/src/lyrics/ui/lyrics_line.dart';
import 'package:hilody/src/lyrics/ui/now_playing_deck_lyrics.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_state.dart';
import 'package:hilody/src/lyrics/ui/style/chat_row.dart';
import 'package:hilody/src/lyrics/ui/style/scene_layer.dart';
import 'package:hilody/src/lyrics/ui/style/scene_look.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/state/skins/installed_skin_lyrics_source.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

import '../lyric_playback.dart';
import '../lyrics_ui_host.dart';
import '../translation/translation_ui_host.dart';

const _id = 'skin-00000000000000000000000000000001';

const _spec = LyricsSpec(
  kind: LyricsSkinKind.scene,
  scene: (
    rest: 'assets/r.png',
    played: 'assets/p.png',
    tileHeight: 300,
    restTint: null,
  ),
);

class _Skins extends InstalledLyricsSkinsSourceNotifier {
  @override
  AsyncValue<List<InstalledLyricsSkinRecord>> build() => AsyncData([
    InstalledLyricsSkinRecord(
      installId: _id,
      name: 'Scene',
      spec: _spec,
      scene: LyricsSceneFiles('files', (_) async => Uint8List(0)),
      readPreview: null,
      previewLight: null,
      previewDark: null,
      hasUpdate: false,
    ),
  ]);
}

ui.Image _solid(Color color, {int width = 168, int height = 300}) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = color,
  );
  return recorder.endRecording().toImageSync(width, height);
}

/// Line 0 starts at 4 s, then lines 4 s apart.
final _song = Lyrics(
  lines: [
    for (var i = 0; i < 40; i++)
      LyricLine(Duration(seconds: 4 + 4 * i), 'Line $i'),
  ],
  synced: true,
  origin: LyricsOrigin.tag,
);

Finder _row(int i) =>
    find.byWidgetPredicate((w) => w is LyricsLine && w.index == i);

LyricsScenePainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byKey(lyricsSceneKey)).painter!
        as LyricsScenePainter;

/// The light's edge and the shift, as last painted, against the row [line].
double _edgeShare(WidgetTester tester, int line) {
  final row = tester.getRect(_row(line));
  final top = tester.getTopLeft(find.byKey(lyricsSceneKey)).dy;
  return (top + _painter(tester).drawn!.edge - row.top) / row.height;
}

void main() {
  late LyricsUiHost host;
  late LyricPlayback playback;

  Future<void> open(
    WidgetTester tester, {
    int line = 1,
    int at = 8000,
    bool playing = false,
    Size size = const Size(400, 800),
    double textScale = 1,
    bool disableAnimations = false,
    List<Override> extra = const [],
    bool scenes = true,
    Lyrics? song,
    bool lengthKnown = true,
  }) async {
    playback = LyricPlayback();
    addTearDown(playback.dispose);
    playback.playing.value = playing;
    if (lengthKnown) {
      playback.report(at);
    } else {
      playback.position.value = PlaybackPosition(
        entryId: 1,
        position: Duration(milliseconds: at),
        duration: null,
      );
    }
    host = LyricsUiHost(
      lyrics: LyricsShown(song ?? _song),
      line: line,
      extra: [
        ...playback.overrides,
        installedLyricsSkinsSourceProvider.overrideWith(_Skins.new),
        if (scenes)
          lyricsSceneProvider.overrideWith(
            (ref, key) async => (
              rest: _solid(const Color(0xFF00FF00)),
              played: _solid(const Color(0xFFFF0000)),
            ),
          ),
        ...extra,
      ],
    );
    await host.container
        .read(lyricsStyleChoiceProvider.notifier)
        .set(const SkinLyricsStyle(_id));
    await host.pump(
      tester,
      const LyricsBody(surface: KLyricsSurface.screen),
      size: size,
      textScale: textScale,
      disableAnimations: disableAnimations,
    );
    await settleScroll(tester);
    await tester.pump();
  }

  Future<void> report(WidgetTester tester, int ms) async {
    playback.report(ms);
    await tester.pump(const Duration(milliseconds: 40));
  }

  Future<void> openCard(
    WidgetTester tester, {
    bool playing = false,
    void Function(LyricsSceneKey key)? scenes,
    Lyrics? song,
    int line = 1,
  }) async {
    playback = LyricPlayback();
    addTearDown(playback.dispose);
    playback
      ..playing.value = playing
      ..report(8000);
    host = LyricsUiHost(
      lyrics: LyricsShown(song ?? _song),
      line: line,
      extra: [
        ...playback.overrides,
        installedLyricsSkinsSourceProvider.overrideWith(_Skins.new),
        lyricsSceneProvider.overrideWith((ref, key) async {
          scenes?.call(key);
          return (
            rest: _solid(const Color(0xFF00FF00)),
            played: _solid(const Color(0xFFFF0000)),
          );
        }),
      ],
    );
    await host.container
        .read(lyricsStyleChoiceProvider.notifier)
        .set(const SkinLyricsStyle(_id));
  }

  /// The tall card over a cover's ground.
  Future<void> pumpCard(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    Lyrics? song,
  }) async {
    final playing = PlayingLyrics(
      entryId: 1,
      trackId: const TrackId(1),
      lyrics: LyricsShown(song ?? _song),
    );
    await host.pump(
      tester,
      CoverTintBackground(
        palette: const [Color(0xFFD9822B)],
        child: Align(
          alignment: Alignment.topCenter,
          child: DeckLyrics(
            playing: playing,
            state: NowPlayingLyricState.of(AppLocalizationsEn(), playing),
            // The page is as wide as the screen.
            size: const Size(360, 200),
            visible: true,
          ),
        ),
      ),
      brightness: brightness,
    );
  }

  testWidgets('a stretch without words counts down in dots and seconds, on '
      'the page and the card', (tester) async {
    final song = Lyrics(
      lines: const [
        LyricLine(Duration(seconds: 4), 'One'),
        LyricLine(Duration(seconds: 8), ''),
        LyricLine(Duration(seconds: 20), 'Two'),
        LyricLine(Duration(seconds: 24), ''),
        LyricLine(Duration(seconds: 25), 'Three'),
      ],
      synced: true,
      origin: LyricsOrigin.tag,
    );
    final left = find.text(AppLocalizationsEn().lyricsChatGapLeft(12));
    await open(tester, song: song, line: 1, at: 8000);
    expect(left, findsOneWidget);
    // The short stretch has no dots, and neither one has notes.
    expect(find.byType(ChatGapContent), findsOneWidget);
    expect(find.byType(LyricsGapMark), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await openCard(tester, song: song);
    await pumpCard(tester, song: song);
    await tester.pumpAndSettle();
    expect(left, findsOneWidget);
    expect(find.byType(LyricsGapMark), findsNothing);
    await tester.pumpWidget(const SizedBox());

    // Too short to count: nothing stands for it.
    await openCard(tester, song: song, line: 3);
    await pumpCard(tester, song: song);
    await tester.pumpAndSettle();
    expect(find.byType(ChatGapContent), findsNothing);
    expect(find.byType(LyricsGapMark), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a drag moves the pictures exactly as far as the rows', (
    tester,
  ) async {
    await open(tester, line: 5, at: 24000);
    final shift = _painter(tester).drawn!.shift;
    final top = tester.getTopLeft(_row(7)).dy;
    final drag = await tester.startGesture(tester.getCenter(_row(7)));
    for (var i = 0; i < 10; i++) {
      await drag.moveBy(const Offset(0, -30));
      await tester.pump();
    }
    final moved = tester.getTopLeft(_row(7)).dy - top;
    expect(moved, lessThan(-200));
    expect(
      _painter(tester).drawn!.shift - shift,
      moreOrLessEquals(moved, epsilon: 1),
    );
    await drag.up();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the light ends as far down the sung line as it has been sung, '
      'also after a seek back', (tester) async {
    await open(tester);
    expect(_edgeShare(tester, 1), moreOrLessEquals(0, epsilon: .02));
    await report(tester, 10000);
    expect(_edgeShare(tester, 1), moreOrLessEquals(.5, epsilon: .02));
    await report(tester, 9000);
    expect(_edgeShare(tester, 1), moreOrLessEquals(.25, epsilon: .02));
  });

  testWidgets('with the sung line scrolled away the playing clock draws '
      'nothing', (tester) async {
    await open(tester, playing: true);
    await report(tester, 8700);
    for (var i = 0; i < 8; i++) {
      await tester.drag(find.byType(SuperListView), const Offset(0, -600));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // The sung line is far above, not even built.
    expect(_painter(tester).drawn!.edge, double.negativeInfinity);
    final painter = _painter(tester)..drawn = null;
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(_painter(tester), same(painter));
    expect(painter.drawn, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('before the first line the playing light comes down by itself', (
    tester,
  ) async {
    await open(tester, line: -1, at: 1000, playing: true);
    final edge = _painter(tester).drawn!.edge;
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(_painter(tester).drawn!.edge, greaterThan(edge));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a stretch without words is lit as it goes by', (tester) async {
    await open(
      tester,
      at: 14000,
      song: Lyrics(
        lines: const [
          LyricLine(Duration(seconds: 4), 'Line 0'),
          LyricLine(Duration(seconds: 8), ''),
          LyricLine(Duration(seconds: 20), 'Line 2'),
        ],
        synced: true,
        origin: LyricsOrigin.tag,
      ),
    );
    expect(_edgeShare(tester, 1), moreOrLessEquals(.5, epsilon: .03));
  });

  testWidgets('without times the pictures stand still and are lit as far as '
      'the song is', (tester) async {
    await open(
      tester,
      at: 90000,
      song: Lyrics(
        lines: [
          for (var i = 0; i < 60; i++) LyricLine(Duration.zero, 'Plain $i'),
        ],
        synced: false,
        origin: LyricsOrigin.lrc,
      ),
    );
    final height = tester.getSize(find.byKey(lyricsSceneKey)).height;
    expect(
      _painter(tester).drawn!.edge,
      moreOrLessEquals(height / 2, epsilon: 1),
    );
    await tester.drag(find.text('Plain 5'), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(_painter(tester).drawn!.shift, 0);
    expect(
      _painter(tester).drawn!.edge,
      moreOrLessEquals(height / 2, epsilon: 1),
    );
    await report(tester, 120000);
    await tester.pump();
    expect(
      _painter(tester).drawn!.edge,
      moreOrLessEquals(height * 2 / 3, epsilon: 1),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('before the first line the light comes down to it', (
    tester,
  ) async {
    await open(tester, line: -1, at: 2000);
    final top = tester.getTopLeft(find.byKey(lyricsSceneKey)).dy;
    expect(
      _painter(tester).drawn!.edge,
      moreOrLessEquals((tester.getTopLeft(_row(0)).dy - top) / 2, epsilon: 2),
    );
  });

  testWidgets('the last line is lit as far as the song is', (tester) async {
    // The last line starts at 160 s; the song ends at 180 s.
    await open(tester, line: 39, at: 170000);
    expect(_edgeShare(tester, 39), moreOrLessEquals(.5, epsilon: .03));
  });

  testWidgets('a song length that arrives under the last line lets the light '
      'go on coming down', (tester) async {
    // Without a length the line is over after five seconds: the clock stands.
    await open(tester, line: 39, at: 170000, playing: true, lengthKnown: false);
    expect(_edgeShare(tester, 39), moreOrLessEquals(1, epsilon: .03));
    // Now 40 s to sing it in.
    playback.position.value = const PlaybackPosition(
      entryId: 1,
      position: Duration(seconds: 170),
      duration: Duration(seconds: 200),
    );
    await tester.pump(const Duration(milliseconds: 40));
    expect(_edgeShare(tester, 39), moreOrLessEquals(.25, epsilon: .03));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(_edgeShare(tester, 39), greaterThan(.26));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the last line on the card lasts as long as the song', (
    tester,
  ) async {
    await openCard(tester);
    await pumpCard(tester);
    host.setLine(39);
    await report(tester, 170000);
    await tester.pumpAndSettle();
    // Half sung, from 160 s to the end of the song at 180 s.
    expect(
      _painter(tester).drawn!.shift,
      moreOrLessEquals(-39.5 * 48, epsilon: 1),
    );
    await tester.pumpWidget(const SizedBox());
  });

  test('the last line ends with its words, else with the song, else after '
      'five seconds', () {
    Duration end(List<LyricWord> words, Duration? length) => sceneLineEnds([
      const LyricLine(Duration(seconds: 4), 'a'),
      LyricLine(const Duration(seconds: 8), 'b', words: words),
    ], length).last;
    const word = LyricWord(Duration(seconds: 8), Duration(seconds: 9), 0, 1);
    expect(end(const [word], const Duration(seconds: 30)).inSeconds, 9);
    expect(end(const [], const Duration(seconds: 30)).inSeconds, 30);
    expect(end(const [], null).inSeconds, 13);
    // A length that ends before the line says nothing.
    expect(end(const [], const Duration(seconds: 8)).inSeconds, 13);
  });

  testWidgets('with animations off the light stands at the end of the line', (
    tester,
  ) async {
    await open(tester, disableAnimations: true);
    expect(_edgeShare(tester, 1), moreOrLessEquals(1, epsilon: .02));
  });

  testWidgets(
    'a playing line rebuilds no row, a paused one asks for no frame',
    (tester) async {
      await open(tester, playing: true);
      // Where the clock has run on to while the page settled.
      await report(tester, 8700);
      var builds = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget is LyricsLine) builds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      final edge = _painter(tester).drawn!.edge;
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      debugOnRebuildDirtyWidget = null;
      expect(builds, 0);
      expect(_painter(tester).drawn!.edge, greaterThan(edge));
      playback.playing.value = false;
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('the words stop short of the full picture, and take the whole '
      'width with large text or a narrow area', (tester) async {
    Future<double> right(Size size, double scale) async {
      await open(tester, size: size, textScale: scale);
      final list = find.byType(SuperListView);
      final padding = tester.widget<SuperListView>(list).padding! as EdgeInsets;
      await tester.pumpWidget(const SizedBox());
      return padding.right;
    }

    expect(await right(const Size(400, 800), 1), 84);
    expect(await right(const Size(400, 800), 1.6), 12);
    // 319 - 24 - 96 leaves less than 200.
    expect(await right(const Size(319, 800), 1), 12);
    expect(await right(const Size(320, 800), 1), 84);
  });

  testWidgets(
    'a scene whose pictures fail shows the list and keeps the choice',
    (tester) async {
      await open(tester);
      host.container.read(lyricsSceneFailuresProvider.notifier).add('files');
      await tester.pump();
      expect(find.byKey(lyricsSceneKey), findsNothing);
      expect(host.container.read(resolvedLyricsStyleProvider).skin, isNull);
      expect(
        host.container.read(lyricsStyleChoiceProvider),
        const SkinLyricsStyle(_id),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a scroll offset that changes while the rows stand moves '
      'nothing', (tester) async {
    final top = ValueNotifier(100.0);
    final offset = ValueNotifier(0.0);
    final built = <int, BuildContext>{};
    addTearDown(top.dispose);
    addTearDown(offset.dispose);
    final frame = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ValueListenableBuilder(
          valueListenable: top,
          builder: (context, y, _) => Stack(
            key: frame,
            children: [
              Positioned(
                top: y,
                width: 100,
                height: 40,
                child: Builder(
                  builder: (context) {
                    built[0] = context;
                    return const SizedBox();
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final list = ListController();
    final drift = SceneDrift(
      lines: _song.lines,
      ends: List.filled(_song.lines.length, null),
      active: ValueNotifier(0),
      scroll: offset,
      clock: null,
    );
    addTearDown(list.dispose);
    addTearDown(drift.dispose);
    double shift() => drift
        .place(
          frame.currentContext!.findRenderObject()! as RenderBox,
          built,
          list,
        )
        .shift;
    expect(shift(), 0);
    offset.value = 500;
    expect(shift(), 0);
    top.value = -200;
    await tester.pump();
    expect(shift(), -300);
  });

  testWidgets('the page and the card ask for the same pictures', (
    tester,
  ) async {
    final keys = <LyricsSceneKey>{};
    await open(
      tester,
      scenes: false,
      extra: [
        lyricsSceneProvider.overrideWith((ref, key) async {
          keys.add(key);
          return null;
        }),
      ],
    );
    final page = keys.single.under;
    await tester.pumpWidget(const SizedBox());
    keys.clear();
    await openCard(tester, scenes: keys.add);
    await pumpCard(tester);
    await tester.pumpAndSettle();
    expect(keys.single.under, page);
    // Where the card's words end.
    expect(page, lyricsSceneWidth - deckSceneRoom);
  });

  testWidgets('the sung line on the card reads over the picture on a cover '
      'ground', (tester) async {
    await openCard(tester);
    for (final brightness in Brightness.values) {
      await pumpCard(tester, brightness: brightness);
      await tester.pumpAndSettle();
      final text = find.text('Line 1');
      final colour = tester
          .renderObject<RenderParagraph>(text)
          .text
          .style!
          .color!;
      final ground = KPageGround.maybeOf(tester.element(text))!;
      for (final stop in ground.stops) {
        final painted = Color.alphaBlend(
          stop.withValues(alpha: stop.a * ground.strength),
          ground.base,
        );
        for (final veil in sceneVeils) {
          expect(
            contrastRatio(colour, Color.alphaBlend(veil, painted)),
            greaterThanOrEqualTo(4.5),
            reason: '$brightness',
          );
        }
      }
    }
  });

  testWidgets('the pictures on the card drift with the line, and are drawn '
      'once a pixel', (tester) async {
    await openCard(tester, playing: true);
    await pumpCard(tester);
    // Two reports: after a jump the clock waits to see the song move.
    await report(tester, 8700);
    await report(tester, 8740);
    final at = _painter(tester).drawn!;
    expect(
      at.edge,
      moreOrLessEquals(.55 * tester.getSize(find.byKey(lyricsSceneKey)).height),
    );
    var draws = 0;
    for (var i = 0; i < 30; i++) {
      final now = _painter(tester)..drawn = null;
      await tester.pump(const Duration(milliseconds: 33));
      if (now.drawn != null) draws++;
    }
    // 48 dp over a line of 4 s: about 12 pixels in this second.
    expect(draws, inInclusiveRange(8, 16));
    playback.playing.value = false;
    await tester.pumpAndSettle();
    await report(tester, 11999);
    await tester.pumpAndSettle();
    final before = _painter(tester).drawn!.shift;
    host.setLine(2);
    await report(tester, 12000);
    await tester.pumpAndSettle();
    expect(before, moreOrLessEquals(-96, epsilon: .5));
    expect(
      _painter(tester).drawn!.shift,
      moreOrLessEquals(before, epsilon: .5),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the translation under the sung line is no fainter than the '
      'other lines', (tester) async {
    await open(
      tester,
      extra: [
        ...translationOverrides(),
        lyricsReadingProvider.overrideWith(
          (ref, key) => AsyncData(
            LyricsReading(
              source: const InlineReadingSource(),
              language: 'ja',
              byText: {'Line 1': LineReading(text: 'rain wan', segments: [])},
            ),
          ),
        ),
      ],
    );
    host.container.read(viewBox.notifier).set(readyView({'Line 1': 'Dòng 1'}));
    await turnTranslationOn(host.container);
    await tester.pumpAndSettle();
    for (final added in ['Dòng 1', 'rain wan']) {
      final colour = tester
          .renderObject<RenderParagraph>(
            find.textContaining(added, findRichText: true).last,
          )
          .text
          .style!
          .color!;
      expect(
        colour.a,
        moreOrLessEquals(sceneDimAlpha(LyricsDim.light), epsilon: .01),
        reason: added,
      );
    }
    await tester.pumpWidget(const SizedBox());
  });

  test('above the edge the lit picture, below it the tinted one, with no gap '
      'between two tiles', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const ratio = 2.75;
    const size = Size(200, 700);
    final painter = LyricsScenePainter(
      pictures: (
        rest: _solid(const Color(0xFF00FF00)),
        played: _solid(const Color(0xFFFF0000)),
      ),
      tileHeight: 300,
      tint: const Color(0xFF0000FF),
      pixel: 1 / ratio,
      place: () => (shift: 123.4, edge: 250.0),
    );
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder)..scale(ratio), size);
    final image = await recorder.endRecording().toImage(550, 1925);
    final data = (await image.toByteData())!;
    (int, int, int, int) at(double x, int row) {
      final i = (row * 550 + (x * ratio).round()) * 4;
      return (
        data.getUint8(i),
        data.getUint8(i + 1),
        data.getUint8(i + 2),
        data.getUint8(i + 3),
      );
    }

    final top = ((250 - 24) * ratio).round();
    final bottom = ((250 + 24) * ratio).round();
    for (var row = 0; row < 1925; row++) {
      expect(at(100, row).$4, greaterThan(250), reason: 'row $row');
      if (row < top) expect(at(100, row).$1, 255, reason: 'row $row');
      if (row > bottom) expect(at(100, row).$3, 255, reason: 'row $row');
    }
    // Left of the strip nothing is drawn.
    expect(at(20, 100).$4, 0);
  });

  test('above the edge nothing of the tinted picture shows through', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final painter = LyricsScenePainter(
      pictures: (
        rest: _solid(const Color(0x8000FF00)),
        played: _solid(const Color(0x80FF0000)),
      ),
      tileHeight: 300,
      tint: const Color(0xFF0000FF),
      pixel: 1,
      place: () => (shift: 0, edge: 200.0),
    );
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), const Size(168, 400));
    final image = await recorder.endRecording().toImage(168, 400);
    final data = (await image.toByteData())!;
    int channel(int row, int c) => data.getUint8((row * 168 + 80) * 4 + c);
    expect(channel(100, 0), greaterThan(0));
    expect(channel(100, 2), 0);
    expect(channel(300, 2), greaterThan(0));
    expect(channel(300, 0), 0);
  });

  test('the words read over a black or a white picture on every ground', () {
    for (final brightness in Brightness.values) {
      final scheme = buildHilodyTheme(brightness: brightness).colorScheme;
      final cover = brightness == Brightness.light ? .35 : .45;
      final grounds = [
        scheme.surface,
        for (final seed in [
          const Color(0xFFD9822B),
          const Color(0xFF7A2E0E),
          const Color(0xFF3F86CF),
          const Color(0xFF123A6B),
        ])
          _tinted(seed, cover, scheme),
      ];
      for (final ground in grounds) {
        for (final veil in sceneVeils) {
          final behind = Color.alphaBlend(veil, ground);
          double reads(double alpha) => contrastRatio(
            Color.alphaBlend(scheme.onSurface.withValues(alpha: alpha), behind),
            behind,
          );
          for (final dim in LyricsDim.values) {
            // Also the translation and the reading under a line.
            expect(reads(sceneDimAlpha(dim)), greaterThanOrEqualTo(3));
          }
          expect(reads(1), greaterThanOrEqualTo(4.5));
          expect(reads(sceneUnsung), greaterThanOrEqualTo(3));
        }
      }
    }
  });
}

/// The gradient of a cover over the surface, as strong as the text still reads.
Color _tinted(Color seed, double most, ColorScheme scheme) {
  var alpha = most;
  Color mixed() =>
      Color.alphaBlend(seed.withValues(alpha: alpha), scheme.surface);
  while (alpha > 0 &&
      [
        scheme.onSurface,
        scheme.onSurfaceVariant,
      ].any((text) => contrastRatio(text, mixed()) < 4.5)) {
    alpha -= .05;
  }
  return mixed();
}
