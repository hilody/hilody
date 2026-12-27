import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

Widget _row() => KSegmentedRow<String>(
  title: 'Con trỏ',
  segments: const [
    KSegment(value: 'a', label: 'Vạch'),
    KSegment(value: 'b', label: 'Chấm'),
  ],
  value: 'a',
  onChanged: (_) => fail('a locked row cannot change'),
  locked: const KLockedValue(label: 'Ảnh của skin'),
);

void main() {
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('a locked row is its title, a lock and the value ($name)', (
      tester,
    ) async {
      useWindow(tester, const Size(360, 800));
      await tester.pumpWidget(
        host(_row(), brightness: brightness, textScale: scale),
      );
      expect(find.text('Con trỏ'), findsOneWidget);
      expect(find.text('Ảnh của skin'), findsOneWidget);
      expect(find.byIcon(KIcons.lockClosed), findsOneWidget);
      // No control: nothing can be tapped or focused.
      expect(find.byType(KSegmented<String>), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the title and the value share one line', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_row()));
    expect(
      tester.getCenter(find.text('Con trỏ')).dy,
      tester.getCenter(find.text('Ảnh của skin')).dy,
    );
    expect(tester.getSize(find.byType(KLockedRow)).height, 40);
  });

  testWidgets('a locked row is one disabled semantics node', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_row()));
    final data = tester
        .getSemantics(find.byType(KLockedRow))
        .getSemanticsData();
    expect(data.label, 'Con trỏ: Ảnh của skin');
    expect(data.flagsCollection.isEnabled, Tristate.isFalse);
    handle.dispose();
  });
}
