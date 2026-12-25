import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget app(Widget child, {double textScale = 1}) => MaterialApp(
    theme: buildHilodyTheme(brightness: Brightness.light),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: Center(child: SizedBox(width: 400, child: child)),
      ),
    ),
  );

  KMediaCard card({Widget? mark, String? line3 = 'Divide'}) => KMediaCard(
    title: 'Perfect',
    line2: 'Ed Sheeran',
    line3: line3,
    line3Leading: mark,
    onTap: () {},
  );

  testWidgets('a mark that draws nothing takes no room and no dot', (
    tester,
  ) async {
    await tester.pumpWidget(app(card()));
    final plain = tester.getTopLeft(find.text('Divide'));
    await tester.pumpWidget(app(card(mark: const SizedBox.shrink())));
    expect(tester.getTopLeft(find.text('Divide')), plain);
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.text('Perfect')).label,
      isNot(contains('·')),
    );
    semantics.dispose();
  });

  testWidgets('a drawn mark leads the line, then the dot, then the text', (
    tester,
  ) async {
    await tester.pumpWidget(app(card()));
    final plain = tester.getTopLeft(find.text('Divide')).dx;
    await tester.pumpWidget(app(card(mark: const Text('Offline'))));
    final mark = tester.getRect(find.text('Offline'));
    final dot = tester.getRect(find.text(' · '));
    final rest = tester.getRect(find.text('Divide'));
    expect(mark.left, plain);
    expect(dot.left, mark.right);
    expect(rest.left, dot.right);
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.text('Perfect')).label,
      contains('Offline'),
    );
    semantics.dispose();
  });

  testWidgets('with an empty third line the mark stands alone', (tester) async {
    await tester.pumpWidget(
      app(card(mark: const Text('Offline'), line3: null)),
    );
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text(' · '), findsNothing);
  });

  testWidgets('long text at 200 percent stays on one line in the card', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        card(mark: const Text('Offline'), line3: 'A very long album name ' * 9),
        textScale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.textContaining('A very long')).right,
      lessThanOrEqualTo(tester.getRect(find.byType(KMediaCard)).right),
    );
  });

  testWidgets('a mark takes no tap and no keyboard focus', (tester) async {
    var taps = 0;
    var rowTaps = 0;
    await tester.pumpWidget(
      app(
        KMediaCard(
          title: 'Perfect',
          line2: 'Ed Sheeran',
          line3Leading: TextButton(
            onPressed: () => taps++,
            child: const Text('Offline'),
          ),
          onTap: () => rowTaps++,
        ),
      ),
    );
    final node = Focus.of(tester.element(find.text('Offline')));
    node.requestFocus();
    await tester.pump();
    expect(node.hasFocus, isFalse);
    await tester.tap(find.text('Offline'), warnIfMissed: false);
    expect(taps, 0);
    expect(rowTaps, 1);
  });

  testWidgets('a detail status keeps room only when it draws', (tester) async {
    KDetailHero hero(Widget? status) => KDetailHero(
      coverBuilder: (context, side, radius) => const SizedBox.shrink(),
      title: 'Road Trip',
      actions: const SizedBox(height: 40),
      status: status,
    );
    Future<double> height(Widget? status) async {
      await tester.pumpWidget(app(Column(children: [hero(status)])));
      return tester.getSize(find.byType(KDetailHero)).height;
    }

    final plain = await height(null);
    expect(await height(const SizedBox.shrink()), plain);
    expect(await height(const SizedBox(height: 48)), plain + 48 + KSpace.x3);
  });
}
