import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/online/ui/source/refresh_keys.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:material_ui/material_ui.dart';

import 'source_shell_support.dart';

Future<void> _ctrlR(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
}

final _outside = FocusNode();

/// Moves the primary focus onto the page's own focus node, so F5 goes through
/// the shortcut map and not the keyboard handler.
Future<void> _focusPage(WidgetTester tester) async {
  final node = tester
      .widgetList<Focus>(
        find.descendant(
          of: find.byType(RefreshKeys),
          matching: find.byType(Focus),
        ),
      )
      .map((f) => f.focusNode)
      .firstWhere((n) => n?.debugLabel == 'online source page')!;
  node.requestFocus();
  await tester.pump();
  expect(node.hasPrimaryFocus, isTrue);
}

/// A Now Playing panel that starts open.
class _OpenPanel extends NowPlayingPanel {
  @override
  NowPlayingPanelState build() => const NowPlayingPanelState(open: true);
}

/// [RefreshKeys] alone, with a button to take focus outside it.
Future<ValueNotifier<int>> _pumpKeys(
  WidgetTester tester, {
  bool ticking = true,
  List<Override> overrides = const [],
}) async {
  final count = ValueNotifier(0);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              TextButton(
                focusNode: _outside,
                onPressed: () {},
                child: const Text('outside'),
              ),
              Expanded(
                child: TickerMode(
                  enabled: ticking,
                  child: RefreshKeys(
                    onRefresh: () => count.value++,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return count;
}

void main() {
  testWidgets('pull to refresh asks once, keeps the rows, spinner ends', (
    tester,
  ) async {
    final h = await pumpSource(tester, tabsPage(1, rows: 5));
    await tester.fling(
      find.byType(OnlineCardRow).first,
      const Offset(0, 400),
      1000,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(OnlineCardRow), findsWidgets);
    await tester.pumpAndSettle();
    expect(h.page.refreshes, 1);
    expect(find.byType(RefreshProgressIndicator), findsNothing);
  });

  testWidgets('F5 with the focus inside the page refreshes, Ctrl+R does not', (
    tester,
  ) async {
    final h = await pumpSource(tester, tabsPage(2));
    await _focusPage(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(h.page.refreshes, 1);
    await _ctrlR(tester);
    expect(h.page.refreshes, 1);
  });

  testWidgets('F5 with the focus outside the page refreshes, Ctrl+R does not', (
    tester,
  ) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    final h = await pumpSource(
      tester,
      tabsPage(2),
      outside: Focus(focusNode: node, child: const SizedBox(height: 4)),
    );
    node.requestFocus();
    await tester.pump();
    expect(node.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(h.page.refreshes, 1);
    await _ctrlR(tester);
    expect(h.page.refreshes, 1);
  });

  testWidgets('F5 does nothing while Now Playing is open, focus in or out', (
    tester,
  ) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    final h = await pumpSource(
      tester,
      tabsPage(2),
      overrides: [nowPlayingPanelProvider.overrideWith(_OpenPanel.new)],
      outside: Focus(focusNode: node, child: const SizedBox(height: 4)),
    );
    // Focus inside the page (the shortcut map), then outside (the handler).
    await _focusPage(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(h.page.refreshes, 0);
    node.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(h.page.refreshes, 0);
  });

  testWidgets('building the page does not take focus', (tester) async {
    await pumpSource(tester, tabsPage(2));
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      isNot('online source page'),
    );
  });

  testWidgets('other keys do not refresh', (tester) async {
    final count = await _pumpKeys(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    expect(count.value, 0);
  });

  testWidgets('a paused page lets go of the keys and takes them back', (
    tester,
  ) async {
    var count = await _pumpKeys(tester, ticking: false);
    _outside.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(count.value, 0);
    count = await _pumpKeys(tester);
    _outside.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(count.value, 1);
  });

  testWidgets('a removed page no longer answers the keys', (tester) async {
    final h = await pumpSource(tester, tabsPage(2));
    await tester.pumpWidget(const SizedBox());
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await _ctrlR(tester);
    expect(h.page.refreshes, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a dialog over the page keeps the keys', (tester) async {
    final count = ValueNotifier(0);
    late BuildContext ctx;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (c) {
              ctx = c;
              return Scaffold(
                body: RefreshKeys(
                  onRefresh: () => count.value++,
                  child: const SizedBox.expand(),
                ),
              );
            },
          ),
        ),
      ),
    );
    showDialog<void>(context: ctx, builder: (_) => const AlertDialog());
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(count.value, 0);
  });

  testWidgets('F5 stays quiet under a sheet on the root navigator', (
    tester,
  ) async {
    var count = 0;
    late BuildContext ctx;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (c) {
              ctx = c;
              return Navigator(
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: RefreshKeys(
                      onRefresh: () => count++,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(count, 1);
    showModalBottomSheet<void>(
      context: ctx,
      useRootNavigator: true,
      builder: (_) => const SizedBox(height: 100),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(count, 1);
  });
}
