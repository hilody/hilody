import 'dart:async' show unawaited;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/k_modal_surface.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart' show useWindow;
import 'support/scaled_host.dart';

const _helpMessage = 'Short help hint.';

/// Like [scaledHost], with a shell-level Esc shortcut above the Navigator so
/// tests can verify a modal host consumes Esc (both press and repeat) itself.
Widget _scaledHostWithEscTrap(
  Widget child, {
  required VoidCallback onShellEsc,
}) {
  return MaterialApp(
    theme: buildHilodyTheme(brightness: Brightness.light),
    builder: (context, app) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): onShellEsc,
        },
        child: app!,
      ),
    ),
    home: Scaffold(body: child),
  );
}

Future<void> _sendHeldEsc(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

void main() {
  group('help popover inside modal hosts consumes Esc for one layer only', () {
    testWidgets('showKDialog with hovered KHelpIcon (desktop)', (tester) async {
      useWindow(tester, const Size(1300, 800));
      await tester.pumpWidget(
        scaledHost(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKDialog<void>(
                context,
                builder: (_) => const AlertDialog(
                  title: Row(
                    children: [
                      Text('Dialog title'),
                      KHelpIcon(message: _helpMessage, tooltip: 'Help'),
                    ],
                  ),
                  content: TextField(autofocus: true),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Dialog title'), findsOneWidget);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byType(KHelpIcon)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text(_helpMessage), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text(_helpMessage), findsNothing);
      expect(
        find.text('Dialog title'),
        findsOneWidget,
        reason: 'Esc closed only the help popover, not the dialog',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Dialog title'), findsNothing);
    });

    testWidgets(
      'showKDialog with pinned KHelpIcon while focus stays outside panel',
      (tester) async {
        // Below desktop breakpoint KHelpIcon pins without moving focus into
        // the panel, so focus remains on the dialog's own content.
        useWindow(tester, const Size(800, 600));
        final fieldNode = FocusNode();
        addTearDown(fieldNode.dispose);
        await tester.pumpWidget(
          scaledHost(
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showKDialog<void>(
                  context,
                  builder: (_) => AlertDialog(
                    title: const Row(
                      children: [
                        Text('Dialog title'),
                        KHelpIcon(message: _helpMessage, tooltip: 'Help'),
                      ],
                    ),
                    content: TextField(autofocus: true, focusNode: fieldNode),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(fieldNode.hasPrimaryFocus, isTrue);

        await tester.tap(find.byType(KHelpIcon));
        await tester.pumpAndSettle();
        expect(find.text(_helpMessage), findsOneWidget);
        expect(fieldNode.hasPrimaryFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text(_helpMessage), findsNothing);
        expect(
          find.text('Dialog title'),
          findsOneWidget,
          reason: 'Esc closed only the pinned help popover, not the dialog',
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Dialog title'), findsNothing);
      },
    );

    testWidgets(
      'showKOverlayPage with pinned KHelpIcon while focus stays outside panel',
      (tester) async {
        useWindow(tester, const Size(800, 600));
        final outsideNode = FocusNode();
        addTearDown(outsideNode.dispose);
        await tester.pumpWidget(
          scaledHost(
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showKOverlayPage<void>(
                  context,
                  title: 'Overlay title',
                  builder: (_) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const KHelpIcon(message: _helpMessage, tooltip: 'Help'),
                      TextButton(
                        autofocus: true,
                        focusNode: outsideNode,
                        onPressed: () {},
                        child: const Text('outside focus'),
                      ),
                    ],
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.text('Overlay title'), findsOneWidget);
        expect(outsideNode.hasPrimaryFocus, isTrue);

        await tester.tap(find.byType(KHelpIcon));
        await tester.pumpAndSettle();
        expect(find.text(_helpMessage), findsOneWidget);
        expect(outsideNode.hasPrimaryFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text(_helpMessage), findsNothing);
        expect(
          find.text('Overlay title'),
          findsOneWidget,
          reason: 'Esc closed only the help popover, not the overlay page',
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Overlay title'), findsNothing);
      },
    );
  });

  group('held Esc closes only one layer', () {
    testWidgets('stacked showKDialog', (tester) async {
      useWindow(tester, const Size(1300, 800));
      await tester.pumpWidget(
        scaledHost(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKDialog<void>(
                context,
                builder: (inner) => AlertDialog(
                  title: const Text('lower dialog'),
                  actions: [
                    TextButton(
                      onPressed: () => showKDialog<void>(
                        inner,
                        builder: (_) =>
                            const AlertDialog(title: Text('upper dialog')),
                      ),
                      child: const Text('second'),
                    ),
                  ],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('second'));
      await tester.pumpAndSettle();
      expect(find.text('upper dialog'), findsOneWidget);

      await _sendHeldEsc(tester);
      expect(find.text('upper dialog'), findsNothing);
      expect(find.text('lower dialog'), findsOneWidget);
    });

    testWidgets('stacked showKOverlayPage', (tester) async {
      useWindow(tester, const Size(1300, 800));
      await tester.pumpWidget(
        scaledHost(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKOverlayPage<void>(
                context,
                title: 'Layer 1',
                builder: (inner) => TextButton(
                  onPressed: () => showKOverlayPage<void>(
                    inner,
                    title: 'Layer 2',
                    builder: (_) => const Text('inner body'),
                  ),
                  child: const Text('deeper'),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('deeper'));
      await tester.pumpAndSettle();
      expect(find.text('Layer 2'), findsOneWidget);

      await _sendHeldEsc(tester);
      expect(find.text('Layer 2'), findsNothing);
      expect(find.text('Layer 1'), findsOneWidget);
    });

    testWidgets('showKLayeredMenu sub-page returns to root without closing', (
      tester,
    ) async {
      useWindow(tester, const Size(1300, 800));
      final sub = KMenuPage(
        title: 'Sub',
        groups: [
          [KMenuRow(title: 'Leaf', onTap: () {})],
        ],
      );
      final root = KMenuPage(
        groups: [
          [KMenuRow(title: 'More', opens: sub)],
        ],
      );
      await tester.pumpWidget(
        scaledHost(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKLayeredMenu(context, root: root),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      expect(find.text('Leaf'), findsOneWidget);

      await _sendHeldEsc(tester);
      expect(find.text('Leaf'), findsNothing);
      expect(find.text('More'), findsOneWidget);
    });

    testWidgets(
      'showKSortDialog swallows repeated Esc after cover closes and consumes Esc',
      (tester) async {
        useWindow(tester, const Size(1300, 800));
        final chosen = ValueNotifier(const [
          KSortEntry(value: 'a', descending: false),
        ]);
        addTearDown(chosen.dispose);
        const strings = KSortDialogStrings(
          title: 'Sort',
          chosen: 'Chosen',
          notChosen: 'Rest',
          reset: 'Reset',
          done: 'Done',
          dragHint: _id,
          flipTooltip: _id,
          flipSemantics: _pair,
          remove: _id,
          add: _id,
        );
        var shellEsc = 0;
        late BuildContext hostContext;
        await tester.pumpWidget(
          _scaledHostWithEscTrap(
            Builder(
              builder: (context) {
                hostContext = context;
                return TextButton(
                  onPressed: () => showKSortDialog<String>(
                    context,
                    options: const [
                      KSortOption(
                        value: 'a',
                        label: 'Title',
                        icon: KIcons.songs,
                        ascendingLabel: 'A-Z',
                        descendingLabel: 'Z-A',
                      ),
                    ],
                    chosen: chosen,
                    onAdd: (_) {},
                    onRemove: (_) {},
                    onFlip: (_) {},
                    onMove: (_, _) {},
                    onReset: () {},
                    strings: strings,
                  ),
                  child: const Text('sort'),
                );
              },
            ),
            onShellEsc: () => shellEsc++,
          ),
        );
        await tester.tap(find.text('sort'));
        await tester.pumpAndSettle();
        expect(find.text('Sort'), findsOneWidget);

        unawaited(
          showKDialog<void>(
            hostContext,
            builder: (_) => const AlertDialog(title: Text('cover modal')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('cover modal'), findsOneWidget);

        await _sendHeldEsc(tester);
        expect(find.text('cover modal'), findsNothing);
        expect(find.text('Sort'), findsOneWidget);
        expect(shellEsc, 0);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Sort'), findsNothing);
        expect(shellEsc, 0);
      },
    );

    testWidgets(
      'showKSortPopover swallows repeated Esc after cover closes and consumes Esc',
      (tester) async {
        useWindow(tester, const Size(1300, 800));
        final anchorKey = GlobalKey();
        var shellEsc = 0;
        late BuildContext hostContext;
        await tester.pumpWidget(
          _scaledHostWithEscTrap(
            Builder(
              builder: (context) {
                hostContext = context;
                return TextButton(
                  key: anchorKey,
                  onPressed: () => showKSortPopover<String>(
                    context,
                    anchor: anchorKey,
                    criteria: const [
                      KSortCriterion(
                        value: 'a',
                        label: 'Title',
                        icon: KIcons.songs,
                      ),
                    ],
                    selected: 'a',
                  ),
                  child: const Text('popover'),
                );
              },
            ),
            onShellEsc: () => shellEsc++,
          ),
        );
        await tester.tap(find.text('popover'));
        await tester.pumpAndSettle();
        expect(find.text('Title'), findsOneWidget);

        unawaited(
          showKDialog<void>(
            hostContext,
            builder: (_) => const AlertDialog(title: Text('cover modal')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('cover modal'), findsOneWidget);

        await _sendHeldEsc(tester);
        expect(find.text('cover modal'), findsNothing);
        expect(find.text('Title'), findsOneWidget);
        expect(shellEsc, 0);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Title'), findsNothing);
        expect(shellEsc, 0);
      },
    );

    testWidgets(
      'showKAnchoredPanel swallows repeated Esc after cover closes and consumes Esc',
      (tester) async {
        useWindow(tester, const Size(1300, 800));
        final anchorKey = GlobalKey();
        var shellEsc = 0;
        late BuildContext hostContext;
        await tester.pumpWidget(
          _scaledHostWithEscTrap(
            Builder(
              builder: (context) {
                hostContext = context;
                return TextButton(
                  key: anchorKey,
                  onPressed: () => showKAnchoredPanel<void>(
                    context,
                    anchor: kAnchorRectOf(anchorKey)!,
                    builder: (_) => const SizedBox(
                      width: 200,
                      height: 80,
                      child: Text('anchored body'),
                    ),
                  ),
                  child: const Text('panel'),
                );
              },
            ),
            onShellEsc: () => shellEsc++,
          ),
        );
        await tester.tap(find.text('panel'));
        await tester.pumpAndSettle();
        expect(find.text('anchored body'), findsOneWidget);

        unawaited(
          showKDialog<void>(
            hostContext,
            builder: (_) => const AlertDialog(title: Text('cover modal')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('cover modal'), findsOneWidget);

        await _sendHeldEsc(tester);
        expect(find.text('cover modal'), findsNothing);
        expect(find.text('anchored body'), findsOneWidget);
        expect(shellEsc, 0);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('anchored body'), findsNothing);
        expect(shellEsc, 0);
      },
    );

    testWidgets(
      'kShowBottomSheet swallows repeated Esc after cover closes and consumes Esc',
      (tester) async {
        useWindow(tester, const Size(400, 800));
        var shellEsc = 0;
        late BuildContext hostContext;
        await tester.pumpWidget(
          _scaledHostWithEscTrap(
            Builder(
              builder: (context) {
                hostContext = context;
                return TextButton(
                  onPressed: () => kShowBottomSheet<void>(
                    context,
                    maxHeightFraction: 0.5,
                    builder: (_) => const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('upper sheet'),
                    ),
                  ),
                  child: const Text('sheet'),
                );
              },
            ),
            onShellEsc: () => shellEsc++,
          ),
        );
        await tester.tap(find.text('sheet'));
        await tester.pumpAndSettle();
        expect(find.text('upper sheet'), findsOneWidget);

        unawaited(
          showKDialog<void>(
            hostContext,
            builder: (_) => const AlertDialog(title: Text('cover modal')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('cover modal'), findsOneWidget);

        await _sendHeldEsc(tester);
        expect(find.text('cover modal'), findsNothing);
        expect(find.text('upper sheet'), findsOneWidget);
        expect(shellEsc, 0);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('upper sheet'), findsNothing);
        expect(shellEsc, 0);
      },
    );
  });

  group('focus behaviour on open', () {
    testWidgets(
      'anchored panel opened by mouse shows no focus ring and Esc closes it',
      (tester) async {
        useWindow(tester, const Size(1300, 800));
        final oldStrategy = FocusManager.instance.highlightStrategy;
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        addTearDown(
          () => FocusManager.instance.highlightStrategy = oldStrategy,
        );

        final firstNode = FocusNode();
        final secondNode = FocusNode();
        addTearDown(() {
          firstNode.dispose();
          secondNode.dispose();
        });
        final anchorKey = GlobalKey();
        await tester.pumpWidget(
          scaledHost(
            Builder(
              builder: (context) => TextButton(
                key: anchorKey,
                onPressed: () => showKAnchoredPanel<void>(
                  context,
                  anchor: kAnchorRectOf(anchorKey)!,
                  builder: (_) => SizedBox(
                    width: 240,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        KNavRow(
                          icon: KIcons.songs,
                          selectedIcon: KIcons.songs,
                          label: 'First option',
                          selected: false,
                          focusNode: firstNode,
                          onTap: () {},
                        ),
                        KNavRow(
                          icon: KIcons.songs,
                          selectedIcon: KIcons.songs,
                          label: 'Second option',
                          selected: false,
                          focusNode: secondNode,
                          onTap: () {},
                        ),
                      ],
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(anchorKey), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(find.text('First option'), findsOneWidget);

        final rings = tester
            .widgetList<KFocusRing>(find.byType(KFocusRing))
            .toList();
        expect(rings, hasLength(2));
        for (final ring in rings) {
          expect(ring.visible, isFalse);
        }
        expect(firstNode.hasFocus, isFalse);
        expect(secondNode.hasFocus, isFalse);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('First option'), findsNothing);
      },
    );

    testWidgets('dialog with autofocus TextField keeps focus on the field', (
      tester,
    ) async {
      useWindow(tester, const Size(1300, 800));
      final fieldNode = FocusNode();
      addTearDown(fieldNode.dispose);
      await tester.pumpWidget(
        scaledHost(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKDialog<void>(
                context,
                builder: (_) => AlertDialog(
                  title: const Text('Enter link'),
                  content: TextField(autofocus: true, focusNode: fieldNode),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(fieldNode.hasPrimaryFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Enter link'), findsNothing);
    });

    testWidgets('showKSheet wraps KModalEscScope exactly once', (tester) async {
      for (final size in [const Size(400, 800), const Size(1300, 800)]) {
        useWindow(tester, size);
        await tester.pumpWidget(
          scaledHost(
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showKSheet<void>(
                  context,
                  builder: (_) => const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('sheet body'),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.byType(KModalEscScope), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
    });
  });

  group('returnFocus restores focus to trigger after close', () {
    Future<void> checkReturnFocus(
      WidgetTester tester, {
      required Size size,
      required void Function(
        BuildContext context,
        GlobalKey key,
        FocusNode node,
      )
      open,
      required Finder content,
    }) async {
      useWindow(tester, size);
      final triggerKey = GlobalKey();
      final triggerFocus = FocusNode();
      addTearDown(triggerFocus.dispose);
      await tester.pumpWidget(
        scaledHost(
          Column(
            children: [
              Focus(focusNode: triggerFocus, child: const Text('trigger')),
              Builder(
                builder: (context) => TextButton(
                  key: triggerKey,
                  onPressed: () => open(context, triggerKey, triggerFocus),
                  child: const Text('open'),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(content, findsOneWidget);
      expect(triggerFocus.hasFocus, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(content, findsNothing);
      expect(triggerFocus.hasFocus, isTrue);
    }

    testWidgets('showKDialog', (tester) async {
      await checkReturnFocus(
        tester,
        size: const Size(1300, 800),
        open: (context, _, node) => showKDialog<void>(
          context,
          returnFocus: node,
          builder: (_) => const AlertDialog(title: Text('dlg')),
        ),
        content: find.text('dlg'),
      );
    });

    testWidgets('kShowDialogCard', (tester) async {
      await checkReturnFocus(
        tester,
        size: const Size(1300, 800),
        open: (context, _, node) => kShowDialogCard<void>(
          context,
          maxWidth: KLayout.dialog,
          returnFocus: node,
          builder: (_) =>
              const Padding(padding: EdgeInsets.all(16), child: Text('card')),
        ),
        content: find.text('card'),
      );
    });

    testWidgets('showKAnchoredPanel', (tester) async {
      await checkReturnFocus(
        tester,
        size: const Size(1300, 800),
        open: (context, key, node) => showKAnchoredPanel<void>(
          context,
          anchor: kAnchorRectOf(key)!,
          returnFocus: node,
          builder: (_) =>
              const SizedBox(width: 180, height: 80, child: Text('anchored')),
        ),
        content: find.text('anchored'),
      );
    });

    testWidgets('kShowBottomSheet', (tester) async {
      await checkReturnFocus(
        tester,
        size: const Size(400, 800),
        open: (context, _, node) => kShowBottomSheet<void>(
          context,
          maxHeightFraction: 0.5,
          returnFocus: node,
          builder: (_) =>
              const Padding(padding: EdgeInsets.all(16), child: Text('bottom')),
        ),
        content: find.text('bottom'),
      );
    });

    testWidgets('showKSideSheet', (tester) async {
      await checkReturnFocus(
        tester,
        size: const Size(1300, 800),
        open: (context, _, node) => showKSideSheet<void>(
          context,
          returnFocus: node,
          builder: (_) => const Text('side'),
        ),
        content: find.text('side'),
      );
    });

    testWidgets('showKOverlayPage', (tester) async {
      await checkReturnFocus(
        tester,
        size: const Size(1300, 800),
        open: (context, _, node) => showKOverlayPage<void>(
          context,
          title: 'Overlay',
          returnFocus: node,
          builder: (_) => const Text('overlay body'),
        ),
        content: find.text('overlay body'),
      );
    });

    testWidgets('showKLayeredMenu', (tester) async {
      await checkReturnFocus(
        tester,
        size: const Size(1300, 800),
        open: (context, _, node) => showKLayeredMenu(
          context,
          returnFocus: node,
          root: KMenuPage(
            groups: [
              [KMenuRow(title: 'Item', onTap: () {})],
            ],
          ),
        ),
        content: find.text('Item'),
      );
    });

    testWidgets('showKSortDialog', (tester) async {
      final chosen = ValueNotifier(const [
        KSortEntry(value: 'a', descending: false),
      ]);
      addTearDown(chosen.dispose);
      const strings = KSortDialogStrings(
        title: 'Sort',
        chosen: 'Chosen',
        notChosen: 'Rest',
        reset: 'Reset',
        done: 'Done',
        dragHint: _id,
        flipTooltip: _id,
        flipSemantics: _pair,
        remove: _id,
        add: _id,
      );
      await checkReturnFocus(
        tester,
        size: const Size(1300, 800),
        open: (context, _, node) => showKSortDialog<String>(
          context,
          options: const [
            KSortOption(
              value: 'a',
              label: 'Title',
              icon: KIcons.songs,
              ascendingLabel: 'A-Z',
              descendingLabel: 'Z-A',
            ),
          ],
          chosen: chosen,
          onAdd: (_) {},
          onRemove: (_) {},
          onFlip: (_) {},
          onMove: (_, _) {},
          onReset: () {},
          strings: strings,
          returnFocus: node,
        ),
        content: find.text('Sort'),
      );
    });

    testWidgets('showKSortPopover', (tester) async {
      await checkReturnFocus(
        tester,
        size: const Size(1300, 800),
        open: (context, key, node) => showKSortPopover<String>(
          context,
          anchor: key,
          criteria: const [
            KSortCriterion(value: 'a', label: 'Title', icon: KIcons.songs),
          ],
          selected: 'a',
          returnFocus: node,
        ),
        content: find.text('Title'),
      );
    });
  });
}

String _id(String s) => s;
String _pair(String a, String b) => '$a $b';
