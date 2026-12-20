import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/detail/detail_route_id.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/browse/browse_fixtures.dart' show browseKey;
import '../online_ui_support.dart' show sourceId;
import 'menu_support.dart';

const _coldplayId = 'UCDPM_n1atn2ijUwHd0NNRQw';

OnlineCard _song(List<CardRef> artists) => OnlineCard(
  kind: OnlineCardKind.track,
  id: 'yellow',
  title: 'Yellow',
  artist: artists.map((a) => a.name).join(', '),
  artists: artists,
);

/// What the artist route of the test router was opened with.
class _Opened {
  String? location;
  String? routeId;
  Object? extra;
}

/// Pumps a row of [card] in a router whose artist route records its arrival.
Future<_Opened> _pump(
  WidgetTester tester,
  OnlineCard card, {
  OnlineCapabilities capabilities = const OnlineCapabilities(artist: true),
}) async {
  final opened = _Opened();
  final rig = MenuRig(capabilities: capabilities);
  await rig.pump(
    tester,
    OnlineCardRow(
      card: card,
      listKey: BrowseListKey(browseKey, 0),
      onPlay: () {},
    ),
    routes: [
      GoRoute(
        path: '${OnlineLocations.root}/${OnlineLocations.artistPattern}',
        builder: (_, s) {
          opened
            ..location = s.uri.toString()
            ..routeId = detailRouteId(s.pathParameters['id'])
            ..extra = s.extra;
          return const Text('artist page');
        },
      ),
    ],
  );
  return opened;
}

Future<void> _goToArtist(
  WidgetTester tester,
  String name, {
  bool multi = false,
}) async {
  await tester.tap(find.byType(KMoreButton));
  await settleMenu(tester);
  if (multi) {
    await tester.tap(find.text('Go to'));
    await settleMenu(tester);
    final sheet = find.byType(BottomSheet).last;
    await tester.tap(find.descendant(of: sheet, matching: find.text(name)));
  } else {
    final row = find.ancestor(
      of: find.text('Go to artist'),
      matching: find.byType(InkWell),
    );
    expect(find.descendant(of: row, matching: find.text(name)), findsOneWidget);
    await tester.tap(row);
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens the page of the first artist with its name as hint', (
    tester,
  ) async {
    final opened = await _pump(
      tester,
      _song(const [
        CardRef(id: _coldplayId, name: 'Coldplay'),
        CardRef(id: 'other-id', name: 'Someone Else'),
      ]),
    );
    await _goToArtist(tester, 'Coldplay', multi: true);

    expect(opened.location, OnlineLocations.artist(sourceId, _coldplayId));
    expect(opened.routeId, _coldplayId);
    expect(opened.extra, 'Coldplay');
  });

  testWidgets('an id with / % and a space reaches the page unchanged', (
    tester,
  ) async {
    const id = 'a/b%20c d';
    final opened = await _pump(
      tester,
      _song(const [CardRef(id: id, name: 'Coldplay')]),
    );
    await _goToArtist(tester, 'Coldplay');

    expect(opened.location, OnlineLocations.artist(sourceId, id));
    expect(opened.routeId, id);
  });

  testWidgets('the row is left out when the plugin has no artist page', (
    tester,
  ) async {
    await _pump(
      tester,
      _song(const [CardRef(id: _coldplayId, name: 'Coldplay')]),
      capabilities: const OnlineCapabilities(),
    );
    await tester.tap(find.byType(KMoreButton));
    await settleMenu(tester);
    expect(find.textContaining('Go to artist'), findsNothing);
    expect(find.text('Go to'), findsNothing);
  });

  testWidgets(
    'an artist without an id is skipped for the next one with an id',
    (tester) async {
      final opened = await _pump(
        tester,
        _song(const [
          CardRef(name: 'Coldplay'),
          CardRef(id: 'other-id', name: 'Someone Else'),
        ]),
      );
      await _goToArtist(tester, 'Someone Else');

      expect(opened.routeId, 'other-id');
      expect(opened.extra, 'Someone Else');
    },
  );

  testWidgets('the row is left out when no artist has an id', (tester) async {
    await _pump(tester, _song(const [CardRef(name: 'Coldplay')]));
    await tester.tap(find.byType(KMoreButton));
    await settleMenu(tester);
    expect(find.textContaining('Go to artist'), findsNothing);
    expect(find.text('Go to'), findsNothing);
  });
}
