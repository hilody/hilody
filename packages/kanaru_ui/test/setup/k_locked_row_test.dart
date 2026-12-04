import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

const _locked = KLockedValue(
  label: 'Ảnh của plugin',
  reason: 'Plugin dùng con trỏ ảnh riêng.',
);

Widget _row() => KSegmentedRow<String>(
  title: 'Con trỏ',
  segments: const [
    KSegment(value: 'a', label: 'Vạch'),
    KSegment(value: 'b', label: 'Chấm'),
  ],
  value: 'a',
  onChanged: (_) => fail('a locked row cannot change'),
  locked: _locked,
);

void main() {
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('a locked row shows its value and reason ($name)', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(_row(), brightness: brightness, textScale: scale),
      );
      expect(find.text('Con trỏ'), findsOneWidget);
      expect(find.text('Ảnh của plugin'), findsOneWidget);
      expect(find.text('Plugin dùng con trỏ ảnh riêng.'), findsOneWidget);
      expect(find.byIcon(KIcons.lockClosed), findsOneWidget);
      // No control: nothing can be tapped or focused.
      expect(find.byType(KSegmented<String>), findsNothing);
    });
  }

  testWidgets('a locked row is one disabled semantics node with the reason', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_row()));
    final node = tester.getSemantics(find.byType(KLockedRow));
    final data = node.getSemanticsData();
    expect(data.label, 'Con trỏ: Ảnh của plugin');
    expect(data.hint, 'Plugin dùng con trỏ ảnh riêng.');
    expect(data.flagsCollection.isEnabled, Tristate.isFalse);
    handle.dispose();
  });

  testWidgets('a locked row cannot carry a reset', (tester) async {
    expect(
      () => KSegmentedRow<String>(
        title: 'x',
        segments: const [
          KSegment(value: 'a', label: 'A'),
          KSegment(value: 'b', label: 'B'),
        ],
        value: 'a',
        onChanged: (_) {},
        resetLabel: 'Về gốc',
        onReset: () {},
        locked: _locked,
      ),
      throwsAssertionError,
    );
  });
}
