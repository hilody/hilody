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
import 'package:hilody/src/lyrics/ui/now_playing_deck_lyrics.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_state.dart';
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

void main() {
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
