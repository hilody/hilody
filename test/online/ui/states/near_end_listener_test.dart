import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/ui/states/near_end_listener.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late int calls;
  setUp(() => calls = 0);

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: NearEndListener(onNearEnd: () => calls++, child: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a rebuild asks once for a list shorter than the window', (
    tester,
  ) async {
    Widget list() => ListView(children: const [SizedBox(height: 50)]);
    await pump(tester, list());
    calls = 0;
    await pump(tester, list());
    expect(calls, 1);
  });

  testWidgets('a list that is gone is not looked at', (tester) async {
    await pump(tester, ListView(children: const [SizedBox(height: 50)]));
    calls = 0;
    await pump(tester, const SizedBox());
    expect(calls, 0);
  });

  testWidgets('a short list inside a long one does not stand for it', (
    tester,
  ) async {
    Widget nested(double row) => ListView(
      children: [
        SizedBox(
          height: 100,
          child: ListView(children: [SizedBox(height: row)]),
        ),
        const SizedBox(height: 5000),
      ],
    );
    await pump(tester, nested(110));
    // The inner list reports last, then nothing changes.
    await pump(tester, nested(120));
    calls = 0;
    await pump(tester, nested(120));
    expect(calls, 0);
  });
}
