import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/state/resolved_lyrics_style_provider.dart';
import 'package:hilody/src/lyrics/ui/lyrics_body.dart';
import 'package:hilody/src/lyrics/ui/lyrics_credit_line.dart';
import 'package:hilody/src/lyrics/ui/lyrics_gap_mark.dart';
import 'package:hilody/src/lyrics/ui/style/bounce_ball.dart';
import 'package:hilody/src/lyrics/ui/style/chat_row.dart';
import 'package:hilody/src/lyrics/ui/style/lyrics_gap_dots.dart';
import 'package:hilody/src/lyrics/ui/style/code_ground.dart';
import 'package:hilody/src/lyrics/ui/style/list_look.dart';
import 'package:hilody/src/lyrics/ui/style/scene_layer.dart';
import 'package:hilody/src/lyrics/ui/style/lyrics_style_look.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_list.dart';
import 'package:hilody/src/playback/data/seek_skin_loader.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/state/skins/installed_skin_lyrics_source.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/reading_segment.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';
import '../lyric_playback.dart';
import '../lyrics_ui_host.dart';
import '../translation/translation_ui_host.dart';

const Color _black = Color(0xFF000000);
const Color _white = Color(0xFFFFFFFF);
const Color _comment = Color(0xFFB0B0FF);
const Color _accent = Color(0xFFFF4FB4);
const Color _line = Color(0xFF202060);

const LyricsListColours _night = (
  background: [0x000000],
  text: 0xFFFFFF,
  artist: null,
  function: null,
  code: null,
  comment: SkinRgbColor(0xB0B0FF),
  primary: SkinRgbColor(0xFF4FB4),
  line: 0x202060,
  pattern: null,
);

LyricsSpec _skin(LyricsList list) =>
    LyricsSpec(kind: LyricsSkinKind.list, list: list);

/// The lyrics screen with the list in [skin].
Future<LyricsUiHost> _screen(
  WidgetTester tester,
  LyricsSpec? skin, {
  Lyrics? lyrics,
  int line = 1,
  Brightness brightness = Brightness.light,
  double textScale = 1,
  bool still = false,
  LyricPlayback? playback,
  String? translation,
  List<Override> extra = const [],
  Color? ground,
  Widget Function(Widget view)? around,
}) async {
  final shown = lyrics ?? syncedLyrics(5);
  final host = LyricsUiHost(
    lyrics: LyricsShown(shown),
    line: line,
    extra: [
      ...translationOverrides(),
      ...?playback?.overrides,
      if (playback == null)
        playbackPositionProvider.overrideWith((ref) => const Stream.empty()),
      trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
      resolvedLyricsStyleProvider.overrideWithValue(
        ResolvedLyricsStyle(LyricsStyle.list, skin: skin),
      ),
      ...extra,
    ],
  );
  const body = LyricsBody(surface: KLyricsSurface.screen);
  await host.pump(
    tester,
    ground == null
        ? around?.call(body) ?? body
        : CoverTintBackground(
            palette: [ground, ground],
            child: const LyricsBody(surface: KLyricsSurface.screen),
          ),
    brightness: brightness,
    textScale: textScale,
    disableAnimations: still,
  );
  await tester.pump();
  if (translation != null) {
    host.container
        .read(viewBox.notifier)
        .set(readyView({for (final l in shown.lines) l.text: translation}));
    await turnTranslationOn(host.container);
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
  return host;
}

Override _readings(Map<String, String> byText) =>
    lyricsReadingProvider.overrideWith(
      (ref, key) => AsyncData(
        LyricsReading(
          source: InlineReadingSource(),
          language: 'ja',
          byText: {
            for (final MapEntry(key: line, value: text) in byText.entries)
              line: LineReading(
                text: text,
                segments: [
                  ReadingSegment(
                    srcStart: 0,
                    srcEnd: line.length,
                    readStart: 0,
                    readEnd: text.length,
                  ),
                ],
              ),
          },
        ),
      ),
    );

/// The colour [text] is drawn in.
Color _colour(WidgetTester tester, String text, {int at = 0}) =>
    _style(tester, text, at: at).color!;

/// The style [text] is drawn in.
TextStyle _style(WidgetTester tester, String text, {int at = 0}) => tester
    .widget<RichText>(
      find
          .byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText() == text,
          )
          .at(at),
    )
    .text
    .style!;

/// [colour] as seen on [ground].
double _reads(Color colour, Color ground) =>
    contrastRatio(Color.alphaBlend(colour, ground), ground);

Future<List<int>> _pixels(WidgetTester tester) async {
  final layer = tester.binding.renderViews.single.debugLayer! as OffsetLayer;
  return (await tester.runAsync(() async {
    final image = await layer.toImage(const Rect.fromLTWH(0, 0, 1200, 2400));
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List();
  }))!;
}

/// The decoration of the row of line [index].
BoxDecoration fill(WidgetTester tester, int index) =>
    tester
            .widget<DecoratedBox>(
              find
                  .descendant(
                    of: find.byKey(lyricsLineFillKey).at(index),
                    matching: find.byType(DecoratedBox),
                  )
                  .first,
            )
            .decoration
        as BoxDecoration;

void main() {
  test('without a skin the list is the one plain look', () {
    expect(
      identical(
        lyricsStyleLook(LyricsStyle.list, const []),
        const ListLyricsLook(),
      ),
      isTrue,
    );
  });

  testWidgets('a list skin that says nothing paints the same pixels as the '
      'list, with and without times', (tester) async {
    for (final lyrics in [syncedLyrics(5), plainLyrics(5)]) {
      final shots = <List<int>>[];
      for (final skin in [null, _skin(const LyricsList())]) {
        await _screen(tester, skin, lyrics: lyrics, translation: 'Đi đi');
        shots.add(await _pixels(tester));
        await tester.pumpWidget(const SizedBox());
      }
      expect(shots[1], shots[0], reason: 'synced: ${lyrics.synced}');
    }
  });

  testWidgets('lyrics without times are written in the colours of the skin on '
      'its ground', (tester) async {
    await _screen(
      tester,
      _skin(const LyricsList(light: _night)),
      lyrics: plainLyrics(3),
      translation: 'Đi đi',
      extra: [
        _readings({'Plain 0': 'pu rein'}),
      ],
    );
    expect(find.byKey(codeGroundKey), findsOneWidget);
    expect(_colour(tester, 'Plain 0'), _white);
    expect(_colour(tester, 'Đi đi'), _comment);
    expect(_colour(tester, 'pu rein'), _comment);
    for (final text in ['Plain 0', 'Đi đi', 'pu rein']) {
      expect(_reads(_colour(tester, text), _black), greaterThanOrEqualTo(4.5));
    }
  });

  testWidgets('the ground carries the texture of the skin in its pattern '
      'colour, and none without one', (tester) async {
    for (final texture in [
      CodeTexture.halo,
      CodeTexture.scanlines,
      CodeTexture.dots,
    ]) {
      for (final pattern in [0x404040, null]) {
        await _screen(
          tester,
          _skin(
            LyricsList(
              texture: texture,
              light: (
                background: [0x000000],
                text: 0xFFFFFF,
                artist: null,
                function: null,
                code: null,
                comment: null,
                primary: null,
                line: null,
                pattern: pattern,
              ),
            ),
          ),
        );
        final painter =
            tester.widget<CustomPaint>(find.byKey(codeGroundKey)).painter!
                as CodeGroundPainter;
        expect(painter.texture, texture);
        expect(
          painter.pattern,
          pattern == null ? null : Color(0xFF000000 | pattern),
        );
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  // The grounds of the two sample skins with the least room for faint words.
  const bakery = (
    background: [0xFFF1E0, 0xFFE0C2],
    text: 0x4A2A12,
    artist: null,
    function: null,
    code: null,
    comment: null,
    primary: null,
    line: null,
    pattern: null,
  );
  const paper = (
    background: [0xF3ECD8],
    text: 0x26303F,
    artist: null,
    function: null,
    code: null,
    comment: null,
    primary: null,
    line: null,
    pattern: 0xB9D0E8,
  );

  testWidgets('a line that is not sung reads 3 to 1 on the ground at every '
      'dim level, its translation too', (tester) async {
    for (final (ground, texture) in [
      (bakery, null),
      (paper, CodeTexture.scanlines),
    ]) {
      for (final dim in LyricsDim.values) {
        final host = await _screen(
          tester,
          _skin(LyricsList(light: ground, texture: texture)),
          translation: 'Đi đi',
        );
        await host.container.read(lyricsDimProvider.notifier).set(dim);
        await tester.pumpAndSettle();
        final grounds = [
          for (final g in [...ground.background, ?ground.pattern])
            Color(0xFF000000 | g),
        ];
        for (final g in grounds) {
          expect(
            _reads(_colour(tester, 'Line 3'), g),
            greaterThanOrEqualTo(3),
            reason: '$dim on $g',
          );
          for (final element
              in find
                  .byWidgetPredicate(
                    (w) => w is RichText && w.text.toPlainText() == 'Đi đi',
                  )
                  .evaluate()) {
            expect(
              _reads((element.widget as RichText).text.style!.color!, g),
              greaterThanOrEqualTo(3),
              reason: '$dim on $g',
            );
          }
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  // White on black leaves room to spare; a mid grey does not.
  const dusk = (
    background: [0x000000],
    text: 0x909090,
    artist: null,
    function: null,
    code: null,
    comment: null,
    primary: null,
    line: 0x141414,
    pattern: null,
  );

  testWidgets('what is not sung yet reads 4.5 to 1 on the ground and on the '
      'line colour, in both themes', (tester) async {
    for (final brightness in Brightness.values) {
      await _screen(
        tester,
        _skin(const LyricsList(light: dusk)),
        lyrics: _timed,
        brightness: brightness,
        playback: LyricPlayback(),
      );
      final sweep = tester.widget<KTextSweep>(find.byType(KTextSweep).at(1));
      expect(sweep.position, isNotNull);
      for (final g in const [_black, Color(0xFF141414)]) {
        expect(
          _reads(const Color(0xFF909090).withValues(alpha: sweep.unsung), g),
          greaterThanOrEqualTo(4.5),
          reason: '$brightness on $g',
        );
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a skin with no line colour washes the sung line only as far as '
      'its words still read on it', (tester) async {
    const grey = (
      background: [0xFFFFFF],
      text: 0x767676,
      artist: null,
      function: null,
      code: null,
      comment: null,
      primary: null,
      line: null,
      pattern: null,
    );
    for (final colours in [bakery, grey]) {
      await _screen(
        tester,
        _skin(LyricsList(light: colours)),
        lyrics: _timed,
        playback: LyricPlayback(),
      );
      final wash = fill(tester, 1).color!;
      final text = Color(0xFF000000 | colours.text);
      final sweep = tester.widget<KTextSweep>(find.byType(KTextSweep).at(1));
      for (final ground in colours.background) {
        final under = Color.alphaBlend(wash, Color(0xFF000000 | ground));
        expect(_reads(text, under), greaterThanOrEqualTo(4.5));
        expect(
          _reads(text.withValues(alpha: sweep.unsung), under),
          greaterThanOrEqualTo(4.5),
        );
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the translation and the reading under the words take the '
      'comment colour and are not swept', (tester) async {
    await _screen(
      tester,
      _skin(const LyricsList(light: _night)),
      lyrics: _timed,
      translation: 'Đi đi',
      playback: LyricPlayback(),
      extra: [
        _readings({'Sing it now': 'shingu'}),
      ],
    );
    // The sung line takes the comment colour whole, the others fade it.
    for (final text in ['Đi đi', 'shingu']) {
      expect(_colour(tester, text, at: 1), _comment);
      final other = _colour(tester, text);
      expect(other.a, lessThan(1));
      expect(_reads(other, _black), greaterThanOrEqualTo(3));
    }
    expect(
      find.ancestor(
        of: find.text('shingu', findRichText: true),
        matching: find.byType(KTextSweep),
      ),
      findsNothing,
    );
  });

  testWidgets('each mark of the sung line draws its own fill and bar', (
    tester,
  ) async {
    for (final mark in CodeActiveLine.values) {
      await _screen(
        tester,
        _skin(LyricsList(light: _night, activeLine: mark)),
        still: true,
      );
      final box = fill(tester, 1);
      final bar = (box.border as Border?)?.left.color;
      switch (mark) {
        case CodeActiveLine.fill:
          expect(box.color, _line);
          expect(box.borderRadius, isNotNull);
          expect(bar, isNull);
        case CodeActiveLine.band:
          expect(box.color, _line);
          expect(box.borderRadius, isNull);
          expect(bar, _accent);
          expect(fill(tester, 0).color!.a, 0);
        case CodeActiveLine.fade:
          expect((box.gradient! as LinearGradient).colors.first, _line);
          expect((box.gradient! as LinearGradient).colors.last.a, 0);
          expect(bar, _accent);
        case CodeActiveLine.marker || CodeActiveLine.none:
          expect(box, const BoxDecoration());
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a bar across the list stays off centred words, and the credit '
      'off the edge', (tester) async {
    final online = Lyrics(
      lines: syncedLyrics(3).lines,
      synced: true,
      origin: LyricsOrigin.tag,
    );
    for (final mark in [CodeActiveLine.band, CodeActiveLine.fade]) {
      await _screen(
        tester,
        LyricsSpec(
          kind: LyricsSkinKind.list,
          align: LyricsSkinAlign.center,
          list: LyricsList(light: _night, activeLine: mark),
        ),
        lyrics: online,
        still: true,
        translation: 'Đi đi',
      );
      final box = fill(tester, 1);
      expect(box.border, isNull);
      if (mark == CodeActiveLine.fade) {
        final colours = (box.gradient! as LinearGradient).colors;
        expect(colours.first.a, 0);
        expect(colours[1], _line);
        expect(colours.last.a, 0);
      }
      expect(tester.getRect(find.byKey(lyricsLineFillKey).at(1)).left, 0);
      expect(
        tester.getRect(find.byType(LyricsCreditLine)).left,
        greaterThanOrEqualTo(lyricsLineInset),
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the credit under lines of a wide row starts where they do', (
    tester,
  ) async {
    final lyrics = Lyrics(
      lines: syncedLyrics(3).lines,
      synced: true,
      origin: LyricsOrigin.tag,
    );
    double left(Finder of) => tester.getRect(of).left;
    await _screen(
      tester,
      _skin(const LyricsList(activeLine: CodeActiveLine.band)),
      lyrics: lyrics,
      still: true,
      translation: 'Đi đi',
    );
    expect(
      left(find.byType(LyricsCreditLine)),
      greaterThanOrEqualTo(left(find.text('Line 0', findRichText: true))),
    );
  });

  testWidgets('a marker lies behind the sung words, whole and row by row, '
      'with word times and without', (tester) async {
    for (final lyrics in [_timed, syncedLyrics(3)]) {
      final playback = LyricPlayback();
      await _screen(
        tester,
        _skin(
          const LyricsList(light: _night, activeLine: CodeActiveLine.marker),
        ),
        lyrics: lyrics,
        playback: playback,
      );
      // Past the end of the last word.
      playback.report(30000);
      await tester.pump(const Duration(milliseconds: 500));
      final sweeps = tester.widgetList<KTextSweep>(find.byType(KTextSweep));
      expect([for (final s in sweeps) s.behind?.a], [0, 1, 0]);
      expect(
        tester.renderObject(find.byType(KTextSweep).at(1)),
        paints..rect(color: _line),
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  const pill = (
    color: SkinRgbColor(0x000000),
    mark: LyricsWordMark.pill,
    markColor: SkinRgbColor(0xFFD54A),
  );
  const yellow = Color(0xFFFFD54A);

  /// The sweep of line [index].
  KTextSweep sweepOf(WidgetTester tester, int index) =>
      tester.widget<KTextSweep>(find.byType(KTextSweep).at(index));

  testWidgets('the word being sung is marked on the sung line, over a marker '
      'it does not tint', (tester) async {
    final playback = LyricPlayback();
    await _screen(
      tester,
      _skin(
        const LyricsList(
          light: _night,
          activeLine: CodeActiveLine.marker,
          activeWord: pill,
        ),
      ),
      lyrics: _timed,
      playback: playback,
    );
    final mark = sweepOf(tester, 1).mark!;
    expect((mark.ink, mark.fill, mark.underline), (_black, yellow, false));
    expect([for (final w in mark.words) (w.from, w.to)], [(0, 11)]);
    expect(sweepOf(tester, 1).behind, _line);
    expect(sweepOf(tester, 0).mark, isNull);
    // Unsung on the pill, and still read on it.
    expect(
      _reads(_black.withValues(alpha: mark.unsung), yellow),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets('with animations off each word still takes its turn, at once', (
    tester,
  ) async {
    final playback = LyricPlayback();
    await _screen(
      tester,
      _skin(const LyricsList(activeWord: pill)),
      lyrics: _timed,
      still: true,
      playback: playback,
    );
    final sweep = sweepOf(tester, 1);
    expect([for (final s in sweep.spans) s.end == s.start], [true]);
    expect(sweep.mark, isNotNull);
    playback.report(5000);
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      sweep.position!.value,
      greaterThanOrEqualTo(const Duration(seconds: 5)),
    );
    await tester.pumpWidget(const SizedBox());

    // A list without the mark runs no clock, so nothing sweeps it.
    await _screen(
      tester,
      _skin(const LyricsList()),
      lyrics: _timed,
      still: true,
      playback: LyricPlayback(),
    );
    expect(find.byType(KTextSweep), findsNothing);
  });

  testWidgets('with animations off typed words stand whole and the sung one '
      'is still marked', (tester) async {
    const typed = LyricsList(
      light: _night,
      reveal: LyricsReveal.type,
      activeWord: pill,
    );
    final playback = LyricPlayback();
    await _screen(
      tester,
      _skin(typed),
      lyrics: _timed,
      still: true,
      playback: playback,
    );
    final marked = tester
        .widgetList<KTextSweep>(find.byType(KTextSweep))
        .where((s) => s.mark != null)
        .single;
    expect(marked.mark!.fill, yellow);
    // Lit at once, the whole line: nothing is typed bit by bit.
    expect(
      [for (final s in marked.spans) (s.start, s.end)],
      [(Duration.zero, Duration.zero)],
    );
    playback.report(5000);
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      marked.position!.value,
      greaterThanOrEqualTo(const Duration(seconds: 5)),
    );
    await tester.pumpWidget(const SizedBox());

    // Without the mark there is no clock to run.
    await _screen(
      tester,
      _skin(const LyricsList(reveal: LyricsReveal.type)),
      lyrics: _timed,
      still: true,
      playback: LyricPlayback(),
    );
    expect(
      tester
          .widgetList<KTextSweep>(find.byType(KTextSweep))
          .where((s) => s.position != null),
      isEmpty,
    );
  });

  testWidgets('typed words are marked too, their marker behind them', (
    tester,
  ) async {
    await _screen(
      tester,
      _skin(
        const LyricsList(
          light: _night,
          reveal: LyricsReveal.type,
          activeLine: CodeActiveLine.marker,
          activeWord: pill,
          statement: (head: '', open: '"', close: '"', tail: ');'),
        ),
      ),
      lyrics: _timed,
      playback: LyricPlayback(),
    );
    final sweeps = tester.widgetList<KTextSweep>(find.byType(KTextSweep));
    final marked = sweeps.where((s) => s.mark != null).single;
    expect(marked.mark!.fill, yellow);
    expect(marked.behind, _line);
    // It comes with the typed words and stops where they close.
    expect(marked.behindSwept, isTrue);
    final drawn = tester
        .widgetList<RichText>(find.byType(RichText))
        .map((text) => text.text.toPlainText())
        .firstWhere((text) => text.contains('Sing it now'));
    expect(
      drawn.substring(0, drawn.length - marked.behindTail),
      endsWith('Sing it now'),
    );
  });

  testWidgets('a mark over the ground of the app is held to the fill of the '
      'sung row and to the colours of the page', (tester) async {
    final scheme = buildHilodyTheme(brightness: Brightness.light).colorScheme;
    final washed = Color.alphaBlend(
      scheme.onSurface.withValues(alpha: .08),
      scheme.surface,
    );
    // The lightest grey that still reads 3 to 1 on the surface, and on the
    // filled row no more.
    final grey = [for (var v = 0; v < 256; v++) Color.fromARGB(255, v, v, v)]
        .lastWhere((grey) => contrastRatio(grey, scheme.surface) >= 3);
    expect(contrastRatio(grey, washed), lessThan(3));
    const dark = Color(0xFF909090);
    for (final (line, reveal, ground, held) in [
      (CodeActiveLine.none, null, null, false),
      (CodeActiveLine.fill, null, null, true),
      (CodeActiveLine.fill, LyricsReveal.type, null, true),
      (CodeActiveLine.none, null, dark, true),
      (CodeActiveLine.none, LyricsReveal.type, null, false),
      (CodeActiveLine.none, LyricsReveal.type, dark, true),
    ]) {
      await _screen(
        tester,
        _skin(
          LyricsList(
            activeLine: line,
            reveal: reveal ?? const LyricsList().reveal,
            activeWord: (
              color: null,
              mark: LyricsWordMark.underline,
              markColor: SkinRgbColor(grey.toARGB32() & 0xFFFFFF),
            ),
          ),
        ),
        lyrics: _timed,
        playback: LyricPlayback(),
        ground: ground,
      );
      final mark = tester
          .widgetList<KTextSweep>(find.byType(KTextSweep))
          .map((sweep) => sweep.mark)
          .nonNulls
          .single;
      expect(
        mark.fill,
        held ? isNot(grey) : grey,
        reason: '$line $reveal ${ground != null}',
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('typed words are held to the line they stand on', (tester) async {
    await _screen(
      tester,
      _skin(
        const LyricsList(
          light: _night,
          reveal: LyricsReveal.type,
          activeLine: CodeActiveLine.fill,
          activeWord: (
            color: SkinRgbColor(0x808080),
            mark: LyricsWordMark.underline,
            markColor: SkinRgbColor(0x5E5E5E),
          ),
        ),
      ),
      lyrics: _timed,
      playback: LyricPlayback(),
    );
    final mark = tester
        .widgetList<KTextSweep>(find.byType(KTextSweep))
        .map((sweep) => sweep.mark)
        .nonNulls
        .single;
    // Both read on the black ground, neither on the line.
    expect(mark.ink, isNull);
    expect(mark.fill, isNot(const Color(0xFF5E5E5E)));
  });

  double opacity(WidgetTester tester, String text) => tester
      .widget<FadeTransition>(
        find
            .ancestor(
              of: find.text(text, findRichText: true),
              matching: find.byType(FadeTransition),
            )
            .first,
      )
      .opacity
      .value;

  testWidgets('hidden lines keep their place and their voice, and show while '
      'the user scrolls', (tester) async {
    final handle = tester.ensureSemantics();
    await _screen(tester, _skin(const LyricsList()), still: true);
    final height = tester.getSize(find.byKey(lyricsLineFillKey).at(0)).height;
    await tester.pumpWidget(const SizedBox());

    final host = await _screen(
      tester,
      _skin(
        const LyricsList(
          past: LyricsOtherLines.hide,
          upcoming: LyricsOtherLines.hide,
        ),
      ),
    );
    expect(opacity(tester, 'Line 0'), 0);
    expect(opacity(tester, 'Line 1'), 1);
    expect(opacity(tester, 'Line 2'), 0);
    expect(tester.getSize(find.byKey(lyricsLineFillKey).at(0)).height, height);
    // Nothing to see is nothing to press, but a screen reader still seeks.
    await tester.tap(find.byKey(lyricsLineFillKey).at(2), warnIfMissed: false);
    expect(host.player.seekTargets, isEmpty);
    final node = tester.getSemantics(find.bySemanticsLabel('Line 2'));
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
      node.id,
      SemanticsAction.tap,
    );
    expect(host.player.seekTargets, [const Duration(seconds: 8)]);
    // The sought line is the sung one now.
    await tester.pumpAndSettle();
    expect(opacity(tester, 'Line 2'), 1);

    await tester.drag(find.byType(SyncedLyricsList), const Offset(0, -150));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(opacity(tester, 'Line 3'), 1);
    await tester.tap(find.byType(KLocateButton).hitTestable());
    await tester.pumpAndSettle();
    expect(opacity(tester, 'Line 3'), 0);
    handle.dispose();
  });

  testWidgets('dots count down a stretch without words on a row of one '
      'height, empty at the end of the song', (tester) async {
    final lyrics = Lyrics(
      lines: [
        LyricLine(Duration.zero, 'Before'),
        LyricLine(const Duration(seconds: 4), ''),
        LyricLine(const Duration(seconds: 20), 'After'),
        LyricLine(const Duration(seconds: 24), ''),
      ],
      synced: true,
      origin: LyricsOrigin.tag,
    );
    final heights = <double>{};
    for (final line in [0, 1, 2, 3]) {
      await _screen(
        tester,
        _skin(const LyricsList(light: _night, gap: LyricsGap.dots)),
        lyrics: lyrics,
        line: line,
        textScale: 2,
      );
      // A stretch that counts is marked; the empty one at the end is not.
      if (line == 1) expect(fill(tester, 1).color, _line);
      if (line == 3) expect(fill(tester, 3).color!.a, 0);
      heights
        ..add(tester.getSize(find.byType(LyricsGapDots).at(0)).height)
        ..add(tester.getSize(find.byType(LyricsGapDots).at(1)).height);
      expect(find.byType(LyricsGapMark), findsNothing);
      expect(
        find.descendant(
          of: find.byType(LyricsGapDots).at(1),
          matching: find.byType(ChatGapContent),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
    expect(heights, hasLength(1));
    expect(heights.single, greaterThan(24));
  });

  testWidgets('bouncing rows are taller, the rows added to them are not', (
    tester,
  ) async {
    for (final (list, height) in [
      (const LyricsList(), 1.3),
      (_bouncing, 1.6),
    ]) {
      await _screen(
        tester,
        _skin(list),
        lyrics: _bounce(),
        translation: 'Đi đi',
        extra: [
          _readings({'aa bb cc': 'aabbcc'}),
        ],
      );
      expect(_style(tester, 'aa bb cc').height, height);
      expect(_style(tester, 'Đi đi').height, 1.3);
      expect(_style(tester, 'aabbcc').height, 1.3);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a bouncing row with readings above its words has room for the '
      'ball over them', (tester) async {
    final heights = <double>[];
    double? size;
    for (final list in [const LyricsList(), _bouncing]) {
      await _screen(
        tester,
        _skin(list),
        lyrics: _bounce(),
        extra: [
          lyricsReadingProvider.overrideWith(
            (ref, key) => AsyncData(
              LyricsReading(
                source: InlineReadingSource(),
                language: 'ja',
                byText: const {
                  'aa bb cc': LineReading(
                    ruby: [RubySpan(start: 0, end: 2, text: 'x')],
                  ),
                },
              ),
            ),
          ),
        ],
      );
      final words = find.byType(KTextSweep).at(1);
      size = DefaultTextStyle.of(tester.element(words)).style.fontSize;
      // The words' own rows grow too, so only what stands over them counts.
      heights.add(
        tester.getTopLeft(words).dy -
            tester.getTopLeft(find.byKey(lyricsLineFillKey).at(1)).dy,
      );
      await tester.pumpWidget(const SizedBox());
    }
    expect(heights[1] - heights[0], closeTo(size! * .39, .5));
  });

  testWidgets('a bouncing word lights whole on its touch, and nothing is drawn '
      'again between two touches', (tester) async {
    final playback = await _playing(tester, _bouncing);
    final sweep = tester.widget<KTextSweep>(find.byType(KTextSweep).at(1));
    expect(
      [for (final s in sweep.spans) s.end - s.start],
      [Duration.zero, Duration.zero, Duration.zero],
    );
    final render = tester.renderObject(find.byType(KTextSweep).at(1));
    final drawn = <Layer?>{_picture(render)};
    // Past the second word at 4600: one touch.
    await _play(
      tester,
      playback,
      4000,
      4800,
      each: () => drawn.add(_picture(render)),
    );
    expect(drawn, hasLength(2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the ball stands over the word just touched, at once after a '
      'seek, even paused', (tester) async {
    final playback = await _playing(tester, _bouncing);
    for (final (ms, word) in [(4600, 1), (5200, 2), (4000, 0)]) {
      await _seek(tester, playback, ms);
      final ball = (await _painted(tester, _accent))!;
      final box = _wordRect(tester, 1, word);
      expect(ball.center.dx, closeTo(box.center.dx, 2), reason: '$ms');
      expect(ball.bottom, lessThan(box.center.dy), reason: '$ms');
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a ball shows on a solid line colour', (tester) async {
    await _playing(
      tester,
      const LyricsList(reveal: LyricsReveal.bounce, light: _night),
    );
    expect(fill(tester, 1).color, _line);
    expect(await _painted(tester, _accent), isNotNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a ball stands clear of the ground of the word being sung', (
    tester,
  ) async {
    final balls = <Rect>[];
    for (final word in [null, pill]) {
      await _playing(
        tester,
        LyricsList(
          reveal: LyricsReveal.bounce,
          light: _night,
          activeWord: word,
        ),
        ms: 4600,
      );
      balls.add((await _painted(tester, _accent))!);
      if (word != null) {
        final ground = (await _painted(tester, yellow))!;
        expect(balls.last.bottom, lessThanOrEqualTo(ground.top));
      }
      await tester.pumpWidget(const SizedBox());
    }
    // Higher, and whole: the ground is painted over what it meets.
    expect(balls[1].bottom, lessThan(balls[0].bottom));
    expect(balls[1].height, closeTo(balls[0].height, 1));
  });

  testWidgets('no ball on a line without word times, with animations off, or '
      'over a translation in its place', (tester) async {
    await _playing(tester, _bouncing, lyrics: syncedLyrics(3));
    expect(_ball, findsNothing);
    expect(await _painted(tester, _accent), isNull);
    await tester.pumpWidget(const SizedBox());

    final playback = await _playing(tester, _bouncing, still: true);
    expect(_ball, findsNothing);
    // The words still take their turn.
    final sweep = tester.widget<KTextSweep>(find.byType(KTextSweep).at(1));
    await _seek(tester, playback, 5200);
    expect(sweep.position!.value, const Duration(milliseconds: 5200));
    await tester.pumpWidget(const SizedBox());

    for (final replace in [false, true]) {
      final host = await _screen(
        tester,
        _skin(_bouncing),
        lyrics: _bounce(),
        playback: LyricPlayback(),
      );
      host.container
          .read(viewBox.notifier)
          .set(readyView({'aa bb cc': 'Đi đi'}));
      await turnTranslationOn(host.container, replace: replace);
      await tester.pumpAndSettle();
      expect(_ball, replace ? findsNothing : findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('no ball flies to or from a line a translation stands in the '
      'place of', (tester) async {
    // Each time only one of the two lines has a translation of its own.
    // Late: the translation comes to a ball already drawn, the song paused.
    for (final (translated, ms, starts, late) in [
      (2, 7990, const [0, 600, 1200], false),
      (1, 8250, const [500, 900, 1300], false),
      (2, 7990, const [0, 600, 1200], true),
      (1, 8250, const [500, 900, 1300], true),
    ]) {
      final playback = LyricPlayback();
      playback.playing.value = !late;
      final lines = [
        for (final (i, line) in _bounce(starts: starts).lines.indexed)
          LyricLine(
            line.time,
            i == translated ? 'dd ee ff' : line.text,
            words: line.words,
          ),
      ];
      final host = await _screen(
        tester,
        _skin(_marked),
        lyrics: Lyrics(lines: lines, synced: true, origin: LyricsOrigin.tag),
        line: translated == 2 ? 1 : 2,
        playback: playback,
      );
      Future<void> translate() async {
        host.container
            .read(viewBox.notifier)
            .set(readyView({'dd ee ff': 'Đi đi'}));
        await tester.pumpAndSettle();
      }

      await turnTranslationOn(host.container, replace: true);
      if (!late) await translate();
      await _seek(tester, playback, ms);
      if (late) {
        // What the ball's own layer holds: a row that grows may cover a ball
        // left where it was.
        final boundary = tester.renderObject(
          find
              .ancestor(of: _ball, matching: find.byType(RepaintBoundary))
              .first,
        );
        // Past the last look the ball takes after a tick.
        await tester.pump(const Duration(milliseconds: 500));
        expect(_picture(boundary), isNotNull, reason: '$ms');
        await translate();
        await tester.pump(const Duration(milliseconds: 400));
        expect(_picture(boundary), isNull, reason: '$ms');
      }
      expect(await _painted(tester, _accent), isNull, reason: '$ms, $late');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a ball goes on from the last word of a line to the first of the '
      'next, the clock running past the last word', (tester) async {
    // The last word ends at 5500; the next line starts at 8000.
    final playback = await _playing(tester, _marked, ms: 5400);
    final last = (await _painted(tester, _accent))!;
    // Between two reports the clock runs by itself, past the last word too.
    await _play(tester, playback, 5400, 5450);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
    expect(
      tester.widget<KTextSweep>(find.byType(KTextSweep).at(1)).position!.value,
      greaterThan(const Duration(milliseconds: 5600)),
    );
    await _play(tester, playback, 5650, 7700);
    final clock = tester
        .widget<KTextSweep>(find.byType(KTextSweep).at(1))
        .position!
        .value;
    expect(clock, greaterThan(const Duration(milliseconds: 7500)));
    // In the air, on its way down to the next row.
    await _seek(tester, playback, 7800);
    final flying = (await _painted(tester, _accent))!;
    expect(flying.center.dy, greaterThan(last.center.dy));
    expect(flying.center.dx, lessThan(last.center.dx));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the ball passes under the letters', (tester) async {
    final seen = <double>[];
    for (final list in [_marked, _bouncing]) {
      // Coming down through the words of the line it leaves.
      await _playing(tester, list, ms: 7800);
      final ball = await _painted(tester, _accent);
      seen.add(ball == null ? 0 : ball.width * ball.height);
      await tester.pumpWidget(const SizedBox());
    }
    expect(seen[1], lessThan(seen[0]));
  });

  testWidgets('the row of a new line draws the end of the flight, then the '
      'touch of its first word', (tester) async {
    // The next line starts at 8000, its first word 500 ms later.
    final lyrics = _bounce(starts: const [500, 900, 1300]);
    final next = await _playing(
      tester,
      _marked,
      lyrics: lyrics,
      line: 2,
      ms: 8250,
    );
    final flying = (await _painted(tester, _accent))!;
    expect(flying.center.dy, lessThan(_wordRect(tester, 2, 0).top));
    await _seek(tester, next, 8500);
    final landed = (await _painted(tester, _accent))!;
    expect(landed.center.dx, closeTo(_wordRect(tester, 2, 0).center.dx, 2));
    expect(landed.center.dy, greaterThan(flying.center.dy));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a ball falls onto the first word of the song, and of the line '
      'after a stretch without words or word times', (tester) async {
    // The line that is current 250 ms before each, and the row fallen onto.
    for (final (line, ms, row) in [
      (-1, 1750, 0),
      (1, 11750, 2),
      (3, 19750, 4),
    ]) {
      final playback = await _playing(
        tester,
        // A line not sung yet is out of sight: the ball is not.
        const LyricsList(
          reveal: LyricsReveal.bounce,
          light: _night,
          upcoming: LyricsOtherLines.hide,
        ),
        lyrics: _stretches,
        line: line,
        ms: ms - 200,
      );
      // Between two reports the clock runs by itself.
      await _play(tester, playback, ms - 200, ms - 100);
      final high = (await _painted(tester, _accent))!;
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 33));
      }
      expect(
        (await _painted(tester, _accent))!.center.dy,
        greaterThan(high.center.dy),
        reason: '$ms',
      );
      await _seek(tester, playback, ms);
      final ball = (await _painted(tester, _accent))!;
      final sweeps = find.byType(KTextSweep);
      // The timed rows come in order; the row without word times has none.
      final word = _wordRect(tester, const {0: 0, 2: 1, 4: 2}[row]!, 0);
      expect(sweeps, findsNWidgets(3));
      expect(ball.center.dx, closeTo(word.center.dx, 2), reason: '$ms');
      expect(ball.bottom, lessThan(word.top), reason: '$ms');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the ball is gone as soon as a line without word times is the '
      'current one', (tester) async {
    for (final (line, ms) in [
      // The clock may stand just short of the line.
      (1, 5990),
      (1, 7000),
      (3, 15990),
      (3, 16500),
    ]) {
      await _playing(tester, _bouncing, lyrics: _stretches, line: line, ms: ms);
      expect(await _painted(tester, _accent), isNull, reason: '$ms');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a picture stands for the ball, the dot where it does not '
      'decode', (tester) async {
    const green = Color(0xFF00FF00);
    final image = (await tester.runAsync(() {
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
          .drawRect(const Rect.fromLTWH(0, 0, 48, 48), Paint()..color = green);
      return recorder.endRecording().toImage(48, 48);
    }))!;
    addTearDown(image.dispose);
    for (final broken in [false, true]) {
      final playback = LyricPlayback();
      await _screen(
        tester,
        _skin(
          const LyricsList(
            reveal: LyricsReveal.bounce,
            light: _night,
            ballImage: 'assets/ball.png',
          ),
        ),
        lyrics: _bounce(),
        playback: playback,
        extra: [seekSkinLoaderProvider.overrideWithValue(_Loader(image))],
        around: (view) => LyricsSceneScope(
          files: LyricsSceneFiles(
            'ball',
            (_) async => broken ? null : Uint8List(1),
          ),
          child: view,
        ),
      );
      await settleIo(tester);
      await _seek(tester, playback, 4600);
      final picture = await _painted(tester, green);
      final dot = await _painted(tester, _accent);
      expect(picture == null, broken, reason: '$broken');
      expect(dot == null, !broken, reason: '$broken');
      if (picture != null) {
        final word = _wordRect(tester, 1, 1);
        expect(picture.center.dx, closeTo(word.center.dx, 2));
        expect(picture.bottom, lessThan(word.top + 2));
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the ball goes from right to left over right to left words', (
    tester,
  ) async {
    final lyrics = Lyrics(
      lines: [
        for (final line in _bounce().lines)
          LyricLine(line.time, 'אב גד הו', words: line.words),
      ],
      synced: true,
      origin: LyricsOrigin.tag,
    );
    final playback = await _playing(tester, _bouncing, lyrics: lyrics);
    var before = double.infinity;
    for (final (ms, word) in [(4000, 0), (4600, 1), (5200, 2)]) {
      await _seek(tester, playback, ms);
      final ball = (await _painted(tester, _accent))!;
      expect(
        ball.center.dx,
        closeTo(_wordRect(tester, 1, word).center.dx, 2),
        reason: '$ms',
      );
      expect(ball.center.dx, lessThan(before), reason: '$ms');
      before = ball.center.dx;
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a ball at rest is not drawn again', (tester) async {
    // 1200 ms apart: it waits from the squash of one touch until 700 ms.
    final playback = await _playing(
      tester,
      _bouncing,
      lyrics: _bounce(starts: const [0, 1200, 2400]),
      ms: 4200,
    );
    final boundary = tester.renderObject(
      find.ancestor(of: _ball, matching: find.byType(RepaintBoundary)).first,
    );
    await _play(tester, playback, 4200, 4300);
    final drawn = <Layer?>{_picture(boundary)};
    await _play(
      tester,
      playback,
      4300,
      4600,
      each: () => drawn.add(_picture(boundary)),
    );
    expect(drawn, hasLength(1));
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a ball in the air is drawn at the pace of the clock, and stops '
      'with the song', (tester) async {
    // In the air from 4100 to 4600.
    final playback = await _playing(tester, _marked, ms: 4200);
    await _play(tester, playback, 4200, 4300);
    final boundary = tester.renderObject(
      find.ancestor(of: _ball, matching: find.byType(RepaintBoundary)).first,
    );
    final drawn = <Layer?>{_picture(boundary)};
    // Eight frames, over which the clock ticks twice.
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      drawn.add(_picture(boundary));
    }
    expect(drawn.length, inInclusiveRange(2, 3));
    playback.playing.value = false;
    // Past the one look after the last tick.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final stopped = _picture(boundary);
    await tester.pump(const Duration(milliseconds: 100));
    expect(_picture(boundary), same(stopped));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a glow comes on once the sung line is sung to its end, not on '
      'its translation', (tester) async {
    final playback = LyricPlayback();
    await _screen(
      tester,
      _skin(const LyricsList(light: _night, glow: 4)),
      lyrics: _timed,
      translation: 'Đi đi',
      playback: playback,
    );
    List<Shadow>? shadows(String text, int at) =>
        _style(tester, text, at: at).shadows;

    playback.report(5000);
    await tester.pump(const Duration(milliseconds: 100));
    expect(shadows('Sing it now', 1), isNull);
    playback.report(7500);
    await tester.pump(const Duration(milliseconds: 100));
    expect(shadows('Sing it now', 1), [
      Shadow(color: _accent.withValues(alpha: .6), blurRadius: 8),
    ]);
    expect(shadows('Sing it now', 0), isNull);
    expect(shadows('Đi đi', 1), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

/// Two words a line: after an intro, a stretch without words and a line
/// without word times, each followed by a timed line.
final _stretches = Lyrics(
  lines: [
    for (final (time, text) in const [
      (2000, 'aa bb'),
      (6000, ''),
      (12000, 'cc dd'),
      (16000, 'only the line'),
      (20000, 'ee ff'),
    ])
      LyricLine(
        Duration(milliseconds: time),
        text,
        words: text.length != 5
            ? const []
            : [
                for (var k = 0; k < 2; k++)
                  LyricWord(
                    Duration(milliseconds: time + k * 600),
                    Duration(milliseconds: time + k * 600 + 300),
                    k * 3,
                    k * 3 + 2,
                  ),
              ],
      ),
  ],
  synced: true,
  origin: LyricsOrigin.tag,
);

/// A marker is opaque, so the ball is drawn over the words: seen in flight.
const LyricsList _marked = LyricsList(
  reveal: LyricsReveal.bounce,
  light: _night,
  activeLine: CodeActiveLine.marker,
);

const LyricsList _bouncing = LyricsList(
  reveal: LyricsReveal.bounce,
  light: _night,
);

/// Three lines 4 s apart, 'aa bb cc' with words at 0, 600 and 1200 ms.
Lyrics _bounce({List<int> starts = const [0, 600, 1200]}) => Lyrics(
  lines: [
    for (var i = 0; i < 3; i++)
      LyricLine(
        Duration(seconds: i * 4),
        'aa bb cc',
        words: [
          for (final (k, start) in starts.indexed)
            LyricWord(
              Duration(milliseconds: i * 4000 + start),
              Duration(milliseconds: i * 4000 + start + 300),
              k * 3,
              k * 3 + 2,
            ),
        ],
      ),
  ],
  synced: true,
  origin: LyricsOrigin.tag,
);

final _ball = find.byKey(bounceBallKey);

/// Runs the song from [ms] on.
Future<LyricPlayback> _playing(
  WidgetTester tester,
  LyricsList list, {
  Lyrics? lyrics,
  int line = 1,
  int ms = 4000,
  bool still = false,
  String? translation,
}) async {
  final playback = LyricPlayback();
  playback.playing.value = true;
  await _screen(
    tester,
    _skin(list),
    lyrics: lyrics ?? _bounce(),
    line: line,
    still: still,
    translation: translation,
    playback: playback,
  );
  await _seek(tester, playback, ms);
  return playback;
}

/// Puts the song at [ms] with the clock standing there.
Future<void> _seek(WidgetTester tester, LyricPlayback playback, int ms) async {
  playback.playing.value = false;
  await tester.pump();
  playback.report(ms);
  await tester.pump();
  await tester.pump();
}

/// Plays from [from] to [to], the player reporting on the way as it does.
Future<void> _play(
  WidgetTester tester,
  LyricPlayback playback,
  int from,
  int to, {
  VoidCallback? each,
}) async {
  playback.playing.value = true;
  await tester.pump();
  for (var at = from + 33; at <= to; at += 33) {
    playback.report(at);
    await tester.pump(const Duration(milliseconds: 33));
    each?.call();
  }
}

/// The picture [boundary] last drew: another one once it draws again.
Layer? _picture(RenderObject boundary) => boundary.debugLayer!.firstChild;

/// The box of the pixels of exactly [colour], in the view.
Future<Rect?> _painted(WidgetTester tester, Color colour) async {
  final pixels = await _pixels(tester);
  Rect? found;
  final want = colour.toARGB32();
  for (var y = 0; y < 800; y++) {
    for (var x = 0; x < 400; x++) {
      final at = (y * 1200 + x) * 4;
      if (pixels[at] == ((want >> 16) & 0xFF) &&
          pixels[at + 1] == ((want >> 8) & 0xFF) &&
          pixels[at + 2] == (want & 0xFF)) {
        final pixel = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
        found = found?.expandToInclude(pixel) ?? pixel;
      }
    }
  }
  return found;
}

/// Where word [word] of the row [line] stands on screen.
Rect _wordRect(WidgetTester tester, int line, int word) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find
        .descendant(
          of: find.byType(KTextSweep).at(line),
          matching: find.byType(RichText),
        )
        .first,
  );
  final box = paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: word * 3, extentOffset: word * 3 + 2),
      )
      .first
      .toRect();
  return MatrixUtils.transformRect(paragraph.getTransformTo(null), box);
}

class _Loader extends SeekSkinLoader {
  const _Loader(this.image);

  final ui.Image image;

  @override
  Future<SkinImageResult> decode(
    String name,
    Uint8List bytes, {
    required double boxWidth,
    required double boxHeight,
    required double dpr,
    int frames = 1,
  }) async => SkinImageDecoded(image.clone());
}

/// Lines timed word by word.
final _timed = Lyrics(
  lines: [
    for (var i = 0; i < 3; i++)
      LyricLine(
        Duration(seconds: i * 4),
        'Sing it now',
        words: [
          LyricWord(
            Duration(seconds: i * 4),
            Duration(seconds: i * 4 + 3),
            0,
            11,
          ),
        ],
      ),
  ],
  synced: true,
  origin: LyricsOrigin.tag,
);
