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
import 'online_rows_expect.dart';

/// Every numbered list of the source in the "Cột số" style, set by a
/// `KRowNumberStyleScope` (the setting does not exist yet): the ranked list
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
    rig.style.value = KRowNumberStyle.onCover;
  }
}

/// The album page and the mixed shelf at 200 % text, in both number styles:
/// no overflow, every row and card still has its numbers and lines.
/// Screenshots end in `-200`.
Future<void> largeTextStates(
  WidgetTester tester,
  RowsRig rig,
  RowsShots shot,
) async {
  await rig.setTextScale(2);
  shot.suffix = '-200';
  try {
    for (final style in KRowNumberStyle.values) {
      await rig.setStyle(style);
      await albumPageStates(tester, rig, shot);
    }
    await rig.setStyle(KRowNumberStyle.onCover);
    await waitForShelves(tester);
    await revealItem(tester, gridCard('Billie Eilish'));
    expectTile(
      tester,
      OnlineCardKind.track,
      'Save Your Tears',
      subtitle: 'The Weeknd',
      detail: 'After Hours • 3:20',
    );
    expectTile(
      tester,
      OnlineCardKind.album,
      'Midnights',
      subtitle: 'Taylor Swift',
    );
    expectTile(
      tester,
      OnlineCardKind.playlist,
      'Pop Rising',
      subtitle: '30 bài',
    );
    expectTile(
      tester,
      OnlineCardKind.artist,
      'Billie Eilish',
      subtitle: 'Nghệ sĩ · $rowsSource',
    );
    expect(
      tester.getTopLeft(gridCard('Save Your Tears')).dy,
      closeTo(tester.getTopLeft(gridCard('Billie Eilish')).dy, 0.5),
      reason: 'the mixed shelf keeps its cards at the top of their cells',
    );
    await shot('shelf-mixed');
    expectNoErrors(tester, 'the mixed shelf at 200 % text');
  } finally {
    shot.suffix = '';
    rig.textScale.value = 1;
    rig.style.value = KRowNumberStyle.onCover;
  }
}
