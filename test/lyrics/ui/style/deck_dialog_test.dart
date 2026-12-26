import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_box.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_look.dart';
import 'package:hilody/src/lyrics/ui/style/lyrics_style_look.dart';
import 'package:hilody/src/lyrics/ui/sung_clock.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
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
                  lines: song,
                  index: index,
                  at: at,
                  sung: sung,
                  room: room,
                  width: 312,
                  visible: false,
                  big: textScale > 1,
                  bare: false,
                  replies: false,
                  original: sung?.text,
                  readingText: null,
                  translated: null,
                  pending: false,
                  replace: false,
                  rtl: null,
                  locale: null,
                  position: null,
                  words: const [],
                  readingWords: const [],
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
