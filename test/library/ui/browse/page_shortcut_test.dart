import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/browse/page_shortcut.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:material_ui/material_ui.dart';

/// A Now Playing panel that starts open.
class _OpenPanel extends NowPlayingPanel {
  @override
  NowPlayingPanelState build() => const NowPlayingPanelState(open: true);
}

class _Page extends StatefulWidget {
  const _Page({required this.onPress, required this.child});

  final VoidCallback onPress;
  final Widget child;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  late final _shortcut = PageShortcut(context, LogicalKeyboardKey.keyA, () {
    widget.onPress();
    return true;
  });

  @override
  void initState() {
    super.initState();
    _shortcut.attach();
  }

  @override
  void dispose() {
    _shortcut.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The page sits on a nested navigator, like a tab of the app.
class _Host {
  int count = 0;
  late BuildContext root;
  late BuildContext page;

  Future<void> pump(
    WidgetTester tester, {
    bool ticking = true,
    List<Override> overrides = const [],
    Widget child = const SizedBox.expand(),
  }) => tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        home: Builder(
          builder: (c) {
            root = c;
            return Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  body: TickerMode(
                    enabled: ticking,
                    child: _Page(
                      onPress: () => count++,
                      child: Builder(
                        builder: (c) {
                          page = c;
                          return child;
                        },
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

Future<void> _chord(
  WidgetTester tester, [
  LogicalKeyboardKey modifier = LogicalKeyboardKey.controlLeft,
  LogicalKeyboardKey? extra,
]) async {
  await tester.sendKeyDownEvent(modifier);
  if (extra != null) await tester.sendKeyDownEvent(extra);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
  if (extra != null) await tester.sendKeyUpEvent(extra);
  await tester.sendKeyUpEvent(modifier);
}

void main() {
  testWidgets('runs with no focus in the page', (tester) async {
    final host = _Host();
    await host.pump(tester);
    await _chord(tester);
    await _chord(tester, LogicalKeyboardKey.metaLeft);
    expect(host.count, 2);
  });

  testWidgets('quiet while Now Playing is open', (tester) async {
    final host = _Host();
    await host.pump(
      tester,
      overrides: [nowPlayingPanelProvider.overrideWith(_OpenPanel.new)],
    );
    await _chord(tester);
    expect(host.count, 0);
  });

  testWidgets('quiet under a root dialog', (tester) async {
    final host = _Host();
    await host.pump(tester);
    showDialog<void>(context: host.root, builder: (_) => const AlertDialog());
    await tester.pumpAndSettle();
    await _chord(tester);
    expect(host.count, 0);
  });

  testWidgets('quiet under a dialog of its own tab', (tester) async {
    final host = _Host();
    await host.pump(tester);
    // Not opaque, so the page keeps its tickers.
    showDialog<void>(
      context: host.page,
      useRootNavigator: false,
      builder: (_) => const AlertDialog(),
    );
    await tester.pumpAndSettle();
    await _chord(tester);
    expect(host.count, 0);
  });

  testWidgets('quiet in a tab that is not showing', (tester) async {
    final host = _Host();
    await host.pump(tester, ticking: false);
    await _chord(tester);
    expect(host.count, 0);
  });

  testWidgets('quiet while typing', (tester) async {
    final host = _Host();
    await host.pump(tester, child: const TextField(autofocus: true));
    await tester.pump();
    await _chord(tester);
    expect(host.count, 0);
  });

  testWidgets('Shift or Alt makes it another chord', (tester) async {
    final host = _Host();
    await host.pump(tester);
    for (final extra in [
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.altLeft,
    ]) {
      await _chord(tester, LogicalKeyboardKey.controlLeft, extra);
    }
    expect(host.count, 0);
  });
}
