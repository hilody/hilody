import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/info/k_overlay_page_frames.dart';
import 'package:hilody_ui/src/widgets/k_dialog_stack.dart';
import 'package:hilody_ui/src/widgets/k_sheet_stack.dart';
import 'package:material_ui/material_ui.dart';

const _midWidth = Size(800, 900);

Future<BuildContext> _pumpMidHost(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _midWidth;
  addTearDown(tester.view.reset);

  late BuildContext hostContext;
  await tester.pumpWidget(
    MaterialApp(
      theme: buildHilodyTheme(brightness: Brightness.light),
      home: Scaffold(
        body: Builder(
          builder: (context) {
            hostContext = context;
            return const Center(child: Text('Host'));
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(FormFactor.of(hostContext), FormFactor.mobile);
  return hostContext;
}

/// Counts visible dark scrims across both [ModalBarrier] routes and
/// [KOverlayBoxFrame]'s scrim [ColoredBox].
int _darkScrimCount(WidgetTester tester, {double threshold = .01}) {
  final barriers = tester
      .widgetList<ModalBarrier>(find.byType(ModalBarrier))
      .where((b) => (b.color?.a ?? 0) > threshold)
      .length;
  final overlayScrims = tester
      .widgetList<ColoredBox>(
        find.descendant(
          of: find.byType(KOverlayBoxFrame),
          matching: find.byType(ColoredBox),
        ),
      )
      .where((b) => b.color.a > threshold)
      .length;
  return barriers + overlayScrims;
}

double _overlayBoxScale(WidgetTester tester) {
  final transform = tester.widget<Transform>(
    find
        .descendant(
          of: find.byType(KOverlayBoxFrame),
          matching: find.byType(Transform),
        )
        .first,
  );
  expect(
    transform.transform.storage[0],
    closeTo(transform.transform.storage[5], 0.0001),
  );
  return transform.transform.storage[0];
}

Future<void> _openMenu(
  WidgetTester t,
  BuildContext ctx, {
  bool info = true,
}) async {
  if (info) {
    unawaited(
      showKOverlayPage<void>(
        ctx,
        title: 'Info',
        builder: (_) => const Text('Body'),
      ),
    );
    await t.pumpAndSettle();
  }
  unawaited(
    showKLayeredMenu(
      ctx,
      root: KMenuPage(
        header: const Text('Song'),
        groups: [
          [KMenuRow(title: 'Playlist', onTap: () {})],
        ],
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _openMenuStack(WidgetTester t, BuildContext ctx) async {
  await _openMenu(t, ctx);
  unawaited(
    showKSheet<void>(
      ctx,
      stacked: true,
      builder: (_) => const SizedBox(height: 300),
    ),
  );
  await t.pumpAndSettle();
  expect(_darkScrimCount(t), 1);
  unawaited(
    showKDialog<void>(
      ctx,
      builder: (_) => const AlertDialog(title: Text('New')),
    ),
  );
}

void main() {
  const narrow = Size(599, 900);
  const tick = Duration(milliseconds: 16);

  /// Alpha of every scrim as painted: its colour times the opacity above it
  /// (a removed box stays in the tree, faded to 0, until the menu is gone).
  List<double> painted(WidgetTester t) {
    final alphas = <double>[];
    void add(Element element, Color? color) {
      var alpha = color?.a ?? 0;
      element.visitAncestorElements((ancestor) {
        final widget = ancestor.widget;
        if (widget is FadeTransition) alpha *= widget.opacity.value;
        if (widget is Opacity) alpha *= widget.opacity;
        return true;
      });
      if (alpha > .01) alphas.add(alpha);
    }

    for (final element in find.byType(ModalBarrier).evaluate()) {
      add(element, (element.widget as ModalBarrier).color);
    }
    final boxes = find.descendant(
      of: find.byType(KOverlayBoxFrame),
      matching: find.byType(ColoredBox),
    );
    for (final element in boxes.evaluate()) {
      add(element, (element.widget as ColoredBox).color);
    }
    return alphas;
  }

  // Song info, its menu, Go to album: the menu closes, then the page under it
  // is removed at once.
  for (final (name, size) in [
    ('sheet', _midWidth),
    ('desktop card', const Size(1400, 900)),
  ]) {
    testWidgets('the menu ($name) fades the scrim out when the box under it '
        'is removed', (t) async {
      final ctx = await _pumpMidHost(t);
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      late Route<void> info;
      unawaited(
        showKOverlayPage<void>(
          ctx,
          title: 'Info',
          builder: (_) => const Text('Body'),
          onRoute: (route) => info = route,
        ),
      );
      await t.pumpAndSettle();
      await _openMenu(t, ctx, info: false);
      expect(_darkScrimCount(t), 1);
      final navigator = Navigator.of(ctx)..pop();
      navigator.removeRoute(info);
      await t.pump();
      var last = painted(t).single;
      expect(last, greaterThan(.25));
      var frames = 0;
      while (find.text('Playlist').evaluate().isNotEmpty) {
        await t.pump(tick);
        final alphas = painted(t);
        expect(alphas.length, lessThanOrEqualTo(1), reason: 'frame $frames');
        final now = alphas.fold<double>(0, math.max);
        expect(now, lessThanOrEqualTo(last));
        expect(last - now, lessThan(.12), reason: 'frame $frames');
        last = now;
        frames++;
      }
      expect(frames, greaterThan(5));
    });
  }

  testWidgets('a box over a dialog removed under a closing menu: the dialog '
      'alone keeps the scrim', (t) async {
    for (final size in [_midWidth, const Size(1400, 900)]) {
      final ctx = await _pumpMidHost(t);
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      unawaited(
        showKDialog<void>(
          ctx,
          builder: (_) => const AlertDialog(title: Text('Under')),
        ),
      );
      await t.pumpAndSettle();
      late Route<void> info;
      unawaited(
        showKOverlayPage<void>(
          ctx,
          title: 'Info',
          builder: (_) => const Text('Body'),
          onRoute: (route) => info = route,
        ),
      );
      await t.pumpAndSettle();
      await _openMenu(t, ctx, info: false);
      expect(painted(t), hasLength(1));
      final navigator = Navigator.of(ctx)..pop();
      navigator.removeRoute(info);
      for (var i = 0; i < 20; i++) {
        await t.pump(tick);
        expect(painted(t), hasLength(1), reason: '$size frame $i');
      }
      await t.pumpAndSettle();
      navigator.pop();
      await t.pumpAndSettle();
    }
  });

  testWidgets('menu and box popped together: the box alone fades the scrim', (
    t,
  ) async {
    final ctx = await _pumpMidHost(t);
    await _openMenu(t, ctx);
    Navigator.of(ctx)
      ..pop()
      ..pop();
    await t.pump();
    var last = painted(t).single;
    for (var i = 0; i < 20; i++) {
      await t.pump(tick);
      final alphas = painted(t);
      expect(alphas.length, lessThanOrEqualTo(1), reason: 'frame $i');
      final now = alphas.fold<double>(0, math.max);
      expect(now, lessThanOrEqualTo(last + .001), reason: 'frame $i');
      last = now;
    }
    expect(last, 0);
  });

  testWidgets('a sheet over a dialog card opened at desktop width and then '
      'narrowed adds no second scrim', (t) async {
    final ctx = await _pumpMidHost(t);
    t.view.physicalSize = const Size(1400, 900);
    await t.pumpAndSettle();
    unawaited(
      showKDialog<void>(
        ctx,
        builder: (_) => const AlertDialog(title: Text('Edit')),
      ),
    );
    await t.pumpAndSettle();
    t.view.physicalSize = _midWidth;
    await t.pumpAndSettle();
    unawaited(
      showKSheet<void>(ctx, builder: (_) => const SizedBox(height: 300)),
    );
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(_darkScrimCount(t), 1);
  });

  testWidgets('F6-2 maximizing while the menu exits keeps one scrim', (
    t,
  ) async {
    final ctx = await _pumpMidHost(t);
    t.view.physicalSize = narrow;
    await t.pumpAndSettle();
    await _openMenu(t, ctx);
    Navigator.of(ctx).pop();
    await t.pump();
    await t.pump(tick);
    t.view.physicalSize = const Size(1280, 900);
    for (var i = 0; i < 15; i++) {
      await t.pump(tick);
      expect(_darkScrimCount(t, threshold: 0), 1, reason: 'exit frame $i');
    }
  });

  for (final (from, to) in [(narrow, _midWidth), (_midWidth, narrow)]) {
    testWidgets('F5-1 resizing ${from.width} to ${to.width} during menu exit', (
      t,
    ) async {
      final ctx = await _pumpMidHost(t);
      t.view.physicalSize = from;
      await t.pumpAndSettle();
      await _openMenuStack(t, ctx);
      await t.pumpAndSettle();
      final menu = ModalRoute.of(t.element(find.text("Song")))!;
      Navigator.of(ctx)
        ..pop()
        ..pop()
        ..pop();
      await t.pump();
      await t.pump(tick);
      expect(_darkScrimCount(t), 1);
      t.view.physicalSize = to;
      for (var i = 0; i < 15; i++) {
        await t.pump(tick);
        // The final 16 ms sample can be below .01 while still fading.
        final closing = (menu.animation?.value ?? 0) > 0;
        if (i == 0) expect(closing, isTrue);
        expect(
          _darkScrimCount(t, threshold: 0),
          closing || to == _midWidth ? 1 : 0,
          reason: 'exit frame $i',
        );
      }
      expect(find.byType(BottomSheet), findsNothing);
    });
  }

  const desktop = Size(1280, 900);
  for (final (from, to) in [(desktop, _midWidth), (_midWidth, desktop)]) {
    for (final info in [false, true]) {
      testWidgets(
        'F5-2 picker at ${from.width} with info $info shares the scrim across desktop resize',
        (t) async {
          final ctx = await _pumpMidHost(t);
          t.view.physicalSize = from;
          await t.pumpAndSettle();
          await _openMenu(t, ctx, info: info);
          unawaited(
            showMultiSelectionPicker<int>(
              ctx,
              stacked: true,
              title: const Text('Pick'),
              options: const [],
              cancelLabel: 'Cancel',
              confirmLabel: (_) => 'OK',
              leadingAction: MultiSelectionAction<int>(
                title: const Text('Create'),
                onPressed: (context) async {
                  await showKDialog<void>(
                    context,
                    builder: (_) => const AlertDialog(title: Text('New')),
                  );
                  return null;
                },
              ),
            ),
          );
          await t.pumpAndSettle();
          await t.tap(find.text('Create'));
          await t.pumpAndSettle();
          expect(find.text('New'), findsOneWidget);
          expect(_darkScrimCount(t), 1);
          for (final size in [to, from]) {
            t.view.physicalSize = size;
            for (var i = 0; i < 15; i++) {
              await t.pump(tick);
              expect(_darkScrimCount(t), 1, reason: 'frame $i at $size');
            }
            if (from == desktop) {
              // Without the recede the two cards blend into one.
              expect(
                KDialogRecedeScope.progressOf(t.element(find.text('Pick'))),
                1,
                reason: 'picker stays receded at $size',
              );
            }
            expect(find.text('New'), findsOneWidget);
          }
        },
      );
    }
  }

  testWidgets('F6-3 a stacked sheet straight over a box keeps one scrim', (
    t,
  ) async {
    final ctx = await _pumpMidHost(t);
    unawaited(
      showKOverlayPage<void>(
        ctx,
        title: 'Info',
        builder: (_) => const Text('Body'),
      ),
    );
    await t.pumpAndSettle();
    unawaited(
      showKSheet<void>(
        ctx,
        stacked: true,
        builder: (_) => const SizedBox(height: 300),
      ),
    );
    await t.pumpAndSettle();
    unawaited(
      showKDialog<void>(
        ctx,
        builder: (_) => const AlertDialog(title: Text('New')),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await t.pump(tick);
      expect(_darkScrimCount(t), 1, reason: 'frame $i');
    }
    expect(find.text('New'), findsOneWidget);
  });

  testWidgets('F5-3 standalone stacked sheet lends one scrim to dialog', (
    t,
  ) async {
    final ctx = await _pumpMidHost(t);
    unawaited(
      showKSheet<void>(
        ctx,
        stacked: true,
        builder: (_) => const SizedBox(height: 300),
      ),
    );
    await t.pumpAndSettle();
    unawaited(
      showKDialog<void>(
        ctx,
        builder: (_) => const AlertDialog(title: Text('New')),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('New'), findsOneWidget);
    expect(_darkScrimCount(t), 1);
  });

  testWidgets('F6-4 one scrim while a sheet leaves under a dialog', (t) async {
    final ctx = await _pumpMidHost(t);
    final controller = AnimationController(
      vsync: t,
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 240),
    );
    final route = KStackedSheetRoute<void>(
      scheme: Theme.of(ctx).colorScheme,
      transitionAnimationController: controller,
      builder: (_) => const SizedBox(height: 300),
    );
    Navigator.of(ctx).push(route);
    await t.pumpAndSettle();
    unawaited(
      showKDialog<void>(
        ctx,
        builder: (_) => const AlertDialog(title: Text('New')),
      ),
    );
    await t.pumpAndSettle();
    expect(_darkScrimCount(t), 1);
    route.transitionAnimationController!.reverse();
    for (var i = 0; i < 10; i++) {
      await t.pump(tick);
      expect(_darkScrimCount(t), 1, reason: 'frame $i');
    }
    controller.stop();
    controller.dispose();
  });

  testWidgets('F4-1 box, menu, picker, dialog share one scrim across resize', (
    t,
  ) async {
    final ctx = await _pumpMidHost(t);
    await _openMenuStack(t, ctx);
    Future<void> frames() async {
      for (var i = 0; i < 15; i++) {
        await t.pump(const Duration(milliseconds: 16));
        expect(
          _darkScrimCount(t),
          1,
          reason: 'frame $i at ${t.view.physicalSize}',
        );
      }
    }

    await frames();
    t.view.physicalSize = const Size(599, 900);
    await frames();
    t.view.physicalSize = _midWidth;
    await frames();
    Navigator.of(ctx).pop();
    await frames();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('F3-4 Song Info becomes a box above a receded menu on resize', (
    tester,
  ) async {
    final host = await _pumpMidHost(tester);
    tester.view.physicalSize = const Size(599, 900);
    await tester.pumpAndSettle();
    unawaited(
      showKLayeredMenu(
        host,
        root: KMenuPage(
          header: const Text('Song Header'),
          onHeaderTap: (_) {
            unawaited(
              showKOverlayPage<void>(
                host,
                title: 'Song Info',
                builder: (_) => const Text('Info Body'),
              ),
            );
          },
          groups: [
            [KMenuRow(title: 'Play', onTap: () {})],
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Song Header'));
    await tester.pumpAndSettle();
    expect(find.byType(KOverlayBoxFrame), findsNothing);
    expect(find.text('Info Body'), findsOneWidget);
    tester.view.physicalSize = _midWidth;
    await tester.pumpAndSettle();
    expect(find.byType(KOverlayBoxFrame), findsOneWidget);
    expect(_darkScrimCount(tester), 1);
    expect(tester.getRect(find.byType(BottomSheet)).width, closeTo(720, .5));
  });

  testWidgets(
    '800 dp: menu sheet -> overlay box (Song Info) keeps 1 dark barrier and recedes parent sheet',
    (tester) async {
      final host = await _pumpMidHost(tester);
      unawaited(
        showKLayeredMenu(
          host,
          root: KMenuPage(
            header: const Text('Song Header'),
            onHeaderTap: (_) {
              unawaited(
                showKOverlayPage<void>(
                  host,
                  title: 'Song Info',
                  builder: (_) => const Center(child: Text('Info Body')),
                ),
              );
            },
            groups: [
              [KMenuRow(title: 'Play', onTap: () {})],
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);
      final menuWidthBefore = tester.getRect(sheets.first).width;
      expect(_darkScrimCount(tester), 1);

      await tester.tap(find.text('Song Header'));
      await tester.pumpAndSettle();

      expect(find.byType(KOverlayBoxFrame), findsOneWidget);
      expect(_darkScrimCount(tester), 1);
      expect(
        tester.getRect(sheets.first).width,
        closeTo(menuWidthBefore * KModal.sheetRecedeScale, 0.5),
      );

      // Closing overlay box restores parent menu sheet.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(KOverlayBoxFrame), findsNothing);
      expect(_darkScrimCount(tester), 1);
      expect(tester.getRect(sheets.first).width, closeTo(menuWidthBefore, 0.5));
    },
  );

  testWidgets(
    '800 dp: overlay box (Song Info) -> menu sheet keeps 1 dark barrier and recedes parent box',
    (tester) async {
      final host = await _pumpMidHost(tester);
      unawaited(
        showKOverlayPage<void>(
          host,
          title: 'Song Info',
          actions: [
            KIconButton(
              icon: KIcons.moreVert,
              tooltip: 'More',
              onPressed: () {
                unawaited(
                  showKLayeredMenu(
                    host,
                    root: KMenuPage(
                      header: const Text('Menu From Info'),
                      groups: [
                        [KMenuRow(title: 'Play', onTap: () {})],
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
          builder: (_) => const Center(child: Text('Info Body')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(KOverlayBoxFrame), findsOneWidget);
      expect(_darkScrimCount(tester), 1);
      expect(_overlayBoxScale(tester), closeTo(1.0, 0.005));

      await tester.tap(find.byIcon(KIcons.moreVert));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsOneWidget);
      expect(_darkScrimCount(tester), 1);
      expect(
        _overlayBoxScale(tester),
        closeTo(KModal.dialogRecedeScale, 0.005),
      );

      // Closing menu restores parent overlay box.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(_darkScrimCount(tester), 1);
      expect(_overlayBoxScale(tester), closeTo(1.0, 0.005));
    },
  );

  testWidgets(
    '800 dp: overlay box (Song Info) -> centered dialog (Unfavorite) keeps 1 dark barrier and recedes parent box',
    (tester) async {
      final host = await _pumpMidHost(tester);
      unawaited(
        showKOverlayPage<void>(
          host,
          title: 'Song Info',
          actions: [
            KIconButton(
              icon: KIcons.heartFilled,
              tooltip: 'Unfavorite',
              onPressed: () {
                unawaited(
                  showKDialog<void>(
                    host,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Remove from Favorites?'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
          builder: (_) => const Center(child: Text('Info Body')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(KOverlayBoxFrame), findsOneWidget);
      expect(_darkScrimCount(tester), 1);
      expect(_overlayBoxScale(tester), closeTo(1.0, 0.005));

      await tester.tap(find.byIcon(KIcons.heartFilled));
      await tester.pumpAndSettle();

      expect(find.text('Remove from Favorites?'), findsOneWidget);
      expect(_darkScrimCount(tester), 1);
      expect(
        _overlayBoxScale(tester),
        closeTo(KModal.dialogRecedeScale, 0.005),
      );

      // Closing dialog restores parent overlay box.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Remove from Favorites?'), findsNothing);
      expect(_darkScrimCount(tester), 1);
      expect(_overlayBoxScale(tester), closeTo(1.0, 0.005));
    },
  );

  testWidgets(
    '400 dp (< 600): full-screen overlay page -> menu sheet or dialog keeps its own dark barrier',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);

      late BuildContext host;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                host = context;
                return const Center(child: Text('Host'));
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      unawaited(
        showKOverlayPage<void>(
          host,
          title: 'Song Info',
          actions: [
            KIconButton(
              icon: KIcons.moreVert,
              tooltip: 'More',
              onPressed: () {
                unawaited(
                  showKLayeredMenu(
                    host,
                    root: KMenuPage(
                      header: const Text('Menu From Page'),
                      groups: [
                        [KMenuRow(title: 'Play', onTap: () {})],
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
          builder: (_) => const Center(child: Text('Info Body')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(KOverlayBoxFrame), findsNothing);
      expect(_darkScrimCount(tester), 0);

      await tester.tap(find.byIcon(KIcons.moreVert));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(_darkScrimCount(tester), 1);
    },
  );
}
