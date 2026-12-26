import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/lyrics/ui/lyrics_gap_mark.dart';
import 'package:hilody/src/lyrics/ui/now_playing_deck_lyrics.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_state.dart';
import 'package:hilody/src/lyrics/ui/style/chat_look.dart';
import 'package:hilody/src/lyrics/ui/style/chat_row.dart' show ChatGapContent;
import 'package:hilody/src/lyrics/ui/style/dialog_box.dart';
import 'package:hilody/src/lyrics/ui/translation/translation_placeholder.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/reading_segment.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'lyrics_ui_host.dart';
import 'translation/translation_ui_host.dart';

const _long = 'one two three four five six seven eight nine ten eleven twelve';

Lyrics _lyrics(List<String> lines) =>
    syncedLyrics(lines.length, text: (i) => lines[i]);

/// The page at [height], at line [line] of [lines].
Future<LyricsUiHost> _pump(
  WidgetTester tester,
  double height, {
  List<String> lines = const ['Sung', 'Next'],
  int line = 0,
  String? reading,
  List<ReadingSegment> segments = const [],
  TranslationView? view,
  String target = 'vi',
  bool replace = false,
  LyricsStyle? style,
  bool reply = false,
  double textScale = 1,
  Lyrics? timed,
}) async {
  final lyrics = LyricsShown(timed ?? _lyrics(lines));
  final host = LyricsUiHost(
    lyrics: lyrics,
    line: line,
    extra: <Override>[
      ...translationOverrides(target: target),
      playbackPositionProvider.overrideWith((ref) => const Stream.empty()),
      if (reading != null)
        lyricsReadingProvider.overrideWith(
          (ref, key) => AsyncData(
            LyricsReading(
              source: const InlineReadingSource(),
              language: 'ja',
              byText: {
                lines[line]: LineReading(text: reading, segments: segments),
              },
            ),
          ),
        ),
    ],
  );
  if (style != null) {
    await host.container
        .read(lyricsStyleChoiceProvider.notifier)
        .set(BuiltinLyricsStyle(style));
    await host.container.read(lyricsChatReplyProvider.notifier).set(reply);
  }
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
        height: height,
        child: DeckLyrics(
          playing: playing,
          state: NowPlayingLyricState.of(AppLocalizationsEn(), playing),
          size: Size(312, height),
          visible: true,
        ),
      ),
    ),
    textScale: textScale,
  );
  if (view != null) {
    host.container.read(viewBox.notifier).set(view);
    await turnTranslationOn(host.container, replace: replace);
    await tester.pump();
    await tester.pump();
  }
  final e = tester.takeException();
  if (e is Error) debugPrint('$e\n${e.stackTrace}');
  expect(e, isNull);
  return host;
}

Text _text(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text));

Color _fill(WidgetTester tester, Key key) =>
    (tester.widget<DecoratedBox>(find.byKey(key)).decoration as BoxDecoration)
        .color!;

void main() {
  testWidgets('the chat style draws the sung line alone, in a bubble of its '
      'side', (tester) async {
    // Two stanzas: line 2 is on the second side.
    await _pump(
      tester,
      160,
      style: LyricsStyle.chat,
      lines: ['One', '', 'Sung', 'Next'],
      line: 2,
    );
    final scheme = Theme.of(tester.element(find.byType(DeckLyrics)))
        .colorScheme;
    expect(find.text('Next'), findsNothing);
    expect(_fill(tester, deckBubbleKey), scheme.tertiary);
    expect(_text(tester, 'Sung').style!.color, scheme.onTertiary);
    expect(tester.getSize(find.byKey(deckBubbleKey)).width, lessThan(150));
  });

  for (final (seconds, shown) in [(3, true), (2, false)]) {
    testWidgets('a wordless stretch of $seconds s in the chat card '
        '${shown ? 'has its own bubble' : 'keeps the sung line'}', (
      tester,
    ) async {
      await _pump(
        tester,
        160,
        style: LyricsStyle.chat,
        line: 1,
        timed: Lyrics(
          lines: [
            const LyricLine(Duration.zero, 'Sung'),
            const LyricLine(Duration(seconds: 4), ''),
            LyricLine(Duration(seconds: 4 + seconds), 'Next'),
          ],
          synced: true,
          origin: LyricsOrigin.tag,
        ),
      );
      expect(find.text('Next'), findsNothing);
      expect(find.byType(LyricsGapMark), findsNothing);
      expect(find.text('Sung'), shown ? findsNothing : findsOneWidget);
      expect(
        find.text(AppLocalizationsEn().lyricsChatGapLeft(seconds)),
        shown ? findsOneWidget : findsNothing,
      );
    });
  }

  for (final replace in [false, true]) {
    testWidgets('the chat card sweeps the sung line and its reading at 80 '
        'percent, ${replace ? 'small above a replacing translation' : 'with a '
                  'reply left alone'}', (tester) async {
      await _pump(
        tester,
        160,
        style: LyricsStyle.chat,
        reply: true,
        reading: 'utatta',
        segments: const [
          ReadingSegment(srcStart: 0, srcEnd: 4, readStart: 0, readEnd: 6),
        ],
        timed: const Lyrics(
          lines: [
            LyricLine(
              Duration.zero,
              'Sung',
              words: [LyricWord(Duration.zero, Duration(seconds: 2), 0, 4)],
            ),
          ],
          synced: true,
          origin: LyricsOrigin.lrc,
        ),
        lines: ['Sung'],
        view: readyView({'Sung': 'Hát'}),
        replace: replace,
      );
      Finder sweepOf(String text) =>
          find.ancestor(of: find.text(text), matching: find.byType(KTextSweep));
      final sung = tester.widget<KTextSweep>(sweepOf('Sung'));
      expect(sung.unsung, 0.8);
      expect(sung.position, isNotNull);
      expect(tester.widget<KTextSweep>(sweepOf('utatta')).unsung, 0.8);
      // Dimmed by the sweep alone, not by its own colour too.
      expect(_text(tester, 'utatta').style!.color!.a, 1);
      expect(sweepOf('Hát'), findsNothing);
    });
  }

  testWidgets('a long line takes the two rows drawn in its bubble', (
    tester,
  ) async {
    await _pump(tester, 160, style: LyricsStyle.chat, lines: [_long, 'Next']);
    expect(_text(tester, _long).maxLines, 2);
    expect(tester.getSize(find.byKey(deckBubbleKey)).height, 2 * 24 + 20);
  });

  testWidgets('a translation as a reply is a second bubble of one row', (
    tester,
  ) async {
    await _pump(
      tester,
      160,
      style: LyricsStyle.chat,
      reply: true,
      view: readyView({'Sung': 'Hát'}),
    );
    final scheme = Theme.of(tester.element(find.byType(DeckLyrics)))
        .colorScheme;
    expect(_fill(tester, deckReplyKey), scheme.tertiaryContainer);
    expect(_text(tester, 'Hát').style!.color, scheme.onTertiaryContainer);
    expect(tester.getSize(find.byKey(deckReplyKey)).height, 20 + 10);
  });

  testWidgets('a thin rule as wide as the words parts a translation from '
      'them, taking no height', (tester) async {
    await _pump(
      tester,
      160,
      style: LyricsStyle.chat,
      lines: ['Sung line', 'Next'],
      view: readyView({'Sung line': 'Hát'}),
    );
    final rule = tester.getRect(find.byKey(deckRuleKey));
    final sung = tester.getRect(find.text('Sung line'));
    expect(rule.width, moreOrLessEquals(sung.width, epsilon: 1));
    expect(rule.top, moreOrLessEquals(sung.bottom));
    expect(tester.getSize(find.byKey(deckBubbleKey)).height, 24 + 20 + 20);
  });

  testWidgets('a long translation inside the bubble ends in "…"', (
    tester,
  ) async {
    await _pump(
      tester,
      160,
      style: LyricsStyle.chat,
      view: readyView({'Sung': _long}),
    );
    expect(_text(tester, _long).overflow, TextOverflow.ellipsis);
  });

  testWidgets('a card with no room for a reply keeps the translation in the '
      'bubble', (tester) async {
    await _pump(
      tester,
      72,
      style: LyricsStyle.chat,
      reply: true,
      view: readyView({'Sung': 'Hát'}),
    );
    expect(find.byKey(deckReplyKey), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(deckBubbleKey),
        matching: find.text('Hát'),
      ),
      findsOneWidget,
    );
  });

  for (final (scale, height) in [(1.0, 72.0), (2.0, 89.0)]) {
    testWidgets('a chat card of $height with a reading at ×$scale overflows '
        'nothing', (tester) async {
      await _pump(
        tester,
        height,
        style: LyricsStyle.chat,
        reading: 'utatta',
        textScale: scale,
      );
      expect(find.text('Sung'), findsOneWidget);
      // The deck's name row names the page, not the card.
      expect(find.text(AppLocalizationsEn().playbackLyricsCard), findsNothing);
    });
  }

  testWidgets('the reading stands under the sung line', (tester) async {
    await _pump(tester, 160, reading: 'utatta');
    expect(
      tester.getTopLeft(find.text('utatta')).dy,
      greaterThan(tester.getTopLeft(find.text('Sung')).dy),
    );
    final drawn = DefaultTextStyle.of(tester.element(find.text('utatta')));
    expect(drawn.style.fontSize, 14);
  });

  testWidgets('a replacing translation takes the line, the original small', (
    tester,
  ) async {
    await _pump(tester, 160, view: readyView({'Sung': 'Hát'}), replace: true);
    final drawn = DefaultTextStyle.of(tester.element(find.text('Hát'))).style;
    expect(drawn.fontSize, 23);
    final small = DefaultTextStyle.of(tester.element(find.text('Sung')));
    expect(small.style.fontSize, 14);
    expect(
      tester.getTopLeft(find.text('Sung')).dy,
      lessThan(tester.getTopLeft(find.text('Hát')).dy),
    );
  });

  testWidgets('a right to left translation is laid out as one', (tester) async {
    await _pump(tester, 160, view: readyView({'Sung': '123'}), target: 'ar');
    expect(_text(tester, '123').textDirection, TextDirection.rtl);
  });

  testWidgets('a bar stands where a translation is still coming', (
    tester,
  ) async {
    await _pump(
      tester,
      160,
      view: const TranslationView(status: TranslationStatus.loading(0, 1)),
    );
    expect(find.byType(TranslationPlaceholder), findsOneWidget);
  });

  testWidgets('a long break shows its dots and seconds, and the line after '
      'it', (tester) async {
    await _pump(tester, 160, lines: ['', 'Next']);
    expect(find.byType(ChatGapContent), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
  });

  testWidgets('a state says itself in 20 of 28 over a button 36 tall', (
    tester,
  ) async {
    const lyrics = LyricsNoSource();
    const playing = PlayingLyrics(
      entryId: 1,
      trackId: TrackId(1),
      lyrics: lyrics,
    );
    final l10n = AppLocalizationsEn();
    final state = NowPlayingLyricState.of(l10n, playing);
    final host = LyricsUiHost(lyrics: lyrics, line: 0);
    await host.pump(
      tester,
      Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 312,
          height: 141,
          child: DeckLyrics(
            playing: playing,
            state: state,
            size: const Size(312, 141),
            visible: true,
          ),
        ),
      ),
    );
    final style = tester.widget<Text>(find.text(state.text)).style!;
    expect(style.fontSize, 20);
    expect(style.fontSize! * style.height!, closeTo(28, .01));
    final button = find
        .ancestor(
          of: find.text(l10n.lyricsStateInstall),
          matching: find.byType(DecoratedBox),
        )
        .first;
    expect(tester.getSize(button).height, 36);
  });

  testWidgets('the next line skips a break', (tester) async {
    await _pump(tester, 160, lines: ['Sung', '', 'Later']);
    expect(find.text('Later'), findsOneWidget);
  });

  // The sung line 30, the gap 8, each next line 28: three at most,
  // and the first that does not fit runs on under the fade.
  for (final (height, whole) in [
    (65.0, 0),
    (66.0, 1),
    (93.0, 1),
    (94.0, 2),
    (200.0, 3),
  ]) {
    testWidgets('a row of $height shows $whole whole next lines', (
      tester,
    ) async {
      await _pump(tester, height, lines: ['Sung', 'A', '', 'B', 'C', 'D']);
      final bottom = tester.getTopLeft(find.byType(DeckLyrics)).dy + height;
      final drawn = [
        for (final l in ['A', 'B', 'C', 'D'])
          if (find.text(l).evaluate().isNotEmpty) l,
      ];
      expect(
        drawn.where((l) => tester.getBottomLeft(find.text(l)).dy <= bottom),
        hasLength(whole),
      );
    });
  }

  testWidgets('the dialog card has no name, and its clock runs with '
      'animations off', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pump(
      tester,
      200,
      style: LyricsStyle.dialog,
      timed: const Lyrics(
        lines: [
          LyricLine(
            Duration.zero,
            'Sung',
            words: [LyricWord(Duration.zero, Duration(seconds: 1), 0, 4)],
          ),
        ],
        synced: true,
        origin: LyricsOrigin.lrc,
      ),
    );
    await tester.pump();
    expect(find.text(AppLocalizationsEn().playbackLyricsCard), findsNothing);
    expect(
      tester.widget<DialogBox>(find.byType(DialogBox)).position,
      isNotNull,
    );
  });
}
