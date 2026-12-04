import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

/// A hand-moved wall clock for the countdown.
class _Clock {
  DateTime t = DateTime.utc(2026, 1, 1);
  DateTime call() => t;
}

String _sentence(Duration left) =>
    left <= Duration.zero ? 'Done' : 'Wait ${left.inSeconds}s';

Future<void> _advance(WidgetTester tester, _Clock clock, Duration d) async {
  clock.t = clock.t.add(d);
  await tester.pump(d);
}

/// Pumps a page whose button opens the bar; [shows] counts the callbacks.
Future<void> _open(
  WidgetTester tester,
  _Clock clock, {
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
                sentence: _sentence,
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

Finder get _retry => find.widgetWithText(TextButton, 'Retry');

void main() {
  testWidgets('ticks, unlocks the action at zero, closes 4 s later', (
    tester,
  ) async {
    var calls = 0;
    final clock = _Clock();
    await _open(tester, clock, onAction: () => calls++);
    expect(find.text('Wait 3s'), findsOneWidget);
    expect(
      tester.getSemantics(_retry),
      isSemantics(isButton: true, isEnabled: false, label: 'Retry'),
    );
    await _advance(tester, clock, const Duration(seconds: 2));
    expect(find.text('Wait 1s'), findsOneWidget);
    await tester.tap(_retry, warnIfMissed: false);
    expect(calls, 0);
    await _advance(tester, clock, const Duration(seconds: 1));
    expect(find.text('Done'), findsOneWidget);
    expect(
      tester.getSemantics(_retry),
      isSemantics(isButton: true, isEnabled: true, label: 'Retry'),
    );
    await _advance(tester, clock, const Duration(seconds: 3));
    expect(find.text('Done'), findsOneWidget);
    await _advance(tester, clock, const Duration(seconds: 2));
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

    final clock = _Clock();
    await _open(tester, clock);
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
    final clock = _Clock();
    await _open(
      tester,
      clock,
      remaining: const Duration(seconds: 1),
      onAction: () => calls++,
    );
    await _advance(tester, clock, const Duration(seconds: 1));
    await tester.tap(_retry);
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Done'), findsNothing);
  });

  testWidgets('a late tick shows the real time left, then ends the count', (
    tester,
  ) async {
    final clock = _Clock();
    await _open(tester, clock, remaining: const Duration(seconds: 45));
    clock.t = clock.t.add(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Wait 15s'), findsOneWidget);
    expect(tester.getSemantics(_retry), isSemantics(isEnabled: false));
    clock.t = clock.t.add(const Duration(seconds: 60));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Done'), findsOneWidget);
    expect(tester.getSemantics(_retry), isSemantics(isEnabled: true));
  });

  testWidgets('a clock moved backwards never shows more than the start', (
    tester,
  ) async {
    final clock = _Clock();
    await _open(tester, clock, remaining: const Duration(seconds: 30));
    clock.t = clock.t.subtract(const Duration(minutes: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Wait 30s'), findsOneWidget);
  });

  testWidgets('the bar stays while counting, past the usual 4 s', (
    tester,
  ) async {
    final clock = _Clock();
    await _open(tester, clock, remaining: const Duration(seconds: 30));
    await _advance(tester, clock, const Duration(seconds: 10));
    expect(find.text('Wait 20s'), findsOneWidget);
  });

  testWidgets('only the ended sentence is a live region', (tester) async {
    final clock = _Clock();
    await _open(tester, clock, remaining: const Duration(seconds: 2));
    Finder live(Finder text) => find.ancestor(
      of: text,
      matching: find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.child is Text &&
            w.properties.liveRegion == true,
      ),
    );
    await _advance(tester, clock, const Duration(seconds: 1));
    expect(live(find.text('Wait 1s')), findsNothing);
    await _advance(tester, clock, const Duration(seconds: 1));
    expect(live(find.text('Done')), findsOneWidget);
  });

  testWidgets('another snack bar replaces a counting one, no timer left', (
    tester,
  ) async {
    final clock = _Clock();
    await _open(tester, clock, remaining: const Duration(seconds: 30));
    await tester.tap(find.text('other'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 40));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Wait'), findsNothing);
  });

  testWidgets('a swiped counting bar leaves no timer behind', (tester) async {
    final clock = _Clock();
    await _open(tester, clock, remaining: const Duration(seconds: 30));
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
              sentence: _sentence,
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
    expect(tester.getSemantics(_retry), isSemantics(isEnabled: false));
  });

  testWidgets('200 % text: no overflow, the action goes below', (tester) async {
    final clock = _Clock();
    await _open(tester, clock, textScale: 2, size: const Size(412, 800));
    expect(tester.takeException(), isNull);
    final text = tester.getRect(find.text('Wait 3s'));
    expect(tester.getRect(_retry).top, greaterThanOrEqualTo(text.bottom));
  });

  testWidgets('100 % text: the action stays right of the sentence', (
    tester,
  ) async {
    final clock = _Clock();
    await _open(tester, clock, size: const Size(412, 800));
    final text = tester.getRect(find.text('Wait 3s'));
    expect(tester.getRect(_retry).left, greaterThanOrEqualTo(text.right));
  });
}
