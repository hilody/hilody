import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'host.dart';

/// A hand-moved wall clock for the countdown.
class CountdownClock {
  DateTime t = DateTime.utc(2026, 1, 1);
  DateTime call() => t;
}

String countdownSentence(Duration left) =>
    left <= Duration.zero ? 'Done' : 'Wait ${left.inSeconds}s';

Future<void> advanceClock(
  WidgetTester tester,
  CountdownClock clock,
  Duration d,
) async {
  clock.t = clock.t.add(d);
  await tester.pump(d);
}

/// Pumps a page whose button opens the bar; [shows] counts the callbacks.
Future<void> openCountdown(
  WidgetTester tester,
  CountdownClock clock, {
  Duration remaining = const Duration(seconds: 3),
  VoidCallback? onAction,
  double textScale = 1,
  Size size = const Size(400, 800),
}) async {
  useWindow(tester, size);
  await tester.pumpWidget(
    host(
      Builder(
        builder: (context) => Column(
          children: [
            TextButton(
              onPressed: () => showCountdownSnackBar(
                context,
                sentence: countdownSentence,
                remaining: remaining,
                actionLabel: 'Retry',
                onAction: onAction ?? () {},
                now: clock.call,
              ),
              child: const Text('go'),
            ),
            TextButton(
              onPressed: () => showAppSnackBar(context, 'other'),
              child: const Text('other'),
            ),
          ],
        ),
      ),
      textScale: textScale,
    ),
  );
  await tester.tap(find.text('go'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Finder get retryButton => find.widgetWithText(TextButton, 'Retry');
