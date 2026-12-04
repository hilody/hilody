import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

import 'support/countdown_support.dart';

void main() {
  testWidgets('ticks, unlocks the action at zero, closes 4 s later', (
    tester,
  ) async {
    var calls = 0;
    final clock = CountdownClock();
    await openCountdown(tester, clock, onAction: () => calls++);
    expect(find.text('Wait 3s'), findsOneWidget);
    expect(
      tester.getSemantics(retryButton),
      isSemantics(isButton: true, isEnabled: false, label: 'Retry'),
    );
    await advanceClock(tester, clock, const Duration(seconds: 2));
    expect(find.text('Wait 1s'), findsOneWidget);
    await tester.tap(retryButton, warnIfMissed: false);
    expect(calls, 0);
    await advanceClock(tester, clock, const Duration(seconds: 1));
    expect(find.text('Done'), findsOneWidget);
    expect(
      tester.getSemantics(retryButton),
      isSemantics(isButton: true, isEnabled: true, label: 'Retry'),
    );
    await advanceClock(tester, clock, const Duration(seconds: 3));
    expect(find.text('Done'), findsOneWidget);
    await advanceClock(tester, clock, const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsNothing);
    expect(calls, 0);
  });

  testWidgets('the action label uses the same style as the plain bar action', (
    tester,
  ) async {
    FontWeight? weightOf(String label) {
      final rich = tester.widget<RichText>(
        find.descendant(
          of: find.widgetWithText(TextButton, label),
          matching: find.byType(RichText),
        ),
      );
      return rich.text.style?.fontWeight;
    }

    final clock = CountdownClock();
    await openCountdown(tester, clock);
    final countdown = weightOf('Retry');

    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showAppSnackBar(
              context,
              'plain',
              actionLabel: 'Undo',
              onAction: () {},
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final plain = weightOf('Undo');

    final expected = Theme.of(tester.element(find.text('go')))
        .textTheme
        .labelLarge
        ?.fontWeight;
    expect(plain, expected);
    expect(countdown, plain);
  });

  testWidgets('the action calls back once and hides the bar', (tester) async {
    var calls = 0;
    final clock = CountdownClock();
    await openCountdown(
      tester,
      clock,
      remaining: const Duration(seconds: 1),
      onAction: () => calls++,
    );
    await advanceClock(tester, clock, const Duration(seconds: 1));
    await tester.tap(retryButton);
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Done'), findsNothing);
  });

  testWidgets('a late tick shows the real time left, then ends the count', (
    tester,
  ) async {
    final clock = CountdownClock();
    await openCountdown(tester, clock, remaining: const Duration(seconds: 45));
    clock.t = clock.t.add(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Wait 15s'), findsOneWidget);
    expect(tester.getSemantics(retryButton), isSemantics(isEnabled: false));
    clock.t = clock.t.add(const Duration(seconds: 60));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Done'), findsOneWidget);
    expect(tester.getSemantics(retryButton), isSemantics(isEnabled: true));
  });

  testWidgets('a clock moved backwards never shows more than the start', (
    tester,
  ) async {
    final clock = CountdownClock();
    await openCountdown(tester, clock, remaining: const Duration(seconds: 30));
    clock.t = clock.t.subtract(const Duration(minutes: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Wait 30s'), findsOneWidget);
  });
}
