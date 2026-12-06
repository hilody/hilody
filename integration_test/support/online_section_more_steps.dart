import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/state/paged/more_route.dart';
import 'package:kanaru/src/online/state/paged/paged_key.dart';
import 'package:kanaru/src/online/ui/see_all/more_location.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../test/online/ui/online_ui_support.dart' show sourceId;
import 'online_playlist_genre_rig.dart';
import 'online_playlist_genre_shots.dart';
import 'online_section_more_data.dart';

/// The `›` button of the section titled [title] (the title row is a
/// `KSeeAllTitle`; the button is the only `KIconButton` in it).
Finder seeAllOf(String title) => find.descendant(
  of: find.ancestor(of: find.text(title), matching: find.byType(KSeeAllTitle)),
  matching: find.byType(KIconButton),
);

/// The scripted plugin of [rig].
SmScript scriptOf(PgRig rig) => rig.script as SmScript;

/// Opens the more page of [script] / [input] the way a `›` does.
Future<void> pushMore(
  WidgetTester tester,
  PgRig rig,
  String input, {
  String script = 'moretracks',
  String title = 'Top Songs',
  bool grid = false,
}) async {
  unawaited(
    rig.router.push(
      moreLocation(
        sourceId,
        MoreRoute(
          script: DeclaredScript(script),
          input: input,
          title: title,
          grid: grid,
        ),
      ),
    ),
  );
  await tester.pump();
}

/// Goes back one page and checks the router is on [location].
Future<void> back(WidgetTester tester, PgRig rig, [String? location]) async {
  rig.router.pop();
  await pumpFor(tester, 700);
  if (location != null) expect(rig.location, location);
}

/// Taps the `›` of [title] (scrolled into view first) and waits [ms].
Future<void> openSeeAll(
  WidgetTester tester,
  String title, [
  int ms = 900,
]) async {
  await scrollUntilFound(tester, find.text(title));
  await tester.tap(seeAllOf(title));
  await pumpFor(tester, ms);
}
