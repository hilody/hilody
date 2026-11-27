import 'package:flutter/material.dart' show TextButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/ui/states/online_icons.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'online_ui_support.dart';

const _recent = ['Blinding Lights', 'Shape of You', 'Levitating'];

void main() {
  testWidgets('× removes, Hoàn tác restores at the same index', (tester) async {
    final h = await pumpOnline(tester, history: _recent);
    await tester.tap(iconButton(KIcons.close).at(1));
    await tester.pumpAndSettle();
    expect(h.history, ['Blinding Lights', 'Levitating']);
    expect(find.text('Đã xoá “Shape of You” khỏi lịch sử tìm'), findsOneWidget);
    await tester.tap(find.text('Hoàn tác'));
    await tester.pumpAndSettle();
    expect(h.history, _recent);
  });

  testWidgets('Xoá tất cả: cancel keeps, confirm empties', (tester) async {
    final h = await pumpOnline(tester, history: _recent);
    await tester.tap(find.text('Xoá tất cả'));
    await tester.pumpAndSettle();
    expect(find.text('Xoá mọi tìm kiếm gần đây?'), findsOneWidget);
    await tester.tap(
      find.text('Huỷ').evaluate().isNotEmpty
          ? find.text('Huỷ')
          : find.byType(TextButton).last,
    );
    await tester.pumpAndSettle();
    expect(h.history, _recent);

    await tester.tap(find.text('Xoá tất cả'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xoá tất cả').last);
    await tester.pumpAndSettle();
    expect(h.history, isEmpty);
    expect(find.text('Tìm trên Audius.'), findsOneWidget);
    expect(find.byType(KEmpty), findsOneWidget);
  });

  testWidgets('row semantics carry the query', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpOnline(tester, history: _recent);
    expect(
      find.bySemanticsLabel(RegExp('Điền “Levitating” vào')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('Xoá “Levitating” khỏi')),
      findsOneWidget,
    );
    expect(iconButton(onlineFillQueryIcon), findsNWidgets(3));
    semantics.dispose();
  });
}
