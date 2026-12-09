import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

Material _surface(WidgetTester tester) => tester.widget<Material>(
  find
      .descendant(
        of: find.byType(KErrorAction),
        matching: find.byType(Material),
      )
      .first,
);

Widget _action({
  VoidCallback? onPressed,
  bool busy = false,
  Color? foreground,
}) => Center(
  child: KErrorAction(
    label: 'Thử lại',
    onPressed: onPressed,
    busy: busy,
    foreground: foreground,
  ),
);

void main() {
  testWidgets('is tonal and taps', (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(_action(onPressed: () => taps++)));
    final scheme = Theme.of(tester.element(find.text('Thử lại'))).colorScheme;
    expect(_surface(tester).color, scheme.secondaryContainer);
    await tester.tap(find.text('Thử lại'));
    expect(taps, 1);
  });

  testWidgets('a band colour gives a 12 % fill of that colour', (tester) async {
    const band = Color(0xFF8C1D18);
    await tester.pumpWidget(host(_action(onPressed: () {}, foreground: band)));
    expect(_surface(tester).color, band.withValues(alpha: 0.12));
  });

  testWidgets('no callback: locked and announced as disabled', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host(_action()));
    expect(
      tester.getSemantics(find.byType(KErrorAction)),
      isSemantics(isButton: true, isEnabled: false, label: 'Thử lại'),
    );
    semantics.dispose();
  });

  testWidgets('busy: spinner instead of the label, cannot be pressed', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(host(_action(onPressed: () => taps++, busy: true)));
    expect(find.text('Thử lại'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byType(KErrorAction), warnIfMissed: false);
    expect(taps, 0);
  });

  for (final (width, height, radius, platform) in [
    (400.0, 40.0, KRadius.sm, TargetPlatform.android),
    (1300.0, 32.0, KRadius.xs, TargetPlatform.linux),
  ]) {
    testWidgets('${width}dp: $height dp tall, corners $radius', (tester) async {
      useWindow(tester, Size(width, 800));
      await tester.pumpWidget(
        host(
          Theme(
            data: buildKanaruTheme(
              brightness: Brightness.light,
              platform: platform,
            ),
            child: _action(onPressed: () {}),
          ),
        ),
      );
      // The tap area may be taller (48 on touch); the drawn button is not.
      final drawn = find
          .descendant(
            of: find.byType(KErrorAction),
            matching: find.byType(Material),
          )
          .first;
      expect(tester.getSize(drawn).height, height);
      expect(
        (_surface(tester).shape as RoundedRectangleBorder).borderRadius,
        radius,
      );
    });
  }

  testWidgets('side padding is 16', (tester) async {
    await tester.pumpWidget(host(_action(onPressed: () {})));
    final button = tester
        .getSize(
          find
              .descendant(
                of: find.byType(KErrorAction),
                matching: find.byType(Material),
              )
              .first,
        )
        .width;
    final text = tester.getSize(find.text('Thử lại')).width;
    expect(button - text, 32);
  });
}
