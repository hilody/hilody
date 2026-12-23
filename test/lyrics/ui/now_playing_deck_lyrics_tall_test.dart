import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/lyrics/ui/lyrics_gap_mark.dart';
import 'package:hilody/src/lyrics/ui/now_playing_deck_lyrics.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_state.dart';
import 'package:hilody/src/lyrics/ui/translation/translation_placeholder.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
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
  TranslationView? view,
  String target = 'vi',
  bool replace = false,
}) async {
  final lyrics = LyricsShown(_lyrics(lines));
  final host = LyricsUiHost(
    lyrics: lyrics,
    line: line,
    extra: <Override>[
      ...translationOverrides(target: target),
      if (reading != null)
        lyricsReadingProvider.overrideWith(
          (ref, key) => AsyncData(
            LyricsReading(
              source: const InlineReadingSource(),
              language: 'ja',
              byText: {lines[line]: LineReading(text: reading)},
            ),
          ),
        ),
    ],
  );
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
  );
  if (view != null) {
    host.container.read(viewBox.notifier).set(view);
    await turnTranslationOn(host.container, replace: replace);
    await tester.pump();
    await tester.pump();
  }
  expect(tester.takeException(), isNull);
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
    expect(_text(tester, 'utatta').style!.fontSize, 12);
  });

  testWidgets('a replacing translation takes the line, the original small', (
    tester,
  ) async {
    await _pump(tester, 160, view: readyView({'Sung': 'Hát'}), replace: true);
    expect(_text(tester, 'Hát').style!.fontSize, 18);
    expect(_text(tester, 'Sung').style!.fontSize, 12);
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

  testWidgets('a break shows the mark, and the line after it', (tester) async {
    await _pump(tester, 160, lines: ['', 'Next']);
    expect(find.byType(LyricsGapMark), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
  });

  testWidgets('the next line skips a break', (tester) async {
    await _pump(tester, 160, lines: ['Sung', '', 'Later']);
    expect(find.text('Later'), findsOneWidget);
  });

  // 80 holds one next line, each further one takes 24.
  for (final (height, count) in [
    (103.0, 1),
    (104.0, 2),
    (127.0, 2),
    (128.0, 3),
  ]) {
    testWidgets('a row of $height shows $count next lines', (tester) async {
      await _pump(tester, height, lines: ['Sung', 'A', '', 'B', 'C', 'D']);
      expect(
        [
          for (final l in ['A', 'B', 'C', 'D']) find.text(l).evaluate().length,
        ],
        [for (var i = 0; i < 4; i++) i < count ? 1 : 0],
      );
    });
  }

  for (final (height, rows) in [(113.0, 1), (114.0, 2)]) {
    testWidgets('with reading and translation a row of $height gives the sung '
        'line $rows', (tester) async {
      await _pump(
        tester,
        height,
        lines: [_long, 'Next'],
        reading: 'utatta',
        view: readyView({_long: 'Hát'}),
      );
      expect(_text(tester, _long).maxLines, rows);
    });
  }

  for (final (height, sung, shown) in [
    (79.0, 'Sung', false),
    (80.0, 'Sung', true),
    (103.0, _long, false),
    (104.0, _long, true),
  ]) {
    testWidgets('a row of $height ${shown ? 'keeps' : 'leaves out'} the next '
        'line under a sung line of ${sung == _long ? 'two rows' : 'one'}', (
      tester,
    ) async {
      await _pump(tester, height, lines: [sung, 'Next']);
      expect(find.text('Next'), shown ? findsOneWidget : findsNothing);
    });
  }
}
