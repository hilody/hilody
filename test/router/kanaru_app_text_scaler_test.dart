import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/router/ui/kanaru_app.dart';
import 'package:kanaru/src/screens/settings/state/display_settings.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';

/// Font size tables (sp to dp) as Android 14 applies them: 14 sp is already
/// above the 2.0 cap at both system sizes below, 18 to 30 sp are not.
const _sp = [8.0, 10.0, 12.0, 14.0, 18.0, 20.0, 24.0, 30.0, 100.0];
final _tables = <double, List<double>>{
  1.3: [10.4, 13.0, 15.6, 18.8, 21.6, 23.6, 26.4, 30.0, 100.0],
  2.0: [16.0, 20.0, 24.0, 26.0, 30.0, 34.0, 36.0, 38.0, 100.0],
};

/// A system scaler that is not linear, like `SystemTextScaler` on Android 14+:
/// it stores one factor and compares by it, `scale()` follows the table.
class _NonLinearScaler extends TextScaler {
  const _NonLinearScaler(this.textScaleFactor);

  @override
  final double textScaleFactor;

  @override
  double scale(double fontSize) {
    final table = _tables[textScaleFactor]!;
    if (fontSize <= _sp.first) return fontSize * table.first / _sp.first;
    final i = _sp.indexWhere((s) => s >= fontSize);
    final t = (fontSize - _sp[i - 1]) / (_sp[i] - _sp[i - 1]);
    return table[i - 1] + (table[i] - table[i - 1]) * t;
  }

  @override
  bool operator ==(Object other) =>
      other is _NonLinearScaler && other.textScaleFactor == textScaleFactor;

  @override
  int get hashCode => textScaleFactor.hashCode;
}

/// Pumps the real [KanaruApp] under a platform-like [MediaQuery] whose scaler
/// follows [system], and returns what a 24 sp dependent last saw.
Future<({ProviderContainer container, List<double> seen})> _pump(
  WidgetTester tester, {
  required ValueNotifier<double> system,
  required int appPercent,
}) async {
  final container = await pumpKanaruApp(tester, settle: false);
  await container.read(appTextScaleProvider.notifier).set(appPercent);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: ValueListenableBuilder<double>(
        valueListenable: system,
        builder: (_, level, child) => MediaQuery(
          data: MediaQueryData(textScaler: _NonLinearScaler(level)),
          child: child!,
        ),
        child: const KanaruApp(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final seen = <double>[];
  final navigator = Navigator.of(
    tester.element(find.byType(Navigator).first),
    rootNavigator: true,
  );
  // One widget instance: the overlay rebuilding does not rebuild it, only a
  // notified MediaQuery dependency does.
  final probe = Builder(
    builder: (context) {
      seen.add(MediaQuery.textScalerOf(context).scale(24));
      return const SizedBox.shrink();
    },
  );
  final entry = OverlayEntry(builder: (_) => probe);
  navigator.overlay!.insert(entry);
  addTearDown(() {
    if (entry.mounted) entry.remove();
  });
  await tester.pump();
  return (container: container, seen: seen);
}

void main() {
  testWidgets('a non-linear system size change above the cap reaches 24 sp', (
    tester,
  ) async {
    final system = ValueNotifier<double>(1.3);
    final rig = await _pump(tester, system: system, appPercent: 150);
    expect(rig.seen.last, closeTo(26.4 * 1.5, 0.001));

    system.value = 2.0;
    await tester.pump();
    await tester.pump();
    // 36 dp * 1.5 is above 2.0 x 24 sp.
    expect(rig.seen.last, 48);
  });

  testWidgets('a non-linear app size change above the cap reaches 24 sp', (
    tester,
  ) async {
    final system = ValueNotifier<double>(2.0);
    final rig = await _pump(tester, system: system, appPercent: 110);
    expect(rig.seen.last, closeTo(36 * 1.1, 0.001));

    await rig.container.read(appTextScaleProvider.notifier).set(150);
    await tester.pump();
    await tester.pump();
    expect(rig.seen.last, 48);
  });

  testWidgets('14 sp is capped before and after, so only 24 sp can notice', (
    tester,
  ) async {
    final system = ValueNotifier<double>(1.3);
    final rig = await _pump(tester, system: system, appPercent: 150);
    final context = tester.element(find.byType(Navigator).first);
    double at14() => MediaQuery.textScalerOf(context).scale(14);
    expect(at14(), 28);
    system.value = 2.0;
    await tester.pump();
    await tester.pump();
    expect(at14(), 28);
    expect(rig.seen.last, 48);
  });
}
