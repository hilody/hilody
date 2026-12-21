import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/collections/k_menu_route.dart';
import 'package:hilody_ui/src/widgets/k_sheet_grip.dart';
import 'package:hilody_ui/src/widgets/k_sheet_stack.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

Future<BuildContext> _pumpHost(
  WidgetTester t, {
  Size size = const Size(400, 800),
  bool reduce = false,
  double topPadding = 0,
}) async {
  useWindow(t, size);
  if (topPadding > 0) {
    t.view.padding = FakeViewPadding(top: topPadding);
    t.view.viewPadding = FakeViewPadding(top: topPadding);
    addTearDown(() {
      t.view.resetPadding();
      t.view.resetViewPadding();
    });
  }
  late BuildContext rootContext;
  await t.pumpWidget(
    MaterialApp(
      theme: buildHilodyTheme(brightness: Brightness.light),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
        child: app!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) {
            rootContext = context;
            return const Text('home');
          },
        ),
      ),
    ),
  );
  return rootContext;
}

// Exercise the low-level replacement transition directly. The public sheet
// helper only pushes children, and stale callers must validate their own route.
Future<void> _replaceCurrent(
  BuildContext context,
  Route<dynamic>? route,
  WidgetBuilder builder,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  if (route == null ||
      !route.isActive ||
      !route.isCurrent ||
      !identical(route.navigator, navigator)) {
    return;
  }
  await navigator.pushReplacement(
    KStackedSheetRoute<void>(
      scheme: Theme.of(context).colorScheme,
      stacked: true,
      isReplacement: true,
      builder: builder,
    ),
  );
}

void main() {
  const tick = Duration(milliseconds: 16);
  for (final (delay, picker) in [(0, false), (3, false), (0, true)]) {
    testWidgets(
      'F4-1 pop sheet $delay ticks after dialog fades continuously (picker $picker)',
      (t) async {
        final ctx = await _pumpHost(t);
        showKSheet<void>(ctx, builder: (_) => const SizedBox(height: 300));
        await t.pumpAndSettle();
        if (picker) {
          showKSheet<void>(
            ctx,
            stacked: true,
            builder: (_) => const SizedBox(height: 400),
          );
          await t.pumpAndSettle();
        }
        showKDialog<void>(
          ctx,
          builder: (_) => const AlertDialog(title: Text('Ask')),
        );
        await t.pumpAndSettle();
        Navigator.of(ctx).pop();
        await t.pump();
        var last = .32;
        for (var i = 0; i < 22; i++) {
          if (i == delay) {
            if (picker) Navigator.of(ctx).pop();
            Navigator.of(ctx).pop();
            await t.pump();
          }
          final alphas = t.allWidgets
              .whereType<ModalBarrier>()
              .map((b) => b.color?.a ?? 0.0)
              .where((a) => a > 0);
          expect(alphas.length, lessThanOrEqualTo(1));
          final alpha = alphas.firstOrNull ?? 0;
          expect(
            alpha,
            inInclusiveRange(last - .07, last + .001),
            reason: 'frame $i',
          );
          if (i < delay + 9) expect(alpha, greaterThan(0));
          last = alpha;
          await t.pump(tick);
        }
        expect(last, 0);
      },
    );
  }

  testWidgets('F4-1 dialog fades on sheet with one constant outer scrim', (
    t,
  ) async {
    final ctx = await _pumpHost(t);
    showKSheet<void>(ctx, builder: (_) => const SizedBox(height: 300));
    await t.pumpAndSettle();
    var last = 0.0;
    for (final opening in [true, false]) {
      if (opening) {
        showKDialog<void>(
          ctx,
          builder: (_) => const AlertDialog(title: Text('Ask')),
        );
      } else {
        Navigator.of(ctx).pop();
      }
      await t.pump();
      for (var i = 0; i < 14; i++) {
        final layers = t.allWidgets
            .where(
              (w) =>
                  w is BottomSheet ||
                  (w is ModalBarrier && (w.color?.a ?? 0) > 0),
            )
            .toList();
        expect(
          layers.whereType<ModalBarrier>().single.color!.a,
          closeTo(.32, .001),
        );
        final tint = t
            .widgetList<DecoratedBox>(
              find.descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(DecoratedBox),
              ),
            )
            .where((box) => box.position == DecorationPosition.foreground)
            .map((box) => (box.decoration as BoxDecoration).color?.a ?? 0.0)
            .fold(0.0, (a, b) => a + b);
        final alpha = tint + (layers.last is ModalBarrier ? .32 : 0);
        expect(
          alpha,
          inInclusiveRange(last - .04, last + .04),
          reason: 'frame $i',
        );
        last = alpha;
        await t.pump(tick);
      }
      expect(last, closeTo(opening ? .32 : 0, .001));
    }
  });

  testWidgets(
    'F3-6 single light barrier paints above picker and below dialog',
    (t) async {
      final ctx = await _pumpHost(t);
      showKSheet<void>(ctx, builder: (_) => const SizedBox(height: 300));
      await t.pumpAndSettle();
      showKSheet<void>(
        ctx,
        stacked: true,
        builder: (_) => const SizedBox(height: 400),
      );
      await t.pumpAndSettle();
      void open() {
        showKDialog<void>(
          ctx,
          builder: (_) => const AlertDialog(title: Text('New playlist')),
        );
      }

      void checkOrder() {
        final layers = t.allWidgets
            .where(
              (w) =>
                  w is BottomSheet ||
                  w is AlertDialog ||
                  (w is ModalBarrier && (w.color?.a ?? 0) > .01),
            )
            .toList();
        expect(layers, [
          isA<BottomSheet>(),
          isA<BottomSheet>(),
          isA<ModalBarrier>(),
          isA<AlertDialog>(),
        ]);
        expect((layers[2] as ModalBarrier).color!.a, closeTo(.32, .01));
      }

      open();
      await t.pumpAndSettle();
      checkOrder();
      Navigator.of(ctx).pop();
      await t.pump();
      await t.pump(const Duration(milliseconds: 40));
      // Mid-reverse the sheet itself carries the fading tint.
      expect(
        t.allWidgets
            .whereType<ModalBarrier>()
            .where((b) => (b.color?.a ?? 0) > .01)
            .single
            .color!
            .a,
        closeTo(.32, .01),
      );
      open();
      await t.pumpAndSettle();
      checkOrder();
      Navigator.of(ctx).pop();
      await t.pumpAndSettle();
      expect(
        t
            .widgetList<ModalBarrier>(find.byType(ModalBarrier))
            .where((b) => (b.color?.a ?? 0) > .01),
        hasLength(1),
      );
    },
  );

  testWidgets(
    'F3-5 closing menu stays full width under same-frame confirmation',
    (t) async {
      final ctx = await _pumpHost(t);
      showKLayeredMenu(
        ctx,
        root: KMenuPage(
          header: const Text('Playlist'),
          groups: [
            [KMenuRow(title: 'Delete', onTap: () {})],
          ],
        ),
      );
      await t.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      final start = t.getRect(sheet);
      Navigator.of(ctx).pop();
      confirmAction(ctx, title: 'Delete?', confirmLabel: 'OK');
      await t.pump();
      for (var i = 0; i < 6; ++i) {
        await t.pump(const Duration(milliseconds: 16));
        expect(t.getRect(sheet).width, closeTo(start.width, .1));
      }
      expect(t.getRect(sheet).top, greaterThan(start.top));
      await t.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(find.text('Delete?'), findsOneWidget);
    },
  );

  for (final cancel in [false, true]) {
    testWidgets(
      'F3-3 F4-2 dialog handoff preserves sheet width (cancel $cancel)',
      (t) async {
        final ctx = await _pumpHost(t);
        showKSheet<void>(ctx, builder: (_) => const SizedBox(height: 300));
        await t.pumpAndSettle();
        void open() {
          showKDialog<void>(
            ctx,
            builder: (_) => const AlertDialog(title: Text('Ask')),
          );
        }

        double width() => t.getRect(find.byType(BottomSheet)).width;
        open();
        await t.pumpAndSettle();
        expect(width(), closeTo(360, .5));
        Navigator.of(ctx).pop();
        await t.pump();
        await t.pump(const Duration(milliseconds: 40));
        var last = width();
        expect(last, inExclusiveRange(360, 400));
        open();
        await t.pump();
        expect(width(), closeTo(last, .1));
        for (var i = 0; i < (cancel ? 1 : 15); ++i) {
          await t.pump(const Duration(milliseconds: 16));
          expect(width(), inInclusiveRange(last - 2, last + .1));
          last = width();
        }
        if (!cancel) expect(last, closeTo(360, .5));
        Navigator.of(ctx).pop();
        await t.pump();
        for (var i = 0; i < 15; ++i) {
          await t.pump(tick);
          expect(
            width(),
            inInclusiveRange(last - .1, last + 4.1),
            reason: 'frame $i',
          );
          last = width();
        }
        expect(find.byType(AlertDialog), findsNothing);
        expect(width(), closeTo(400, .5));
      },
    );
  }
  testWidgets(
    'stacked child recedes parent to 0.9 scale, 24 dp peek, and surfaceContainerHigh',
    (t) async {
      final ctx = await _pumpHost(t);
      showKSheet<void>(
        ctx,
        builder: (c) => SizedBox(
          height: 360,
          child: Center(
            child: TextButton(
              onPressed: () => showKSheet<void>(
                c,
                stacked: true,
                builder: (_) => const SizedBox(
                  height: 180,
                  child: Center(child: Text('child')),
                ),
              ),
              child: const Text('open child'),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      final sheets = find.byType(BottomSheet);
      final before = t.getRect(sheets.first);

      await t.tap(find.text('open child'));
      await t.pumpAndSettle();

      expect(sheets, findsNWidgets(2));
      final parentRect = t.getRect(sheets.first);
      final childRect = t.getRect(sheets.last);
      expect(
        parentRect.width,
        closeTo(before.width * KModal.sheetRecedeScale, 0.5),
      );
      expect(parentRect.center.dx, closeTo(before.center.dx, 0.5));
      expect(
        parentRect.top,
        closeTo(childRect.top - KModal.sheetPeekHeight, 1.0),
      );
      expect(childRect.height, lessThan(before.height));

      final scheme = Theme.of(t.element(sheets.first)).colorScheme;
      final recededFill = find.descendant(
        of: sheets.first,
        matching: find.byWidgetPredicate(
          (w) =>
              w is ColoredBox && w.color == KModal.sheetRecedeSurface(scheme),
        ),
      );
      expect(recededFill, findsOneWidget);

      // Child barrier is transparent (alpha 0) and tapping the 24 dp peek strip
      // closes only the child.
      final childBarrier = t
          .widgetList<ModalBarrier>(find.byType(ModalBarrier))
          .last;
      expect(childBarrier.color?.a ?? 0, 0);

      await t.tapAt(Offset(parentRect.center.dx, parentRect.top + 12));
      await t.pumpAndSettle();

      expect(sheets, findsOneWidget);
      expect(find.text('child'), findsNothing);
      final restored = t.getRect(sheets.first);
      expect(restored.width, closeTo(before.width, 0.5));
      expect(restored.top, closeTo(before.top, 0.5));
    },
  );

  testWidgets('non-stacked child sheet leaves parent un-receded', (t) async {
    final ctx = await _pumpHost(t);
    showKSheet<void>(
      ctx,
      builder: (c) => SizedBox(
        height: 360,
        child: TextButton(
          onPressed: () => showKSheet<void>(
            c,
            builder: (_) => const SizedBox(height: 180, child: Text('plain')),
          ),
          child: const Text('open plain'),
        ),
      ),
    );
    await t.pumpAndSettle();
    final before = t.getRect(find.byType(BottomSheet).first);

    await t.tap(find.text('open plain'));
    await t.pumpAndSettle();

    final parentAfter = t.getRect(find.byType(BottomSheet).first);
    expect(parentAfter, before);
  });

  testWidgets('stacked child caps height at screen - topInset - 6 - 24', (
    t,
  ) async {
    final ctx = await _pumpHost(t, size: const Size(400, 800), topPadding: 24);
    showKSheet<void>(
      ctx,
      builder: (c) => SizedBox(
        height: 300,
        child: TextButton(
          onPressed: () => showKSheet<void>(
            c,
            stacked: true,
            maxHeightFraction: 1,
            fixedHeight: true,
            builder: (_) => const Text('tall'),
          ),
          child: const Text('open tall'),
        ),
      ),
    );
    await t.pumpAndSettle();

    await t.tap(find.text('open tall'));
    await t.pumpAndSettle();

    final childRect = t.getRect(find.byType(BottomSheet).last);
    const maxHeight =
        800 - 24 - KModal.sheetStatusBarGap - KModal.sheetPeekHeight;
    expect(childRect.height, closeTo(maxHeight, 0.5));
    expect(
      childRect.top,
      closeTo(24 + KModal.sheetStatusBarGap + KModal.sheetPeekHeight, 0.5),
    );
  });

  testWidgets('level 2 fades level 0 to opacity 0 while level 1 recedes', (
    t,
  ) async {
    final ctx = await _pumpHost(t);
    showKSheet<void>(
      ctx,
      builder: (c0) => SizedBox(
        height: 360,
        child: TextButton(
          onPressed: () => showKSheet<void>(
            c0,
            stacked: true,
            builder: (c1) => SizedBox(
              height: 280,
              child: TextButton(
                onPressed: () => showKSheet<void>(
                  c1,
                  stacked: true,
                  builder: (_) =>
                      const SizedBox(height: 160, child: Text('level2')),
                ),
                child: const Text('open 2'),
              ),
            ),
          ),
          child: const Text('open 1'),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('open 1'));
    await t.pumpAndSettle();
    await t.tap(find.text('open 2'));
    await t.pumpAndSettle();

    final sheets = find.byType(BottomSheet);
    expect(sheets, findsNWidgets(3));

    final l0Route =
        ModalRoute.of(t.element(find.text('open 1')))! as KStackedSheetRoute;
    expect(l0Route.recedeOpacity, 0.0);

    final l0Opacity = t.widget<Opacity>(
      find.ancestor(of: sheets.at(0), matching: find.byType(Opacity)).first,
    );
    expect(l0Opacity.opacity, 0.0);

    final l1Rect = t.getRect(sheets.at(1));
    final l2Rect = t.getRect(sheets.at(2));
    expect(l1Rect.width, closeTo(400 * KModal.sheetRecedeScale, 0.5));
    expect(l1Rect.top, closeTo(l2Rect.top - KModal.sheetPeekHeight, 1.0));
  });

  testWidgets('reduced motion settles child and parent in a single pump', (
    t,
  ) async {
    final ctx = await _pumpHost(t, reduce: true);
    showKSheet<void>(
      ctx,
      builder: (c) => SizedBox(
        height: 360,
        child: TextButton(
          onPressed: () => showKSheet<void>(
            c,
            stacked: true,
            builder: (_) => const SizedBox(height: 180, child: Text('instant')),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await t.pump();
    final before = t.getRect(find.byType(BottomSheet).first);

    await t.tap(find.text('open'));
    await t.pump();

    final sheets = find.byType(BottomSheet);
    expect(sheets, findsNWidgets(2));
    final parentRect = t.getRect(sheets.first);
    final childRect = t.getRect(sheets.last);
    expect(
      parentRect.width,
      closeTo(before.width * KModal.sheetRecedeScale, 0.5),
    );
    expect(
      parentRect.top,
      closeTo(childRect.top - KModal.sheetPeekHeight, 1.0),
    );
  });

  testWidgets('covered parent content is excluded from semantics', (t) async {
    final handle = t.ensureSemantics();
    try {
      final ctx = await _pumpHost(t);
      showKSheet<void>(
        ctx,
        builder: (c) => SizedBox(
          height: 300,
          child: TextButton(
            onPressed: () => showKSheet<void>(
              c,
              stacked: true,
              builder: (_) => const SizedBox(height: 160, child: Text('front')),
            ),
            child: const Text('parent row'),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.semantics.byPredicate(
          (n) => n.getSemanticsData().label == 'parent row',
        ),
        findsOneWidget,
      );

      await t.tap(find.text('parent row'));
      await t.pumpAndSettle();
      expect(
        find.semantics.byPredicate(
          (n) => n.getSemanticsData().label == 'parent row',
        ),
        findsNothing,
      );
    } finally {
      handle.dispose();
    }
  });

  testWidgets(
    'replacing a stacked child keeps parent receded without flickering',
    (t) async {
      final ctx = await _pumpHost(t);
      showKSheet<void>(
        ctx,
        builder: (c) => SizedBox(
          height: 360,
          child: TextButton(
            onPressed: () => showKSheet<void>(
              c,
              stacked: true,
              builder: (c1) => SizedBox(
                height: 220,
                child: TextButton(
                  onPressed: () => _replaceCurrent(
                    c1,
                    ModalRoute.of(c1),
                    (_) => const SizedBox(height: 400, child: Text('replaced')),
                  ),
                  child: const Text('swap'),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('open'));
      await t.pumpAndSettle();

      final parentRoute =
          ModalRoute.of(t.element(find.text('open')))! as KStackedSheetRoute;
      expect(parentRoute.recedeProgress, 1.0);
      expect(parentRoute.recedeOpacity, 1.0);

      await t.tap(find.text('swap'));
      // Check mid-transition frames: parent stays at progress 1.0, opacity 1.0.
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 30));
        expect(parentRoute.recedeProgress, 1.0);
        expect(parentRoute.recedeOpacity, 1.0);
      }
      await t.pumpAndSettle();

      expect(find.byType(BottomSheet), findsNWidgets(2));
      expect(find.text('replaced'), findsOneWidget);
      final parentRect = t.getRect(find.byType(BottomSheet).first);
      final childRect = t.getRect(find.byType(BottomSheet).last);
      expect(parentRect.width, closeTo(400 * KModal.sheetRecedeScale, 0.5));
      expect(
        parentRect.top,
        closeTo(childRect.top - KModal.sheetPeekHeight, 1.0),
      );
    },
  );

  testWidgets(
    'C1/m4: the replacement caller refuses to replace a popped or covered route',
    (t) async {
      final ctx = await _pumpHost(t);
      Route<dynamic>? childRoute;
      showKSheet<void>(
        ctx,
        builder: (c) => SizedBox(
          height: 300,
          child: TextButton(
            onPressed: () => showKSheet<void>(
              c,
              stacked: true,
              builder: (c1) {
                childRoute = ModalRoute.of(c1);
                return const SizedBox(height: 180, child: Text('child'));
              },
            ),
            child: const Text('parent'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('parent'));
      await t.pumpAndSettle();
      expect(childRoute, isNotNull);

      // Push cover over child, then attempt to replace childRoute: must be ignored.
      final nav = Navigator.of(ctx, rootNavigator: true);
      nav.push(
        RawDialogRoute<void>(
          pageBuilder: (_, _, _) => const Dialog(child: Text('cover')),
        ),
      );
      await t.pumpAndSettle();

      await _replaceCurrent(
        ctx,
        childRoute,
        (_) => const SizedBox(height: 180, child: Text('wrong')),
      );
      await t.pumpAndSettle();
      expect(find.text('cover'), findsOneWidget);
      expect(find.text('wrong'), findsNothing);

      // Pop cover, then pop childRoute and attempt to replace childRoute: parent stays.
      nav.pop();
      await t.pumpAndSettle();
      nav.pop();
      await _replaceCurrent(
        ctx,
        childRoute,
        (_) => const SizedBox(height: 180, child: Text('wrong')),
      );
      await t.pumpAndSettle();
      expect(find.text('parent'), findsOneWidget);
      expect(find.text('wrong'), findsNothing);
    },
  );

  testWidgets(
    'KMenuSubSheetRoute pushes own grip, recedes KMenuRoute, and fires onPopped',
    (t) async {
      final ctx = await _pumpHost(t);
      var popped = 0;
      Navigator.of(ctx, rootNavigator: true).push(
        KMenuRoute(
          ctx,
          SizedBox(
            height: 360,
            child: Builder(
              builder: (c) => TextButton(
                onPressed: () => Navigator.of(c, rootNavigator: true).push(
                  KMenuSubSheetRoute(
                    c,
                    onPopped: () => popped++,
                    builder: (_) => const SizedBox(
                      height: 160,
                      child: Center(child: Text('sub')),
                    ),
                  ),
                ),
                child: const Text('open sub'),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      await t.tap(find.text('open sub'));
      await t.pumpAndSettle();

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsNWidgets(2));
      expect(
        find.descendant(of: sheets.last, matching: find.byType(KSheetGrip)),
        findsOneWidget,
      );
      final parentRect = t.getRect(sheets.first);
      final childRect = t.getRect(sheets.last);
      expect(parentRect.width, closeTo(400 * KModal.sheetRecedeScale, 0.5));
      expect(
        parentRect.top,
        closeTo(childRect.top - KModal.sheetPeekHeight, 1.0),
      );

      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(popped, 1);
      expect(sheets, findsOneWidget);
    },
  );

  testWidgets(
    'I1: receding and restoring a sheet preserves unkeyed content State',
    (t) async {
      final ctx = await _pumpHost(t);
      final states = <State>[];
      showKSheet<void>(
        ctx,
        builder: (c) => _StateProbe(
          onInit: states.add,
          child: SizedBox(
            height: 360,
            child: Center(
              child: TextButton(
                onPressed: () => showKSheet<void>(
                  c,
                  stacked: true,
                  builder: (_) => const SizedBox(
                    height: 180,
                    child: Center(child: Text('child')),
                  ),
                ),
                child: const Text('open child'),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(states, hasLength(1));
      final initialState = states.single;

      await t.tap(find.text('open child'));
      await t.pumpAndSettle();
      expect(states, hasLength(1));
      expect(
        identical(t.state(find.byType(_StateProbe)), initialState),
        isTrue,
      );

      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(states, hasLength(1));
      expect(
        identical(t.state(find.byType(_StateProbe)), initialState),
        isTrue,
      );
    },
  );

  testWidgets(
    'I2: showKSheet, KMenuRoute, and KMenuSubSheetRoute expose bottom-sheet barrierOnTapHint',
    (t) async {
      final handle = t.ensureSemantics();
      try {
        final ctx = await _pumpHost(t);
        final localizations = MaterialLocalizations.of(ctx);
        final expectedHint = localizations.scrimOnTapHint(
          localizations.bottomSheetLabel,
        );

        Finder lastBarrierSemantics() => find
            .descendant(
              of: find.byType(ModalBarrier).last,
              matching: find.byType(Semantics),
            )
            .first;

        // 1. showKSheet (kShowBottomSheet)
        showKSheet<void>(
          ctx,
          builder: (_) => const SizedBox(height: 160, child: Text('sheet')),
        );
        await t.pumpAndSettle();
        expect(
          t.getSemantics(lastBarrierSemantics()),
          isSemantics(onTapHint: expectedHint),
        );

        await t.binding.handlePopRoute();
        await t.pumpAndSettle();

        // 2. KMenuRoute + KMenuSubSheetRoute
        Navigator.of(ctx, rootNavigator: true).push(
          KMenuRoute(
            ctx,
            SizedBox(
              height: 240,
              child: Builder(
                builder: (c) => TextButton(
                  onPressed: () => Navigator.of(c, rootNavigator: true).push(
                    KMenuSubSheetRoute(
                      c,
                      builder: (_) =>
                          const SizedBox(height: 140, child: Text('sub')),
                    ),
                  ),
                  child: const Text('open sub'),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(
          t.getSemantics(lastBarrierSemantics()),
          isSemantics(onTapHint: expectedHint),
        );

        await t.tap(find.text('open sub'));
        await t.pumpAndSettle();
        expect(
          t.getSemantics(lastBarrierSemantics()),
          isSemantics(onTapHint: expectedHint),
        );
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'm8: KStackedSheetRoute.buildPage does not rebuild on unrelated MediaQuery changes',
    (t) async {
      useWindow(t, const Size(400, 800));
      final boldText = ValueNotifier<bool>(false);
      addTearDown(boldText.dispose);
      late BuildContext rootContext;
      await t.pumpWidget(
        MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          builder: (context, app) => ValueListenableBuilder<bool>(
            valueListenable: boldText,
            builder: (context, bold, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(boldText: bold),
              child: child!,
            ),
            child: app,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                rootContext = context;
                return const Text('home');
              },
            ),
          ),
        ),
      );

      var pageBuilds = 0;
      Navigator.of(rootContext, rootNavigator: true).push(
        _CountingStackedRoute(
          scheme: Theme.of(rootContext).colorScheme,
          onBuildPage: () => pageBuilds++,
          builder: (_) => const SizedBox(height: 160, child: Text('child')),
        ),
      );
      await t.pumpAndSettle();
      final buildsBefore = pageBuilds;

      boldText.value = true;
      await t.pump();
      expect(pageBuilds, buildsBefore);
    },
  );

  testWidgets(
    'm9: semantics rect tracks receding transform when paint transform updates',
    (t) async {
      final handle = t.ensureSemantics();
      try {
        final ctx = await _pumpHost(t);
        showKSheet<void>(
          ctx,
          builder: (c) => SizedBox(
            height: 360,
            child: Align(
              alignment: Alignment.topCenter,
              child: TextButton(
                onPressed: () => Navigator.of(c, rootNavigator: true).push(
                  _NonBlockingStackedRoute(
                    scheme: Theme.of(c).colorScheme,
                    builder: (_) =>
                        const SizedBox(height: 160, child: Text('child')),
                  ),
                ),
                child: const Text('parent row'),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();

        final semBefore = _globalSemanticsRect(
          t.getSemantics(find.text('parent row')),
        );

        await t.tap(find.text('parent row'));
        await t.pumpAndSettle();

        // Pop the non-blocking child so parent semantics is active during the
        // reverse animation while the receding transform animates back to rest.
        Navigator.of(ctx, rootNavigator: true).pop();
        await t.pump();
        await t.pump(const Duration(milliseconds: 20));
        final semMid1 = _globalSemanticsRect(
          t.getSemantics(find.text('parent row')),
        );
        final visualMid1 = t.getRect(find.text('parent row'));

        await t.pump(const Duration(milliseconds: 100));
        final semMid2 = _globalSemanticsRect(
          t.getSemantics(find.text('parent row')),
        );
        final visualMid2 = t.getRect(find.text('parent row'));

        expect((visualMid2.top - visualMid1.top).abs(), greaterThan(5.0));
        expect(
          semMid2.top - semMid1.top,
          closeTo(visualMid2.top - visualMid1.top, 2.0),
        );

        await t.pumpAndSettle();
        final semAfter = _globalSemanticsRect(
          t.getSemantics(find.text('parent row')),
        );
        expect(semAfter.top, closeTo(semBefore.top, 1.0));
        expect(semAfter.width, closeTo(semBefore.width, 1.0));
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'm4: KStackedSheetRoute pushReplacement glides parent top smoothly and keeps recedeProgress >= base',
    (t) async {
      final ctx = await _pumpHost(t);
      final scheme = Theme.of(ctx).colorScheme;
      final nav = Navigator.of(ctx, rootNavigator: true);

      final parentRoute = KStackedSheetRoute<void>(
        scheme: scheme,
        stacked: false,
        builder: (_) => const SizedBox(height: 300, child: Text('parent')),
      );
      nav.push(parentRoute);
      await t.pumpAndSettle();

      // Push a short child and interrupt mid-entry with a taller replacement.
      nav.push(
        KStackedSheetRoute<void>(
          scheme: scheme,
          stacked: true,
          builder: (_) => const SizedBox(height: 180, child: Text('child A')),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));

      final baseRecede = parentRoute.recedeProgress;
      expect(baseRecede, greaterThan(0.1));
      expect(baseRecede, lessThan(0.95));
      final topAtStart = t.getRect(find.byType(BottomSheet).first).top;

      nav.pushReplacement(
        KStackedSheetRoute<void>(
          scheme: scheme,
          stacked: true,
          isReplacement: true,
          builder: (_) => const SizedBox(height: 420, child: Text('child B')),
        ),
      );
      await t.pump(Duration.zero);
      expect(
        parentRoute.recedeProgress,
        greaterThanOrEqualTo(baseRecede - 1e-6),
      );
      expect(parentRoute.recedeOpacity, 1.0);

      await t.pump(const Duration(milliseconds: 100));
      final midRecede = parentRoute.recedeProgress;
      final midTop = t.getRect(find.byType(BottomSheet).first).top;
      expect(midRecede, greaterThan(baseRecede));
      expect(midRecede, lessThan(1.0));
      expect(parentRoute.recedeOpacity, 1.0);

      await t.pumpAndSettle();
      final settledTop = t.getRect(find.byType(BottomSheet).first).top;
      final childBTop = t.getRect(find.byType(BottomSheet).last).top;
      expect(parentRoute.recedeProgress, 1.0);
      expect(settledTop, closeTo(childBTop - KModal.sheetPeekHeight, 1.0));
      expect(midTop, lessThan(topAtStart - 10));
      expect(midTop, greaterThan(settledTop + 10));
    },
  );

  testWidgets(
    'm4: KStackedSheetRoute interrupted pushReplacement via second replacement and pop preserves parent geometry',
    (t) async {
      final ctx = await _pumpHost(t);
      final scheme = Theme.of(ctx).colorScheme;
      final nav = Navigator.of(ctx, rootNavigator: true);

      final parentRoute = KStackedSheetRoute<void>(
        scheme: scheme,
        stacked: false,
        builder: (_) => const SizedBox(height: 300, child: Text('parent')),
      );
      nav.push(parentRoute);
      await t.pumpAndSettle();
      final restingRect = t.getRect(find.byType(BottomSheet).first);

      nav.push(
        KStackedSheetRoute<void>(
          scheme: scheme,
          stacked: true,
          builder: (_) => const SizedBox(height: 180, child: Text('short A')),
        ),
      );
      await t.pumpAndSettle();
      final shortParentTop = t.getRect(find.byType(BottomSheet).first).top;

      // Replace short A with tall B, interrupt at 120 ms with short C.
      nav.pushReplacement(
        KStackedSheetRoute<void>(
          scheme: scheme,
          stacked: true,
          isReplacement: true,
          builder: (_) => const SizedBox(height: 480, child: Text('tall B')),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 120));
      final beforeSecond = t.getRect(find.byType(BottomSheet).first);
      expect(beforeSecond.top, lessThan(shortParentTop - 20));

      nav.pushReplacement(
        KStackedSheetRoute<void>(
          scheme: scheme,
          stacked: true,
          isReplacement: true,
          builder: (_) => const SizedBox(height: 180, child: Text('short C')),
        ),
      );
      await t.pump(Duration.zero);
      final handoffSecond = t.getRect(find.byType(BottomSheet).first);
      expect(handoffSecond.top, closeTo(beforeSecond.top, 1.0));
      expect(handoffSecond.width, closeTo(beforeSecond.width, 0.5));

      var prevTop = handoffSecond.top;
      for (var i = 0; i < 15; i++) {
        await t.pump(const Duration(milliseconds: 20));
        final rect = t.getRect(find.byType(BottomSheet).first);
        expect(rect.top, greaterThanOrEqualTo(prevTop - 1.0));
        expect(rect.width, closeTo(beforeSecond.width, 0.5));
        prevTop = rect.top;
      }
      await t.pumpAndSettle();
      expect(
        t.getRect(find.byType(BottomSheet).first).top,
        closeTo(shortParentTop, 1.0),
      );

      // Replace short C with tall D, interrupt at 120 ms with pop.
      nav.pushReplacement(
        KStackedSheetRoute<void>(
          scheme: scheme,
          stacked: true,
          isReplacement: true,
          builder: (_) => const SizedBox(height: 480, child: Text('tall D')),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 120));
      final beforePop = t.getRect(find.byType(BottomSheet).first);

      nav.pop();
      await t.pump(Duration.zero);
      final handoffPop = t.getRect(find.byType(BottomSheet).first);
      expect(handoffPop.top, closeTo(beforePop.top, 1.0));
      expect(handoffPop.width, closeTo(beforePop.width, 0.5));

      var prevPopTop = handoffPop.top;
      var prevPopWidth = handoffPop.width;
      var sawMidWidth = false;
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 15));
        final rect = t.getRect(find.byType(BottomSheet).first);
        expect(rect.top, greaterThanOrEqualTo(prevPopTop - 1.0));
        expect(rect.width, greaterThanOrEqualTo(prevPopWidth - 0.5));
        if (rect.width > beforePop.width + 2 &&
            rect.width < restingRect.width - 2) {
          sawMidWidth = true;
        }
        prevPopTop = rect.top;
        prevPopWidth = rect.width;
      }
      await t.pumpAndSettle();
      expect(sawMidWidth, isTrue);
      expect(
        t.getRect(find.byType(BottomSheet).first).top,
        closeTo(restingRect.top, 1.0),
      );
      expect(
        t.getRect(find.byType(BottomSheet).first).width,
        closeTo(restingRect.width, 0.5),
      );
    },
  );

  testWidgets(
    'P2 mobile: confirmAction / showKDialog over an open sheet recedes the sheet with 1 dim barrier and restores on close',
    (t) async {
      final ctx = await _pumpHost(t);
      showKSheet<void>(
        ctx,
        builder: (sheetCtx) => SizedBox(
          height: 300,
          child: Center(
            child: TextButton(
              onPressed: () {
                confirmAction(
                  sheetCtx,
                  title: 'Confirm over sheet?',
                  confirmLabel: 'OK',
                );
              },
              child: const Text('Ask'),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      expect(sheet, findsOneWidget);
      final restingRect = t.getRect(sheet);

      await t.tap(find.text('Ask'));
      await t.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Confirm over sheet?'), findsOneWidget);
      expect(sheet, findsOneWidget);
      final dimBarriers = t
          .widgetList<ModalBarrier>(find.byType(ModalBarrier))
          .where((b) => (b.color?.a ?? 0) > 0.01)
          .toList();
      expect(dimBarriers, hasLength(1));
      expect(dimBarriers.single.color!.a, closeTo(KModalScrim.light, 0.01));
      expect(
        t.getRect(sheet).width,
        closeTo(restingRect.width * KModal.sheetRecedeScale, 0.5),
      );

      // Closing the centred dialog restores the sheet underneath.
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(t.getRect(sheet).width, closeTo(restingRect.width, 0.5));
    },
  );

  testWidgets(
    'P2 mobile: standalone showKDialog not over a sheet keeps its own dim scrim (0.45)',
    (t) async {
      final ctx = await _pumpHost(t);
      showKDialog<void>(
        ctx,
        builder: (_) => const AlertDialog(title: Text('Standalone dialog')),
      );
      await t.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      final dimBarriers = t
          .widgetList<ModalBarrier>(find.byType(ModalBarrier))
          .where((b) => (b.color?.a ?? 0) > 0.01)
          .toList();
      expect(dimBarriers, hasLength(1));
      expect(dimBarriers.single.color!.a, closeTo(KModalScrim.dim, 0.01));
    },
  );
}

class _NonBlockingStackedRoute extends KStackedSheetRoute<void> {
  _NonBlockingStackedRoute({required super.scheme, required super.builder})
    : super(stacked: true);

  @override
  Widget buildModalBarrier() => const SizedBox.shrink();
}

Rect _globalSemanticsRect(SemanticsNode node) {
  var rect = node.rect;
  SemanticsNode? cur = node;
  while (cur != null) {
    final transform = cur.transform;
    if (transform != null) {
      rect = MatrixUtils.transformRect(transform, rect);
    }
    cur = cur.parent;
  }
  return rect;
}

class _CountingStackedRoute extends KStackedSheetRoute<void> {
  _CountingStackedRoute({
    required super.scheme,
    required this.onBuildPage,
    required super.builder,
  }) : super(stacked: true);

  final VoidCallback onBuildPage;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    onBuildPage();
    return super.buildPage(context, animation, secondaryAnimation);
  }
}

class _StateProbe extends StatefulWidget {
  const _StateProbe({required this.onInit, required this.child});

  final ValueChanged<State> onInit;
  final Widget child;

  @override
  State<_StateProbe> createState() => _StateProbeState();
}

class _StateProbeState extends State<_StateProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit(this);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
