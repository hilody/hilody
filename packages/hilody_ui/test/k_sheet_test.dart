import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter/services.dart';

import 'support/host.dart';
import 'support/scaled_host.dart';

Widget _opener({bool draggable = true}) => Builder(
  builder: (context) => TextButton(
    onPressed: () => showKSheet<void>(
      context,
      draggable: draggable,
      builder: (_) =>
          const Padding(padding: EdgeInsets.all(24), child: Text('content')),
    ),
    child: const Text('open'),
  ),
);

void main() {
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('narrow window uses a bottom sheet ($name)', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(_opener(), brightness: brightness, textScale: scale),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'wide mobile window stays a bottom sheet; desktop uses a dialog',
    (tester) async {
      useWindow(tester, const Size(700, 800));
      await tester.pumpWidget(scaledHost(_opener()));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      useWindow(tester, const Size(1300, 800));
      await tester.pumpWidget(scaledHost(_opener()));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
    },
  );

  testWidgets('scrim tap closes the sheet', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_opener()));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(find.text('content'), findsNothing);
  });

  testWidgets('dragging down past the threshold closes the sheet', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_opener()));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('content'), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('content'), findsNothing);
  });

  testWidgets('system Back closes the sheet', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_opener()));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('content'), findsNothing);
  });

  testWidgets('keyboard shrinks the sheet room', (tester) async {
    useWindow(tester, const Size(400, 800));
    tester.view.viewInsets = const FakeViewPadding(bottom: 500);
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showKSheet<void>(
              context,
              fixedHeight: true,
              builder: (_) => const SizedBox.expand(key: Key('body')),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const Key('body'))).height,
      lessThanOrEqualTo(300),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('fixedHeight applies only to bottom sheets; desktop honours '
      'desktopMaxHeight', (tester) async {
    useWindow(tester, const Size(1300, 800));
    await tester.pumpWidget(
      scaledHost(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showKSheet<void>(
              context,
              fixedHeight: true,
              builder: (_) => const Padding(
                padding: EdgeInsets.all(KSpace.x4),
                child: Text('short'),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final dialogCard = find
        .descendant(of: find.byType(Dialog), matching: find.byType(Material))
        .first;
    expect(tester.getSize(dialogCard).height, lessThan(200));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      scaledHost(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showKSheet<void>(
              context,
              desktopMaxHeight: 300,
              builder: (_) =>
                  const SizedBox(width: 400, height: 700, child: Text('tall')),
            ),
            child: const Text('open tall'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open tall'));
    await tester.pumpAndSettle();
    expect(tester.getSize(dialogCard).height, closeTo(300, 1));
  });

  testWidgets(
    'desktop dialog caps tall content at 85 % of window height by default',
    (tester) async {
      useWindow(tester, const Size(1300, 800));
      await tester.pumpWidget(
        scaledHost(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKSheet<void>(
                context,
                builder: (_) => const SingleChildScrollView(
                  child: SizedBox(
                    width: 400,
                    height: 1000,
                    child: Text('tall'),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final dialogCard = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;
      expect(tester.getSize(dialogCard).height, lessThanOrEqualTo(680));
    },
  );

  testWidgets('useRootNavigator shows the sheet on the root navigator', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final nestedKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      host(
        Navigator(
          key: nestedKey,
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (context) => TextButton(
              onPressed: () => showKSheet<void>(
                context,
                useRootNavigator: true,
                builder: (_) => const Text('content'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('content'), findsOneWidget);
    // The nested navigator still holds only its page; the sheet went to the root.
    expect(nestedKey.currentState!.canPop(), isFalse);
  });

  for (final (width, expected) in [
    (400.0, KRowEdges.fullBleed),
    (700.0, KRowEdges.fullBleed),
    (1300.0, KRowEdges.inset),
  ]) {
    testWidgets('hosts rows with $expected at ${width}dp', (tester) async {
      useWindow(tester, Size(width, 800));
      KRowEdges? seen;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKSheet<void>(
                context,
                builder: (_) => Builder(
                  builder: (context) {
                    seen = KRowEdgesScope.maybeOf(context);
                    return const Text('content');
                  },
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(seen, expected);
    });
  }

  group('sheet and dialog behaviour', () {
    Widget sheetOpener({
      Widget content = const SizedBox(
        width: KLayout.dialog,
        height: 100,
        child: Text('content'),
      ),
      double maxWidth = KLayout.sheet,
      FocusNode? returnFocus,
    }) => Builder(
      builder: (context) => TextButton(
        onPressed: () => showKSheet<void>(
          context,
          maxWidth: maxWidth,
          returnFocus: returnFocus,
          builder: (_) => content,
        ),
        child: const Text('open'),
      ),
    );

    Finder card() => find
        .ancestor(of: find.text('content'), matching: find.byType(Material))
        .first;

    testWidgets('dialog honours custom maxWidth', (tester) async {
      useWindow(tester, const Size(1200, 600));
      await tester.pumpWidget(
        scaledHost(
          sheetOpener(
            maxWidth: KLayout.dialog,
            content: const SizedBox(
              width: 1000,
              height: 120,
              child: Text('content'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.getRect(card()).width, closeTo(KLayout.dialog, 0.5));
    });

    testWidgets('dialog scales in over the dialog token, not with reduced '
        'motion', (tester) async {
      useWindow(tester, const Size(1200, 600));
      await tester.pumpWidget(
        scaledHost(
          sheetOpener(
            maxWidth: KLayout.dialog,
            content: const SizedBox(
              width: KLayout.dialog,
              height: 120,
              child: Text('content'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(KMotion.dialogIn ~/ 4);
      expect(tester.getRect(card()).width, lessThan(KLayout.dialog));
      await tester.pumpAndSettle();
      expect(tester.getRect(card()).width, closeTo(KLayout.dialog, 0.5));
    });

    testWidgets('reduced motion shows the dialog at full size at once', (
      tester,
    ) async {
      useWindow(tester, const Size(1200, 600));
      await tester.pumpWidget(
        scaledHost(
          sheetOpener(
            maxWidth: KLayout.dialog,
            content: const SizedBox(
              width: KLayout.dialog,
              height: 120,
              child: Text('content'),
            ),
          ),
          reduceMotion: true,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(tester.getRect(card()).width, closeTo(KLayout.dialog, 0.5));
    });

    testWidgets('phone gets the sheet (surfaceContainerLow, 60 %)', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        scaledHost(
          sheetOpener(
            content: const SingleChildScrollView(
              child: SizedBox(height: 1000, child: Text('content')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
      final scheme = Theme.of(tester.element(find.byType(BottomSheet)))
          .colorScheme;
      expect(sheet.backgroundColor, scheme.surfaceContainerLow);
      expect(
        tester.getSize(find.byType(BottomSheet)).height,
        closeTo(800 * 0.60, 0.5),
      );
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('keyboard inset keeps the field and the footer hit-testable', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      var footer = 0;
      await tester.pumpWidget(
        scaledHost(
          sheetOpener(
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 100),
                const TextField(key: Key('field')),
                const SizedBox(height: 100),
                TextButton(onPressed: () => footer++, child: const Text('ok')),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byKey(const Key('field'))).bottom,
        lessThan(500),
      );
      expect(tester.getRect(find.text('ok')).bottom, lessThan(500));
      await tester.tap(find.byKey(const Key('field')));
      await tester.tap(find.text('ok'));
      expect(footer, 1);
    });

    for (final inset in [24.0, 48.0]) {
      testWidgets('bottom system inset $inset: footer fully visible and '
          'tappable above the bar', (tester) async {
        useWindow(tester, const Size(400, 800));
        tester.view.padding = FakeViewPadding(bottom: inset);
        tester.view.viewPadding = FakeViewPadding(bottom: inset);
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetViewPadding);
        var taps = 0;
        await tester.pumpWidget(
          scaledHost(
            sheetOpener(
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 100),
                  TextButton(onPressed: () => taps++, child: const Text('ok')),
                ],
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        final bottom = tester.getRect(find.byType(TextButton).last).bottom;
        expect(bottom, lessThanOrEqualTo(800 - inset - KSpace.x2 + 0.5));
        await tester.tap(find.text('ok'));
        expect(taps, 1);
      });
    }

    for (final (name, width) in [('dialog', 1200.0), ('sheet', 400.0)]) {
      testWidgets('returnFocus gets focus back when attached ($name)', (
        tester,
      ) async {
        useWindow(tester, Size(width, 800));
        final node = FocusNode();
        addTearDown(node.dispose);
        await tester.pumpWidget(
          scaledHost(
            Column(
              children: [
                Focus(focusNode: node, child: const Text('anchor')),
                sheetOpener(content: const Text('content'), returnFocus: node),
              ],
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(node.hasFocus, isFalse);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('content'), findsNothing);
        expect(node.hasFocus, isTrue);
      });
    }

    testWidgets('returnFocus whose widget left the tree is not focused', (
      tester,
    ) async {
      useWindow(tester, const Size(1200, 800));
      final node = FocusNode();
      addTearDown(node.dispose);
      final anchorShown = ValueNotifier(true);
      addTearDown(anchorShown.dispose);
      await tester.pumpWidget(
        scaledHost(
          Column(
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: anchorShown,
                builder: (_, shown, _) => shown
                    ? Focus(focusNode: node, child: const Text('anchor'))
                    : const SizedBox.shrink(),
              ),
              sheetOpener(content: const Text('content'), returnFocus: node),
            ],
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      anchorShown.value = false;
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('content'), findsNothing);
      expect(node.hasFocus, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('returnFocus that is not attached does nothing', (
      tester,
    ) async {
      useWindow(tester, const Size(1200, 800));
      final node = FocusNode();
      addTearDown(node.dispose);
      await tester.pumpWidget(
        scaledHost(
          sheetOpener(content: const Text('content'), returnFocus: node),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('content'), findsNothing);
      expect(node.hasFocus, isFalse);
      expect(tester.takeException(), isNull);
    });

    for (final (name, size) in [
      ('dialog', const Size(1200, 800)),
      ('sheet', const Size(400, 800)),
    ]) {
      testWidgets(
        'Esc closes and never reaches a shortcut above the route ($name)',
        (tester) async {
          useWindow(tester, size);
          var shell = 0;
          await tester.pumpWidget(
            MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              builder: (context, app) => CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () =>
                      shell++,
                },
                child: app!,
              ),
              home: Scaffold(body: sheetOpener(content: const Text('content'))),
            ),
          );
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          expect(
            find.byType(name == 'sheet' ? BottomSheet : Dialog),
            findsOneWidget,
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.text('content'), findsNothing);
          expect(shell, 0);
        },
      );
    }

    for (final (name, size) in [
      ('dialog', const Size(1200, 800)),
      ('sheet', const Size(400, 800)),
    ]) {
      testWidgets(
        'an autofocus in the content wins; Esc still closes ($name)',
        (tester) async {
          useWindow(tester, size);
          final node = FocusNode();
          addTearDown(node.dispose);
          await tester.pumpWidget(
            scaledHost(
              sheetOpener(
                content: KStartTile(
                  title: '45 phút',
                  semanticLabel: '45 phút',
                  onPressed: () {},
                  autofocus: true,
                  focusNode: node,
                ),
              ),
            ),
          );
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          expect(
            node.hasPrimaryFocus,
            isTrue,
            reason: '${FocusManager.instance.primaryFocus}',
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.text('45 phút'), findsNothing);
        },
      );
    }

    testWidgets('content without a focusable still holds focus for Esc', (
      tester,
    ) async {
      useWindow(tester, const Size(1200, 800));
      await tester.pumpWidget(
        scaledHost(sheetOpener(content: const Text('content'))),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'KModalEscScope');
    });

    testWidgets('dialog scrim comes from the dim token', (tester) async {
      useWindow(tester, const Size(1200, 800));
      await tester.pumpWidget(
        scaledHost(sheetOpener(content: const Text('content'))),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final scheme = Theme.of(tester.element(find.text('content'))).colorScheme;
      final barrier = tester.widget<ModalBarrier>(
        find.byType(ModalBarrier).last,
      );
      expect(barrier.color, scheme.scrim.withValues(alpha: KModalScrim.dim));
    });

    testWidgets('scrim tap closes the dialog', (tester) async {
      useWindow(tester, const Size(1200, 800));
      await tester.pumpWidget(
        scaledHost(sheetOpener(content: const Text('content'))),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('content'), findsNothing);
    });
  });

  testWidgets('a full height sheet follows the theme\'s status bar icons', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 873);
    tester.view.viewPadding = const FakeViewPadding(top: 24);
    tester.view.padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.reset);
    final brightness = ValueNotifier(Brightness.light);
    addTearDown(brightness.dispose);
    late BuildContext page;
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: brightness,
        builder: (_, value, _) => MaterialApp(
          theme: buildHilodyTheme(brightness: value),
          themeAnimationDuration: Duration.zero,
          // As the app does, over every route.
          builder: (_, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: value == Brightness.dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            child: child!,
          ),
          home: Builder(
            builder: (context) {
              page = context;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    unawaited(
      showKSheet<void>(
        page,
        fixedHeight: true,
        maxHeightFraction: 1,
        builder: (_) => const Text('over'),
      ),
    );
    await tester.pumpAndSettle();
    Brightness? icons() => SystemChrome.latestStyle?.statusBarIconBrightness;
    expect(icons(), Brightness.dark);
    brightness.value = Brightness.dark;
    await tester.pumpAndSettle();
    expect(icons(), Brightness.light);
  });
}
