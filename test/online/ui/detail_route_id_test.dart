import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/online/ui/detail/detail_route_id.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';

/// Opens [location] in a router that has the real route patterns and reports
/// the `id` parameter the router hands to a route builder.
Future<String?> _routedId(WidgetTester tester, String location) async {
  String? seen;
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
        path: OnlineLocations.root,
        builder: (_, _) => const SizedBox(),
        routes: [
          for (final p in [
            OnlineLocations.albumPattern,
            OnlineLocations.playlistPattern,
            OnlineLocations.artistPattern,
          ])
            GoRoute(
              path: p,
              builder: (_, state) {
                seen = state.pathParameters['id'];
                return const SizedBox();
              },
            ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
  return seen;
}

void main() {
  const ids = [
    'plain',
    'a/b',
    '100%',
    'a%2Fb',
    '%41',
    'two words',
    'q?x=1',
    'h#frag',
    'Đặng Thái Sơn',
    '日本語',
    'emoji 🎵',
    'a&b=c+d',
  ];

  for (final id in ids) {
    testWidgets('album id "$id" reaches the route unchanged', (tester) async {
      final seen = await _routedId(tester, OnlineLocations.album('inst', id));
      expect(seen, id);
      expect(detailRouteId(seen), id);
    });

    testWidgets('playlist id "$id" reaches the route unchanged', (
      tester,
    ) async {
      final seen = await _routedId(
        tester,
        OnlineLocations.playlist('inst', id),
      );
      expect(seen, id);
      expect(detailRouteId(seen), id);
    });

    testWidgets('artist id "$id" reaches the route unchanged', (tester) async {
      final seen = await _routedId(tester, OnlineLocations.artist('inst', id));
      expect(seen, id);
      expect(detailRouteId(seen), id);
    });
  }

  testWidgets('the install id is one path part too', (tester) async {
    String? install;
    final router = GoRouter(
      initialLocation: OnlineLocations.album('a/b c', 'x'),
      routes: [
        GoRoute(
          path: OnlineLocations.root,
          builder: (_, _) => const SizedBox(),
          routes: [
            GoRoute(
              path: OnlineLocations.albumPattern,
              builder: (_, s) {
                install = s.pathParameters['installId'];
                return const SizedBox();
              },
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(install, 'a/b c');
  });

  group('ids the page leaves for', () {
    for (final bad in [
      null,
      '',
      '.',
      '..',
      'https://x.test/a',
      '//x.test',
      'a\u0001b',
      'a\nb',
      'x' * 5000,
    ]) {
      test(bad == null ? 'null' : '"${bad.length > 12 ? 'long' : bad}"', () {
        expect(detailRouteId(bad), isNull);
      });
    }

    testWidgets('a control character in the location reaches as is, then is '
        'refused', (tester) async {
      final seen = await _routedId(
        tester,
        OnlineLocations.album('inst', 'a\u0001b'),
      );
      expect(seen, 'a\u0001b');
      expect(detailRouteId(seen), isNull);
    });
  });
}
