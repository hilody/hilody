import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

LinearProgressIndicator _bar(WidgetTester tester) =>
    tester.widget(find.byType(LinearProgressIndicator));

Widget _wrap(KProgressBar bar, {bool reduceMotion = false}) =>
    host(SizedBox(width: 300, child: bar), reduceMotion: reduceMotion);

void main() {
  testWidgets('reads its label and the value', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrap(const KProgressBar(value: 0.5, semanticLabel: 'Đang tải bài')),
    );
    final node = tester.getSemantics(find.bySemanticsLabel('Đang tải bài'));
    expect(node.value, '50%');
    handle.dispose();
  });

  testWidgets('an unknown total has a label and no value', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrap(const KProgressBar(semanticLabel: 'Đang tải bài')),
    );
    final node = tester.getSemantics(find.bySemanticsLabel('Đang tải bài'));
    expect(node.value, '');
    expect(_bar(tester).value, isNull);
    handle.dispose();
  });

  testWidgets('a value change moves the bar over time, not at once', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(const KProgressBar(value: 0.2, semanticLabel: 'x')),
    );
    await tester.pumpWidget(
      _wrap(const KProgressBar(value: 0.8, semanticLabel: 'x')),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final mid = _bar(tester).value!;
    expect(mid, inInclusiveRange(0.2, 0.8));
    expect(mid, isNot(0.8));
    await tester.pumpAndSettle();
    expect(_bar(tester).value, closeTo(0.8, 1e-9));
  });

  testWidgets('reduced motion: the value jumps', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const KProgressBar(value: 0.2, semanticLabel: 'x'),
        reduceMotion: true,
      ),
    );
    await tester.pumpWidget(
      _wrap(
        const KProgressBar(value: 0.8, semanticLabel: 'x'),
        reduceMotion: true,
      ),
    );
    expect(_bar(tester).value, 0.8);
  });

  testWidgets('reduced motion: an unknown total is a still partial bar', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(const KProgressBar(semanticLabel: 'x'), reduceMotion: true),
    );
    expect(_bar(tester).value, KProgressBar.stillFill);
  });

  testWidgets('error paints the bar in the error colour', (tester) async {
    await tester.pumpWidget(
      _wrap(const KProgressBar(value: 0.4, error: true, semanticLabel: 'x')),
    );
    final scheme = Theme.of(tester.element(find.byType(KProgressBar)))
        .colorScheme;
    expect(_bar(tester).color, scheme.error);
    await tester.pumpWidget(
      _wrap(const KProgressBar(value: 0.4, semanticLabel: 'x')),
    );
    expect(_bar(tester).color, scheme.primary);
  });

  testWidgets('error with an unknown total is a still bar, even with motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(const KProgressBar(error: true, semanticLabel: 'x')),
    );
    expect(_bar(tester).value, KProgressBar.stillFill);
    // Nothing is left running.
    await tester.pumpAndSettle();
    expect(_bar(tester).value, KProgressBar.stillFill);
  });

  testWidgets('a thin bar is as thick as asked', (tester) async {
    await tester.pumpWidget(_wrap(const KProgressBar(value: 0.4)));
    expect(_bar(tester).minHeight, 4);
    await tester.pumpWidget(
      _wrap(const KProgressBar(value: 0.4, thickness: 2)),
    );
    expect(_bar(tester).minHeight, 2);
  });

  testWidgets('without a label only the value is read', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_wrap(const KProgressBar(value: 0.4)));
    final node = tester.getSemantics(find.byType(KProgressBar));
    expect(node.value, '40%');
    expect(node.label, '');
    handle.dispose();
  });

  testWidgets('an unknown total that is not an error keeps running', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const KProgressBar(semanticLabel: 'x')));
    expect(_bar(tester).value, isNull);
  });
}
