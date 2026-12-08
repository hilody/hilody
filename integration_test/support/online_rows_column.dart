import 'package:flutter/widgets.dart' show MediaQuery;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'online_rows_finders.dart';
import 'online_rows_home.dart';
import 'online_rows_pages.dart';
import 'online_rows_ranked.dart';
import 'online_rows_rig.dart';
import 'online_rows_shots.dart';
import 'online_rows_data.dart';

/// Every numbered list of the source in the "Cột số" style, set by a
/// `KRowNumberStyleScope` (the rig's style knob; the number style self-check
/// drives the same lists through the setting): the ranked list
/// with its album, the flat ranked tab, the album and playlist pages (the
/// playing row shows its bars in the number column, the paused one the play
/// glyph) and the artist page, whose covers stay. The default style is put
/// back at the end, also after a failure.
Future<void> columnStates(
  WidgetTester tester,
  RowsRig rig,
  RowsShots shot,
) async {
  await rig.setStyle(KRowNumberStyle.column);
  try {
    await rankedMixedStates(tester, rig, shot);
    await flatRankedStates(tester, rig, shot);
    await albumPageStates(tester, rig, shot);
    await playlistPageStates(tester, rig, shot);
    await artistPageStates(tester, rig, shot);
  } finally {
    await rig.resetStyle();
  }
}

/// What the text scale did to the album row "Alone Again" and to the song
/// card "Save Your Tears" of the mixed shelf: the scale the widget reads
/// from its context, and its height.
typedef _TextMeasure = ({
  double rowScale,
  double rowHeight,
  double cardScale,
  double cardHeight,
});

Future<_TextMeasure> _measureText(WidgetTester tester, RowsRig rig) async {
  await openPage(
    tester,
    rig,
    OnlineCardKind.album,
    'album-page',
    'After Hours',
    'Alone Again',
  );
  final row = mediaCard('Alone Again');
  final rowScale = MediaQuery.textScalerOf(tester.element(row)).scale(10) / 10;
  final rowHeight = tester.getSize(row).height;
  await rig.popPage();
  await waitForShelves(tester);
  await revealItem(tester, gridCard('Save Your Tears'));
  final card = gridCard('Save Your Tears');
  final measure = (
    rowScale: rowScale,
    rowHeight: rowHeight,
    cardScale: MediaQuery.textScalerOf(tester.element(card)).scale(10) / 10,
    cardHeight: tester.getSize(card).height,
  );
  // Back to the top, where the next step expects the first shelf.
  await scrollShelvesToStart(tester);
  await scrollToTop(tester);
  return measure;
}

/// The album page and the mixed shelf at 200 % text, in both number styles:
/// the scale reaches the page (a row and a card read 2 and are taller than
/// at 100 % in the same run), no overflow, every row and card still has its
/// numbers and lines. Screenshots end in `-200`.
Future<void> largeTextStates(
  WidgetTester tester,
  RowsRig rig,
  RowsShots shot,
) async {
  final normal = await _measureText(tester, rig);
  expect(normal.rowScale, closeTo(1, 0.01), reason: 'the row starts at 100 %');
  expect(
    normal.cardScale,
    closeTo(1, 0.01),
    reason: 'the card starts at 100 %',
  );
  await rig.setTextScale(2);
  shot.suffix = '-200';
  try {
    final large = await _measureText(tester, rig);
    expect(large.rowScale, closeTo(2, 0.01), reason: 'the row reads 200 %');
    expect(large.cardScale, closeTo(2, 0.01), reason: 'the card reads 200 %');
    expect(
      large.rowHeight,
      greaterThan(normal.rowHeight),
      reason: 'an album row is taller at 200 % than at 100 %',
    );
    expect(
      large.cardHeight,
      greaterThan(normal.cardHeight),
      reason: 'a mixed shelf card is taller at 200 % than at 100 %',
    );
    for (final style in KRowNumberStyle.values) {
      await rig.setStyle(style);
      await albumPageStates(tester, rig, shot);
    }
    await rig.setStyle(KRowNumberStyle.onCover);
    await waitForShelves(tester);
    await revealItem(tester, gridCard('Billie Eilish'));
    await shelfTile(
      tester,
      OnlineCardKind.track,
      'Save Your Tears',
      subtitle: 'The Weeknd',
      detail: 'After Hours • 3:20',
    );
    await shelfTile(
      tester,
      OnlineCardKind.album,
      'Midnights',
      subtitle: 'Taylor Swift',
    );
    await shelfTile(
      tester,
      OnlineCardKind.playlist,
      'Pop Rising',
      subtitle: '30 bài',
    );
    await shelfTile(
      tester,
      OnlineCardKind.artist,
      'Billie Eilish',
      subtitle: 'Nghệ sĩ · $rowsSource',
    );
    expect(
      await shelfCardTop(tester, 'Save Your Tears'),
      closeTo(await shelfCardTop(tester, 'Billie Eilish'), 0.5),
      reason: 'the mixed shelf keeps its cards at the top of their cells',
    );
    await mixedShelfShots(tester, shot, 'shelf-mixed', canExceed: true);
    expectNoErrors(tester, 'the mixed shelf at 200 % text');
  } finally {
    shot.suffix = '';
    rig.textScale.value = 1;
    await rig.resetStyle();
  }
}
