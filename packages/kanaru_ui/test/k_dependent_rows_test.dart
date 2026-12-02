import 'dart:ui' show SemanticsFlag;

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
    expect(find.semantics.byFlag(SemanticsFlag.isTextField), findsNothing);
    handle.dispose();
  });

  testWidgets('shown: built and in the tree', (tester) async {
    await tester.pumpWidget(_host(visible: true));
    expect(find.byKey(const Key('dep')), findsOneWidget);
    expect(tester.getSize(find.byType(KDependentRows)).height, greaterThan(0));
  });

  testWidgets('opening grows downward: top stays at the widget top', (
    tester,
  ) async {
    await tester.pumpWidget(_host(visible: false));
    await tester.pumpWidget(_host(visible: true));
    await tester.pump(KMotion.normal ~/ 4);
    final top = tester.getTopLeft(find.byType(KDependentRows)).dy;
    expect(tester.getTopLeft(find.byKey(const Key('dep'))).dy, top);
    await tester.pumpAndSettle();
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
    expect(find.semantics.byFlag(SemanticsFlag.isTextField), findsNothing);
    final focusNode = Focus.of(tester.element(find.byType(EditableText)));
    expect(focusNode.canRequestFocus, isFalse);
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

  testWidgets('caller-owned value survives a hide and show round trip', (
    tester,
  ) async {
    // The rows are unbuilt while hidden, so only state the caller owns lives on.
    final controller = TextEditingController(text: 'kept');
    addTearDown(controller.dispose);
    Widget build(bool v) => MaterialApp(
      home: Scaffold(
        body: KDependentRows(
          visible: v,
          child: TextField(controller: controller),
        ),
      ),
    );
    await tester.pumpWidget(build(true));
    await tester.pumpWidget(build(false));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.pumpWidget(build(true));
    await tester.pumpAndSettle();
    expect(find.text('kept'), findsOneWidget);
  });
}
