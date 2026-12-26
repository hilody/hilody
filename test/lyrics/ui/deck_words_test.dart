import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/src/lyrics/domain/reading/deck_reading.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_size.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/state/translation/translation_settings.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/lyrics/ui/lyric_clock.dart';
import 'package:hilody/src/lyrics/ui/now_playing_deck_line.dart';
import 'package:hilody/src/lyrics/ui/now_playing_deck_lyrics.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_state.dart';
import 'package:hilody/src/lyrics/ui/style/chat_row.dart' show ChatGapContent;
import 'package:hilody/src/lyrics/ui/translation/translated_line_text.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'lyric_playback.dart';
import 'lyrics_ui_host.dart';
import 'translation/translation_ui_host.dart';

/// Far more rows than the two the words take.
final _long = List.generate(30, (i) => 'word$i').join(' ');
const _translated =
    'bản dịch này dài hơn hai hàng của một trang lời nên nó '
    'cũng phải trôi theo câu đang hát để người nghe đọc được cho hết câu';
const _row = 30.0;

/// How far under their row the words of 23 in 30, and the 16 in 21 under
/// them, are drawn.
const _drop = 3.0;
const _addedDrop = 2.0;

Lyrics _timed(List<LyricLine> lines) =>
    Lyrics(lines: lines, synced: true, origin: LyricsOrigin.lrc);

/// [text] with a time for every word, sung over [seconds] from the start.
LyricLine _marked(String text, int seconds) {
  final words = <LyricWord>[];
  final all = text.split(' ');
  var from = 0;
  for (var i = 0; i < all.length; i++) {
    Duration at(int n) =>
        Duration(milliseconds: seconds * 1000 * n ~/ all.length);
    words.add(LyricWord(at(i), at(i + 1), from, from + all[i].length));
    from += all[i].length + 1;
  }
  return LyricLine(Duration.zero, text, words: words);
}

/// The page 141 tall, as on a row of 144, at line [line].
Future<(LyricsUiHost, LyricPlayback)> _pump(
  WidgetTester tester,
  Lyrics lyrics, {
  int line = 0,
  TranslationView? view,
  bool still = false,
  bool playing = false,
  bool replace = false,
  double height = 141,
  double textScale = 1,
  LyricsStyle? style,
  List<Override> extra = const [],
}) async {
  final playback = LyricPlayback()..playing.value = playing;
  addTearDown(playback.dispose);
  playback.report(0);
  final shown = LyricsShown(lyrics);
  final host = LyricsUiHost(
    lyrics: shown,
    line: line,
    extra: <Override>[
      ...translationOverrides(),
      ...playback.overrides,
      ...extra,
    ],
  );
  if (style != null) {
    await host.container
        .read(lyricsStyleChoiceProvider.notifier)
        .set(BuiltinLyricsStyle(style));
  }
  final state = PlayingLyrics(
    entryId: 1,
    trackId: const TrackId(1),
    lyrics: shown,
  );
  await host.pump(
    tester,
    Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: 312,
        height: height,
        child: DeckLyrics(
          playing: state,
          state: NowPlayingLyricState.of(AppLocalizationsEn(), state),
          size: Size(312, height),
          visible: true,
        ),
      ),
    ),
    disableAnimations: still,
    textScale: textScale,
  );
  if (view != null) {
    host.container.read(viewBox.notifier).set(view);
    await turnTranslationOn(host.container, replace: replace);
  }
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  return (host, playback);
}

/// How far [text] has rolled in its window, and the rows it has.
({double offset, int rows}) _rolled(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderBox>(
    find.text(text, findRichText: true),
  );
  final box = tester.renderObject<RenderBox>(find.byType(KRollRows));
  final rows = (paragraph.size.height / _row).round();
  // The words are the first child: their window starts at the top.
  return (
    offset: _drop - paragraph.localToGlobal(Offset.zero, ancestor: box).dy,
    rows: rows,
  );
}

Future<void> _at(WidgetTester tester, LyricPlayback playback, int ms) async {
  playback.report(ms);
  await tester.pump();
  await tester.pumpAndSettle();
}

LyricClock _clock(WidgetTester tester) =>
    tester
            .widget<TranslatedLineText>(find.byType(TranslatedLineText))
            .roll!
            .position!
        as LyricClock;

void main() {
  testWidgets('words without times roll by the time of their line, and back', (
    tester,
  ) async {
    final (_, playback) = await _pump(
      tester,
      _timed([
        LyricLine(Duration.zero, _long),
        const LyricLine(Duration(seconds: 10), 'Next'),
      ]),
    );
    final rows = _rolled(tester, _long).rows;
    expect(rows, greaterThan(4));
    for (final ms in [1000, 4000, 9900, 1000]) {
      await _at(tester, playback, ms);
      final sung = (ms / 10000 * rows).floor();
      expect(
        _rolled(tester, _long).offset,
        (sung - 1).clamp(0, rows - 2) * _row,
        reason: '$ms ms',
      );
    }
  });

  testWidgets('words with times show the row of the voice, also after a seek '
      'to the end', (tester) async {
    final (_, playback) = await _pump(
      tester,
      _timed([_marked(_long, 4), const LyricLine(Duration(seconds: 24), 'N')]),
    );
    final rows = _rolled(tester, _long).rows;
    expect(_rolled(tester, _long).offset, 0);
    await _at(tester, playback, 3900);
    expect(_rolled(tester, _long).offset, (rows - 2) * _row);
  });

  testWidgets('words with times go by the voice, not by the clock', (
    tester,
  ) async {
    // Every word but the last in the first second, the last one over three.
    final sung = _marked(_long, 1);
    final last = sung.words.last;
    final (_, playback) = await _pump(
      tester,
      _timed([
        LyricLine(
          Duration.zero,
          _long,
          words: [
            ...sung.words.take(sung.words.length - 1),
            LyricWord(
              const Duration(seconds: 1),
              const Duration(seconds: 4),
              last.from,
              last.to,
            ),
          ],
        ),
        const LyricLine(Duration(seconds: 24), 'N'),
      ]),
    );
    await _at(tester, playback, 2000);
    final rows = _rolled(tester, _long).rows;
    expect(_rolled(tester, _long).offset, (rows - 2) * _row);
  });

  testWidgets('the translation stands by the words and reaches its last row '
      'with the last word', (tester) async {
    final (_, playback) = await _pump(
      tester,
      _timed([_marked(_long, 4), const LyricLine(Duration(seconds: 24), 'N')]),
      view: readyView({_long: _translated}),
    );
    final window = tester.getRect(find.byType(KRollRows));
    final translation = find.text(_translated);
    final start = tester.getTopLeft(translation).dy;
    expect(start, lessThan(window.bottom));
    final height = tester.getSize(translation).height;
    await _at(tester, playback, 4000);
    expect(tester.getBottomLeft(translation).dy, window.bottom + _addedDrop);
    expect(start - tester.getTopLeft(translation).dy, height - 2 * 21);
    await _at(tester, playback, 20000);
    expect(tester.getBottomLeft(translation).dy, window.bottom + _addedDrop);
  });

  testWidgets('with animations off nothing is swept and rows still move on, '
      'at once', (tester) async {
    final (_, playback) = await _pump(
      tester,
      _timed([_marked(_long, 4), const LyricLine(Duration(seconds: 24), 'N')]),
      still: true,
    );
    expect(tester.widget<KTextSweep>(find.byType(KTextSweep)).position, isNull);
    playback.report(3900);
    await tester.pump();
    final rows = _rolled(tester, _long).rows;
    expect(_rolled(tester, _long).offset, (rows - 2) * _row);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the clock of lines without word times runs only while a line '
      'has rows out of sight', (tester) async {
    final (host, playback) = await _pump(
      tester,
      _timed([
        const LyricLine(Duration.zero, 'Short'),
        LyricLine(const Duration(seconds: 4), _long),
        const LyricLine(Duration(seconds: 14), 'Short again'),
      ]),
    );
    playback.playing.value = true;
    await tester.pump();
    expect(_clock(tester).running, isFalse);
    host.setLine(1);
    // A report that moved: playing was only just pressed.
    playback.report(4000);
    playback.report(4100);
    await tester.pump();
    await tester.pump();
    expect(_clock(tester).running, isTrue);
    playback.report(14000);
    host.setLine(2);
    await tester.pump();
    await tester.pump();
    expect(_clock(tester).running, isFalse);
  });

  testWidgets('a long stretch counts in the place of the line, a short one '
      'keeps the line', (tester) async {
    Lyrics gap(int seconds) => _timed([
      const LyricLine(Duration.zero, 'Sung'),
      const LyricLine(Duration(seconds: 4), ''),
      LyricLine(Duration(seconds: 4 + seconds), 'Next'),
      LyricLine(Duration(seconds: 8 + seconds), 'Later'),
      LyricLine(Duration(seconds: 12 + seconds), 'Last'),
    ]);
    await _pump(tester, gap(2), line: 1);
    expect(find.text('Sung'), findsOneWidget);
    expect(find.byType(ChatGapContent), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, gap(8), line: 1);
    expect(find.text('Sung'), findsNothing);
    expect(find.byType(ChatGapContent), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
  });

  testWidgets('at the end of the song the lines before fill the room', (
    tester,
  ) async {
    await _pump(tester, syncedLyrics(6, text: (i) => 'Line $i'), line: 5);
    final sung = tester.getTopLeft(find.text('Line 5')).dy;
    for (final before in ['Line 3', 'Line 4']) {
      expect(tester.getTopLeft(find.text(before)).dy, lessThan(sung));
    }
    expect(
      tester.getTopLeft(find.text('Line 3')).dy,
      lessThan(tester.getTopLeft(find.text('Line 4')).dy),
    );
  });

  testWidgets('a replacing translation also takes the next lines, those '
      'still without one stay', (tester) async {
    await _pump(
      tester,
      syncedLyrics(6, text: (i) => 'Line $i'),
      view: readyView({'Line 0': 'Dòng 0', 'Line 1': 'Dòng 1'}),
      replace: true,
    );
    expect(find.text('Dòng 1'), findsOneWidget);
    expect(find.text('Line 1'), findsNothing);
    expect(find.text('Line 2'), findsOneWidget);
  });

  testWidgets('the seconds of a long stretch are large, bold and in full ink', (
    tester,
  ) async {
    await _pump(
      tester,
      _timed([
        const LyricLine(Duration.zero, 'Sung'),
        const LyricLine(Duration(seconds: 4), ''),
        const LyricLine(Duration(seconds: 12), 'Next'),
      ]),
      line: 1,
    );
    final gap = find.byType(ChatGapContent);
    final seconds = tester.widget<Text>(
      find.descendant(of: gap, matching: find.byType(Text)),
    );
    expect(seconds.style!.fontSize, closeTo(18.4, .01));
    expect(seconds.style!.fontWeight, FontWeight.w700);
    expect(
      seconds.style!.color,
      Theme.of(tester.element(gap)).colorScheme.onSurface,
    );
  });

  testWidgets('a right to left line stands at the right edge', (tester) async {
    const line = 'مرحبا';
    await _pump(tester, _timed([const LyricLine(Duration.zero, line)]));
    final page = tester.getRect(find.byType(DeckLyrics));
    final paragraph = tester.renderObject<RenderParagraph>(find.text(line));
    final boxes = paragraph.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: line.length),
    );
    final right = paragraph
        .localToGlobal(Offset(boxes.map((b) => b.right).reduce(_max), 0))
        .dx;
    expect(right, closeTo(page.right - 24, 1));
  });

  testWidgets('the low row holds a row of the line and one of its '
      'translation, and rolls the line', (tester) async {
    final playback = LyricPlayback();
    addTearDown(playback.dispose);
    playback.report(0);
    final lyrics = _timed([
      _marked(_long, 4),
      const LyricLine(Duration(seconds: 24), 'N'),
    ]);
    final host = LyricsUiHost(
      lyrics: LyricsShown(lyrics),
      line: 0,
      extra: [...translationOverrides(), ...playback.overrides],
    );
    await host.pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 312,
          child: DeckLyricLine(
            trackId: const TrackId(1),
            lyrics: lyrics,
            visible: true,
          ),
        ),
      ),
    );
    host.container.read(viewBox.notifier).set(readyView({_long: 'Hát'}));
    await turnTranslationOn(host.container);
    await tester.pumpAndSettle();
    final box = tester.getRect(find.byType(KRollRows));
    expect(box.height, 23 + 2 + 18);
    // Drawn 1 under its row, the words above it 2.
    expect(tester.getRect(find.text('Hát')).bottom, box.bottom + 1);
    playback.report(3900);
    await tester.pump();
    await tester.pumpAndSettle();
    final words = tester.getRect(find.text(_long, findRichText: true));
    expect(words.bottom, box.top + 23 + 2);
  });

  testWidgets('a short line in a bubble stays narrow while it may roll', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: TranslatedLineText(
            original: 'Hi',
            textAlign: TextAlign.start,
            duration: Duration.zero,
            hug: true,
            roll: LineRoll(
              limit: 100,
              position: null,
              range: (from: Duration.zero, to: Duration.zero),
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(KRollRows)).width, lessThan(100));
  });

  // The page of a row of 89 and of 92 at 200 %, and of 67 at 160 %.
  for (final (scale, height) in [(2.0, 78.0), (2.0, 81.0), (1.6, 62.0)]) {
    for (final style in LyricsStyle.values) {
      testWidgets('text ×$scale in ${style.name}, $height of page: large '
          'words and the translation stand whole in it', (tester) async {
        await _pump(
          tester,
          _timed([
            LyricLine(Duration.zero, _long),
            const LyricLine(Duration(seconds: 10), 'Next'),
          ]),
          view: readyView({_long: 'Hát'}),
          height: height,
          textScale: scale,
          style: style,
        );
        final page = tester.getRect(find.byType(DeckLyrics));
        expect(
          tester.getRect(find.byType(KRollRows)).bottom,
          lessThanOrEqualTo(page.bottom),
        );
        // Its box stands lower by what it is drawn under its row.
        expect(
          tester.getRect(find.text('Hát')).bottom,
          lessThanOrEqualTo(page.bottom + (.15 * 14 * scale).floor()),
        );
        expect(find.text('Next'), findsNothing);
      });
    }

    testWidgets('text ×$scale, $height of page: two rows of words without a '
        'translation', (tester) async {
      await _pump(
        tester,
        _timed([LyricLine(Duration.zero, _long)]),
        height: height,
        textScale: scale,
      );
      final words = tester.getRect(find.byType(KRollRows));
      expect(words.height / 2, greaterThanOrEqualTo(17 * scale * 1.1));
      expect(
        words.bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(DeckLyrics)).bottom),
      );
    });
  }

  testWidgets('lyrics without times show their first five lines, still, '
      'each with its translation', (tester) async {
    final lyrics = plainLyrics(9);
    await _pump(
      tester,
      lyrics,
      view: readyView({'Plain 0': 'Một'}),
      height: 141,
    );
    final lines = [
      for (var i = 0; i < 9; i++)
        if (find.text('Plain $i').evaluate().isNotEmpty) i,
    ];
    expect(lines, [0, 1, 2, 3, 4]);
    expect(
      tester.getTopLeft(find.text('Một')).dy,
      greaterThan(tester.getTopLeft(find.text('Plain 0')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Plain 1')).dy,
      greaterThan(tester.getTopLeft(find.text('Một')).dy),
    );
    // The fade starts under the last whole line: 48 and three of 28.
    final top = tester.getTopLeft(find.byType(DeckLyrics)).dy;
    expect(tester.getTopLeft(find.byType(KGroundFade)).dy - top, 132);
    await tester.pump(const Duration(seconds: 60));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('large text shows two lines without times and no translation', (
    tester,
  ) async {
    await _pump(
      tester,
      plainLyrics(9),
      view: readyView({'Plain 0': 'Một'}),
      height: 78,
      textScale: 2,
    );
    expect(find.text('Một'), findsNothing);
    final page = tester.getRect(find.byType(DeckLyrics));
    expect(
      tester.getRect(find.text('Plain 1')).bottom,
      lessThanOrEqualTo(page.bottom),
    );
    expect(find.text('Plain 2'), findsNothing);
  });

  // Nunito takes 1.25 of its size from the top of an accent to the foot of a
  // tail at 32, and a little more of a smaller one.
  testWidgets('large text rolls in rows that hold its tails and accents', (
    tester,
  ) async {
    for (final height in [79.0, 141.0]) {
      await tester.pumpWidget(const SizedBox());
      await _pump(
        tester,
        _timed([LyricLine(Duration.zero, _long)]),
        view: readyView({_long: _translated}),
        height: height,
        textScale: 2,
      );
      for (final text in tester.widgetList<KRollText>(find.byType(KRollText))) {
        expect(
          text.row,
          greaterThanOrEqualTo((text.size * (text.size < 30 ? 1.29 : 1.25))),
          reason: '${text.kind} of ${text.size} at $height',
        );
      }
    }
  });

  testWidgets('a low page gives the room of the ruby to the translation', (
    tester,
  ) async {
    final ruby = lyricsReadingProvider.overrideWith(
      (ref, key) => AsyncData(
        LyricsReading(
          source: InlineReadingSource(),
          language: 'ja',
          byText: {
            '夜空': LineReading(
              text: 'yozora',
              ruby: [RubySpan(start: 0, end: 2, text: 'よぞら')],
            ),
          },
        ),
      ),
    );
    final lyrics = _timed([const LyricLine(Duration.zero, '夜空')]);
    // Low is under 120 times the text scale of the row, its label included.
    for (final (scale, height, has) in [
      (1.0, 141.0, true),
      (1.0, 89.0, false),
      (1.3, 154.0, true),
      (1.3, 152.0, false),
      (1.5, 178.0, true),
      (1.5, 176.0, false),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await _pump(
        tester,
        lyrics,
        view: readyView({'夜空': 'Đêm'}),
        height: height,
        textScale: scale,
        extra: [ruby],
      );
      expect(find.text('Đêm'), findsOneWidget);
      expect(
        find.byType(KRubyText),
        has ? findsOneWidget : findsNothing,
        reason: '$height at $scale',
      );
    }
  });

  testWidgets('a low page keeps the translation at the usual size', (
    tester,
  ) async {
    for (final (height, size) in [(141.0, 16 * .75 / .62), (89.0, 16.0)]) {
      await tester.pumpWidget(const SizedBox());
      final (host, _) = await _pump(
        tester,
        _timed([const LyricLine(Duration.zero, 'Sung')]),
        view: readyView({'Sung': 'Hát'}),
        height: height,
      );
      await host.container
          .read(translationSizeProvider.notifier)
          .set(TranslationSize.large);
      await tester.pumpAndSettle();
      final text = tester.renderObject<RenderParagraph>(find.text('Hát')).text;
      expect(text.style!.fontSize, closeTo(size, .01), reason: '$height');
    }
  });

  testWidgets('the sung line keeps its contrast while dimmed, not yet sung', (
    tester,
  ) async {
    // Reads on white in full, not at the opacity of the unsung words.
    const primary = Color(0xFF6F6F6F);
    final lyrics = _timed([const LyricLine(Duration.zero, 'Sung')]);
    final shown = LyricsShown(lyrics);
    final host = LyricsUiHost(
      lyrics: shown,
      line: 0,
      extra: [...translationOverrides()],
    );
    final state = PlayingLyrics(
      entryId: 1,
      trackId: const TrackId(1),
      lyrics: shown,
    );
    await host.pump(
      tester,
      Builder(
        builder: (context) => Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme
                .copyWith(primary: primary, surface: const Color(0xFFFFFFFF)),
          ),
          child: DeckLyrics(
            playing: state,
            state: NowPlayingLyricState.of(AppLocalizationsEn(), state),
            size: const Size(312, 141),
            visible: true,
          ),
        ),
      ),
    );
    final ink = DefaultTextStyle.of(
      tester.element(find.byType(TranslatedLineText)),
    ).style.color;
    expect(ink, isNot(primary));
  });

  testWidgets('the last line rolls to the end of the song', (tester) async {
    final (_, playback) = await _pump(
      tester,
      _timed([LyricLine(Duration.zero, _long)]),
    );
    final rows = _rolled(tester, _long).rows;
    // Half of three minutes: half of the rows, not all of them.
    await _at(tester, playback, 90000);
    expect(_rolled(tester, _long).offset, (rows ~/ 2 - 1) * _row);
  });

  testWidgets('large text gives the words one row beside a translation', (
    tester,
  ) async {
    // Room for more: two rows of words and the translation would fit.
    await _pump(
      tester,
      _timed([LyricLine(Duration.zero, _long)]),
      view: readyView({_long: 'Hát'}),
      height: 200,
      textScale: 2,
    );
    final words = tester.getRect(find.byType(KRollRows));
    // 4: what the translation is drawn under its row.
    expect(tester.getTopLeft(find.text('Hát')).dy - words.top, 40 + 2 + 4);
  });

  test(
    'the translation takes the room of the reading only when short of it',
    () {
      const reading = LineReading(
        displayText: 'x',
        text: 'r',
        ruby: [RubySpan(start: 0, end: 1, text: 'f')],
      );
      LineReading? of({
        bool translating = true,
        bool low = false,
        bool big = false,
        bool dialog = false,
      }) => deckReading(
        reading,
        translating: translating,
        low: low,
        big: big,
        dialog: dialog,
      );
      expect(of(), reading);
      expect(of(translating: false, low: true, big: true), reading);
      expect(of(low: true), const LineReading(displayText: 'x', text: 'r'));
      expect(of(low: true, dialog: true), const LineReading(displayText: 'x'));
      expect(of(big: true), const LineReading(displayText: 'x'));
    },
  );
}

double _max(double a, double b) => a > b ? a : b;
