import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart' show Colors;

import 'online_rows_expect.dart';
import 'online_rows_finders.dart';
import 'online_rows_home.dart';
import 'online_rows_rig.dart';
import 'online_rows_shots.dart';

/// The ranked list of the "Xếp hạng" tab: twelve cards, an album at rank 4.
/// Tracks carry their place in the list (top 3 emphasised), the album keeps
/// its cover and has no number, in both number styles. Then a playing and a
/// paused row.
Future<void> rankedMixedStates(
  WidgetTester tester,
  RowsRig rig,
  RowsShots shot,
) async {
  final style = rig.style.value;
  final tag = styleTag(rig);
  await waitForShelves(tester);
  await openTab(tester, 'Xếp hạng', mediaCard('Blinding Lights'));

  const ranks = {
    'Blinding Lights': 1,
    'Shape of You': 2,
    'Levitating': 3,
    'As It Was': 5,
    'bad guy': 6,
  };
  for (final e in ranks.entries) {
    expectRowNumber(tester, e.key, position: e.value, ranked: true, max: 12);
    expectNumberMark(tester, e.key, numbered: true, style: style);
  }
  expectRowLines(tester, 'Blinding Lights', line2: 'The Weeknd');
  // The album: no number, no emphasis, its cover, its artist.
  expectRowNumber(tester, 'After Hours', position: null);
  expectNumberMark(tester, 'After Hours', numbered: false, style: style);
  expectRowLines(tester, 'After Hours', line2: 'The Weeknd');
  expect(rowOf(tester, 'After Hours').circleLeading, isFalse);
  if (style == KRowNumberStyle.onCover) {
    expect(
      coverRadiusIn(tester, mediaCard('Blinding Lights')),
      KMediaCard.coverRadius,
      reason: 'row covers use the row cover corners',
    );
  }
  expectNoLyricsLabel(tester);
  await shotOf(tester, shot, '${tag}home-ranked-mixed', [
    mediaCard('Blinding Lights'),
    mediaCard('After Hours'),
  ]);

  final card = mediaCard('Shape of You');
  await playCard(rig, card, 'Shape of You');
  await expectPlayingLook(rig, card, 'Shape of You', playing: true);
  if (style == KRowNumberStyle.column) {
    // The bars take the number's place and the row keeps its column.
    expect(
      find.descendant(
        of: card,
        matching: find.byKey(KMediaCard.numberColumnKey),
      ),
      findsOneWidget,
    );
  } else {
    expect(
      barsOf(tester, card).color,
      Colors.white,
      reason: 'white cover mark',
    );
  }
  expectNotPlaying(tester, mediaCard('Levitating'), 'Levitating');
  await shotOf(tester, shot, '${tag}home-ranked-playing', [card]);

  rig.play.setPlaying(false);
  await expectPlayingLook(rig, card, 'Shape of You', playing: false);
  await shotOf(tester, shot, '${tag}home-ranked-paused', [card]);
  rig.play.stop();
  await waitUntil(
    tester,
    () => !rowOf(tester, 'Shape of You').current,
    'the ranked row to stop being current',
  );
  expectNoErrors(tester, 'the ranked tab');
}

/// The flat ranked tab "Top 15": fifteen tracks, every row numbered and
/// ranked in the style in effect.
Future<void> flatRankedStates(
  WidgetTester tester,
  RowsRig rig,
  RowsShots shot,
) async {
  final style = rig.style.value;
  final tag = styleTag(rig);
  await waitForShelves(tester);
  await openTab(tester, 'Top 15', mediaCard('Blinding Lights'));
  const ranks = {
    'Blinding Lights': 1,
    'Shape of You': 2,
    'Levitating': 3,
    'Save Your Tears': 4,
  };
  for (final e in ranks.entries) {
    expectRowNumber(tester, e.key, position: e.value, ranked: true, max: 15);
    expectNumberMark(tester, e.key, numbered: true, style: style);
  }
  await shotOf(tester, shot, '${tag}flat-ranked', [
    mediaCard('Blinding Lights'),
  ]);
  await revealItem(tester, mediaCard('Perfect'));
  expectRowNumber(tester, 'Perfect', position: 10, ranked: true, max: 15);
  expectNumberMark(tester, 'Perfect', numbered: true, style: style);
  await shotOf(tester, shot, '${tag}flat-ranked-lower', [mediaCard('Perfect')]);
  expectNoLyricsLabel(tester);
  expectNoErrors(tester, 'the flat ranked tab');
}
