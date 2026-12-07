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

  testWidgets('dense desktop row keeps its 40 dp height, button fits', (
    tester,
  ) async {
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_row(dense: true, onTap: () {})));
    expect(tester.takeException(), isNull);
    final row = tester.getRect(find.byType(SelectionRow));
    final button = tester.getRect(find.byType(TextButton));
    expect(button.top, greaterThanOrEqualTo(row.top));
    expect(button.bottom, lessThanOrEqualTo(row.bottom));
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
