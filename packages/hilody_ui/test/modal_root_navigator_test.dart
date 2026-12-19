import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/finders.dart';
import 'support/host.dart';

/// A page on a nested navigator (a tab) under the app's root navigator.
class _Tab {
  final nestedKey = GlobalKey<NavigatorState>();

  Widget build(Widget Function(BuildContext context) opener) => host(
    Navigator(
      key: nestedKey,
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => opener(context),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

/// True when [content] sits on the root navigator, not the nested one.
bool _onRoot(WidgetTester tester, Finder content) {
  final context = tester.element(content);
  return identical(
    Navigator.of(context),
    Navigator.of(context, rootNavigator: true),
  );
}

const _options = [
  SelectionOption<int>(value: 1, title: Text('One')),
  SelectionOption<int>(value: 2, title: Text('Two')),
];

final _longHint = List.filled(30, 'Một câu giải thích khá dài.').join(' ');

void main() {
  Future<void> expectRootThenBack(
    WidgetTester tester,
    Widget Function(BuildContext) opener,
    String content, {
    Size size = const Size(400, 800),
    Future<void> Function()? open,
  }) async {
    useWindow(tester, size);
    final tab = _Tab();
    await tester.pumpWidget(tab.build(opener));
    await (open ?? () => tester.tap(find.text('open')))();
    await tester.pumpAndSettle();
    expect(find.text(content), findsOneWidget);
    expect(_onRoot(tester, find.text(content)), isTrue);
    // The tab's own stack holds only its page.
    expect(tab.nestedKey.currentState!.canPop(), isFalse);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(content), findsNothing);
    expect(find.text('open'), findsOneWidget);
  }

  testWidgets('showKSheet defaults to the root navigator, Back closes it', (
    tester,
  ) async {
    await expectRootThenBack(tester, (c) {
      showKSheet<void>(c, builder: (_) => const Text('content'));
      return const SizedBox();
    }, 'content');
  });

  testWidgets('showKSheet with useRootNavigator false stays on the tab', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final tab = _Tab();
    await tester.pumpWidget(
      tab.build((c) {
        showKSheet<void>(
          c,
          useRootNavigator: false,
          builder: (_) => const Text('content'),
        );
        return const SizedBox();
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(_onRoot(tester, find.text('content')), isFalse);
    expect(tab.nestedKey.currentState!.canPop(), isTrue);

    // Back reaches the tab's navigator first, as the app's shell routes it.
    tab.nestedKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('content'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('showKSheet dialog form (desktop window) is on the root '
      'navigator', (tester) async {
    useWindow(tester, const Size(1300, 800));
    final tab = _Tab();
    await tester.pumpWidget(
      tab.build((c) {
        showKSheet<void>(c, builder: (_) => const Text('content'));
        return const SizedBox();
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(_onRoot(tester, find.text('content')), isTrue);
    expect(tab.nestedKey.currentState!.canPop(), isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('content'), findsNothing);
  });

  testWidgets('selection picker sheet is on the root navigator', (
    tester,
  ) async {
    await expectRootThenBack(tester, (c) {
      showSelectionPicker<int>(
        c,
        options: _options,
        selected: 1,
        title: const Text('Pick'),
      );
      return const SizedBox();
    }, 'Two');
  });

  testWidgets('multi selection picker sheet is on the root navigator', (
    tester,
  ) async {
    await expectRootThenBack(tester, (c) {
      showMultiSelectionPicker<int>(
        c,
        title: const Text('Multi'),
        options: _options,
        cancelLabel: 'Cancel',
        confirmLabel: (_) => 'Done',
      );
      return const SizedBox();
    }, 'Two');
  });

  testWidgets('slider sheet is on the root navigator', (tester) async {
    await expectRootThenBack(tester, (c) {
      showSliderSheet(
        c,
        title: const Text('Slider title'),
        sliders: [
          KStopSliderSpec<int>(
            stops: const [0, 100, 200],
            value: 100,
            liveLabel: (v) => '$v KB',
            minLabel: 'Tắt',
            maxLabel: '200 KB',
            onCommitted: (_) {},
          ),
        ],
      );
      return const SizedBox();
    }, 'Slider title');
  });

  testWidgets('long hint sheet is on the root navigator', (tester) async {
    useWindow(tester, const Size(400, 800));
    final tab = _Tab();
    await tester.pumpWidget(
      host(
        Navigator(
          key: tab.nestedKey,
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (_) => Center(
              child: KHelpIcon(
                message: _longHint,
                tooltip: 'Giải thích',
                title: 'Thư mục nhạc',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(_onRoot(tester, find.byType(BottomSheet)), isTrue);
    expect(tab.nestedKey.currentState!.canPop(), isFalse);
  });
}
