import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/platform/state/edge_to_edge_provider.dart';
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

  test('without edge-to-edge the navigation bar is left to the system', () {
    for (final b in Brightness.values) {
      final style = kanaruOverlayStyle(b);
      expect(style.systemNavigationBarColor, isNull);
      expect(style.systemNavigationBarIconBrightness, isNull);
      expect(style.systemNavigationBarContrastEnforced, isNull);
      expect(style.systemNavigationBarDividerColor, isNull);
    }
  });

  test('edge-to-edge: transparent navigation bar, icons follow the theme', () {
    final light = kanaruOverlayStyle(Brightness.light, edgeToEdge: true);
    expect(light.systemNavigationBarColor, Colors.transparent);
    expect(light.systemNavigationBarDividerColor, Colors.transparent);
    expect(light.systemNavigationBarContrastEnforced, isFalse);
    expect(light.systemNavigationBarIconBrightness, Brightness.dark);
    final dark = kanaruOverlayStyle(Brightness.dark, edgeToEdge: true);
    expect(dark.systemNavigationBarColor, Colors.transparent);
    expect(dark.systemNavigationBarIconBrightness, Brightness.light);
    // The status bar part is the same either way.
    expect(
      light.statusBarIconBrightness,
      kanaruOverlayStyle(Brightness.light).statusBarIconBrightness,
    );
  });

  testWidgets('the root region and AppBar theme carry the edge-to-edge style', (
    tester,
  ) async {
    final c = await pumpKanaruApp(
      tester,
      overrides: [
        edgeToEdgeProvider.overrideWith(
          () => EdgeToEdgeNotifier(initial: true),
        ),
      ],
    );
    await c.read(themeChoiceProvider.notifier).set(ThemeChoice.dark);
    await tester.pumpAndSettle();
    expect(
      _rootStyle(tester),
      kanaruOverlayStyle(Brightness.dark, edgeToEdge: true),
    );
    expect(
      c.read(appThemeProvider(Brightness.dark)).appBarTheme.systemOverlayStyle,
      kanaruOverlayStyle(Brightness.dark, edgeToEdge: true),
    );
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
