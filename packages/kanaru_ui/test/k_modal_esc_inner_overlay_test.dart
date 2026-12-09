import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

const _body = ValueKey('sheet-body');

Widget _opener(Widget Function() content) => Builder(
  builder: (context) => TextButton(
    onPressed: () => showKSideSheet<void>(
      context,
      builder: (_) => KSheetToastHost(
        child: Container(key: _body, child: content()),
      ),
    ),
    child: const Text('open'),
  ),
);

Future<void> _open(WidgetTester tester, Widget Function() content) async {
  useWindow(tester, const Size(1400, 800));
  await tester.pumpWidget(host(_opener(content)));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a text field context menu closes before the sheet', (
    tester,
  ) async {
    await _open(tester, () => const TextField(autofocus: true));
    await tester.enterText(find.byType(TextField), 'abc');
    final state = tester.state<EditableTextState>(find.byType(EditableText));
    expect(state.showToolbar(), isTrue);
    await tester.pump();
    expect(state.selectionOverlay?.toolbarIsVisible, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(_body), findsOneWidget, reason: 'the sheet stays');
    expect(state.selectionOverlay?.toolbarIsVisible ?? false, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(_body), findsNothing, reason: 'the next Esc closes it');
  });

  testWidgets('an autocomplete list closes before the sheet', (tester) async {
    await _open(
      tester,
      () => RawAutocomplete<String>(
        optionsBuilder: (v) => v.text.isEmpty
            ? const []
            : const ['alpha', 'alps'].where((o) => o.startsWith(v.text)),
        fieldViewBuilder: (context, controller, node, _) =>
            TextField(controller: controller, focusNode: node, autofocus: true),
        optionsViewBuilder: (context, onSelected, options) =>
            Column(children: [for (final o in options) Text(o)]),
      ),
    );
    await tester.enterText(find.byType(TextField), 'al');
    await tester.pumpAndSettle();
    expect(find.text('alpha'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('alpha'), findsNothing, reason: 'the list closed');
    expect(find.byKey(_body), findsOneWidget, reason: 'the sheet stays');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(_body), findsNothing);
  });
}
