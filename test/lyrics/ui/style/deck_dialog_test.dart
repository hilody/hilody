import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_art.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_box.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_look.dart';
import 'package:hilody/src/lyrics/ui/style/lyrics_style_look.dart';
import 'package:hilody/src/lyrics/ui/sung_clock.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../lyrics_ui_host.dart';

final _lines = [
  const LyricLine(Duration(seconds: 5), 'the line just sung'),
  const LyricLine(Duration(seconds: 8), ''),
  const LyricLine(Duration(seconds: 9), 'the next line'),
];

void main() {
  Future<int> pump(
    WidgetTester tester, {
    required int index,
    double room = 150,
    double textScale = 1,
    List<LyricLine>? lines,
    double foot = 0,
    String? translated,
    List<LyricWord> words = const [],
  }) async {
    final song = lines ?? _lines;
    final host = LyricsUiHost(
      extra: [
        isPlayingProvider.overrideWithValue(true),
        trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
      ],
    );
    final look = DialogLyricsLook(song);
    final at = look.deckLine(index);
    final sung = at < 0 || song[at].isGap ? null : song[at];
    var opened = 0;
    await host.pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: GestureDetector(
          onTap: () => opened++,
          child: SizedBox(
            width: 312,
            child: Builder(
              builder: (context) => look.deckBody(
                context,
                LyricsDeckCard(
                  trackId: const TrackId(1),
                  lyrics: Lyrics(
                    lines: song,
                    synced: true,
                    origin: LyricsOrigin.lrc,
                  ),
                  foot: foot,
                  low: room < 120,
                  index: index,
                  at: at,
                  sung: sung,
                  room: room,
                  width: 312,
                  visible: false,
                  big: textScale > 1,
                  original: sung?.text,
                  readingText: null,
                  translated: translated,
                  pending: false,
                  replace: false,
                  rtl: null,
                  locale: null,
                  position: null,
                  words: words,
                ),
              ),
            ),
          ),
        ),
      ),
      textScale: textScale,
    );
    await tester.pump();
    await tester.tapAt(tester.getCenter(find.byKey(dialogBoxKey)));
    expect(host.player.seekTargets, isEmpty);
    return opened;
  }

  testWidgets('a tap on the box is the page\'s: it opens, never seeks', (
    tester,
  ) async {
    expect(await pump(tester, index: 0), 1);
  });

  for (final (foot, under) in [(0.0, 16.0), (24.0, 12.0)]) {
    testWidgets('the box stands $under over a foot of $foot, 12 from the '
        'sides', (tester) async {
      await pump(tester, index: 0, room: 144, foot: foot);
      final box = tester.getRect(find.byKey(dialogBoxKey));
      expect((box.left, box.right), (12, 300));
      expect(box.bottom, 144 - under);
    });
  }

  testWidgets('a tall row holds two rows of words and one of the translation, '
      'clear of the page number', (tester) async {
    await pump(
      tester,
      index: 0,
      // The tallest row the layout asks for, over a system bar.
      room: 141,
      foot: 24,
      lines: [
        LyricLine(const Duration(seconds: 5), List.filled(40, 'abc').join(' ')),
      ],
      translated: List.filled(30, 'xyz').join(' '),
    );
    expect(tester.takeException(), isNull);
    final rows = find.byType(KRollRows);
    expect(rows, findsOneWidget);
    final box = tester.getRect(find.byKey(dialogBoxKey));
    expect(tester.getRect(rows).right, lessThanOrEqualTo(box.right - 46));
    expect(tester.getRect(rows).bottom, lessThanOrEqualTo(box.bottom - 18));
    expect(tester.widget<Text>(find.textContaining('abc abc')).maxLines, 2);
  });

  testWidgets('the page number stands clear of the line inside the frame', (
    tester,
  ) async {
    final text = List.filled(40, 'abc').join(' ');
    await pump(
      tester,
      index: 0,
      room: 141,
      foot: 24,
      lines: [LyricLine(const Duration(seconds: 5), text)],
      translated: 'xyz',
      words: [
        LyricWord(
          const Duration(seconds: 5),
          const Duration(seconds: 8),
          0,
          text.length,
        ),
      ],
    );
    // The line inside the frame is 7 from its edge.
    expect(
      tester.getRect(find.byKey(dialogPageKey)).bottom,
      lessThanOrEqualTo(tester.getRect(find.byKey(dialogBoxKey)).bottom - 8),
    );
  });

  testWidgets('a low row has no picture or name, one row of words and one of '
      'the translation', (tester) async {
    await pump(tester, index: 0, room: 90, translated: 'xyz');
    expect(tester.takeException(), isNull);
    expect(find.byType(DialogPortrait), findsNothing);
    expect(find.text('xyz'), findsOneWidget);
    expect(tester.widget<Text>(find.text('the line just sung')).maxLines, 1);
    // A row under 88 keeps the words only.
    await tester.pumpWidget(const SizedBox());
    await pump(tester, index: 0, room: 80, translated: 'xyz');
    expect(find.text('xyz'), findsNothing);
  });

  testWidgets('a short break keeps the line just sung, without the next one', (
    tester,
  ) async {
    await pump(tester, index: 1);
    expect(find.text('the line just sung'), findsOneWidget);
    expect(find.textContaining('the next line'), findsNothing);
  });

  testWidgets('a long line ends in an ellipsis and never scrolls', (
    tester,
  ) async {
    final long = List.filled(40, 'abcdef').join(' ');
    await pump(
      tester,
      index: 0,
      lines: [LyricLine(const Duration(seconds: 5), long)],
    );
    final words = tester.widget<Text>(find.text(long));
    expect((words.maxLines, words.overflow), (2, TextOverflow.ellipsis));
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).last)
        .position;
    expect(position.physics.shouldAcceptUserOffset(position), isFalse);
  });

  testWidgets('a wait too short shows no dots before the first line', (
    tester,
  ) async {
    await pump(
      tester,
      index: -1,
      lines: [const LyricLine(Duration(seconds: 1), 'soon')],
    );
    expect(find.textContaining('1'), findsNothing);
  });

  testWidgets('the card\'s clock can run with animations off', (tester) async {
    final host = LyricsUiHost();
    ValueListenable<Duration>? position;
    await host.pump(
      tester,
      SungClock(
        lyrics: syncedLyrics(1),
        line: null,
        span: (from: Duration.zero, to: const Duration(seconds: 1)),
        runsStill: DialogLyricsLook(_lines).deckClocksStill,
        builder: (context, clock) {
          position = clock;
          return const SizedBox.shrink();
        },
      ),
      disableAnimations: true,
    );
    expect(position, isNotNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('it fits a short card at $scale times the text', (
      tester,
    ) async {
      await pump(tester, index: 0, room: 120, textScale: scale);
      expect(tester.takeException(), isNull);
    });
  }
}
