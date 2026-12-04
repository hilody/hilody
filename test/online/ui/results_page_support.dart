import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:material_ui/material_ui.dart';

import 'online_ui_support.dart';
import 'results_test_support.dart';

Future<(OnlineHarness, FakeSearch, FakePlay)> openResults(
  WidgetTester tester,
  OnlineSearchView view, {
  double width = 412,
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  final search = FakeSearch(view, searchKey);
  final play = FakePlay();
  final h = await pumpOnline(
    tester,
    location: resultsLocation,
    width: width,
    textScale: textScale,
    brightness: brightness,
    search: search,
    overrides: resultsOverrides(play),
  );
  return (h, search, play);
}
