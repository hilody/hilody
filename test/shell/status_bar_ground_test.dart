import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/kanaru.dart';
import 'package:kanaru/src/library/ui/detail/detail_header.dart';
import 'package:kanaru/src/library/ui/detail/detail_tint.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';
import '../support/nav_fixture.dart';

const _statusBar = 59.0;
const _red = Color(0xFFCC2211);
const _blue = Color(0xFF0000FF);
const _green = Color(0xFF00FF00);

/// A tinted detail page and an untinted one, both inside the first tab.
class _DetailRoutes implements KanaruExtension {
  const _DetailRoutes();

  @override
  String get id => 'detail-routes';

  @override
  void register(ExtensionRegistry r) {
    KDetailPage page(GoRouterState s, DetailTint? tint) => KDetailPage(
      key: s.pageKey,
      child: DetailFrame(
        title: tint == null ? 'plain' : 'tinted',
        titleInContent: false,
        fallback: '/',
        tint: tint,
        child: const SizedBox.expand(),
      ),
    );
    r
      ..addNavItem(
        NavItem(
          id: 'music',
          path: '/music',
          icon: KIcons.placeholder,
          selectedIcon: KIcons.placeholder,
          label: (_) => 'Music',
          order: 50,
        ),
      )
      ..addRoute(
        GoRoute(
          path: '/music',
          builder: (_, _) => const Text('music root'),
          routes: [
            GoRoute(
              path: 'tinted',
              pageBuilder: (_, s) => page(s, const DetailTint(palette: [_red])),
            ),
            GoRoute(path: 'plain', pageBuilder: (_, s) => page(s, null)),
            for (final (path, color) in [('blue', _blue), ('green', _green)])
              GoRoute(
                path: path,
                builder: (_, _) => ColoredBox(
                  key: ValueKey(path),
                  color: color,
                  child: const SizedBox.expand(),
                ),
              ),
          ],
        ),
      );
  }
}

Future<ProviderContainer> _open(
  WidgetTester tester,
  double width, {
  double height = 800,
  FakeViewPadding pad = const FakeViewPadding(top: _statusBar),
}) async {
  tester.view.padding = pad;
  tester.view.viewPadding = pad;
  addTearDown(tester.view.reset);
  final c = await pumpKanaruApp(
    tester,
    extensions: const [NavFixture(), _DetailRoutes()],
    width: width,
    height: height,
  );
  c.read(routerProvider).go('/music/tinted');
  await tester.pumpAndSettle();
  return c;
}

/// The colours the whole window shows at [points].
Future<List<Color>> _pixels(WidgetTester tester, List<Offset> points) async {
  final layer = tester.binding.renderViews.single.debugLayer! as OffsetLayer;
  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  final colors = await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & size);
    final data = (await image.toByteData())!;
    final out = [
      for (final p in points)
        () {
          final i = (p.dy.floor() * image.width + p.dx.floor()) * 4;
          return Color.fromARGB(
            data.getUint8(i + 3),
            data.getUint8(i),
            data.getUint8(i + 1),
            data.getUint8(i + 2),
          );
        }(),
    ];
    image.dispose();
    return out;
  });
  return colors!;
}

double _distance(Color a, Color b) =>
    ((a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs()) * 255;

void main() {
  testWidgets('mobile: the tint of a detail page also fills the status bar, '
      'with no edge under it', (tester) async {
    await _open(tester, 400);
    final surface = Theme.of(tester.element(find.text('tinted')))
        .colorScheme
        .surface;
    final [top, above, below] = await _pixels(tester, const [
      Offset(200, 2),
      Offset(200, _statusBar - 2),
      Offset(200, _statusBar + 2),
    ]);
    expect(_distance(top, surface), greaterThan(20));
    expect(_distance(above, below), lessThan(4));
    // Only the ground reaches up: the header stays below the status bar.
    expect(tester.getTopLeft(find.byType(PageHeader)).dy, _statusBar);
  });

  testWidgets('landscape: the tint also fills the strips beside the page', (
    tester,
  ) async {
    await _open(
      tester,
      852,
      height: 393,
      pad: const FakeViewPadding(left: _statusBar, right: _statusBar),
    );
    final surface = Theme.of(tester.element(find.text('tinted')))
        .colorScheme
        .surface;
    const y = 150.0;
    final [left, outL, inL, inR, outR, right] = await _pixels(tester, const [
      Offset(2, y),
      Offset(_statusBar - 2, y),
      Offset(_statusBar + 2, y),
      Offset(852 - _statusBar - 2, y),
      Offset(852 - _statusBar + 2, y),
      Offset(849, y),
    ]);
    expect(_distance(left, surface), greaterThan(20));
    expect(_distance(right, surface), greaterThan(20));
    expect(_distance(outL, inL), lessThan(4));
    expect(_distance(outR, inR), lessThan(4));
    expect(
      tester.getTopLeft(find.byType(PageHeader)).dx,
      greaterThanOrEqualTo(_statusBar),
    );
  });

  testWidgets('landscape: a pushed page starts outside the screen, its ground '
      'included', (tester) async {
    final c = await _open(
      tester,
      852,
      height: 393,
      pad: const FakeViewPadding(left: _statusBar, right: _statusBar),
    );
    const right = Offset(845, 150);
    final [tinted] = await _pixels(tester, const [right]);
    c.read(routerProvider).push('/music/plain');
    await tester.pump();
    await tester.pump();
    expect(find.text('plain', skipOffstage: false), findsOneWidget);
    final [first] = await _pixels(tester, const [right]);
    expect(_distance(first, tinted), lessThan(2));
    await tester.pumpAndSettle();
  });

  testWidgets('mobile: a page pushed over a tinted one covers the status bar '
      'too, and gives it back', (tester) async {
    final c = await _open(tester, 400);
    final surface = Theme.of(tester.element(find.text('tinted')))
        .colorScheme
        .surface;
    const right = Offset(390, 20);
    final [tinted] = await _pixels(tester, const [right]);
    c.read(routerProvider).push('/music/plain');
    await tester.pump();
    // Part of the way in: the new page's edge is left of x 390.
    await tester.pump(KMotion.pageIn * 0.5);
    expect(tester.getTopLeft(find.text('plain')).dx, greaterThan(60));
    final [moving] = await _pixels(tester, const [right]);
    expect(_distance(moving, surface), lessThan(2));
    await tester.pumpAndSettle();
    final [settled] = await _pixels(tester, const [right]);
    expect(_distance(settled, surface), lessThan(2));
    c.read(routerProvider).pop();
    await tester.pumpAndSettle();
    final [again] = await _pixels(tester, const [right]);
    expect(_distance(again, tinted), lessThan(2));
  });

  testWidgets('desktop: the tint stays inside the page area', (tester) async {
    await _open(tester, 1400);
    expect(
      tester
          .widget<CoverTintBackground>(
            find
                .ancestor(
                  of: find.text('tinted'),
                  matching: find.byType(CoverTintBackground),
                )
                .first,
          )
          .bleed,
      EdgeInsets.zero,
    );
  });

  /// Pushes a `builder:` page over another one and checks that [outside], points
  /// beside the page area, keep their colour the whole time.
  Future<void> expectStaysInside(
    WidgetTester tester,
    ProviderContainer c,
    List<Offset> Function(Rect page) outside,
  ) async {
    final router = c.read(routerProvider)..go('/music/blue');
    await tester.pumpAndSettle();
    final points = outside(tester.getRect(find.byKey(const ValueKey('blue'))));
    final rest = await _pixels(tester, points);
    for (final color in rest) {
      expect(_distance(color, _blue), greaterThan(100));
    }
    Future<void> watch(String step) async {
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        final now = await _pixels(tester, points);
        for (var p = 0; p < points.length; p++) {
          expect(
            _distance(now[p], rest[p]),
            lessThan(2),
            reason: '$step, frame $i, ${points[p]}',
          );
        }
      }
      await tester.pumpAndSettle();
    }

    router.push('/music/green');
    await watch('push');
    expect(find.byKey(const ValueKey('green')), findsOneWidget);
    router.pop();
    await watch('pop');
  }

  testWidgets(
    'landscape: a page without such a ground stays out of the strips',
    (tester) async {
      final c = await _open(
        tester,
        852,
        height: 393,
        pad: const FakeViewPadding(left: _statusBar, right: _statusBar),
      );
      final surface = Theme.of(tester.element(find.text('tinted')))
          .colorScheme
          .surface;
      await expectStaysInside(
        tester,
        c,
        (page) => [Offset(page.left - 2, 150), Offset(page.right + 2, 150)],
      );
      // At rest too: no edge shadow beside the page.
      final [left] = await _pixels(tester, const [Offset(_statusBar - 2, 150)]);
      expect(_distance(left, surface), lessThan(2));
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets(
    'desktop: a page transition stays out of the sidebar and the top bar',
    (tester) async {
      final c = await _open(tester, 1400);
      await expectStaysInside(
        tester,
        c,
        (page) => [
          Offset(page.left - 3, page.center.dy),
          Offset(page.center.dx, page.top - 3),
        ],
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
