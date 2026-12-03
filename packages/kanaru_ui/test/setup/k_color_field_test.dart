import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

Widget _field({
  KColorChoice value = const KColorChoice.app(),
  String source = 'Màu app · Theo ảnh bìa',
  Color shown = const Color(0xFF6750A4),
  VoidCallback? onTap,
  String label = 'Màu',
}) => KColorField(
  label: label,
  value: value,
  shown: shown,
  source: source,
  onTap: onTap ?? () {},
);

void main() {
  testWidgets('shows the label, the source and a dot of the shown colour', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(host(_field(shown: const Color(0xFFE53935))));
    expect(find.text('Màu'), findsOneWidget);
    expect(find.text('Màu app · Theo ảnh bìa'), findsOneWidget);
    final dot = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .map((d) => d.decoration)
        .whereType<BoxDecoration>()
        .where((d) => d.shape == BoxShape.circle);
    expect(dot.single.color, const Color(0xFFE53935));
  });

  testWidgets('a custom colour writes its code in the mono font', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(
      host(
        _field(
          value: const KColorChoice.custom(Color(0xFF7B2CBF)),
          source: '#7B2CBF',
        ),
      ),
    );
    expect(
      tester.widget<Text>(find.text('#7B2CBF')).style?.fontFamily,
      'JetBrains Mono',
    );
    await tester.pumpWidget(host(_field()));
    expect(
      tester
          .widget<Text>(find.text('Màu app · Theo ảnh bìa'))
          .style
          ?.fontFamily,
      isNot('JetBrains Mono'),
    );
  });

  testWidgets('semantics: one button named "label, source"', (tester) async {
    useWindow(tester, const Size(400, 400));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_field()));
    expect(
      tester.getSemantics(find.byType(KColorField)),
      isSemantics(
        label: 'Màu, Màu app · Theo ảnh bìa',
        isButton: true,
        isFocusable: true,
        hasTapAction: true,
        hasEnabledState: false,
      ),
    );
    handle.dispose();
  });

  testWidgets('a tap and Enter / Space call onTap', (tester) async {
    useWindow(tester, const Size(400, 400));
    var taps = 0;
    await tester.pumpWidget(host(_field(onTap: () => taps++)));
    await tester.tap(find.byType(KColorField));
    expect(taps, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(taps, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(taps, 3);
  });

  testWidgets('a keyboard focus ring shows only after Tab', (tester) async {
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(host(_field()));
    expect(tester.widget<KFocusRing>(find.byType(KFocusRing)).visible, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(tester.widget<KFocusRing>(find.byType(KFocusRing)).visible, isTrue);
  });

  testWidgets(
    'is 56 tall on the mobile shell and under that, at least 48, on desktop',
    (tester) async {
      useWindow(tester, const Size(412, 800));
      await tester.pumpWidget(host(_field()));
      expect(tester.getSize(find.byType(KColorField)).height, 56);
      useWindow(tester, const Size(1400, 800));
      await tester.pumpWidget(host(_field()));
      await tester.pump();
      // Two lines of text and 8 dp of padding make it 52: at least 48.
      final desktop = tester.getSize(find.byType(KColorField)).height;
      expect(desktop, greaterThanOrEqualTo(48));
      expect(desktop, lessThan(56));
    },
  );

  testWidgets('200 % text grows the box instead of cutting the words', (
    tester,
  ) async {
    useWindow(tester, const Size(300, 800));
    await tester.pumpWidget(
      host(
        Center(
          child: SizedBox(
            width: 220,
            child: _field(label: 'Màu cuối', source: 'Màu app · Theo ảnh bìa'),
          ),
        ),
        textScale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(KColorField)).height, greaterThan(56));
  });
}
