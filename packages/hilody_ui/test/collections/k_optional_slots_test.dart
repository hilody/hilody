import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/collections/k_optional_slots.dart';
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

  for (final width in [220.0, 360.0, 412.0]) {
    testWidgets('a long mark at 200% leaves no stray dot, width $width', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          Center(
            child: SizedBox(
              width: width,
              child: card(mark: const Text('Waiting to sign in again')),
            ),
          ),
          textScale: 2,
        ),
      );
      final line = tester.renderObject<RenderBox>(find.byType(KLeadingLine));
      final box = line.localToGlobal(Offset.zero) & line.size;
      final cardRight = tester.getRect(find.byType(KMediaCard)).right;
      expect(box.right, lessThanOrEqualTo(cardRight));
      final dot = tester.renderObject<RenderBox>(find.text(' · '));
      final rest = tester.renderObject<RenderBox>(find.text('Divide'));
      // Both or neither, and whatever is drawn stays in the line.
      expect(line.paintsChild(rest), line.paintsChild(dot));
      for (final finder in [
        find.text('Waiting to sign in again'),
        if (line.paintsChild(dot)) ...[find.text(' · '), find.text('Divide')],
      ]) {
        expect(tester.getRect(finder).right, lessThanOrEqualTo(box.right));
      }
      if (line.paintsChild(dot)) {
        expect(
          tester.getSize(find.text('Divide')).width,
          greaterThanOrEqualTo(dot.size.width),
        );
      }
      final semantics = tester.ensureSemantics();
      expect(
        tester.getSemantics(find.text('Perfect')).label,
        contains('Divide'),
      );
      semantics.dispose();
    });
  }

  testWidgets('room for the dot alone draws no dot', (tester) async {
    Widget sized(double width) =>
        app(card(mark: SizedBox(width: width, height: 10)));
    await tester.pumpWidget(sized(10));
    final dot = tester.getSize(find.text(' · ')).width;
    await tester.pumpWidget(sized(1000));
    final full = tester.getSize(find.byType(KLeadingLine)).width;
    final line = tester.renderObject<RenderBox>(find.byType(KLeadingLine));
    for (final (left, drawn) in [(1.5 * dot, false), (2.5 * dot, true)]) {
      await tester.pumpWidget(sized(full - left));
      expect(
        line.paintsChild(tester.renderObject(find.text(' · '))),
        drawn,
        reason: 'left=$left',
      );
    }
  });

  testWidgets('a mark learns when its row is highlighted', (tester) async {
    // One instance, so only the inherited value can rebuild it.
    final mark = Builder(
      builder: (context) =>
          Text('highlighted ${KMediaRowHighlight.of(context)}'),
    );
    for (final (current, selected) in [
      (false, false),
      (true, false),
      (false, false),
      (false, true),
    ]) {
      await tester.pumpWidget(
        app(
          KMediaCard(
            title: 'Perfect',
            line3Leading: mark,
            current: current,
            selected: selected,
            onTap: () {},
          ),
        ),
      );
      expect(find.text('highlighted ${current || selected}'), findsOneWidget);
    }
    await tester.pumpWidget(app(mark));
    expect(find.text('highlighted false'), findsOneWidget);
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
