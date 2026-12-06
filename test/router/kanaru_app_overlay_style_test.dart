import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/router/ui/app_theme_provider.dart';
import 'package:kanaru/src/screens/settings/state/appearance_settings.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';

SystemUiOverlayStyle _rootStyle(WidgetTester tester) => tester
    .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
    )
    .value;

void main() {
  test('overlay style: transparent bar, icons contrast the theme', () {
    final light = kanaruOverlayStyle(Brightness.light);
    expect(light.statusBarColor, Colors.transparent);
    expect(light.systemStatusBarContrastEnforced, isFalse);
    expect(light.statusBarIconBrightness, Brightness.dark);
    final dark = kanaruOverlayStyle(Brightness.dark);
    expect(dark.statusBarColor, Colors.transparent);
    expect(dark.statusBarIconBrightness, Brightness.light);
  });

  testWidgets('root region and AppBar theme follow the theme brightness', (
    tester,
  ) async {
    final c = await pumpKanaruApp(tester);
    await c.read(themeChoiceProvider.notifier).set(ThemeChoice.light);
    await tester.pumpAndSettle();
    expect(_rootStyle(tester).statusBarIconBrightness, Brightness.dark);
    expect(
      c.read(appThemeProvider(Brightness.light)).appBarTheme.systemOverlayStyle,
      kanaruOverlayStyle(Brightness.light),
    );

    await c.read(themeChoiceProvider.notifier).set(ThemeChoice.dark);
    await tester.pumpAndSettle();
    expect(_rootStyle(tester).statusBarIconBrightness, Brightness.light);
    expect(
      c.read(appThemeProvider(Brightness.dark)).appBarTheme.systemOverlayStyle,
      kanaruOverlayStyle(Brightness.dark),
    );
  });
}
