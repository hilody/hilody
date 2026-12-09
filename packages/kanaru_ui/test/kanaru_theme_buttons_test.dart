import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

Finder _drawn(Finder button) =>
    find.descendant(of: button, matching: find.byType(Material)).first;

Widget _buttons() => Column(
  children: [
    FilledButton(onPressed: () {}, child: const Text('a')),
    TextButton(onPressed: () {}, child: const Text('b')),
    OutlinedButton(onPressed: () {}, child: const Text('c')),
    ElevatedButton(onPressed: () {}, child: const Text('d')),
  ],
);

void main() {
  // The shell (the width) decides, whatever the platform is.
  for (final (width, height, radius, platform) in [
    (400.0, 40.0, KRadius.sm, TargetPlatform.android),
    (1300.0, 32.0, KRadius.xs, TargetPlatform.linux),
    (1300.0, 32.0, KRadius.xs, TargetPlatform.android),
    (400.0, 40.0, KRadius.sm, TargetPlatform.linux),
  ]) {
    testWidgets('${width}dp on $platform: Material buttons are $height tall, '
        'corners $radius', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        useWindow(tester, Size(width, 800));
        await tester.pumpWidget(host(_buttons()));
        for (final type in [
          FilledButton,
          TextButton,
          OutlinedButton,
          ElevatedButton,
        ]) {
          final drawn = _drawn(find.byType(type));
          expect(tester.getSize(drawn).height, height, reason: '$type');
          final shape = tester.widget<Material>(drawn).shape;
          expect((shape as RoundedRectangleBorder).borderRadius, radius);
        }
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('crossing the breakpoint switches the buttons at once', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_buttons()));
    expect(tester.getSize(_drawn(find.byType(FilledButton))).height, 40);
    useWindow(tester, const Size(1300, 800));
    await tester.pumpWidget(host(_buttons()));
    await tester.pump();
    expect(tester.getSize(_drawn(find.byType(FilledButton))).height, 32);
  });

  test('icon and segmented buttons keep their own shape', () {
    final t = buildKanaruTheme(brightness: Brightness.light);
    expect(t.iconButtonTheme.style?.shape, isNull);
    expect(t.segmentedButtonTheme.style?.shape, isNull);
  });

  test('buttons still switch colours without animation', () {
    final t = buildKanaruTheme(brightness: Brightness.light);
    expect(t.filledButtonTheme.style?.animationDuration, Duration.zero);
    expect(t.iconButtonTheme.style?.animationDuration, Duration.zero);
  });
}
