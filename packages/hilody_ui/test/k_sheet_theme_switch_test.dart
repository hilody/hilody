import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

/// What the sheet holding [text] is painted with: the innermost fill as large
/// as the whole sheet (cards inside it are smaller).
Color _sheetFill(WidgetTester t, String text) {
  final sheet = t.element(
    find.ancestor(of: find.text(text), matching: find.byType(BottomSheet)),
  );
  Color? fill;
  t.element(find.text(text)).visitAncestorElements((element) {
    final color = switch (element.widget) {
      ColoredBox(:final color) => color,
      Material(:final color) => color,
      _ => null,
    };
    if (color == null || color.a == 0 || element.size != sheet.size) {
      return true;
    }
    fill = color;
    return false;
  });
  return fill!;
}

Future<BuildContext> _pumpHost(
  WidgetTester t,
  ValueNotifier<ThemeMode> mode, {
  ThemeData? local,
  ValueNotifier<Color>? seed,
}) async {
  useWindow(t, const Size(400, 800));
  late BuildContext context;
  final body = Scaffold(
    body: Builder(
      builder: (c) {
        context = c;
        return const SizedBox.shrink();
      },
    ),
  );
  await t.pumpWidget(
    ListenableBuilder(
      listenable: Listenable.merge([mode, seed]),
      builder: (_, _) {
        final color = seed?.value ?? hilodySeed;
        return MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light, seed: color),
          darkTheme: buildHilodyTheme(brightness: Brightness.dark, seed: color),
          themeMode: mode.value,
          home: local == null ? body : Theme(data: local, child: body),
        );
      },
    ),
  );
  return context;
}

void main() {
  final light = buildHilodyTheme(brightness: Brightness.light).colorScheme;
  final dark = buildHilodyTheme(brightness: Brightness.dark).colorScheme;

  testWidgets('an open menu and its sub sheet follow a theme switch', (
    t,
  ) async {
    final mode = ValueNotifier(ThemeMode.light);
    addTearDown(mode.dispose);
    final context = await _pumpHost(t, mode);
    showKLayeredMenu(
      context,
      root: KMenuPage(
        groups: [
          [
            KMenuRow(
              title: 'More',
              opens: KMenuPage(
                title: 'Sub',
                groups: [
                  [KMenuRow(title: 'Deep', onTap: () {})],
                ],
              ),
            ),
          ],
        ],
      ),
    );
    await t.pumpAndSettle();
    expect(_sheetFill(t, 'More'), light.surfaceContainerLow);

    mode.value = ThemeMode.dark;
    await t.pumpAndSettle();
    expect(_sheetFill(t, 'More'), dark.surfaceContainerLow);

    await t.tap(find.text('More'));
    await t.pumpAndSettle();
    expect(_sheetFill(t, 'Deep'), dark.surfaceContainerLow);

    mode.value = ThemeMode.light;
    await t.pumpAndSettle();
    expect(_sheetFill(t, 'Deep'), light.surfaceContainerLow);
    // The receded menu under it follows too.
    expect(_sheetFill(t, 'More'), light.surfaceContainerHigh);
  });

  testWidgets('an open showKSheet follows a theme switch', (t) async {
    final mode = ValueNotifier(ThemeMode.light);
    addTearDown(mode.dispose);
    final context = await _pumpHost(t, mode);
    showKSheet<void>(
      context,
      builder: (_) => const SizedBox(height: 200, child: Text('body')),
    );
    await t.pumpAndSettle();
    mode.value = ThemeMode.dark;
    await t.pumpAndSettle();
    expect(_sheetFill(t, 'body'), dark.surfaceContainerLow);
  });

  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('an open sheet follows a new app color, ${theme.name}', (
      t,
    ) async {
      const green = Color(0xFF43A047);
      final mode = ValueNotifier(theme);
      final seed = ValueNotifier(hilodySeed);
      addTearDown(mode.dispose);
      addTearDown(seed.dispose);
      final context = await _pumpHost(t, mode, seed: seed);
      showKSheet<void>(
        context,
        builder: (_) => const SizedBox(height: 200, child: Text('body')),
      );
      await t.pumpAndSettle();
      final before = _sheetFill(t, 'body');
      seed.value = green;
      await t.pumpAndSettle();
      final expected = buildHilodyTheme(
        brightness: theme == ThemeMode.light
            ? Brightness.light
            : Brightness.dark,
        seed: green,
      ).colorScheme.surfaceContainerLow;
      expect(expected, isNot(before));
      expect(_sheetFill(t, 'body'), expected);
    });
  }

  testWidgets('a sheet opened under its own theme keeps it', (t) async {
    final mode = ValueNotifier(ThemeMode.light);
    addTearDown(mode.dispose);
    final local = buildHilodyTheme(brightness: Brightness.dark);
    final context = await _pumpHost(t, mode, local: local);
    showKSheet<void>(
      context,
      builder: (_) => const SizedBox(height: 200, child: Text('body')),
    );
    await t.pumpAndSettle();
    mode.value = ThemeMode.dark;
    await t.pumpAndSettle();
    mode.value = ThemeMode.light;
    await t.pumpAndSettle();
    expect(_sheetFill(t, 'body'), dark.surfaceContainerLow);
  });
}
