import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_size.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/lyrics/ui/now_playing_deck_line.dart';
import 'package:hilody/src/lyrics/ui/now_playing_deck_lyrics.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_state.dart';
import 'package:hilody/src/lyrics/ui/now_playing_sung_line.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/reading_segment.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'lyric_playback.dart';
import 'lyrics_ui_host.dart';
import 'translation/translation_ui_host.dart';

const _words = Lyrics(
  lines: [
    LyricLine(
      Duration.zero,
      'one two',
      words: [
        LyricWord(Duration.zero, Duration(seconds: 2), 0, 3),
        LyricWord(Duration(seconds: 2), Duration(seconds: 4), 4, 7),
      ],
    ),
    LyricLine(Duration(seconds: 4), 'next line'),
  ],
  synced: true,
  origin: LyricsOrigin.lrc,
);

const _reading = LineReading(
  text: 'wan tsu',
  segments: [ReadingSegment(srcStart: 0, srcEnd: 7, readStart: 0, readEnd: 7)],
);

void main() {
  late LyricPlayback playback;

  /// The widget [build] makes, the song playing inside the first line.
  Future<LyricsUiHost> open(
    WidgetTester tester,
    Widget child, {
    Lyrics lyrics = _words,
    bool reading = false,
    Map<String, LineReading> readings = const {'one two': _reading},
    TranslationView? view,
    bool replace = false,
    bool disableAnimations = false,
  }) async {
    playback = LyricPlayback();
    addTearDown(playback.dispose);
    playback.playing.value = true;
    playback.report(500);
    final host = LyricsUiHost(
      lyrics: LyricsShown(lyrics),
      line: 0,
      extra: [
        ...playback.overrides,
        ...translationOverrides(),
        if (reading)
          lyricsReadingProvider.overrideWith(
            (ref, key) => AsyncData(
              LyricsReading(
                source: const InlineReadingSource(),
                language: 'ja',
                byText: readings,
              ),
            ),
          ),
      ],
    );
    await host.pump(
      tester,
      Align(alignment: Alignment.topCenter, child: child),
      disableAnimations: disableAnimations,
    );
    if (view != null) {
      host.container.read(viewBox.notifier).set(view);
      await turnTranslationOn(host.container, replace: replace);
    }
    await tester.pump(const Duration(milliseconds: 300));
    return host;
  }

  KTextSweep? sweepOf(WidgetTester tester, String text) => tester
      .widgetList<KTextSweep>(
        find.ancestor(of: find.text(text), matching: find.byType(KTextSweep)),
      )
      .firstOrNull;

  Color colorOf(WidgetTester tester, String text) =>
      (tester.widget<Text>(find.text(text)).style ??
              DefaultTextStyle.of(tester.element(find.text(text))).style)
          .color!;

  Color onSurface(WidgetTester tester) =>
      Theme.of(tester.element(find.byType(Scaffold))).colorScheme.onSurface;

  bool scheduled() => SchedulerBinding.instance.transientCallbackCount > 0;

  /// Whether the sweep of [text] moves on by itself.
  Future<bool> moves(WidgetTester tester, String text) async {
    final position = sweepOf(tester, text)!.position!;
    final from = position.value;
    await tester.pump(const Duration(milliseconds: 100));
    return position.value > from;
  }

  Widget sungLine({bool underTitle = false, Lyrics lyrics = _words}) =>
      SungLine(
        trackId: const TrackId(1),
        lyrics: lyrics,
        translationSize: TranslationSize.medium,
        underTitle: underTitle,
      );

  for (final (underTitle, unsung) in [(false, 0.8), (true, 0.65)]) {
    testWidgets('the line and its reading are swept, underTitle $underTitle', (
      tester,
    ) async {
      await open(
        tester,
        sungLine(underTitle: underTitle),
        reading: true,
        view: readyView({'one two': 'một hai'}),
      );
      expect(sweepOf(tester, 'one two')!.unsung, unsung);
      expect(sweepOf(tester, 'one two')!.position, isNotNull);
      expect(sweepOf(tester, 'wan tsu')!.unsung, 0.65);
      expect(colorOf(tester, 'wan tsu'), onSurface(tester));
      expect(sweepOf(tester, 'một hai'), isNull);
    });
  }

  testWidgets('a replacing translation: the small original is swept', (
    tester,
  ) async {
    await open(
      tester,
      sungLine(),
      reading: true,
      view: readyView({'one two': 'một hai'}),
      replace: true,
    );
    expect(sweepOf(tester, 'one two')!.unsung, 0.65);
    expect(colorOf(tester, 'one two'), onSurface(tester));
    expect(sweepOf(tester, 'wan tsu')!.unsung, 0.65);
    expect(sweepOf(tester, 'một hai'), isNull);
  });

  testWidgets('line times only: nothing is wrapped', (tester) async {
    final lyrics = syncedLyrics(3);
    await open(tester, sungLine(lyrics: lyrics), lyrics: lyrics);
    expect(find.text('Line 0'), findsOneWidget);
    expect(find.byType(KTextSweep), findsNothing);
    // The line's fade has had its time.
    await tester.pump(const Duration(seconds: 1));
    expect(scheduled(), isFalse);
  });

  testWidgets('with animations off nothing is swept', (tester) async {
    await open(tester, sungLine(), reading: true, disableAnimations: true);
    expect(find.byType(KTextSweep), findsNothing);
    expect(colorOf(tester, 'wan tsu'), isNot(onSurface(tester)));
    expect(scheduled(), isFalse);
  });

  Widget deck({required bool visible, Lyrics lyrics = _words}) {
    final playing = PlayingLyrics(
      entryId: 1,
      trackId: TrackId(1),
      lyrics: LyricsShown(lyrics),
    );
    return SizedBox(
      width: 312,
      height: 200,
      child: DeckLyrics(
        playing: playing,
        state: NowPlayingLyricState.of(AppLocalizationsEn(), playing),
        size: const Size(312, 200),
        visible: visible,
      ),
    );
  }

  testWidgets('the tall card sweeps the sung line and reading only', (
    tester,
  ) async {
    await open(tester, deck(visible: true), reading: true);
    expect(sweepOf(tester, 'one two')!.unsung, 0.8);
    expect(sweepOf(tester, 'wan tsu')!.unsung, 0.8);
    expect(colorOf(tester, 'wan tsu'), onSurface(tester));
    expect(sweepOf(tester, 'next line'), isNull);
    expect(await moves(tester, 'one two'), isTrue);
  });

  Widget oneLine({required bool visible, Lyrics lyrics = _words}) => SizedBox(
    width: 312,
    child: DeckLyricLine(
      trackId: const TrackId(1),
      lyrics: lyrics,
      visible: visible,
    ),
  );

  testWidgets('the one line card is swept at the text level', (tester) async {
    await open(tester, oneLine(visible: true));
    expect(sweepOf(tester, 'one two')!.unsung, 0.65);
    expect(await moves(tester, 'one two'), isTrue);
  });

  for (final (name, card) in [('tall', deck), ('one line', oneLine)]) {
    testWidgets('a $name card that is not shown asks for no frame', (
      tester,
    ) async {
      await open(tester, card(visible: false));
      // The line's fade has had its time.
      await tester.pump(const Duration(seconds: 1));
      expect(scheduled(), isFalse);
      expect(await moves(tester, 'one two'), isFalse);
    });
  }

  testWidgets('the tall card, replacing: the small original is swept', (
    tester,
  ) async {
    await open(
      tester,
      deck(visible: true),
      reading: true,
      view: readyView({'one two': 'một hai'}),
      replace: true,
    );
    expect(sweepOf(tester, 'one two')!.unsung, 0.8);
    expect(colorOf(tester, 'one two'), onSurface(tester));
    expect(sweepOf(tester, 'wan tsu')!.unsung, 0.8);
    expect(colorOf(tester, 'wan tsu'), onSurface(tester));
    expect(find.text('một hai'), findsOneWidget);
    expect(sweepOf(tester, 'một hai'), isNull);
  });

  final places = <String, Widget Function(Lyrics)>{
    'the line under the cover': (lyrics) => sungLine(lyrics: lyrics),
    'the tall card': (lyrics) => deck(visible: true, lyrics: lyrics),
    'the one line card': (lyrics) => oneLine(visible: true, lyrics: lyrics),
  };
  for (final MapEntry(key: name, value: place) in places.entries) {
    testWidgets('$name sweeps a line without its bracketed reading', (
      tester,
    ) async {
      const lyrics = Lyrics(
        lines: [
          LyricLine(
            Duration.zero,
            '夜空(よぞら) two',
            words: [
              LyricWord(Duration.zero, Duration(seconds: 2), 0, 7),
              LyricWord(Duration(seconds: 2), Duration(seconds: 4), 8, 11),
            ],
          ),
        ],
        synced: true,
        origin: LyricsOrigin.lrc,
      );
      await open(
        tester,
        place(lyrics),
        lyrics: lyrics,
        reading: true,
        readings: const {
          '夜空(よぞら) two': LineReading(
            displayText: '夜空 two',
            ruby: [RubySpan(start: 0, end: 2, text: 'よぞら')],
          ),
        },
      );
      // The deck draws the ruby, so the words are not one plain text there.
      final spans = tester.widget<KTextSweep>(find.byType(KTextSweep)).spans;
      expect([for (final s in spans) (s.from, s.to)], [(0, 2), (3, 6)]);
    });
  }

  testWidgets('a covered page has a still sweep', (tester) async {
    await open(tester, TickerMode(enabled: false, child: sungLine()));
    expect(await moves(tester, 'one two'), isFalse);
  });

  testWidgets('another song gets a clock of its own', (tester) async {
    final host = await open(tester, sungLine());
    host.setLyrics(const LyricsShown(_words), entryId: 2);
    await tester.pump();
    playback.report(1500, entryId: 2);
    await tester.pump();
    expect(
      sweepOf(tester, 'one two')!.position!.value,
      const Duration(milliseconds: 1500),
    );
  });
}
