import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  Widget block(VoidCallback? onPressed) => Center(
    child: KPressDim(
      onPressed: onPressed,
      radius: KRadius.xs,
      semanticLabel: 'Lyrics',
      semanticHint: 'Open the lyrics screen',
      child: const SizedBox(width: 200, height: 60, child: Text('a line')),
    ),
  );

  double opacity(WidgetTester tester) => tester
      .widget<Opacity>(
        find.ancestor(of: find.text('a line'), matching: find.byType(Opacity)),
      )
      .opacity;

  testWidgets('dims while held down and keeps its size, then taps', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(host(block(() => taps++)));
    final rect = tester.getRect(find.text('a line'));
    expect(opacity(tester), 1);
    final g = await tester.startGesture(tester.getCenter(find.text('a line')));
    await tester.pump(const Duration(milliseconds: 150));
    expect(opacity(tester), 0.6);
    expect(tester.getRect(find.text('a line')), rect);
    await g.up();
    await tester.pump();
    expect(opacity(tester), 1);
    expect(taps, 1);
  });

  testWidgets('a press that slides away dims no more and does not tap', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(host(block(() => taps++)));
    final g = await tester.startGesture(tester.getCenter(find.text('a line')));
    await tester.pump(const Duration(milliseconds: 150));
    await g.moveBy(const Offset(0, 200));
    await g.up();
    await tester.pump();
    expect(opacity(tester), 1);
    expect(taps, 0);
  });

  testWidgets('one button with a hint; the keyboard reaches it', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(host(block(() => taps++)));
    expect(
      tester.getSemantics(find.byType(KPressDim)),
      isSemantics(
        label: 'Lyrics',
        isButton: true,
        isEnabled: true,
        isFocusable: true,
        hasTapAction: true,
        onTapHint: 'Open the lyrics screen',
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('without a callback it is inert', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(block(null)));
    final g = await tester.startGesture(tester.getCenter(find.text('a line')));
    await tester.pump(const Duration(milliseconds: 150));
    expect(opacity(tester), 1);
    await g.up();
    expect(
      tester.getSemantics(find.byType(KPressDim)),
      isSemantics(isButton: true, isEnabled: false, hasTapAction: false),
    );
    handle.dispose();
  });
}
