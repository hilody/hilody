import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/ui/lyrics_gap_mark.dart';
import 'package:hilody/src/playback/domain/queue_neighbours.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/up_next_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart';
import '../../../lyrics/ui/translation/translation_ui_host.dart';

/// Swipes the deck by hand: a finger to the right goes back a page.
Future<void> _swipe(WidgetTester tester, double dx) async {
  await tester.drag(find.byType(KBottomDeck), Offset(dx, 0));
  await tester.pumpAndSettle();
}

/// The deck with the lyrics page switched by [lyricsPage].
Future<(LyricsUiHost, ValueNotifier<bool>)> _open(
  WidgetTester tester,
  TrackLyrics lyrics, {
  int line = -1,
  double textScale = 1,
  VoidCallback? onOpen,
  List<Override> extra = const [],
}) async {
  final host = LyricsUiHost(
    lyrics: lyrics,
    line: line,
    extra: [
      nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      upNextProvider.overrideWithValue(const NoNeighbour()),
      ...extra,
    ],
  );
  final lyricsPage = ValueNotifier(true);
  addTearDown(lyricsPage.dispose);
  await host.pump(
    tester,
    ValueListenableBuilder(
      valueListenable: lyricsPage,
      builder: (context, page, _) => NowPlayingDeck(
        onQueue: () {},
        onInfo: () {},
        lyricsPage: page,
        onOpenLyrics: onOpen,
      ),
    ),
    size: const Size(360, 800),
    textScale: textScale,
  );
  return (host, lyricsPage);
}

/// The text of the shown page, as a screen reader hears it.
Finder _shows(String label) => find.bySemanticsLabel(label);

void main() {
  testWidgets('the lyrics page is shown first, with the line being sung', (
    tester,
  ) async {
    final (host, _) = await _open(
      tester,
      LyricsShown(syncedLyrics(10)),
      line: 3,
    );
    expect(_shows('Lyrics'), findsOneWidget);
    expect(find.text('Line 3'), findsOneWidget);
    expect(find.text('Line 2'), findsNothing);
    // It follows the song.
    host.setLine(4);
    await tester.pump();
    expect(find.text('Line 4'), findsOneWidget);
    expect(find.text('Line 3'), findsNothing);
    // Neither the source nor Hide is on the card.
    expect(find.text('In tag'), findsNothing);
    expect(find.text('Hide'), findsNothing);
  });

  testWidgets('a new line rebuilds nothing else of the deck', (tester) async {
    final (host, _) = await _open(
      tester,
      LyricsShown(syncedLyrics(10000)),
      line: 9000,
    );
    final rebuilt = <Type>[];
    debugOnRebuildDirtyWidget = (element, _) =>
        rebuilt.add(element.widget.runtimeType);
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    host.setLine(9001);
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    expect(find.text('Line 9001'), findsOneWidget);
    expect(rebuilt, isNot(contains(NowPlayingDeck)));
    expect(rebuilt, isNot(contains(KBottomDeck)));
    expect(find.textContaining('Line ', skipOffstage: false), findsOneWidget);
  });

  testWidgets('before the first line and in a break a mark stands', (
    tester,
  ) async {
    const lyrics = Lyrics(
      lines: [
        LyricLine(Duration.zero, 'A'),
        LyricLine(Duration(seconds: 4), ''),
        LyricLine(Duration(seconds: 20), 'B'),
      ],
      synced: true,
      origin: LyricsOrigin.lrc,
    );
    final (host, _) = await _open(tester, const LyricsShown(lyrics));
    expect(find.byType(LyricsGapMark), findsOneWidget);
    host.setLine(0);
    await tester.pump();
    expect(find.byType(LyricsGapMark), findsNothing);
    host.setLine(1);
    await tester.pump();
    expect(find.byType(LyricsGapMark), findsOneWidget);
  });

  testWidgets('a short break keeps the line just sung', (tester) async {
    const lyrics = Lyrics(
      lines: [
        LyricLine(Duration.zero, 'A'),
        LyricLine(Duration(seconds: 4), ''),
        LyricLine(Duration(seconds: 5), 'B'),
      ],
      synced: true,
      origin: LyricsOrigin.lrc,
    );
    await _open(tester, const LyricsShown(lyrics), line: 1);
    expect(find.text('A'), findsOneWidget);
    expect(find.byType(LyricsGapMark), findsNothing);
  });

  testWidgets('lyrics without times: the name says so once, the low row holds '
      'the first line and the action', (tester) async {
    await _open(tester, LyricsShown(plainLyrics(3)), onOpen: () {});
    const said = 'Lyrics don’t follow the song';
    expect(find.textContaining(said, findRichText: true), findsOneWidget);
    expect(find.text('Plain 0'), findsOneWidget);
    expect(_shows('$said, Show all'), findsOneWidget);
  });

  testWidgets('the mark of a gap stands still while the song is not playing', (
    tester,
  ) async {
    await _open(tester, LyricsShown(syncedLyrics(10)));
    expect(
      tester.widget<LyricsGapMark>(find.byType(LyricsGapMark)).active,
      isFalse,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('loading: the title only, at the same height', (tester) async {
    final (host, _) = await _open(tester, const LyricsLoading());
    expect(_shows('Lyrics'), findsOneWidget);
    final height = tester.getSize(find.byType(NowPlayingDeck)).height;
    host.setLyrics(const LyricsSearching(1));
    await tester.pump();
    expect(tester.getSize(find.byType(NowPlayingDeck)).height, height);
  });

  testWidgets('a tap opens the lyrics screen; null leaves it inert', (
    tester,
  ) async {
    var opened = 0;
    await _open(
      tester,
      LyricsShown(syncedLyrics(3)),
      line: 1,
      onOpen: () => opened++,
    );
    await tester.tap(find.text('Line 1'));
    expect(opened, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await _open(tester, LyricsShown(syncedLyrics(3)), line: 1);
    await tester.tap(find.text('Line 1'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('without the page the deck stands on Next; the page comes back '
      'where it was left', (tester) async {
    final (_, lyricsPage) = await _open(tester, LyricsShown(syncedLyrics(3)));
    lyricsPage.value = false;
    await tester.pumpAndSettle();
    expect(_shows('Next up, End of the queue'), findsOneWidget);
    // The user never chose a page: the lyrics are shown again.
    lyricsPage.value = true;
    await tester.pumpAndSettle();
    expect(_shows('Lyrics'), findsOneWidget);
    // Lyrics, Next, Info: after a swipe to Info it stays there.
    await _swipe(tester, 120);
    await _swipe(tester, 120);
    lyricsPage.value = false;
    await tester.pumpAndSettle();
    lyricsPage.value = true;
    await tester.pumpAndSettle();
    expect(_shows('Song info'), findsOneWidget);
    expect(_shows('Lyrics'), findsNothing);
  });

  final long = 'Một câu rất dài để thử cắt chữ ' * 4;
  // The rows close up before the translation is given up.
  for (final (scale, height, translated) in [
    (1.0, 43.0, true),
    (1.05, 39.0, true),
    (1.15, 43.0, true),
    (1.3, 30.0, false),
    (2.0, 38.0, false),
  ]) {
    testWidgets('the low row at text ×$scale stays inside the page, '
        '${translated ? 'with' : 'without'} the translation', (tester) async {
      final (host, _) = await _open(
        tester,
        LyricsShown(syncedLyrics(3, text: (_) => long)),
        line: 1,
        textScale: scale,
        extra: translationOverrides(),
      );
      host.container.read(viewBox.notifier).set(readyView({long: 'Hát'}));
      await turnTranslationOn(host.container);
      await tester.pumpAndSettle();
      final rows = tester.getRect(find.byType(KRollRows));
      expect(rows.height, height);
      if (!translated) {
        // The words stand in rows of that height, not in taller ones cut off.
        final words = tester.getSize(find.text(long, findRichText: true));
        expect(words.height % height, 0);
      }
      expect(
        rows.bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(KBottomDeck)).bottom),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
