import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

Widget _card({bool unreadable = true, VoidCallback? onTap}) => SizedBox(
  width: 200,
  child: KSeekStyleCard(
    preview: const SizedBox(key: ValueKey('picture'), height: 56),
    title: 'Neon',
    caption: 'Không đọc được · đang chờ',
    selected: false,
    unreadable: unreadable,
    onTap: onTap ?? () {},
  ),
);

BoxDecoration _tile(WidgetTester tester) => tester
    .widgetList<DecoratedBox>(find.byType(DecoratedBox))
    .map((d) => d.decoration)
    .whereType<BoxDecoration>()
    .firstWhere((d) => d.borderRadius == KRadius.md);

void main() {
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('an unreadable card shows the error tile ($name)', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(_card(), brightness: brightness, textScale: scale),
      );
      final scheme = Theme.of(tester.element(find.byType(KSeekStyleCard)))
          .colorScheme;
      expect(find.byIcon(KIcons.errorCircle), findsOneWidget);
      // The picture is replaced, not stacked.
      expect(find.byKey(const ValueKey('picture')), findsNothing);
      expect(_tile(tester).color, scheme.errorContainer);
      final caption = tester.widget<Text>(
        find.text('Không đọc được · đang chờ'),
      );
      expect(caption.style?.color, scheme.error);
    });
  }

  testWidgets('a readable card keeps its picture and caption colour', (
    tester,
  ) async {
    await tester.pumpWidget(host(_card(unreadable: false)));
    expect(find.byKey(const ValueKey('picture')), findsOneWidget);
    expect(find.byIcon(KIcons.errorCircle), findsNothing);
    final scheme = Theme.of(tester.element(find.byType(KSeekStyleCard)))
        .colorScheme;
    expect(
      tester.widget<Text>(find.text('Không đọc được · đang chờ')).style?.color,
      scheme.onSurfaceVariant,
    );
  });

  testWidgets('an unreadable card is still one tappable card', (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(_card(onTap: () => taps++)));
    await tester.tap(find.byType(KSeekStyleCard));
    expect(taps, 1);
  });

  testWidgets('a group never chooses an unreadable card by arrow key', (
    tester,
  ) async {
    final chosen = <int>[];
    final reopened = <int>[];
    await tester.pumpWidget(
      host(
        SingleChildScrollView(
          child: KPreviewCardGroup<int>(
            selected: 0,
            onChanged: chosen.add,
            options: [
              for (final i in [0, 1])
                KPreviewOption<int>(
                  value: i,
                  preview: const SizedBox(height: 40),
                  title: 'Kiểu $i',
                  caption: 'Mô tả',
                  unreadable: i == 1,
                  onReselect: () => reopened.add(i),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    // The focus is on it (Enter runs its action), the choice is not.
    expect(chosen, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(reopened, [1]);
    reopened.clear();
    // A tap on the unreadable card opens its sheet, never chooses it.
    await tester.tap(find.text('Kiểu 1'));
    expect(chosen, isEmpty);
    expect(reopened, [1]);
  });

  testWidgets('unreadable card retry action invokes onRetry without onTap', (
    tester,
  ) async {
    var cardTaps = 0;
    var retries = 0;
    await tester.pumpWidget(
      host(
        SizedBox(
          width: 200,
          child: KSeekStyleCard(
            preview: const SizedBox(height: 56),
            title: 'Neon',
            status: 'Không đọc được',
            selected: false,
            unreadable: true,
            retryLabel: 'Thử lại',
            onRetry: () => retries++,
            onTap: () => cardTaps++,
          ),
        ),
      ),
    );
    await tester.tap(find.widgetWithText(TextButton, 'Thử lại'));
    expect(retries, 1);
    expect(cardTaps, 0);
  });
}
