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
    ValueListenableBuilder<ThemeMode>(
      valueListenable: mode,
      builder: (_, value, _) => MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        darkTheme: buildHilodyTheme(brightness: Brightness.dark),
        themeMode: value,
        home: local == null ? body : Theme(data: local, child: body),
      ),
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
