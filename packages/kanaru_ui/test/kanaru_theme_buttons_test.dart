import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

BorderRadius? _radius(ButtonStyle? style) {
  final shape = style?.shape?.resolve(const {});
  return (shape as RoundedRectangleBorder?)?.borderRadius as BorderRadius?;
}

void main() {
  for (final (platform, radius) in [
    (TargetPlatform.android, KRadius.sm),
    (TargetPlatform.iOS, KRadius.sm),
    (TargetPlatform.linux, KRadius.xs),
    (TargetPlatform.macOS, KRadius.xs),
    (TargetPlatform.windows, KRadius.xs),
  ]) {
    test(
      '$platform: filled, text, outlined and elevated buttons get $radius',
      () {
        final t = buildKanaruTheme(
          brightness: Brightness.light,
          platform: platform,
        );
        expect(_radius(t.filledButtonTheme.style), radius);
        expect(_radius(t.textButtonTheme.style), radius);
        expect(_radius(t.outlinedButtonTheme.style), radius);
        expect(_radius(t.elevatedButtonTheme.style), radius);
      },
    );
  }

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
