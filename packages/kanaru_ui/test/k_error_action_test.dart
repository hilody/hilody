import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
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

Finder _drawn() => find
    .descendant(of: find.byType(KErrorAction), matching: find.byType(Material))
    .first;

void _noop() {}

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

  testWidgets('busy: spinner over the label, locked, width and fill kept', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(host(_action(onPressed: () => taps++)));
    final idle = tester.getSize(find.byType(FilledButton)).width;
    final idleFill = _surface(tester).color;
    await tester.pumpWidget(host(_action(onPressed: () => taps++, busy: true)));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.getSize(find.byType(FilledButton)).width, idle);
    expect(_surface(tester).color, idleFill);
    await tester.tap(find.byType(KErrorAction), warnIfMissed: false);
    expect(taps, 0);
  });

  testWidgets('busy: a screen reader still hears the label, or the busy one', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host(_action(onPressed: () {}, busy: true)));
    expect(find.bySemanticsLabel('Thử lại'), findsOneWidget);
    await tester.pumpWidget(
      host(
        Center(
          child: KErrorAction(
            label: 'Thử lại',
            busyLabel: 'Đang thử lại',
            busy: true,
            onPressed: () {},
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Đang thử lại'), findsOneWidget);
    expect(find.bySemanticsLabel('Thử lại'), findsNothing);
    semantics.dispose();
  });

  testWidgets('locked: the fill stays, only the label dims', (tester) async {
    await tester.pumpWidget(host(_action()));
    final scheme = Theme.of(tester.element(find.text('Thử lại'))).colorScheme;
    expect(_surface(tester).color, scheme.secondaryContainer);
  });

  testWidgets('an icon comes before the label', (tester) async {
    await tester.pumpWidget(
      host(
        const Center(
          child: KErrorAction(
            label: 'Quét lại',
            icon: KIcons.rescan,
            onPressed: _noop,
          ),
        ),
      ),
    );
    expect(
      tester.getRect(find.byIcon(KIcons.rescan)).right,
      lessThan(tester.getRect(find.text('Quét lại')).left),
    );
  });

  // The shell (the width) decides, whatever the platform is.
  for (final (width, height, radius, platform) in [
    (400.0, 40.0, KRadius.sm, TargetPlatform.android),
    (1300.0, 32.0, KRadius.xs, TargetPlatform.linux),
    (1300.0, 32.0, KRadius.xs, TargetPlatform.android),
    (400.0, 40.0, KRadius.sm, TargetPlatform.linux),
  ]) {
    testWidgets('${width}dp on $platform: $height tall, corners $radius', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        useWindow(tester, Size(width, 800));
        await tester.pumpWidget(host(_action(onPressed: () {})));
        // The tap area may be taller (48 on touch); the drawn button is not.
        expect(tester.getSize(_drawn()).height, height);
        expect(
          (_surface(tester).shape as RoundedRectangleBorder).borderRadius,
          radius,
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('locked label is readable on the button, $brightness', (
      tester,
    ) async {
      await tester.pumpWidget(host(_action(), brightness: brightness));
      final scheme = Theme.of(tester.element(find.text('Thử lại'))).colorScheme;
      for (final band in [null, scheme.onErrorContainer]) {
        final (fill, label) = KErrorAction.colors(scheme, band);
        final ground = band == null ? scheme.surface : scheme.errorContainer;
        final base = Color.alphaBlend(fill, ground);
        final text = Color.alphaBlend(
          label.withValues(alpha: KErrorAction.lockedLabel),
          base,
        );
        final a = text.computeLuminance() + 0.05;
        final b = base.computeLuminance() + 0.05;
        final ratio = a > b ? a / b : b / a;
        expect(ratio, greaterThanOrEqualTo(3), reason: 'band $band');
      }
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
