import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

Finder _card(int i) => find.byWidgetPredicate(
  (w) => w is KSeekStyleCard && w.title == 'Style $i',
  description: 'the card Style $i',
);

/// The grid of tiles ("see all"), two columns at this width.
Widget _grid(List<int> chosen, {required bool tiles}) => host(
  Column(
    children: [
      KPreviewCardGroup<int>(
        tiles: tiles,
        chooseOnArrows: !tiles,
        selected: 2,
        onChanged: chosen.add,
        options: [
          for (var i = 0; i < 6; i++)
            KPreviewOption<int>(
              value: i,
              preview: const SizedBox.shrink(),
              title: 'Style $i',
            ),
        ],
      ),
      TextButton(onPressed: () {}, child: const Text('after')),
    ],
  ),
);

void main() {
  testWidgets('the grid of tiles is one Tab stop on the chosen one; arrows go '
      'by column, Home and End to the ends', (tester) async {
    useWindow(tester, const Size(400, 900));
    await tester.pumpWidget(_grid([], tiles: true));
    await tester.pumpAndSettle();
    bool focused(int i) =>
        tester.widget<KSeekStyleCard>(_card(i)).focusNode!.hasPrimaryFocus;
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.tab);
    expect(focused(2), isTrue);
    await press(LogicalKeyboardKey.arrowDown);
    expect(focused(4), isTrue);
    await press(LogicalKeyboardKey.home);
    expect(focused(0), isTrue);
    await press(LogicalKeyboardKey.end);
    expect(focused(5), isTrue);
    await press(LogicalKeyboardKey.arrowUp);
    expect(focused(3), isTrue);
    await press(LogicalKeyboardKey.tab);
    expect(
      Focus.of(tester.element(find.text('after'))).hasPrimaryFocus,
      isTrue,
    );
  });

  testWidgets('an arrow with a modifier held is left to the app', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 900));
    final chosen = <int>[];
    await tester.pumpWidget(_grid(chosen, tiles: false));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    for (final held in [
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.metaLeft,
    ]) {
      await tester.sendKeyDownEvent(held);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(held);
      await tester.pumpAndSettle();
    }
    expect(chosen, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(chosen, hasLength(1));
  });
}
