import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/widgets.dart' show Size, Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/screens/plugins/page/plugin_head_card.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show Divider;

import '../support/page_fixtures.dart';
import '../support/plugin_fixtures.dart';

void main() {
  // The choices live in each job's Settings page, not in the head card.
  for (final kind in [
    'lyrics',
    'translate',
    'ai-translate',
    'ai-chat',
    'streaming',
    'metadata',
  ]) {
    testWidgets('the head card has no use row ($kind)', (tester) async {
      await pumpPlugins(
        tester,
        StoreFixture(),
        location: pagePath,
        size: const Size(400, 2400),
        overrides: pageOverrides(AsyncData(pageData(row: pageRow(kind: kind)))),
      );
      final head = find.byType(PluginHeadCard);
      expect(
        find.descendant(of: head, matching: find.byType(SetupRowFrame)),
        findsNothing,
      );
      expect(
        find.descendant(of: head, matching: find.byType(Divider)),
        findsNothing,
      );
      for (final gone in [
        'Find lyrics automatically',
        'Default translation service',
        'Set as default',
        'Use in AI chat',
      ]) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
    });
  }

  testWidgets('an 80-rune name is laid out in full at 200 % text', (
    tester,
  ) async {
    final name = List.generate(
      10,
      (i) => 'Plugin$i',
    ).join(' ').padRight(80, 'x');
    expect(name.runes.length, 80);
    await pumpPlugins(
      tester,
      StoreFixture(),
      location: pagePath,
      size: const Size(400, 2400),
      textScale: 2,
      overrides: pageOverrides(
        AsyncData(
          pageData(
            row: pageRow(name: name, kind: 'streaming'),
          ),
        ),
      ),
    );
    final finder = find.text(name);
    expect(finder, findsOneWidget);
    final render = tester.renderObject<RenderParagraph>(finder);
    expect(render.didExceedMaxLines, isFalse);
    expect(tester.widget<Text>(finder).overflow, isNull);
  });
}
