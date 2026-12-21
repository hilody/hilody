import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/k_dialog_stack.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<BuildContext> pumpDesktopHost(
    WidgetTester tester, {
    bool disableAnimations = false,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.reset);

    late BuildContext hostContext;
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(
          size: const Size(1400, 900),
          disableAnimations: disableAnimations,
        ),
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );
    return hostContext;
  }

  List<ModalBarrier> nonZeroBarriers(WidgetTester tester) => tester
      .widgetList<ModalBarrier>(find.byType(ModalBarrier))
      .where((b) => (b.color?.a ?? 0) > 0.01)
      .toList();

  testWidgets(
    'desktop Type B: child dialog recedes parent (0.95, surfaceContainerHighest, 0.55 opacity), single scrim, Esc returns focus',
    (tester) async {
      final host = await pumpDesktopHost(tester);
      final scheme = Theme.of(host).colorScheme;
      final openerFocus = FocusNode(debugLabel: 'opener');
      addTearDown(openerFocus.dispose);
      var parentClicks = 0;

      final parentFuture = showKSheet<void>(
        host,
        maxWidth: KLayout.dialog,
        builder: (parentCtx) => Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Parent Dialog'),
              FilledButton(
                focusNode: openerFocus,
                onPressed: () {
                  parentClicks++;
                  showKSheet<void>(
                    parentCtx,
                    maxWidth: KLayout.dialog,
                    builder: (childCtx) => Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Child Dialog'),
                          TextButton(
                            onPressed: () => Navigator.of(childCtx).pop(),
                            child: const Text('Close child'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
                child: const Text('Open child'),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      openerFocus.requestFocus();
      await tester.pump();
      expect(openerFocus.hasFocus, isTrue);

      final parentCenterBefore = tester.getCenter(find.text('Parent Dialog'));
      final parentDialogBefore = tester.widget<Dialog>(
        find.ancestor(
          of: find.text('Parent Dialog'),
          matching: find.byType(Dialog),
        ),
      );
      expect(parentDialogBefore.backgroundColor, isNull);
      expect(nonZeroBarriers(tester), hasLength(1));

      // Trigger child from focused opener.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.text('Child Dialog'), findsOneWidget);
      expect(parentClicks, 1);

      // Single dark scrim for the whole stack (child barrier has alpha 0).
      final dimBarriers = nonZeroBarriers(tester);
      expect(dimBarriers, hasLength(1));
      expect(dimBarriers.single.color!.a, closeTo(KModalScrim.dim, 0.01));

      // Parent stays centred, scaled to 0.95 around center, surface ->
      // surfaceContainerHighest, interior opacity -> 0.55.
      final parentDialog = tester.widget<Dialog>(
        find.ancestor(
          of: find.text('Parent Dialog'),
          matching: find.byType(Dialog),
        ),
      );
      expect(
        parentDialog.backgroundColor,
        equals(KModal.dialogRecedeSurface(scheme)),
      );
      final parentOpacity = tester.widget<Opacity>(
        find
            .ancestor(
              of: find.text('Parent Dialog'),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(parentOpacity.opacity, closeTo(KModal.dialogRecedeOpacity, 0.001));

      final parentTransform = tester.widget<Transform>(
        find
            .ancestor(
              of: find.text('Parent Dialog'),
              matching: find.byType(Transform),
            )
            .first,
      );
      expect(
        parentTransform.transform.storage[0],
        closeTo(KModal.dialogRecedeScale, 0.001),
      );
      expect(
        parentTransform.transform.storage[5],
        closeTo(KModal.dialogRecedeScale, 0.001),
      );
      expect(
        tester.getCenter(find.text('Parent Dialog')).dx,
        closeTo(parentCenterBefore.dx, 0.5),
      );

      // Covered parent excludes pointer, focus and semantics.
      final excludeFocus = tester.widget<ExcludeFocus>(
        find
            .ancestor(
              of: find.text('Parent Dialog'),
              matching: find.byType(ExcludeFocus),
            )
            .first,
      );
      expect(excludeFocus.excluding, isTrue);
      final excludeSemantics = tester.widget<ExcludeSemantics>(
        find
            .ancestor(
              of: find.text('Parent Dialog'),
              matching: find.byType(ExcludeSemantics),
            )
            .first,
      );
      expect(excludeSemantics.excluding, isTrue);
      final ignorePointer = tester.widget<IgnorePointer>(
        find
            .ancestor(
              of: find.text('Parent Dialog'),
              matching: find.byType(IgnorePointer),
            )
            .first,
      );
      expect(ignorePointer.ignoring, isTrue);

      // Esc closes ONLY the child dialog; parent un-recedes and focus returns
      // to the opener button.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.text('Child Dialog'), findsNothing);
      expect(find.text('Parent Dialog'), findsOneWidget);
      expect(openerFocus.hasFocus, isTrue);

      final restoredDialog = tester.widget<Dialog>(
        find.ancestor(
          of: find.text('Parent Dialog'),
          matching: find.byType(Dialog),
        ),
      );
      expect(restoredDialog.backgroundColor, isNull);
      final restoredOpacity = tester.widget<Opacity>(
        find
            .ancestor(
              of: find.text('Parent Dialog'),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(restoredOpacity.opacity, closeTo(1.0, 0.001));

      // Outside tap on a reopened child closes only the child.
      await tester.tap(find.text('Open child'));
      await tester.pumpAndSettle();
      expect(find.text('Child Dialog'), findsOneWidget);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Child Dialog'), findsNothing);
      expect(find.text('Parent Dialog'), findsOneWidget);

      // Esc now closes the parent dialog.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await parentFuture;
      expect(find.text('Parent Dialog'), findsNothing);
    },
  );

  testWidgets('a card opened at desktop width stays covered when narrowed; '
      'resizing after the child closed uses nothing disposed', (tester) async {
    final host = await pumpDesktopHost(tester);
    late KDesktopDialogStackMixin<dynamic> parent;
    void open(String text, [ValueChanged<ModalRoute<dynamic>>? onRoute]) =>
        showKSheet<void>(
          host,
          maxWidth: KLayout.dialog,
          onRoutePushed: onRoute,
          builder: (_) => Text(text),
        ).ignore();
    open('parent', (route) {
      parent = route as KDesktopDialogStackMixin<dynamic>;
    });
    await tester.pumpAndSettle();
    open('child');
    await tester.pumpAndSettle();
    expect(parent.isCoveredByDesktopDialog, isTrue);

    tester.view.physicalSize = const Size(800, 900);
    await tester.pumpAndSettle();
    expect(parent.isCoveredByDesktopDialog, isTrue);

    Navigator.of(host).pop();
    await tester.pumpAndSettle();
    expect(find.text('child'), findsNothing);
    for (final width in [1400.0, 800.0]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'desktop Type B: menu dialog -> overlay box 620 and KMenuAction.onRunOver keep single scrim and leave side submenu unchanged',
    (tester) async {
      final host = await pumpDesktopHost(tester);
      final scheme = Theme.of(host).colorScheme;
      var runOverCount = 0;

      final menuFuture = showKLayeredMenu(
        host,
        root: KMenuPage(
          header: const Text('Song Header'),
          onHeaderTap: (_) {
            showKOverlayPage<void>(
              host,
              title: 'Song Info 620',
              builder: (_) => const Center(child: Text('Info Body')),
            );
          },
          groups: [
            [
              KMenuRow(
                title: 'Advanced',
                opens: KMenuPage(
                  title: 'Advanced',
                  groups: [
                    [KMenuRow(title: 'Sub Action', onTap: () {})],
                  ],
                ),
              ),
            ],
          ],
          actions: [
            KMenuAction(
              icon: KIcons.playlistAdd,
              label: 'Playlist',
              tooltip: 'Add to playlist',
              onRunOver: () async {
                runOverCount++;
                final done = await showKSheet<bool>(
                  host,
                  maxWidth: KLayout.dialog,
                  builder: (ctx) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Playlist Picker'),
                      FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                );
                return done == true;
              },
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // 1. Desktop side submenu ("Advanced") stays unchanged (no Type B recede).
      await tester.tap(find.text('Advanced'));
      await tester.pumpAndSettle();
      expect(find.text('Sub Action'), findsOneWidget);
      final menuDialogWithSub = tester.widget<Dialog>(find.byType(Dialog));
      expect(
        menuDialogWithSub.backgroundColor,
        equals(scheme.surfaceContainerHigh),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Sub Action'), findsNothing);

      // 2. Menu -> Song Info 620 overlay box: menu recedes Type B, single scrim.
      await tester.tap(find.text('Song Header'));
      await tester.pumpAndSettle();
      expect(find.text('Song Info 620'), findsOneWidget);
      expect(nonZeroBarriers(tester), hasLength(1));
      // Single dim scrim across the whole stack (KMenuRoute draws the dim
      // barrier; KOverlayBoxFrame's scrim ColoredBox has alpha 0).
      final dimColoredBoxes = tester
          .widgetList<ColoredBox>(find.byType(ColoredBox))
          .where((b) => b.color == KModalScrim.of(scheme, KModalScrim.dim));
      expect(dimColoredBoxes, hasLength(1));

      final menuDialogReceded = tester.widget<Dialog>(find.byType(Dialog));
      expect(
        menuDialogReceded.backgroundColor,
        equals(KModal.dialogRecedeSurface(scheme)),
      );

      // Esc closes only Song Info 620.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Song Info 620'), findsNothing);
      expect(find.text('Song Header'), findsOneWidget);

      // 3. KMenuAction.onRunOver: opens picker over menu; Esc returns to menu.
      await tester.tap(find.text('Playlist'));
      await tester.pumpAndSettle();
      expect(find.text('Playlist Picker'), findsOneWidget);
      expect(runOverCount, 1);
      expect(nonZeroBarriers(tester), hasLength(1));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Playlist Picker'), findsNothing);
      expect(find.text('Song Header'), findsOneWidget);

      // Confirming inside picker closes BOTH picker and menu once.
      await tester.tap(find.text('Playlist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await menuFuture;
      expect(find.text('Playlist Picker'), findsNothing);
      expect(find.text('Song Header'), findsNothing);
      expect(runOverCount, 2);
    },
  );

  testWidgets(
    'desktop Type B with reduced motion reaches final state after a single pump',
    (tester) async {
      final host = await pumpDesktopHost(tester, disableAnimations: true);
      final scheme = Theme.of(host).colorScheme;

      final parentFuture = showKSheet<void>(
        host,
        maxWidth: KLayout.dialog,
        builder: (parentCtx) => FilledButton(
          onPressed: () {
            showKSheet<void>(
              parentCtx,
              maxWidth: KLayout.dialog,
              builder: (_) => const Text('Instant Child'),
            );
          },
          child: const Text('Open Instant'),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Open Instant'));
      // One single pump(): child is open and parent is already at final Type B state.
      await tester.pump();

      expect(find.text('Instant Child'), findsOneWidget);
      final parentDialog = tester.widget<Dialog>(
        find.ancestor(
          of: find.text('Open Instant'),
          matching: find.byType(Dialog),
        ),
      );
      expect(
        parentDialog.backgroundColor,
        equals(KModal.dialogRecedeSurface(scheme)),
      );
      final parentOpacity = tester.widget<Opacity>(
        find
            .ancestor(
              of: find.text('Open Instant'),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(parentOpacity.opacity, closeTo(KModal.dialogRecedeOpacity, 0.001));
      final parentTransform = tester.widget<Transform>(
        find
            .ancestor(
              of: find.text('Open Instant'),
              matching: find.byType(Transform),
            )
            .first,
      );
      expect(
        parentTransform.transform.storage[0],
        closeTo(KModal.dialogRecedeScale, 0.001),
      );

      // Esc + one pump(): child gone, parent immediately restored.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.text('Instant Child'), findsNothing);
      final restoredOpacity = tester.widget<Opacity>(
        find
            .ancestor(
              of: find.text('Open Instant'),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(restoredOpacity.opacity, closeTo(1.0, 0.001));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await parentFuture;
    },
  );

  testWidgets(
    'confirmation dialog opened after closing parent dialog keeps its dim scrim',
    (tester) async {
      final host = await pumpDesktopHost(tester);

      final menuFuture = showKLayeredMenu(
        host,
        root: KMenuPage(
          header: const Text('Parent Menu'),
          groups: [
            [
              KMenuRow(
                title: 'Delete',
                danger: true,
                onTap: () {
                  confirmAction(
                    host,
                    title: 'Delete item?',
                    confirmLabel: 'Delete now',
                  );
                },
              ),
            ],
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await menuFuture;

      expect(find.text('Parent Menu'), findsNothing);
      expect(find.text('Delete item?'), findsOneWidget);
      final barriers = nonZeroBarriers(tester);
      expect(barriers, hasLength(1));
      expect(barriers.single.color!.a, closeTo(KModalScrim.dim, 0.01));
    },
  );

  testWidgets(
    'P2/I2: simultaneous close-both keeps child barrier transparent mid-exit while parent removal promotes surviving child',
    (tester) async {
      final host = await pumpDesktopHost(tester);
      final nav = Navigator.of(host, rootNavigator: true);

      // Part A: close both parent and child together -> at most 1 dim barrier
      // throughout the exit animation (sampled every 20 ms including 40 ms).
      final parentA = showKSheet<void>(
        host,
        maxWidth: KLayout.dialog,
        builder: (parentCtx) => FilledButton(
          onPressed: () {
            showKSheet<void>(
              parentCtx,
              maxWidth: KLayout.dialog,
              builder: (_) => const Text('Child B'),
            );
          },
          child: const Text('Parent A'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Parent A'));
      await tester.pumpAndSettle();
      expect(nonZeroBarriers(tester), hasLength(1));

      // Pop child and parent together (like successful Add / Save / preset).
      nav
        ..pop()
        ..pop();
      await tester.pump();
      expect(nonZeroBarriers(tester).length, lessThanOrEqualTo(1));
      for (final ms in [20, 20, 40, 40]) {
        await tester.pump(Duration(milliseconds: ms));
        final dim = nonZeroBarriers(tester);
        expect(
          dim.length,
          lessThanOrEqualTo(1),
          reason: 'close-both must never double the dim barrier mid-exit',
        );
        if (dim.isNotEmpty) {
          expect(
            dim.single.color!.a,
            lessThanOrEqualTo(KModalScrim.dim + 0.01),
          );
        }
      }
      await tester.pumpAndSettle();
      await parentA;

      // Part B: removing only the parent while child stays alive promotes the
      // surviving child to own the dim scrim, which then fades out on Esc.
      ModalRoute<dynamic>? parentRoute;
      final parent2 = showKSheet<void>(
        host,
        maxWidth: KLayout.dialog,
        onRoutePushed: (r) => parentRoute = r,
        builder: (parentCtx) => FilledButton(
          onPressed: () {
            showKSheet<void>(
              parentCtx,
              maxWidth: KLayout.dialog,
              builder: (_) => const Text('Surviving Child'),
            );
          },
          child: const Text('Parent 2'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Parent 2'));
      await tester.pumpAndSettle();
      expect(nonZeroBarriers(tester), hasLength(1));

      nav.removeRoute(parentRoute!);
      await tester.pumpAndSettle();
      expect(find.text('Surviving Child'), findsOneWidget);
      final promoted = nonZeroBarriers(tester);
      expect(promoted, hasLength(1));
      expect(promoted.single.color!.a, closeTo(KModalScrim.dim, 0.01));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final fading = nonZeroBarriers(tester);
      expect(fading, hasLength(1));
      expect(fading.single.color!.a, greaterThan(0.01));
      expect(fading.single.color!.a, lessThan(KModalScrim.dim));

      await tester.pumpAndSettle();
      await parent2;
    },
  );

  testWidgets(
    'P2: pushing a new desktop child while previous child is reversing smoothly hands off parent recede without a full-size flash',
    (tester) async {
      final host = await pumpDesktopHost(tester);
      final nav = Navigator.of(host, rootNavigator: true);

      double parentOpacity() => tester
          .widget<Opacity>(
            find
                .ancestor(
                  of: find.text('Parent A'),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity;

      double parentScale() => tester
          .widget<Transform>(
            find
                .ancestor(
                  of: find.text('Parent A'),
                  matching: find.byType(Transform),
                )
                .first,
          )
          .transform
          .storage[0];

      late BuildContext parentContext;
      final parentFuture = showKSheet<void>(
        host,
        maxWidth: KLayout.dialog,
        builder: (ctx) {
          parentContext = ctx;
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Parent A'),
          );
        },
      );
      await tester.pumpAndSettle();

      // Open Child B over A and settle.
      final childB = showKSheet<void>(
        parentContext,
        maxWidth: KLayout.dialog,
        builder: (_) => const Text('Child B'),
      );
      await tester.pumpAndSettle();
      expect(parentOpacity(), closeTo(KModal.dialogRecedeOpacity, 0.001));
      expect(parentScale(), closeTo(KModal.dialogRecedeScale, 0.001));

      // Dismiss B and advance 40 ms into B's reverse animation.
      nav.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));

      var prevOpacity = parentOpacity();
      var prevScale = parentScale();
      expect(prevOpacity, greaterThan(KModal.dialogRecedeOpacity));
      expect(prevOpacity, lessThan(0.95));
      expect(prevScale, greaterThan(KModal.dialogRecedeScale));
      expect(prevScale, lessThan(0.995));

      // Push Child C normally while B is still reversing: A must smoothly
      // interpolate from its current recede back to full recede, never jumping
      // to 1.0 on C's first frame or any subsequent frame.
      final childC = showKSheet<void>(
        parentContext,
        maxWidth: KLayout.dialog,
        builder: (_) => const Text('Child C'),
      );
      await tester.pump();
      for (var step = 0; step < 10; step++) {
        final op = parentOpacity();
        final sc = parentScale();
        expect(
          op,
          lessThanOrEqualTo(prevOpacity + 0.001),
          reason: 'opacity jumped at step $step ($prevOpacity -> $op)',
        );
        expect(
          sc,
          lessThanOrEqualTo(prevScale + 0.001),
          reason: 'scale jumped at step $step ($prevScale -> $sc)',
        );
        prevOpacity = op;
        prevScale = sc;
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
      await childB;

      expect(find.text('Child C'), findsOneWidget);
      expect(parentOpacity(), closeTo(KModal.dialogRecedeOpacity, 0.001));
      expect(parentScale(), closeTo(KModal.dialogRecedeScale, 0.001));

      // Closing C restores A to full size/opacity.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await childC;
      expect(parentOpacity(), closeTo(1.0, 0.001));
      expect(parentScale(), closeTo(1.0, 0.001));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await parentFuture;
    },
  );
}
