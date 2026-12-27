import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final (width, below) in [(600.0, false), (200.0, true)]) {
    testWidgets('KMinTextRow in $width: actions below = $below', (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Material(
            child: Center(
              child: SizedBox(
                width: width,
                child: const KMinTextRow(
                  leading: SizedBox.square(dimension: 32),
                  text: Text('Something to say'),
                  actions: [
                    SizedBox(key: Key('a'), width: 110, height: 40),
                    SizedBox(key: Key('b'), width: 110, height: 40),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull);
      final a = t.getRect(find.byKey(const Key('a')));
      final b = t.getRect(find.byKey(const Key('b')));
      final text = t.getRect(find.text('Something to say'));
      final row = t.getRect(find.byType(KMinTextRow));
      expect(a.top >= text.bottom, below);
      // Too narrow for both side by side: they wrap, still at the end edge.
      expect(b.top >= a.bottom, below);
      expect(b.right, row.right);
      expect(a.left, greaterThanOrEqualTo(row.left));
    });
  }

  testWidgets('KFloatingOverBody floats over the body end', (t) async {
    var padding = 0.0;
    var builds = 0;
    final body = Builder(
      builder: (context) {
        builds++;
        return const ColoredBox(key: Key('body'), color: Color(0xFF000000));
      },
    );
    final reader = Builder(
      builder: (context) {
        padding = MediaQuery.paddingOf(context).bottom;
        return body;
      },
    );
    Future<void> pump(double height) => t.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300,
            height: height,
            child: KFloatingOverBody(
              body: reader,
              bottom: const SizedBox(key: Key('bottom'), height: 100),
              floating: const SizedBox(key: Key('floating'), height: 60),
            ),
          ),
        ),
      ),
    );
    await pump(500);
    final bottom = t.getRect(find.byKey(const Key('bottom')));
    final floating = t.getRect(find.byKey(const Key('floating')));
    final area = t.getRect(find.byKey(const Key('body')));
    expect(padding, 60);
    expect(area.bottom, bottom.top);
    expect(floating.bottom, bottom.top);
    final before = builds;
    await pump(400);
    expect(builds, before);
  });
}
