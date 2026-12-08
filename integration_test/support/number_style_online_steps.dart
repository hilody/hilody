import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/screens/settings/state/display_settings.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'online_rows_column.dart';
import 'online_rows_pages.dart';
import 'online_rows_rig.dart';
import 'online_rows_shots.dart';

/// The online numbered lists with the style read from the setting through the
/// app root's own scope ([openRowsRig] with `styleFromSetting`): the artist
/// page has covers and no numbers in the default style, then the style is
/// chosen in the setting and the ranked list, the flat ranked tab, the album
/// and playlist pages and the artist page are visited in column style (the
/// artist page keeps its covers and has no numbers). The default is put back.
Future<void> onlineStyleStates(
  WidgetTester tester,
  RowsRig rig,
  RowsShots shot,
) async {
  expect(
    rig.container!.read(numberStyleProvider),
    KRowNumberStyle.onCover,
    reason: 'the default style',
  );
  try {
    await artistPageStates(tester, rig, shot);
    await columnStates(tester, rig, shot);
    expect(
      rig.container!.read(numberStyleProvider),
      KRowNumberStyle.onCover,
      reason: 'the default style is back',
    );
  } finally {
    await rig.resetStyle();
  }
}
