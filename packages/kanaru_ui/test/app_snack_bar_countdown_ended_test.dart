import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

import 'support/countdown_support.dart';

void main() {
  testWidgets('the bar stays while counting, past the usual 4 s', (
    tester,
  ) async {
    final clock = CountdownClock();
    await openCountdown(tester, clock, remaining: const Duration(seconds: 30));
    await advanceClock(tester, clock, const Duration(seconds: 10));
    expect(find.text('Wait 20s'), findsOneWidget);
  });

  testWidgets('only the ended sentence is a live region', (tester) async {
    final clock = CountdownClock();
    await openCountdown(tester, clock, remaining: const Duration(seconds: 2));
    Finder live(Finder text) => find.ancestor(
      of: text,
      matching: find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.child is Text &&
            w.properties.liveRegion == true,
      ),
    );
    await advanceClock(tester, clock, const Duration(seconds: 1));
    expect(live(find.text('Wait 1s')), findsNothing);
    await advanceClock(tester, clock, const Duration(seconds: 1));
    expect(live(find.text('Done')), findsOneWidget);
  });

  testWidgets('another snack bar replaces a counting one, no timer left', (
    tester,
  ) async {
    final clock = CountdownClock();
    await openCountdown(tester, clock, remaining: const Duration(seconds: 30));
    await tester.tap(find.text('other'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 40));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Wait'), findsNothing);
  });

  testWidgets('a swiped counting bar leaves no timer behind', (tester) async {
    final clock = CountdownClock();
    await openCountdown(tester, clock, remaining: const Duration(seconds: 30));
    await tester.drag(find.byType(SnackBar), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
    // The test ends without a pending timer.
  });

  testWidgets('without a clock it follows the real time', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showCountdownSnackBar(
              context,
              sentence: countdownSentence,
              remaining: const Duration(seconds: 30),
              actionLabel: 'Retry',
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
    expect(find.text('Wait 30s'), findsOneWidget);
    expect(tester.getSemantics(retryButton), isSemantics(isEnabled: false));
  });

  testWidgets('200 % text: no overflow, the action goes below', (tester) async {
    final clock = CountdownClock();
    await openCountdown(
      tester,
      clock,
      textScale: 2,
      size: const Size(412, 800),
    );
    expect(tester.takeException(), isNull);
    final text = tester.getRect(find.text('Wait 3s'));
    expect(tester.getRect(retryButton).top, greaterThanOrEqualTo(text.bottom));
  });

  testWidgets('100 % text: the action stays right of the sentence', (
    tester,
  ) async {
    final clock = CountdownClock();
    await openCountdown(tester, clock, size: const Size(412, 800));
    final text = tester.getRect(find.text('Wait 3s'));
    expect(tester.getRect(retryButton).left, greaterThanOrEqualTo(text.right));
  });
}
