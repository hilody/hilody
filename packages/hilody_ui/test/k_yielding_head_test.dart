import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const head = ValueKey('head');
  const child = ValueKey('body');

  Future<void> pump(
    WidgetTester tester, {
    required double childHeight,
    bool withHead = true,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200, maxWidth: 300),
            child: KYieldingHead(
              head: withHead
                  ? const SingleChildScrollView(
                      key: head,
                      child: SizedBox(height: 150),
                    )
                  : null,
              child: SizedBox(
                key: child,
                height: childHeight,
                child: const TextField(expands: true, maxLines: null),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('the head gets all the child leaves', (tester) async {
    await pump(tester, childHeight: 50);
    expect(tester.getSize(find.byKey(head)).height, 150);
    expect(tester.getSize(find.byKey(child)).height, 50);
    expect(tester.getSize(find.byType(KYieldingHead)).height, 200);

    await pump(tester, childHeight: 120);
    expect(tester.getSize(find.byKey(head)).height, 80);
    expect(tester.getSize(find.byKey(child)).height, 120);
  });

  testWidgets('a child taller than the room is cut to it', (tester) async {
    await pump(tester, childHeight: 400);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byKey(child)).height, 200);
  });

  testWidgets('the child keeps its state when the head goes', (tester) async {
    await pump(tester, childHeight: 50);
    final state = tester.state(find.byType(EditableText));
    await pump(tester, childHeight: 50, withHead: false);
    expect(tester.state(find.byType(EditableText)), same(state));
  });
}
