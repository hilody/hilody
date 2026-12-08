import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

TransitionRoute<void>? _route;

Widget _app({
  required bool disableAnimations,
  bool instantTheme = false,
  ValueNotifier<bool>? instantNotifier,
  bool swipe = false,
  EdgeInsets? bleed,
}) {
  final base = buildKanaruTheme(brightness: Brightness.light);
  ThemeData themeFor(bool instant) => instant
      ? base.copyWith(
          pageTransitionsTheme: kanaruPageTransitionsTheme(instant: true),
        )
      : base;
  Widget app(bool instant) => MaterialApp(
    theme: themeFor(instant),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(disableAnimations: disableAnimations),
      child: bleed == null ? child! : KPageBleed(insets: bleed, child: child!),
    ),
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(context).push(
            _route = KDetailPage(
              key: const ValueKey('p'),
              edgeSwipeBack: swipe,
              child: const Text('content'),
            ).createRoute(context) as TransitionRoute<void>,
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  if (instantNotifier == null) return app(instantTheme);
  return ValueListenableBuilder<bool>(
    valueListenable: instantNotifier,
    builder: (_, instant, _) => app(instant),
  );
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 40));
}

void main() {
  testWidgets('paints an opaque surface ground under its child', (
    tester,
  ) async {
    useWindow(tester, const Size(500, 900));
    await tester.pumpWidget(_app(disableAnimations: false));
    await _open(tester);
    await tester.pumpAndSettle();
    final surface = Theme.of(tester.element(find.text('content')))
        .colorScheme
        .surface;
    final ground = find.byKey(KDetailPage.groundKey);
    expect(tester.widget<ColoredBox>(ground).color, surface);
    expect(tester.getRect(ground), const Rect.fromLTWH(0, 0, 500, 900));
    expect(surface.a, 1.0);
  });

  testWidgets('desktop fades in and does not slide', (tester) async {
    useWindow(tester, const Size(1400, 900));
    await tester.pumpWidget(_app(disableAnimations: false));
    await _open(tester);
    final c = find.ancestor(
      of: find.text('content'),
      matching: find.byType(FadeTransition),
    );
    expect(
      tester.widgetList<FadeTransition>(c).any((f) => f.opacity.value < 1),
      isTrue,
    );
    expect(
      find.ancestor(
        of: find.text('content'),
        matching: find.byType(SlideTransition),
      ),
      findsNothing,
    );
    await tester.pumpAndSettle();
    expect(find.text('content'), findsOneWidget);
  });

  testWidgets('mobile slides in from the right', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(_app(disableAnimations: false));
    await _open(tester);
    final slide = tester.widget<SlideTransition>(
      find
          .ancestor(
            of: find.text('content'),
            matching: find.byType(SlideTransition),
          )
          .first,
    );
    expect(slide.position.value.dx, greaterThan(0));
    await tester.pumpAndSettle();
    expect(slide.position.value.dx, 0);
  });

  for (final mobile in [true, false]) {
    testWidgets(
      'disableAnimations: page is there at once (${mobile ? 'mobile' : 'desktop'})',
      (tester) async {
        useWindow(
          tester,
          mobile ? const Size(400, 800) : const Size(1400, 900),
        );
        await tester.pumpWidget(_app(disableAnimations: true));
        await tester.tap(find.text('open'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1));
        expect(find.text('content'), findsOneWidget);
        expect(_route!.transitionDuration, Duration.zero);
        expect(_route!.reverseTransitionDuration, Duration.zero);
        expect(
          find
              .byType(SlideTransition)
              .evaluate()
              .where(
                (e) =>
                    find
                        .descendant(
                          of: find.byWidget(e.widget),
                          matching: find.text('content'),
                        )
                        .evaluate()
                        .isNotEmpty &&
                    (e.widget as SlideTransition).position.value.dx != 0,
              ),
          isEmpty,
        );
      },
    );
  }

  testWidgets('instant theme: zero duration, no transition', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(_app(disableAnimations: false, instantTheme: true));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('content'), findsOneWidget);
    expect(_route!.transitionDuration, Duration.zero);
    expect(
      find.ancestor(
        of: find.text('content'),
        matching: find.byType(SlideTransition),
      ),
      findsNothing,
    );
  });

  testWidgets('motion turned off while the page is open: Back is instant', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final instant = ValueNotifier(false);
    await tester.pumpWidget(
      _app(disableAnimations: false, instantNotifier: instant),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(_route!.reverseTransitionDuration, KMotion.pageOut);
    instant.value = true;
    // MaterialApp animates a theme change; let it finish.
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('content'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('content'), findsNothing);
  });

  testWidgets('motion turned on while the page is open: Back animates', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final instant = ValueNotifier(true);
    await tester.pumpWidget(
      _app(disableAnimations: false, instantNotifier: instant),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    instant.value = false;
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('content'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('content'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('content'), findsNothing);
  });

  testWidgets('the pushed page is a route-scoping semantics node', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(disableAnimations: true));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final node = tester.getSemantics(
      find
          .ancestor(
            of: find.text('content'),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.scopesRoute == true,
            ),
          )
          .first,
    );
    expect(node, isSemantics(scopesRoute: true));
    handle.dispose();
  });

  group('ground bleed', () {
    const side = EdgeInsets.symmetric(horizontal: 59);

    Future<Rect> groundRect(WidgetTester tester, {required bool swipe}) async {
      useWindow(tester, const Size(852, 393));
      await tester.pumpWidget(
        _app(disableAnimations: false, swipe: swipe, bleed: side),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return tester.getRect(find.byKey(KDetailPage.groundKey));
    }

    testWidgets('iOS swipe page: the ground stays inside the page', (
      tester,
    ) async {
      final rect = await groundRect(tester, swipe: true);
      expect(rect, const Rect.fromLTWH(0, 0, 852, 393));
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('iOS page without the flag: the ground reaches the strips', (
      tester,
    ) async {
      final rect = await groundRect(tester, swipe: false);
      expect(rect, const Rect.fromLTWH(-59, 0, 970, 393));
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('Android with the flag: the ground reaches the strips', (
      tester,
    ) async {
      final rect = await groundRect(tester, swipe: true);
      expect(rect, const Rect.fromLTWH(-59, 0, 970, 393));
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  group('edgeSwipeBack', () {
    Future<void> openSettled(WidgetTester tester, {required bool swipe}) async {
      await tester.pumpWidget(_app(disableAnimations: false, swipe: swipe));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('content'), findsOneWidget);
    }

    final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

    testWidgets('iOS: a swipe from the left edge pops the page', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      await openSettled(tester, swipe: true);
      await tester.dragFrom(const Offset(2, 400), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(find.text('content'), findsNothing);
    }, variant: ios);

    testWidgets('iOS: a short swipe cancels and the page stays', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      await openSettled(tester, swipe: true);
      await tester.dragFrom(const Offset(2, 400), const Offset(30, 0));
      await tester.pumpAndSettle();
      expect(find.text('content'), findsOneWidget);
      expect(tester.getTopLeft(find.text('content')).dx, lessThan(100));
    }, variant: ios);

    testWidgets('iOS: without the flag the same swipe does nothing', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      await openSettled(tester, swipe: false);
      await tester.dragFrom(const Offset(2, 400), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(find.text('content'), findsOneWidget);
    }, variant: ios);

    testWidgets('iOS: the flag uses the theme builder durations', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      await openSettled(tester, swipe: true);
      final builder = Theme.of(tester.element(find.text('content')))
          .pageTransitionsTheme
          .builders[TargetPlatform.iOS]!;
      expect(_route!.transitionDuration, builder.transitionDuration);
      expect(
        _route!.reverseTransitionDuration,
        builder.reverseTransitionDuration,
      );
      expect((_route! as ModalRoute<void>).delegatedTransition, isNotNull);
    }, variant: ios);

    testWidgets('iOS: motion turned off while open: Back is instant', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      final instant = ValueNotifier(false);
      await tester.pumpWidget(
        _app(disableAnimations: false, swipe: true, instantNotifier: instant),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      instant.value = true;
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('content'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('content'), findsNothing);
    }, variant: ios);

    testWidgets(
      'iOS: motion turned on while open: Back animates, swipe works',
      (tester) async {
        useWindow(tester, const Size(400, 800));
        final instant = ValueNotifier(true);
        await tester.pumpWidget(
          _app(disableAnimations: false, swipe: true, instantNotifier: instant),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        instant.value = false;
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.text('content'))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.text('content'), findsOneWidget);
        await tester.pumpAndSettle();
        expect(find.text('content'), findsNothing);

        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await tester.dragFrom(const Offset(2, 400), const Offset(300, 0));
        await tester.pumpAndSettle();
        expect(find.text('content'), findsNothing);
      },
      variant: ios,
    );

    testWidgets('iOS: animations off is instant, durations zero', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(_app(disableAnimations: true, swipe: true));
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('content'), findsOneWidget);
      expect(_route!.transitionDuration, Duration.zero);
      expect(_route!.reverseTransitionDuration, Duration.zero);
      expect(tester.getTopLeft(find.text('content')).dx, lessThan(100));
    }, variant: ios);

    testWidgets(
      'Android: the flag changes nothing (slide, own durations, no swipe)',
      (tester) async {
        useWindow(tester, const Size(400, 800));
        await tester.pumpWidget(_app(disableAnimations: false, swipe: true));
        await _open(tester);
        final slide = tester.widget<SlideTransition>(
          find
              .ancestor(
                of: find.text('content'),
                matching: find.byType(SlideTransition),
              )
              .first,
        );
        expect(slide.position.value.dx, greaterThan(0));
        expect(_route!.transitionDuration, KMotion.pageIn);
        expect(_route!.reverseTransitionDuration, KMotion.pageOut);
        expect((_route! as ModalRoute<void>).delegatedTransition, isNull);
        await tester.pumpAndSettle();
        await tester.dragFrom(const Offset(2, 400), const Offset(300, 0));
        await tester.pumpAndSettle();
        expect(find.text('content'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets('Linux desktop width: the flag changes nothing (fade)', (
      tester,
    ) async {
      useWindow(tester, const Size(1400, 900));
      await tester.pumpWidget(_app(disableAnimations: false, swipe: true));
      await _open(tester);
      expect(
        tester
            .widgetList<FadeTransition>(
              find.ancestor(
                of: find.text('content'),
                matching: find.byType(FadeTransition),
              ),
            )
            .any((f) => f.opacity.value < 1),
        isTrue,
      );
      expect(
        find.ancestor(
          of: find.text('content'),
          matching: find.byType(SlideTransition),
        ),
        findsNothing,
      );
      expect(_route!.transitionDuration, KMotion.pageIn);
      expect(_route!.reverseTransitionDuration, KMotion.pageOut);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    group('page below follows the finger (iOS)', () {
      const width = 400.0;

      /// Opens a page over a normal Material page and returns the x of the
      /// page below ("open" button) and of the top page ("content") per step.
      Future<List<(double, double)>> trace(
        WidgetTester tester, {
        required bool swipeRoute,
        required double release,
      }) async {
        useWindow(tester, const Size(width, 800));
        final theme = buildKanaruTheme(brightness: Brightness.light);
        // Drop any navigator left over from a previous trace in this test.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    swipeRoute
                        ? KDetailPage(
                            key: const ValueKey('p'),
                            edgeSwipeBack: true,
                            child: const Text('content'),
                          ).createRoute(context)
                        : MaterialPageRoute<void>(
                            builder: (_) =>
                                const Scaffold(body: Text('content')),
                          ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        // The page below is offstage once the top page settles: read its rest
        // position first.
        final rest = tester.getTopLeft(find.text('open')).dx;
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        final contentRest = tester.getTopLeft(find.text('content')).dx;
        double below() => tester.getTopLeft(find.text('open')).dx - rest;
        double top() =>
            tester.getTopLeft(find.text('content')).dx - contentRest;

        final out = <(double, double)>[];
        final g = await tester.startGesture(const Offset(2, 400));
        for (var i = 1; i <= 6; i++) {
          await g.moveBy(const Offset(30, 0));
          await tester.pump(const Duration(milliseconds: 16));
          out.add((top(), below()));
        }
        // Held frame, then release (the first frame after it).
        await g.moveTo(Offset(release, 400));
        await tester.pump(const Duration(milliseconds: 16));
        out.add((top(), below()));
        await g.up();
        await tester.pump();
        out.add((top(), below()));
        await tester.pumpAndSettle();
        return out;
      }

      void expectFollows(List<(double, double)> t) {
        // Held steps (all but the last, which is the first frame after
        // release): page below at -(1 - topX / width) * width / 3.
        for (final (top, below) in t.take(t.length - 1)) {
          expect(
            below,
            closeTo(-(1 - top / width) * width / 3, 1.0),
            reason: 'top at $top',
          );
        }
        final held = t[t.length - 2];
        final after = t.last;
        expect(
          (after.$2 - held.$2).abs(),
          lessThan(24),
          reason: 'page below jumped on release',
        );
        expect(
          (after.$1 - held.$1).abs(),
          lessThan(24),
          reason: 'top page jumped on release',
        );
      }

      for (final (name, release) in [
        ('completed', 280.0),
        ('cancelled', 40.0),
      ]) {
        testWidgets('$name swipe: the page below tracks the drag', (
          tester,
        ) async {
          expectFollows(
            await trace(tester, swipeRoute: true, release: release),
          );
        }, variant: ios);

        testWidgets('$name swipe matches a plain Material page', (
          tester,
        ) async {
          final mine = await trace(tester, swipeRoute: true, release: release);
          final plain = await trace(
            tester,
            swipeRoute: false,
            release: release,
          );
          expect(mine.length, plain.length);
          for (var i = 0; i < mine.length; i++) {
            expect(mine[i].$1, closeTo(plain[i].$1, 1.0), reason: 'top $i');
            expect(mine[i].$2, closeTo(plain[i].$2, 1.0), reason: 'below $i');
          }
        }, variant: ios);
      }
    });

    group('canTransitionTo (iOS)', () {
      final key = GlobalKey<NavigatorState>();
      late TransitionRoute<void> below;

      TransitionRoute<void> route(bool swipe) => KDetailPage(
        key: UniqueKey(),
        edgeSwipeBack: swipe,
        child: const Text('content'),
      ).createRoute(key.currentContext!) as TransitionRoute<void>;

      Future<void> start(WidgetTester tester, {required bool swipe}) async {
        useWindow(tester, const Size(400, 800));
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: key,
            theme: buildKanaruTheme(brightness: Brightness.light),
            home: const Text('home'),
          ),
        );
        below = route(swipe);
        unawaited(key.currentState!.push(below));
        await tester.pumpAndSettle();
      }

      testWidgets('a swipe page stays still under a plain page', (
        tester,
      ) async {
        await start(tester, swipe: true);
        final plain = route(false);
        unawaited(key.currentState!.push(plain));
        await tester.pumpAndSettle();
        expect(below.canTransitionTo(plain), isFalse);
      }, variant: ios);

      testWidgets('a swipe page moves for another swipe page', (tester) async {
        await start(tester, swipe: true);
        final next = route(true);
        unawaited(key.currentState!.push(next));
        await tester.pumpAndSettle();
        expect(below.canTransitionTo(next), isTrue);
      }, variant: ios);

      testWidgets('a plain page keeps the default for any route', (
        tester,
      ) async {
        await start(tester, swipe: false);
        final plain = route(false);
        unawaited(key.currentState!.push(plain));
        await tester.pumpAndSettle();
        expect(below.canTransitionTo(plain), isTrue);
      }, variant: ios);
    });
  });
}
