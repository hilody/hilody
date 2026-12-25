import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/shell/ui/desktop_top_bar.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';
import '../support/nav_fixture.dart';

String _focused() {
  final f = FocusManager.instance.primaryFocus;
  final ctx = f?.context;
  final texts = <String>[];
  void walk(Element e) {
    if (e.widget is Text) texts.add((e.widget as Text).data ?? '');
    e.visitChildren(walk);
  }

  if (ctx is Element) walk(ctx);
  final label = texts.isEmpty ? '${f?.debugLabel}' : texts.join();
  return '$label@${f?.rect.topLeft}';
}

void main() {
  testWidgets('Tab from no focus visits every sidebar row in order', (
    tester,
  ) async {
    await pumpHilodyApp(
      tester,
      extensions: [const NavFixture()],
      width: 1400,
      height: 900,
      overrides: [hasCurrentTrackProvider.overrideWithValue(true)],
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final seen = <String>[];
    final inTopBar = <bool>[];
    for (var i = 0; i < 25; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      seen.add(_focused());
      inTopBar.add(
        FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<DesktopTopBar>() !=
            null,
      );
    }
    final a = seen.indexWhere((e) => e.startsWith('Alpha@'));
    expect(a, greaterThanOrEqualTo(0), reason: 'Alpha never focused');
    expect(seen.sublist(a, a + 6).map((e) => e.split('@').first), [
      'Alpha',
      'Beta',
      'Gamma',
      'ThemeFollow system',
      'Sleep timer',
      'Gear',
    ]);
    // Before the sidebar come only the top bar buttons (toggle, history,
    // search...), all at the top edge.
    expect(
      inTopBar.sublist(0, a),
      everyElement(isTrue),
      reason: 'only top bar buttons precede the sidebar: $seen',
    );
  });
}
