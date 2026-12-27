import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show Divider;
import 'package:hilody/src/plugins/state/plugin_page_provider.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';

import '../support/page_fixtures.dart';
import '../support/plugin_fixtures.dart';

Future<void> _pump(
  WidgetTester tester,
  PluginPageData data, {
  Size size = const Size(400, 2400),
  double textScale = 1,
}) async {
  await pumpPlugins(
    tester,
    StoreFixture(
      repos: const [
        RepoView(
          id: 1,
          name: 'Hilody Plugins',
          url: repoAddress,
          pluginCount: 3,
        ),
      ],
    ),
    location: pagePath,
    size: size,
    textScale: textScale,
    overrides: pageOverrides(AsyncData(data)),
  );
}

void main() {
  for (final (shell, size) in [
    ('narrow', const Size(400, 2400)),
    ('wide', const Size(1400, 2400)),
  ]) {
    testWidgets('$shell: no origin, hosts, date or type rows; the description '
        'is behind the ⓘ', (tester) async {
      await _pump(tester, pageData(), size: size);
      for (final gone in [
        'Installed from',
        'Sends data to',
        'Installed',
        'Type',
        'Description',
        'Demo plugin',
        'music.example.com',
        repoAddress,
      ]) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      final details = find.ancestor(
        of: find.text('Details'),
        matching: find.byType(SetupSection),
      );
      expect(tester.widget<SetupSection>(details).hint, 'Demo plugin');
      expect(
        find.descendant(of: details, matching: find.byType(KHelpIcon)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: details, matching: find.byType(Divider)),
        findsNothing,
      );
    });
  }

  testWidgets('no description: no ⓘ', (tester) async {
    await _pump(tester, pageData(manifest: pageManifest(description: '')));
    expect(find.byType(KHelpIcon), findsNothing);
  });

  testWidgets('features that are not built are dimmed rows', (tester) async {
    await _pump(tester, pageData());
    for (final title in [
      'Static facts',
      'Requests at once, spacing',
      'Plugin’s own storage',
      'Lyrics saved from this source',
      'Log',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(find.text('Coming soon'), findsWidgets);
    expect(find.text('Source code'), findsNothing);
    expect(find.text('Track and cover cache'), findsNothing);
  });

  testWidgets('a translate plugin has the AI tag', (tester) async {
    await _pump(
      tester,
      pageData(
        row: pageRow(kind: 'ai-translate', name: 'Gemini'),
      ),
    );
    expect(find.text('AI'), findsOneWidget);
    expect(find.text('Lyrics saved from this source'), findsNothing);
  });

  testWidgets('an author-less plugin and 200 % text still read', (
    tester,
  ) async {
    await _pump(tester, pageData(row: pageRow(author: null)), textScale: 2);
    expect(tester.takeException(), isNull);
    expect(find.text('Unknown author · version 3'), findsOneWidget);
  });
}
