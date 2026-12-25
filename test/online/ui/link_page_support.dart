import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/state/link/link_open_controller.dart';
import 'package:hilody/src/online/state/link/link_open_state.dart';
import 'package:hilody/src/online/state/search/online_search_controller.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'online_ui_support.dart';
import 'results_test_support.dart';

const pastedLink = 'https://youtu.be/x';
final linkLocation =
    '/online/search/$sourceId/results?q=${Uri.encodeQueryComponent(pastedLink)}';

/// Shows the state a test gives it; counts the retries.
class FakeLink extends LinkOpenController {
  FakeLink(super.key, this.initial);

  final LinkOpenState initial;
  int retries = 0;

  @override
  LinkOpenState build() => initial;

  @override
  void retry() => retries++;

  void emit(LinkOpenState next) => state = next;
}

/// A search that counts how many are ever built: a link must build none.
class CountingSearch extends FakeSearch {
  CountingSearch(SearchKey key, [String? filter])
    : super(const SearchLoading(), key, filter);

  static int builds = 0;

  @override
  OnlineSearchView build() {
    builds++;
    return super.build();
  }
}

/// Pumps the link results page showing [state].
Future<(OnlineHarness, FakeLink, FakePlay)> openLink(
  WidgetTester tester,
  LinkOpenState state, {
  String location = '',
  double width = 412,
  double textScale = 1,
}) async {
  final play = FakePlay();
  late FakeLink link;
  final h = await pumpOnline(
    tester,
    location: location.isEmpty ? linkLocation : location,
    width: width,
    textScale: textScale,
    overrides: <Override>[
      ...resultsOverrides(play),
      linkOpenProvider.overrideWith2((key) => link = FakeLink(key, state)),
    ],
  );
  return (h, link, play);
}
