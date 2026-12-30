import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter/widgets.dart' show BuildContext, Widget;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/paged/more_route.dart';
import 'package:hilody/src/online/state/paged/paged_key.dart';
import 'package:hilody/src/online/ui/see_all/more_location.dart';

import '../../state/browse/browse_fixtures.dart' show pageOk;
import '../genre/genre_support.dart' show GenreEnv, genreCaps, pumpGenre;
import '../online_ui_support.dart' show sourceId;
import '../results_test_support.dart' show songs;

/// The location of a more page for the test plugin's `more` script.
String morePageLocation({
  String script = 'more',
  bool grid = false,
  bool artists = false,
  String? ownArtist,
  ({OnlineCardKind kind, String name})? owner,
}) => moreLocation(
  sourceId,
  MoreRoute(
    script: DeclaredScript(script),
    input: 'tok',
    title: 'Top Songs',
    grid: grid,
    artists: artists,
    ownArtist: ownArtist,
    owner: owner,
  ),
);

/// Opens a more page with a [FakeBrowse] the test answers by hand.
Future<GenreEnv> openMore(
  WidgetTester tester, {
  String? location,
  double width = 412,
  double textScale = 1,
  List<Override> overrides = const [],
  OnlineCapabilities capabilities = genreCaps,
  Widget? Function(BuildContext)? rootBody,
  List<Widget> shellTrailing = const [],
}) => pumpGenre(
  tester,
  location: location ?? morePageLocation(),
  width: width,
  textScale: textScale,
  overrides: overrides,
  capabilities: capabilities,
  rootBody: rootBody,
  shellTrailing: shellTrailing,
);

/// Answers the [call]th page call.
Future<void> answerMore(
  WidgetTester tester,
  GenreEnv env,
  OnlinePage page, {
  int call = 0,
}) async {
  env.client.pages[call].answer(pageOk(page));
  await tester.pumpAndSettle();
}

/// A flat answer of [n] songs named after [prefix].
OnlinePage songsPage(int n, {String? next, String prefix = 'Hot'}) =>
    OnlinePage(
      flat: true,
      next: next,
      sections: [
        PageSection(
          layout: SectionLayout.list,
          cards: songs(n, prefix: prefix),
        ),
      ],
    );
