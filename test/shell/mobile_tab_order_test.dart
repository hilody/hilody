import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';
import '../support/icon_button_finders.dart';
import '../support/nav_fixture.dart';

/// Labels of the texts under the focused node, or its debug label.
String _focused() {
  final f = FocusManager.instance.primaryFocus;
  final ctx = f?.context;
  final texts = <String>[];
  void walk(Element e) {
    if (e.widget is Text) texts.add((e.widget as Text).data ?? '');
    e.visitChildren(walk);
  }

  if (ctx is Element) walk(ctx);
  return texts.isEmpty ? '${f?.debugLabel}' : texts.join();
}

void main() {
  // The sidebar's rows share a left edge, the theme buttons do not: a reading
  // order that sorts by left edge instead of top would put them last.
  for (final h in [300.0, 800.0]) {
    testWidgets('Tab in the open mobile sidebar follows the screen order, '
        'height $h', (tester) async {
      await pumpKanaruApp(
        tester,
        extensions: [const NavFixture()],
        width: 400,
        height: h,
        overrides: [hasCurrentTrackProvider.overrideWithValue(true)],
      );
      await tester.tap(byIconButton('Menu').first);
      await tester.pumpAndSettle();
      final seen = <String>[];
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        seen.add(_focused());
      }
      const order = [
        'Alpha',
        'Beta',
        'Gamma',
        'KSegmented 0',
        'KSegmented 1',
        'KSegmented 2',
        'Sleep timer',
        'Gear',
      ];
      expect(seen, order);
    });
  }
}
