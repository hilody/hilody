import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

Widget _host({required bool visible, bool reduce = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduce),
    child: Scaffold(
      body: Column(
        children: [
          const Text('Parent'),
          KDependentRows(
            visible: visible,
            child: const TextField(key: Key('dep')),
          ),
        ],
      ),
    ),
  ),
);

void main() {
  testWidgets('hidden: not built, not focusable, not in semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host(visible: false));
    expect(find.byKey(const Key('dep')), findsNothing);
    expect(find.byType(EditableText), findsNothing);
    handle.dispose();
  });

  testWidgets('shown: built and in the tree', (tester) async {
    await tester.pumpWidget(_host(visible: true));
    expect(find.byKey(const Key('dep')), findsOneWidget);
    expect(tester.getSize(find.byType(KDependentRows)).height, greaterThan(0));
  });

  testWidgets('animates open and closed', (tester) async {
    await tester.pumpWidget(_host(visible: false));
    await tester.pumpWidget(_host(visible: true));
    await tester.pump(KMotion.normal ~/ 2);
    final mid = tester.getSize(find.byType(KDependentRows)).height;
    await tester.pumpAndSettle();
    final full = tester.getSize(find.byType(KDependentRows)).height;
    expect(mid, greaterThan(0));
    expect(mid, lessThan(full));

    await tester.pumpWidget(_host(visible: false));
    await tester.pump(KMotion.normal ~/ 2);
    // Still on its way out but already out of focus and semantics.
    expect(find.byKey(const Key('dep')), findsOneWidget);
    expect(
      tester.widget<ExcludeFocus>(find.byType(ExcludeFocus).last).excluding,
      isTrue,
    );
    expect(
      tester
          .widget<ExcludeSemantics>(find.byType(ExcludeSemantics).last)
          .excluding,
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dep')), findsNothing);
  });

  testWidgets('reduced motion: instant', (tester) async {
    await tester.pumpWidget(_host(visible: false, reduce: true));
    await tester.pumpWidget(_host(visible: true, reduce: true));
    await tester.pump();
    expect(find.byKey(const Key('dep')), findsOneWidget);
    final full = tester.getSize(find.byType(KDependentRows)).height;
    expect(full, greaterThan(0));
    await tester.pumpWidget(_host(visible: false, reduce: true));
    await tester.pump();
    expect(find.byKey(const Key('dep')), findsNothing);
  });

  testWidgets('child state is the caller\'s: value survives a round trip', (
    tester,
  ) async {
    const value = 'kept';
    Widget build(bool v) => MaterialApp(
      home: Scaffold(
        body: KDependentRows(visible: v, child: Text(value)),
      ),
    );
    await tester.pumpWidget(build(true));
    await tester.pumpWidget(build(false));
    await tester.pumpAndSettle();
    expect(find.text('kept'), findsNothing);
    await tester.pumpWidget(build(true));
    await tester.pumpAndSettle();
    expect(find.text('kept'), findsOneWidget);
  });
}
