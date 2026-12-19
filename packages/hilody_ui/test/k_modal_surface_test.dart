import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/k_modal_surface.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

/// A root navigator whose home is a nested navigator holding the opener.
Widget _nestedHost(Widget Function(BuildContext) opener) => MaterialApp(
  key: UniqueKey(),
  theme: buildHilodyTheme(brightness: Brightness.light),
  home: Navigator(
    key: const Key('nested'),
    onGenerateRoute: (_) => MaterialPageRoute<void>(
      builder: (context) => Scaffold(body: opener(context)),
    ),
  ),
);

Widget _button(void Function(BuildContext) onTap) => Builder(
  builder: (c) =>
      TextButton(onPressed: () => onTap(c), child: const Text('open')),
);

void main() {
  testWidgets('dialog card insets rows and honours its size box', (
    tester,
  ) async {
    useWindow(tester, const Size(900, 900));
    KRowEdges? edges;
    await tester.pumpWidget(
      host(
        _button(
          (c) => kShowDialogCard<void>(
            c,
            maxWidth: 300,
            maxHeight: 200,
            minHeight: 120,
            builder: (_) => Builder(
              builder: (context) {
                edges = KRowEdgesScope.maybeOf(context);
                return const SizedBox(
                  key: Key('body'),
                  width: 900,
                  height: 900,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(edges, KRowEdges.inset);
    expect(find.byType(Dialog), findsOneWidget);
    final box = tester.getSize(
      find
          .descendant(
            of: find.byType(Dialog),
            matching: find.byType(ConstrainedBox),
          )
          .first,
    );
    expect(box.width, 300);
    expect(box.height, 200);
    final card = find.ancestor(
      of: find.byKey(const Key('body')),
      matching: find.byType(Material),
    );
    expect(tester.getSize(card.first).height, 200);
  });

  testWidgets('bottom sheet is full bleed, fixed height fills maxHeight', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    KRowEdges? edges;
    await tester.pumpWidget(
      host(
        _button(
          (c) => kShowBottomSheet<void>(
            c,
            maxHeightFraction: 0.5,
            fixedHeight: true,
            builder: (_) => Builder(
              builder: (context) {
                edges = KRowEdgesScope.maybeOf(context);
                return const SizedBox.expand(key: Key('body'));
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(edges, KRowEdges.fullBleed);
    // The drag handle takes its share of maxHeight.
    final height = tester.getSize(find.byKey(const Key('body'))).height;
    expect(height, greaterThan(300));
    expect(height, lessThan(400));
  });

  testWidgets('bottom sheet shrinks with the keyboard; bottomGap sits under', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        _button(
          (c) => kShowBottomSheet<void>(
            c,
            maxHeightFraction: 700 / 800,
            fixedHeight: true,
            bottomGap: 0,
            builder: (_) => const SizedBox.expand(key: Key('body')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final before = tester.getSize(find.byKey(const Key('body'))).height;
    expect(tester.getBottomLeft(find.byKey(const Key('body'))).dy, 800);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final after = tester.getSize(find.byKey(const Key('body'))).height;
    expect(after, lessThan(before));
    expect(tester.getBottomLeft(find.byKey(const Key('body'))).dy, 500);
  });

  for (final inset in [0.0, 24.0, 48.0]) {
    testWidgets('bottom sheet clears a $inset dp system bar by the gap', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      tester.view.padding = FakeViewPadding(bottom: inset);
      tester.view.viewPadding = FakeViewPadding(bottom: inset);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      await tester.pumpWidget(
        host(
          _button(
            (c) => kShowBottomSheet<void>(
              c,
              maxHeightFraction: 1.0,
              fixedHeight: true,
              builder: (_) => const SizedBox.expand(key: Key('body')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // A full-height sheet neither overflows nor reaches under the bar.
      expect(tester.takeException(), isNull);
      expect(
        tester.getBottomLeft(find.byKey(const Key('body'))).dy,
        800 - inset - KSpace.x2,
      );
    });
  }

  group('content of a sheet that cleared the system bar', () {
    void bar(WidgetTester tester, double inset) {
      useWindow(tester, const Size(400, 800));
      tester.view.padding = FakeViewPadding(bottom: inset);
      tester.view.viewPadding = FakeViewPadding(bottom: inset);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
    }

    testWidgets('sees no bottom inset', (tester) async {
      bar(tester, 48);
      double? seen;
      await tester.pumpWidget(
        host(
          _button(
            (c) => kShowBottomSheet<void>(
              c,
              maxHeightFraction: 0.75,
              builder: (context) {
                seen = MediaQuery.paddingOf(context).bottom;
                return const SizedBox(height: 50);
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(seen, 0);
    });

    testWidgets('a toast sits inside its strip and its action is tappable', (
      tester,
    ) async {
      bar(tester, 48);
      var undone = 0;
      await tester.pumpWidget(
        host(
          _button(
            (c) => kShowBottomSheet<void>(
              c,
              maxHeightFraction: 0.75,
              builder: (_) => KSheetToastHost(
                child: Builder(
                  builder: (context) => SizedBox(
                    width: double.infinity,
                    height: 200,
                    child: TextButton(
                      onPressed: () => KSheetToastHost.show(
                        context,
                        'Đã đặt Neon về gốc plugin.',
                        actionLabel: 'Hoàn tác',
                        onAction: () => undone++,
                      ),
                      child: const Text('reset'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('reset'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Hoàn tác'));
      expect(undone, 1);
    });

    testWidgets('a lazy list has no blank tail', (tester) async {
      bar(tester, 48);
      await tester.pumpWidget(
        host(
          _button(
            (c) => kShowBottomSheet<void>(
              c,
              maxHeightFraction: 700 / 800,
              builder: (_) => KSheetLazyList(
                heightFactor: 0.5,
                itemCount: 40,
                itemBuilder: (_, i) => SizedBox(height: 40, child: Text('r$i')),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final list = find.byType(ListView);
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)),
          )
          .position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.text('r39')).bottom,
        closeTo(tester.getRect(list).bottom, 0.5),
      );
    });
  });

  testWidgets('keyboard open: the system bar is not added on top of it', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    tester.view.padding = const FakeViewPadding(bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    await tester.pumpWidget(
      host(
        _button(
          (c) => kShowBottomSheet<void>(
            c,
            maxHeightFraction: 700 / 800,
            fixedHeight: true,
            builder: (_) => const SizedBox.expand(key: Key('body')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // The embedder reports no padding while the keyboard covers the bar.
    tester.view.padding = FakeViewPadding.zero;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(find.byKey(const Key('body'))).dy,
      800 - 300 - KSpace.x2,
    );
  });

  testWidgets('both default to the root navigator, false stays nested', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    Future<void> openWith(void Function(BuildContext) open) async {
      await tester.pumpWidget(_nestedHost((_) => _button(open)));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    for (final root in [true, false]) {
      for (final sheet in [true, false]) {
        await openWith((c) {
          Widget b(BuildContext _) => const Text('content');
          if (sheet) {
            root
                ? kShowBottomSheet<void>(c, builder: b, maxHeightFraction: 0.4)
                : kShowBottomSheet<void>(
                    c,
                    builder: b,
                    maxHeightFraction: 0.4,
                    useRootNavigator: false,
                  );
          } else {
            root
                ? kShowDialogCard<void>(c, builder: b, maxWidth: 300)
                : kShowDialogCard<void>(
                    c,
                    builder: b,
                    maxWidth: 300,
                    useRootNavigator: false,
                  );
          }
        });
        final context = tester.element(find.text('content'));
        expect(
          identical(
            Navigator.of(context),
            Navigator.of(context, rootNavigator: true),
          ),
          root,
          reason: 'sheet=$sheet root=$root',
        );
        expect(find.text('content'), findsOneWidget);
        Navigator.of(context).pop();
        await tester.pumpAndSettle();
        expect(find.text('content'), findsNothing);
        expect(find.text('open'), findsOneWidget);
      }
    }
  });

  testWidgets('focus returns after close only while the node is attached', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      host(
        Focus(
          focusNode: node,
          child: _button(
            (c) => kReturnFocusAfter<void>(
              kShowDialogCard<void>(
                c,
                builder: (_) => const Text('content'),
                maxWidth: 300,
              ),
              node,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(node.hasFocus, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(node.hasFocus, isTrue);

    // Detached node: no throw, no focus.
    final detached = FocusNode();
    addTearDown(detached.dispose);
    await kReturnFocusAfter<int>(Future.value(1), detached);
    await tester.pump();
    expect(detached.hasFocus, isFalse);
    expect(await kReturnFocusAfter<int>(Future.value(2), null), 2);
  });
}
