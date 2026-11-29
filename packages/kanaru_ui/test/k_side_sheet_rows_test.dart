import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

const _contentKey = ValueKey('content');

/// Key of the row the primary focus sits in, or null.
Key? _focusedRow() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<SelectionRow>()
    ?.key;

Widget _sheet({required bool rowArrows, required FocusNode close}) => Column(
  key: _contentKey,
  children: [
    KIconButton(
      icon: Icons.close,
      tooltip: 'close',
      focusNode: close,
      onPressed: () {},
    ),
    const TextField(key: ValueKey('field')),
    TextField(
      key: const ValueKey('suffixed'),
      decoration: InputDecoration(
        suffixIcon: KIconButton(
          icon: Icons.clear,
          tooltip: 'clear',
          onPressed: () {},
        ),
      ),
    ),
    SelectionRow(
      key: const ValueKey('a'),
      title: const Text('A'),
      selected: false,
      onTap: () {},
    ),
    SelectionRow(
      key: const ValueKey('b'),
      title: const Text('B'),
      selected: true,
      onTap: () {},
      actions: [
        SelectionRowAction(
          icon: Icons.settings,
          tooltip: 'settings',
          onPressed: () {},
        ),
      ],
    ),
    SelectionRow(
      key: const ValueKey('c'),
      title: const Text('C'),
      selected: false,
      onTap: () {},
    ),
  ],
);

Future<void> _open(
  WidgetTester tester, {
  required bool rowArrows,
  required FocusNode close,
  double? width,
}) async {
  await tester.pumpWidget(
    host(
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showKSideSheet<void>(
            context,
            width: width,
            rowArrows: rowArrows,
            builder: (_) => _sheet(rowArrows: rowArrows, close: close),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

void main() {
  group('width', () {
    final close = FocusNode();
    tearDownAll(close.dispose);

    Future<double> widthAt(WidgetTester tester, Size window) async {
      useWindow(tester, window);
      await _open(tester, rowArrows: false, close: close);
      return tester.getSize(find.byKey(_contentKey)).width;
    }

    testWidgets('desktop: 380', (tester) async {
      expect(await widthAt(tester, const Size(1300, 800)), 380);
    });

    testWidgets('mobile 600 wide: 360', (tester) async {
      expect(await widthAt(tester, const Size(600, 800)), 360);
    });

    testWidgets('mobile 320 wide: 88 % of the window', (tester) async {
      expect(await widthAt(tester, const Size(320, 800)), closeTo(281.6, 0.01));
    });

    testWidgets('an explicit width wins', (tester) async {
      useWindow(tester, const Size(1300, 800));
      await _open(tester, rowArrows: false, close: close, width: 420);
      expect(tester.getSize(find.byKey(_contentKey)).width, 420);
    });
  });

  group('rowArrows', () {
    late FocusNode close;
    setUp(() => close = FocusNode());
    tearDown(() => close.dispose());

    testWidgets('Down from the close button enters the selected row', (
      tester,
    ) async {
      useWindow(tester, const Size(1300, 800));
      await _open(tester, rowArrows: true, close: close);
      close.requestFocus();
      await tester.pump();
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedRow(), const ValueKey('b'));
    });

    testWidgets('Down / Up move row to row, skip actions, no wrap', (
      tester,
    ) async {
      useWindow(tester, const Size(1300, 800));
      await _open(tester, rowArrows: true, close: close);
      close.requestFocus();
      await tester.pump();
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedRow(), const ValueKey('c'));
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedRow(), const ValueKey('c'));
      await _key(tester, LogicalKeyboardKey.arrowUp);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusedRow(), const ValueKey('a'));
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusedRow(), const ValueKey('a'));
    });

    testWidgets('a text field keeps its arrow keys', (tester) async {
      useWindow(tester, const Size(1300, 800));
      await _open(tester, rowArrows: true, close: close);
      await tester.tap(find.byKey(const ValueKey('field')));
      await tester.pump();
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedRow(), isNull);
      final ctx = FocusManager.instance.primaryFocus?.context;
      expect(ctx?.findAncestorWidgetOfExactType<EditableText>(), isNotNull);
    });

    testWidgets('a button inside a text field keeps its arrow keys', (
      tester,
    ) async {
      useWindow(tester, const Size(1300, 800));
      await _open(tester, rowArrows: true, close: close);
      final clear = find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == 'clear',
      );
      Focus.of(tester.element(clear)).requestFocus();
      await tester.pump();
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedRow(), isNull);
    });

    testWidgets('Enter on a focused row calls its onTap', (tester) async {
      useWindow(tester, const Size(1300, 800));
      var taps = 0;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKSideSheet<void>(
                context,
                rowArrows: true,
                builder: (_) => SelectionRow(
                  title: const Text('Only'),
                  selected: false,
                  autofocus: true,
                  onTap: () => taps++,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await _key(tester, LogicalKeyboardKey.enter);
      expect(taps, 1);
    });

    testWidgets('without rowArrows the arrows are untouched', (tester) async {
      useWindow(tester, const Size(1300, 800));
      await _open(tester, rowArrows: false, close: close);
      close.requestFocus();
      await tester.pump();
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedRow(), isNull);
    });

    testWidgets('Esc closes the sheet', (tester) async {
      useWindow(tester, const Size(1300, 800));
      await _open(tester, rowArrows: true, close: close);
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(_contentKey), findsNothing);
    });
  });

  testWidgets('reduced motion: the sheet appears without sliding', (
    tester,
  ) async {
    useWindow(tester, const Size(1300, 800));
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showKSideSheet<void>(
              context,
              builder: (_) => const SizedBox.expand(key: _contentKey),
            ),
            child: const Text('open'),
          ),
        ),
        reduceMotion: true,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    expect(tester.getRect(find.byKey(_contentKey)).right, 1300);
  });
}
