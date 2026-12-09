import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/screens/first_run/state/first_run_gate.dart';
import 'package:kanaru/src/screens/first_run/ui/setup_handoff_guard.dart';

class _Gate extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool value) => state = value;
}

final _gate = NotifierProvider<_Gate, bool>(_Gate.new);

void main() {
  late int taps;
  late ProviderContainer container;

  Future<void> pump(WidgetTester tester, {required bool setupRequired}) async {
    taps = 0;
    container = ProviderContainer(
      overrides: [
        firstRunRequiredProvider.overrideWith((ref) => ref.watch(_gate)),
      ],
    );
    addTearDown(container.dispose);
    container.read(_gate.notifier).set(setupRequired);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: SetupHandoffGuard(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('taps just after setup ends are not given to the new page, '
      'later ones are', (tester) async {
    await pump(tester, setupRequired: true);
    await tester.tap(find.byType(GestureDetector));
    expect(taps, 1, reason: 'setup page itself is untouched');

    container.read(_gate.notifier).set(false);
    await tester.pump();
    // The frame that shows the new page may take long; the tap that was held
    // back and the quick second tap both come in this time.
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.byType(GestureDetector), warnIfMissed: false);
    expect(taps, 1, reason: '700 ms after the first frame is held');

    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byType(GestureDetector));
    expect(taps, 2);
  });

  testWidgets('the quiet time starts when the new page is on screen', (
    tester,
  ) async {
    await pump(tester, setupRequired: true);
    container.read(_gate.notifier).set(false);
    // No frame yet: nothing has started counting.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.byType(GestureDetector), warnIfMissed: false);
    expect(taps, 0);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.byType(GestureDetector));
    expect(taps, 1);
  });

  testWidgets('without a change from setup to the app, taps are never held', (
    tester,
  ) async {
    await pump(tester, setupRequired: false);
    await tester.tap(find.byType(GestureDetector));
    expect(taps, 1);
    // Setup turning on again (not a handoff) does not arm it either.
    container.read(_gate.notifier).set(true);
    await tester.pump();
    await tester.tap(find.byType(GestureDetector));
    expect(taps, 2);
  });
}
