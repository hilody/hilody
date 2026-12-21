import 'dart:ui' show SemanticsAction;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';

/// Body that remembers a counter (state to keep across a resize), says what
/// it is drawn as and opens the next layer.
class _Body extends StatefulWidget {
  const _Body(this.depth);

  final int depth;

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    final kind = KOverlayPageScope.maybeKindOf(context);
    return ListView(
      children: [
        Text('kind ${kind?.name}'),
        TextButton(
          onPressed: () => setState(() => _count++),
          child: Text('count $_count'),
        ),
        if (widget.depth < 3)
          TextButton(
            onPressed: () => _open(context, widget.depth + 1),
            child: Text('deeper ${widget.depth}'),
          ),
      ],
    );
  }
}

Future<void> _open(
  BuildContext context,
  int depth, {
  double maxWidth = KLayout.dialogWide,
}) => showKOverlayPage<void>(
  context,
  title: 'Layer $depth',
  builder: (_) => _Body(depth),
  actions: [
    KIconButton(tooltip: 'Eye $depth', icon: KIcons.eye, onPressed: () {}),
  ],
  maxWidth: maxWidth,
  closeTooltip: 'Close',
);

Widget _opener({double maxWidth = 620}) => Builder(
  builder: (context) => Align(
    alignment: Alignment.topLeft,
    child: TextButton(
      onPressed: () => _open(context, 1, maxWidth: maxWidth),
      child: const Text('open'),
    ),
  ),
);

Future<void> _show(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// True when a node of the live semantics tree has [label].
bool _spoken(WidgetTester tester, String label) =>
    find.semantics.byLabel(label).evaluate().isNotEmpty;

Finder _barrier() => find.byWidgetPredicate(
  (w) =>
      w is ColoredBox &&
      w.color ==
          buildHilodyTheme(brightness: Brightness.light).colorScheme.scrim
              .withValues(alpha: KModalScrim.dim),
  description: 'dim barrier',
);

/// Opens a layer whose body has a button that shows a snack bar.
Widget _toastOpener(void Function(Route<void>) onRoute) => Builder(
  builder: (context) => TextButton(
    onPressed: () => showKOverlayPage<void>(
      context,
      title: 'Toast',
      onRoute: onRoute,
      builder: (_) => Builder(
        builder: (inner) => TextButton(
          onPressed: () => showAppSnackBar(inner, 'Hello toast'),
          child: const Text('toast'),
        ),
      ),
    ),
    child: const Text('open'),
  ),
);

void main() {
  for (final (name, size) in [
    ('page', const Size(360, 800)),
    ('box', const Size(1300, 900)),
  ]) {
    testWidgets('a snack bar shown inside the $name is drawn above it', (
      tester,
    ) async {
      useWindow(tester, size);
      Route<void>? route;
      await tester.pumpWidget(host(_toastOpener((r) => route = r)));
      await _show(tester);
      expect(route?.isActive, isTrue); // handed over before the push ends
      await tester.tap(find.text('toast'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final text = find.text('Hello toast');
      final hit = tester.hitTestOnBinding(tester.getCenter(text));
      expect(
        hit.path.any((e) => identical(e.target, tester.renderObject(text))),
        isTrue,
        reason: 'the barrier or the page is drawn over the toast',
      );
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('360 wide: a full-screen page with a down chevron, no barrier', (
    tester,
  ) async {
    useWindow(tester, const Size(360, 800));
    await tester.pumpWidget(host(_opener()));
    await _show(tester);
    expect(find.text('kind page'), findsOneWidget);
    expect(byIconButton('Close'), findsOneWidget);
    expect(byIconButton('Back'), findsNothing);
    expect(_barrier(), findsNothing);
    expect(byIconButton('Eye 1'), findsOneWidget);
    expect(tester.getRect(find.byIcon(KIcons.collapse)).left, 24);
    expect(tester.getSize(find.text('Layer 1')).height, lessThan(56));
  });

  for (final (size, expectedHeight) in [
    (const Size(800, 1280), 1280 * 0.85),
    (const Size(1440, 900), 900 * 0.85),
    (const Size(1280, 700), 700.0 - 48),
  ]) {
    testWidgets('${size.width.toInt()}x${size.height.toInt()}: a 620 box of '
        '$expectedHeight at most, with barrier, close and actions', (
      tester,
    ) async {
      useWindow(tester, size);
      await tester.pumpWidget(host(_opener()));
      await _show(tester);
      expect(find.text('kind box'), findsOneWidget);
      expect(_barrier(), findsOneWidget);
      expect(byIconButton('Close'), findsOneWidget);
      expect(byIconButton('Back'), findsNothing);
      expect(byIconButton('Eye 1'), findsOneWidget);
      final surface = tester.getRect(
        find
            .ancestor(
              of: find.text('kind box'),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(surface.width, 620);
      expect(surface.height, closeTo(expectedHeight, 0.5));
      expect(surface.center.dx, closeTo(size.width / 2, 0.5));
    });
  }

  for (final (size, label) in [
    (const Size(360, 800), 'page'),
    (const Size(1000, 900), 'box'),
  ]) {
    testWidgets('a subtitle sits under the title in the $label', (
      tester,
    ) async {
      useWindow(tester, size);
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKOverlayPage<void>(
                context,
                title: 'Lời bài hát',
                subtitle: 'Tên bài',
                builder: (_) => const SizedBox(),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await _show(tester);
      final title = tester.getTopLeft(find.text('Lời bài hát'));
      final sub = tester.getTopLeft(find.text('Tên bài'));
      expect(sub.dy, greaterThan(title.dy));
      expect(sub.dx, title.dx);
    });
  }

  testWidgets('maxWidth narrows the box (lyrics modal 560)', (tester) async {
    useWindow(tester, const Size(1440, 900));
    await tester.pumpWidget(host(_opener(maxWidth: 560)));
    await _show(tester);
    final surface = tester.getRect(
      find
          .ancestor(of: find.text('kind box'), matching: find.byType(Material))
          .first,
    );
    expect(surface.width, 560);
  });

  testWidgets('crossing 600 while open switches page <-> box and keeps the '
      'body state; Back still closes one layer', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_opener()));
    await _show(tester);
    await tester.tap(find.text('count 0'));
    await tester.pump();
    await tester.tap(find.text('count 1'));
    await tester.pump();
    expect(find.text('kind page'), findsOneWidget);

    tester.view.physicalSize = const Size(900, 800);
    await tester.pumpAndSettle();
    expect(find.text('kind box'), findsOneWidget);
    expect(find.text('count 2'), findsOneWidget);
    expect(_barrier(), findsOneWidget);

    tester.view.physicalSize = const Size(500, 800);
    await tester.pumpAndSettle();
    expect(find.text('kind page'), findsOneWidget);
    expect(find.text('count 2'), findsOneWidget);
    expect(_barrier(), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Layer 1'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  for (final width in [800.0, 1440.0]) {
    group('box at $width', () {
      testWidgets('fades in and out in place and takes taps mid-fade', (
        tester,
      ) async {
        useWindow(tester, Size(width, 900));
        await tester.pumpWidget(host(_opener()));
        await tester.tap(find.text('open'));
        await tester.pump();
        final title = find.text('Layer 1');
        final at = tester.getTopLeft(title);
        final fade = find
            .ancestor(
              of: find.byType(KOverlayPageScope),
              matching: find.byType(FadeTransition),
            )
            .first;
        void checkFade(double progress) {
          expect(tester.getTopLeft(title), at);
          expect(
            tester.widget<FadeTransition>(fade).opacity.value,
            closeTo(KMotion.dialogCurve.transform(progress), 1e-6),
          );
        }

        checkFade(0);
        await tester.pump(KMotion.dialogIn ~/ 2);
        checkFade(.5);
        await tester.tap(find.text('count 0'));
        await tester.pump(KMotion.dialogIn ~/ 2);
        checkFade(1);
        expect(find.text('count 1'), findsOneWidget);

        await tester.tap(byIconButton('Close'));
        await tester.pump();
        await tester.pump(KMotion.dialogIn ~/ 2);
        checkFade(.5);
        await tester.pump(KMotion.dialogIn ~/ 2);
        checkFade(0);
        await tester.pumpAndSettle();
        expect(title, findsNothing);
      });

      testWidgets('only the named route offers dismiss, never the barrier', (
        tester,
      ) async {
        useWindow(tester, Size(width, 900));
        await tester.pumpWidget(host(_opener()));
        await _show(tester);
        final dismiss = find.semantics
            .byAction(SemanticsAction.dismiss)
            .evaluate()
            .single;
        final data = dismiss.getSemanticsData();
        expect(data.label, 'Layer 1');
        expect(data.flagsCollection.namesRoute, isTrue);
        expect(
          tester
              .widgetList<ModalBarrier>(find.byType(ModalBarrier))
              .map((b) => b.dismissible),
          everyElement(isFalse),
        );
      });

      for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
        testWidgets(
          '$kind dragging header or list leaves the box still and open',
          (tester) async {
            useWindow(tester, Size(width, 900));
            await tester.pumpWidget(host(_opener()));
            await _show(tester);
            final title = find.text('Layer 1');
            final at = tester.getTopLeft(title);
            for (final target in [title, find.byType(ListView)]) {
              final drag = await tester.startGesture(
                tester.getCenter(target),
                kind: kind,
              );
              await drag.moveBy(const Offset(0, 30));
              await drag.moveBy(const Offset(0, KPanelFeel.commitDistance + 1));
              await tester.pump();
              expect(tester.getTopLeft(title), at);
              await drag.up();
              await tester.pumpAndSettle();
              expect(tester.getTopLeft(title), at);
              expect(_barrier(), findsOneWidget);
            }
          },
        );
      }
    });
  }

  for (final widths in [
    [599.0, 600.0, 599.0],
    [1200.0, 599.0, 1200.0],
  ]) {
    for (final pulling in [false, true]) {
      testWidgets(
        'scroll pixels survive $widths, pulling: $pulling',
        (tester) async {
          useWindow(tester, Size(widths.first, 900));
          await tester.pumpWidget(
            host(
              Builder(
                builder: (context) => TextButton(
                  onPressed: () => showKOverlayPage<void>(
                    context,
                    title: 'Layer',
                    builder: (_) =>
                        ListView(children: const [SizedBox(height: 3000)]),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          );
          await _show(tester);
          ScrollPosition position() =>
              tester.state<ScrollableState>(find.byType(Scrollable)).position;
          position().jumpTo(213);
          await tester.pump();
          expect(position().pixels, 213);
          for (final width in widths.skip(1)) {
            TestGesture? finger;
            // Each round trip crosses from page to box exactly once.
            if (pulling && width >= KBreakpoints.compactSheet) {
              finger = await tester.startGesture(
                tester.getCenter(find.text('Layer')),
              );
              await finger.moveBy(
                const Offset(0, KPanelFeel.commitDistance + 1),
              );
              await tester.pump();
              expect(
                tester.getTopLeft(find.byType(KOverlayPageScope)).dy,
                greaterThan(0),
              );
            }
            tester.view.physicalSize = Size(width, 900);
            await tester.pump();
            final scope = find.byType(KOverlayPageScope);
            expect(
              tester.widget<KOverlayPageScope>(scope).isPage,
              width < KBreakpoints.compactSheet,
            );
            expect(tester.getTopLeft(scope).dy, 0);
            expect(position().pixels, 213);
            await finger?.up();
            await tester.pumpAndSettle();
            expect(position().pixels, 213);
          }
        },
        variant: const TargetPlatformVariant({
          TargetPlatform.linux,
          TargetPlatform.android,
        }),
      );
    }
  }

  group('three stacked layers', () {
    Future<void> openAll(WidgetTester tester) async {
      await tester.pumpWidget(host(_opener()));
      await _show(tester);
      await tester.tap(find.text('deeper 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('deeper 2'));
      await tester.pumpAndSettle();
      expect(find.text('Layer 3'), findsWidgets);
    }

    void expectLayers(WidgetTester tester, int count) {
      // Offstage routes stay mounted but are skipped by these finders.
      for (final title in [
        'open',
        for (var i = 1; i <= count; i++) 'Layer $i',
      ]) {
        final layer = find.text(title);
        expect(layer, findsOneWidget);
        expect(TickerMode.valuesOf(tester.element(layer)).enabled, isTrue);
      }
    }

    for (final width in [800.0, 1440.0]) {
      for (final (name, close)
          in <(String, Future<void> Function(WidgetTester))>[
            (
              'Esc',
              (t) async {
                await t.sendKeyEvent(LogicalKeyboardKey.escape);
              },
            ),
            (
              'system Back',
              (t) async {
                await t.binding.handlePopRoute();
              },
            ),
          ]) {
        testWidgets('$name closes one layer at a time (box $width)', (
          tester,
        ) async {
          useWindow(tester, Size(width, 900));
          await openAll(tester);
          expectLayers(tester, 3);
          // Desktop Type B stacking shares a single dim scrim across the stack.
          expect(_barrier(), findsOneWidget);
          await close(tester);
          await tester.pumpAndSettle();
          expect(find.text('Layer 3'), findsNothing);
          expect(find.text('Layer 2'), findsWidgets);
          expect(_barrier(), findsOneWidget);
          expectLayers(tester, 2);
          await close(tester);
          await tester.pumpAndSettle();
          expect(find.text('Layer 2'), findsNothing);
          expect(find.text('Layer 1'), findsWidgets);
          expectLayers(tester, 1);
          await close(tester);
          await tester.pumpAndSettle();
          expect(find.text('Layer 1'), findsNothing);
        });
      }

      testWidgets(
        'the close button and the barrier close the top layer only ($width)',
        (tester) async {
          useWindow(tester, Size(width, 900));
          await openAll(tester);
          expectLayers(tester, 3);
          await tester.tap(byIconButton('Close').last);
          await tester.pumpAndSettle();
          expect(find.text('Layer 3'), findsNothing);
          expect(find.text('Layer 2'), findsWidgets);
          expectLayers(tester, 2);
          await tester.tapAt(const Offset(10, 10));
          await tester.pumpAndSettle();
          expect(find.text('Layer 2'), findsNothing);
          expect(find.text('Layer 1'), findsWidgets);
          expectLayers(tester, 1);
        },
      );
    }

    testWidgets('the down chevron closes the top page only', (tester) async {
      useWindow(tester, const Size(400, 800));
      await openAll(tester);
      await tester.tap(byIconButton('Close').last);
      await tester.pumpAndSettle();
      expect(find.text('Layer 3'), findsNothing);
      expect(find.text('Layer 2'), findsWidgets);
    });
  });

  testWidgets('a tap inside the box does not close it', (tester) async {
    useWindow(tester, const Size(1440, 900));
    await tester.pumpWidget(host(_opener()));
    await _show(tester);
    await tester.tap(find.text('kind box'));
    await tester.pumpAndSettle();
    expect(find.text('Layer 1'), findsWidgets);
  });

  testWidgets('viaKeyboard focuses the first header button (page)', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    var back = 0;
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showKOverlayPage<void>(
              context,
              title: 'T',
              builder: (_) => const SizedBox(),
              viaKeyboard: true,
            ).then((_) => back++),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(back, 1, reason: 'Enter pressed the focused close button');
  });

  testWidgets('viaKeyboard focuses the first action in a box', (tester) async {
    useWindow(tester, const Size(1440, 900));
    var eye = 0;
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showKOverlayPage<void>(
              context,
              title: 'T',
              builder: (_) => const SizedBox(),
              actions: [
                KIconButton(
                  tooltip: 'Eye',
                  icon: KIcons.eye,
                  onPressed: () => eye++,
                ),
              ],
              viaKeyboard: true,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(eye, 1);
  });

  testWidgets('screen readers do not see the layer below', (tester) async {
    final handle = tester.ensureSemantics();
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_opener()));
    expect(_spoken(tester, 'open'), isTrue);
    await _show(tester);
    expect(_spoken(tester, 'open'), isFalse);
    expect(_spoken(tester, 'Layer 1'), isTrue);
    handle.dispose();
  });

  testWidgets('animations off: opens and closes with no transition', (
    tester,
  ) async {
    useWindow(tester, const Size(1440, 900));
    await tester.pumpWidget(host(_opener(), reduceMotion: true));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump();
    expect(find.text('kind box'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump();
    expect(find.text('Layer 1'), findsNothing);
  });

  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('renders in $name with a long title, no overflow', (
      tester,
    ) async {
      useWindow(tester, const Size(360, 800));
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKOverlayPage<void>(
                context,
                title: 'A very long title ' * 8,
                builder: (_) => const Text('body'),
                actions: [
                  KIconButton(
                    tooltip: 'Eye',
                    icon: KIcons.eye,
                    onPressed: () {},
                  ),
                ],
              ),
              child: const Text('open'),
            ),
          ),
          brightness: brightness,
          textScale: scale,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('body'), findsOneWidget);
    });
  }

  for (final (name, size) in [
    ('page', const Size(360, 800)),
    ('box', const Size(1440, 900)),
  ]) {
    testWidgets('the route paints no barrier of its own ($name)', (
      tester,
    ) async {
      useWindow(tester, size);
      await tester.pumpWidget(host(_opener()));
      await _show(tester);
      final colours = [
        for (final b in tester.widgetList<ModalBarrier>(
          find.byType(ModalBarrier),
        ))
          b.color,
      ];
      expect(
        colours.where((c) => c != null && c.a > 0),
        isEmpty,
        reason: 'the box draws the one 45 % barrier itself',
      );
      expect(_barrier(), name == 'box' ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('Esc still closes the layer after the focused child is removed', (
    tester,
  ) async {
    useWindow(tester, const Size(1440, 900));
    final show = ValueNotifier(true);
    addTearDown(show.dispose);
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showKOverlayPage<void>(
              context,
              title: 'T',
              builder: (_) => ValueListenableBuilder<bool>(
                valueListenable: show,
                builder: (_, on, _) => on
                    ? TextButton(
                        autofocus: true,
                        onPressed: () => show.value = false,
                        child: const Text('field'),
                      )
                    : const Text('gone'),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter); // removes the child
    await tester.pumpAndSettle();
    expect(find.text('gone'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('gone'), findsNothing);
  });
}
