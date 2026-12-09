import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/k_fab_menu_parts.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  testWidgets('an item chosen with the mouse that opens a dialog: after the '
      'dialog closes on Esc, focus is on the menu button', (tester) async {
    useWindow(tester, const Size(1300, 800));
    late BuildContext pageContext;
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) {
            pageContext = context;
            return KFabMenu(
              openTooltip: 'Create',
              closeTooltip: 'Close',
              items: [
                KFabMenuItem(
                  icon: KIcons.add,
                  label: 'New',
                  onPressed: () => showKDialog<void>(
                    pageContext,
                    builder: (_) => const AlertDialog(content: Text('dialog')),
                  ),
                ),
              ],
              child: const SizedBox.expand(),
            );
          },
        ),
      ),
    );
    await tester.tap(find.byTooltip('Create'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();
    expect(find.text('dialog'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('dialog'), findsNothing);

    final context = FocusManager.instance.primaryFocus?.context;
    expect(context, isNotNull, reason: 'something holds focus');
    expect(
      context!.findAncestorWidgetOfExactType<FabMenuButton>(),
      isNotNull,
      reason: 'the button of the menu holds focus',
    );
  });

  testWidgets('an item that opens a dialog and then pushes a page leaves '
      'focus off the hidden menu button', (tester) async {
    useWindow(tester, const Size(1300, 800));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildKanaruTheme(brightness: Brightness.light),
        home: Builder(
          builder: (home) => Scaffold(
            body: KFabMenu(
              openTooltip: 'Create',
              closeTooltip: 'Close',
              items: [
                KFabMenuItem(
                  icon: KIcons.add,
                  label: 'New',
                  onPressed: () async {
                    await showKDialog<void>(
                      home,
                      builder: (_) =>
                          const AlertDialog(content: Text('dialog')),
                    );
                    if (!home.mounted) return;
                    // The new page has nothing to autofocus.
                    unawaited(
                      Navigator.of(home).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              const Scaffold(body: Text('new page')),
                        ),
                      ),
                    );
                  },
                ),
              ],
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Create'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('new page'), findsOneWidget);
    final context = FocusManager.instance.primaryFocus?.context;
    expect(
      context?.findAncestorWidgetOfExactType<FabMenuButton>(),
      isNull,
      reason: 'the covered page keeps no focus',
    );
  });
}
