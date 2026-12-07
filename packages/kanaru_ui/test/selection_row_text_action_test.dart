import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

const _desktop = Size(1300, 800);
const _mobile = Size(400, 800);

SelectionRow _row({
  bool enabled = true,
  bool dense = false,
  VoidCallback? onTap,
  VoidCallback? onRetry,
  String title = 'ZingMP3',
  bool multi = false,
  bool selected = false,
}) => SelectionRow(
  title: Text(title),
  subtitle: const Text('Không lấy được lời · lỗi mạng'),
  selected: selected,
  multi: multi,
  enabled: enabled,
  dense: dense,
  onTap: onTap,
  trailingAction: SelectionRowAction.text(
    label: 'Thử lại',
    onPressed: onRetry ?? () {},
  ),
);

void main() {
  testWidgets('phone width, 200 % text, long reason: button fully visible', (
    tester,
  ) async {
    useWindow(tester, const Size(360, 800));
    await tester.pumpWidget(
      host(
        SelectionRow(
          title: const Text('Nguồn nhạc trực tuyến tên rất dài'),
          subtitle: const Text(
            'Không lấy được lời · máy chủ báo quá nhiều yêu cầu',
          ),
          selected: false,
          onTap: () {},
          trailingAction: SelectionRowAction.text(
            label: 'Thử lại',
            onPressed: () {},
          ),
        ),
        textScale: 2.0,
      ),
    );
    expect(tester.takeException(), isNull);
    final button = tester.getRect(find.byType(TextButton));
    expect(button.left, greaterThanOrEqualTo(0));
    expect(button.right, lessThanOrEqualTo(360));
    expect(find.text('Thử lại'), findsOneWidget);
    expect(tester.getRect(find.text('Thử lại')).width, greaterThan(0));
  });

  testWidgets('a tap on the button fires only its own action', (tester) async {
    useWindow(tester, _mobile);
    var row = 0;
    var button = 0;
    await tester.pumpWidget(
      host(_row(onTap: () => row++, onRetry: () => button++)),
    );
    await tester.tap(find.text('Thử lại'));
    expect((row, button), (0, 1));
    await tester.tap(find.text('ZingMP3'));
    expect((row, button), (1, 1));
  });

  testWidgets('row and button are separate focus targets', (tester) async {
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_row(onTap: () {})));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final first = FocusManager.instance.primaryFocus?.context;
    expect(first?.findAncestorWidgetOfExactType<TextButton>(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final second = FocusManager.instance.primaryFocus?.context;
    expect(second?.findAncestorWidgetOfExactType<TextButton>(), isNotNull);
  });

  testWidgets('screen reader sees the button apart from the row', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    useWindow(tester, _mobile);
    await tester.pumpWidget(host(_row(onTap: () {})));
    final button = tester.getSemantics(find.text('Thử lại'));
    expect(button.label, 'Thử lại');
    // Own node: the row's label does not swallow it.
    final rowNode = tester.getSemantics(find.text('ZingMP3'));
    expect(rowNode.id, isNot(button.id));
    expect(tester.semantics.find(find.text('Thử lại')), isNotNull);
    handle.dispose();
  });

  testWidgets('a disabled row leaves the button inert', (tester) async {
    useWindow(tester, _mobile);
    var button = 0;
    await tester.pumpWidget(
      host(_row(enabled: false, onTap: () {}, onRetry: () => button++)),
    );
    final widget = tester.widget<TextButton>(find.byType(TextButton));
    expect(widget.onPressed, isNull);
    await tester.tap(find.text('Thử lại'), warnIfMissed: false);
    expect(button, 0);
  });

  testWidgets('long title at 200 % gives way, no overflow', (tester) async {
    useWindow(tester, _mobile);
    await tester.pumpWidget(
      host(
        _row(title: 'Nguồn nhạc trực tuyến tên rất dài', onTap: () {}),
        textScale: 2.0,
      ),
    );
    expect(tester.takeException(), isNull);
    final button = tester.getRect(find.byType(TextButton));
    expect(button.right, lessThanOrEqualTo(400));
    expect(button.left, greaterThanOrEqualTo(0));
  });

  testWidgets('sheet row is at least 48 dp tall', (tester) async {
    useWindow(tester, _mobile);
    await tester.pumpWidget(host(_row(onTap: () {})));
    expect(
      tester.getSize(find.byType(SelectionRow)).height,
      greaterThanOrEqualTo(48),
    );
  });

  /// The row's own height: the host's scaffold would stretch a lone child.
  Future<double> heightOf(
    WidgetTester tester,
    Size size, {
    required bool action,
    bool dense = false,
    double textScale = 1,
  }) async {
    useWindow(tester, size);
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topLeft,
          child: SelectionRow(
            title: const Text('ZingMP3'),
            selected: false,
            dense: dense,
            onTap: () {},
            trailingAction: action
                ? SelectionRowAction.text(label: 'Thử lại', onPressed: () {})
                : null,
          ),
        ),
        textScale: textScale,
      ),
    );
    expect(tester.takeException(), isNull);
    return tester.getSize(find.byType(SelectionRow)).height;
  }

  for (final (name, size, dense) in [
    ('mobile sheet row', _mobile, false),
    ('mobile dense row', _mobile, true),
    ('desktop row', _desktop, false),
    ('dense desktop row', _desktop, true),
  ]) {
    testWidgets('$name: the same height with and without the action', (
      tester,
    ) async {
      final without = await heightOf(tester, size, action: false, dense: dense);
      final with_ = await heightOf(tester, size, action: true, dense: dense);
      expect(with_, without);
      final button = tester.getRect(find.byType(TextButton));
      final row = tester.getRect(find.byType(SelectionRow));
      expect(button.top, greaterThanOrEqualTo(row.top));
      expect(button.bottom, lessThanOrEqualTo(row.bottom));
    });
  }

  testWidgets('at 200 % text the row may grow, nothing overflows', (
    tester,
  ) async {
    final base = await heightOf(tester, _desktop, action: true);
    final big = await heightOf(tester, _desktop, action: true, textScale: 2);
    expect(big, greaterThanOrEqualTo(base));
  });

  testWidgets('works on a selected multi row too', (tester) async {
    useWindow(tester, _mobile);
    var button = 0;
    await tester.pumpWidget(
      host(
        _row(
          multi: true,
          selected: true,
          onTap: () {},
          onRetry: () => button++,
        ),
      ),
    );
    await tester.tap(find.text('Thử lại'));
    expect(button, 1);
  });
}
