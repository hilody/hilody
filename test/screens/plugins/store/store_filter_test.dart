import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show Size, Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/state/store_filter.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/screens/plugins/store/store_filter_body.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show TextButton;

import '../../../support/icon_button_finders.dart';
import '../support/plugin_fixtures.dart';

StoreFixture _fixture() => StoreFixture(
  items: [
    itemOf('l', StoreItemState.notInstalled, name: 'Lyr', author: 'ann'),
    itemOf(
      't',
      StoreItemState.notInstalled,
      name: 'Trans',
      kind: PluginKind.translate,
      author: 'bob',
      languages: ['vie'],
    ),
    itemOf('h', StoreItemState.installed, name: 'Have', author: 'ann'),
  ],
  live: [liveRow('id-h', name: 'Have', author: 'ann')],
  repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 3)],
);

/// A chip of the Lọc body (the rows underneath carry tags of the same text).
Finder _chip(String label) => find.descendant(
  of: find.byType(StoreFilterBody),
  matching: find.widgetWithText(KChip, label),
);

Future<void> _open(WidgetTester tester) async {
  await tester.tap(byIconButton('Filter'));
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, size) in [
    ('sheet on mobile', const Size(400, 900)),
    ('panel on desktop', const Size(1400, 900)),
  ]) {
    group(name, () {
      testWidgets('groups, live filtering, footer count, clear all', (
        tester,
      ) async {
        final h = await pumpPlugins(tester, _fixture(), size: size);
        await _open(tester);
        expect(find.text('Plugin type'), findsOneWidget);
        expect(find.text('Status'), findsOneWidget);
        expect(find.text('Language'), findsOneWidget);
        expect(find.text('Author'), findsOneWidget);
        expect(find.text('Repository'), findsOneWidget);
        expect(find.text('Showing 3 plugins'), findsOneWidget);
        // Reset is disabled while nothing is chosen.
        expect(
          tester
              .widget<TextButton>(find.widgetWithText(TextButton, 'Reset'))
              .onPressed,
          isNull,
        );

        // D6: "All" starts selected; specific kind chips start unselected, and
        // Seek bar is gone.
        expect(
          tester.getSemantics(_chip('All')),
          isSemantics(isSelected: true),
        );
        expect(
          tester.getSemantics(_chip('Translation')),
          isSemantics(isSelected: false),
        );
        expect(_chip('Seek bar'), findsNothing);
        await tester.tap(_chip('Translation'));
        await tester.pump();
        expect(
          tester.getSemantics(_chip('All')),
          isSemantics(isSelected: false),
        );
        expect(
          tester.getSemantics(_chip('Translation')),
          isSemantics(isSelected: true),
        );
        expect(find.text('Showing 1 plugin'), findsOneWidget);
        expect(h.container.read(storeFilterProvider).kinds, const {
          PluginKind.translate,
          PluginKind.aiTranslate,
        });
        await tester.ensureVisible(_chip('ann'));
        await tester.pumpAndSettle();
        await tester.tap(_chip('ann'));
        await tester.pump();
        expect(h.container.read(storeFilterProvider).authors, {'ann'});

        await tester.tap(find.text('Reset'));
        await tester.pump();
        expect(h.container.read(storeFilterProvider).isEmpty, isTrue);
        expect(
          tester.getSemantics(_chip('All')),
          isSemantics(isSelected: true),
        );
        expect(find.text('Showing 3 plugins'), findsOneWidget);

        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(find.text('Plugin type'), findsNothing);
      });
    });
  }

  testWidgets('Reset keeps the search text', (tester) async {
    final h = await pumpPlugins(tester, _fixture());
    await tester.enterText(find.byType(KFilterField), 'tra');
    await _open(tester);
    await tester.tap(_chip('Translation'));
    await tester.pump();
    await tester.tap(find.text('Reset'));
    await tester.pump();
    final filter = h.container.read(storeFilterProvider);
    expect(filter.query, 'tra');
    expect(filter.kinds, isEmpty);
  });

  testWidgets('the badge is a dot, never a number, once the filter differs', (
    tester,
  ) async {
    await pumpPlugins(tester, _fixture());
    await _open(tester);
    await tester.tap(_chip('Lyrics'));
    await tester.tap(_chip('Installed'));
    await tester.tap(_chip('bob'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final button = tester.widget<KIconButton>(byIconButton('Filter'));
    expect(button.badgeDot, isTrue);
    expect(button.badgeCount, isNull);
    expect(find.bySemanticsLabel('Filter, differs from default'), findsOne);
  });

  testWidgets('D6: All chip is first, clears kind picks, and clears the dot', (
    tester,
  ) async {
    final h = await pumpPlugins(
      tester,
      StoreFixture(
        items: [
          itemOf('l', StoreItemState.notInstalled, name: 'Lyr'),
          itemOf(
            't',
            StoreItemState.notInstalled,
            name: 'Trans',
            kind: PluginKind.translate,
          ),
        ],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 2)],
      ),
    );
    await _open(tester);
    // "All" is the first chip in Lọc › Plugin type, followed by the 5 groups.
    final chips = tester
        .widgetList<KChip>(
          find.descendant(
            of: find.byType(StoreFilterBody),
            matching: find.byType(KChip),
          ),
        )
        .take(6)
        .map((c) => (c.label as Text).data)
        .toList();
    expect(chips, [
      'All',
      'Lyrics',
      'Translation',
      'Music source',
      'Metadata',
      'AI chat',
    ]);
    expect(_chip('Seek bar'), findsNothing);
    expect(tester.getSemantics(_chip('All')), isSemantics(isSelected: true));
    expect(
      tester.getSemantics(_chip('Lyrics')),
      isSemantics(isSelected: false),
    );
    expect(find.text('Showing 2 plugins'), findsOneWidget);

    await tester.tap(_chip('Lyrics'));
    await tester.pump();
    expect(tester.getSemantics(_chip('All')), isSemantics(isSelected: false));
    expect(tester.getSemantics(_chip('Lyrics')), isSemantics(isSelected: true));
    expect(find.text('Showing 1 plugin'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(tester.widget<KIconButton>(byIconButton('Filter')).badgeDot, isTrue);

    // Tapping All returns to the default state and clears the dot.
    await _open(tester);
    await tester.tap(_chip('All'));
    await tester.pump();
    expect(h.container.read(storeFilterProvider).kinds, isEmpty);
    expect(tester.getSemantics(_chip('All')), isSemantics(isSelected: true));
    expect(find.text('Showing 2 plugins'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<KIconButton>(byIconButton('Filter')).badgeDot,
      isFalse,
    );
    expect(find.bySemanticsLabel('Filter'), findsOneWidget);
  });

  testWidgets('the Metadata chip keeps only metadata plugins', (tester) async {
    await pumpPlugins(
      tester,
      StoreFixture(
        items: [
          itemOf('l', StoreItemState.notInstalled, name: 'Lyr'),
          itemOf(
            'm',
            StoreItemState.notInstalled,
            name: 'Brainz',
            kind: PluginKind.metadata,
          ),
        ],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 2)],
      ),
    );
    await _open(tester);
    await tester.tap(_chip('Metadata'));
    await tester.pump();
    expect(find.text('Showing 1 plugin'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Brainz'), findsOneWidget);
    expect(find.text('Lyr'), findsNothing);
  });

  testWidgets('selecting several kinds shows a dot, no number', (tester) async {
    await pumpPlugins(
      tester,
      StoreFixture(
        items: [
          itemOf('l', StoreItemState.notInstalled, name: 'Lyr'),
          itemOf(
            't',
            StoreItemState.notInstalled,
            name: 'Trans',
            kind: PluginKind.translate,
          ),
          itemOf(
            's',
            StoreItemState.notInstalled,
            name: 'Stream',
            kind: PluginKind.streaming,
          ),
        ],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 3)],
      ),
    );
    expect(
      tester.widget<KIconButton>(byIconButton('Filter')).badgeDot,
      isFalse,
    );
    await _open(tester);
    for (final kind in ['Lyrics', 'Translation', 'Music source']) {
      await tester.tap(_chip(kind));
    }
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final button = byIconButton('Filter');
    expect(tester.widget<KIconButton>(button).badgeDot, isTrue);
    expect(
      find.descendant(of: button, matching: find.byType(Text)),
      findsNothing,
    );
  });

  testWidgets(
    'Installed holds a plugin with an update, Update available only it',
    (tester) async {
      final h = await pumpPlugins(
        tester,
        StoreFixture(
          items: [
            itemOf('u', StoreItemState.updateAvailable, name: 'Upd'),
            itemOf('h', StoreItemState.installed, name: 'Have'),
            itemOf('n', StoreItemState.notInstalled, name: 'Fresh'),
          ],
          live: [
            liveRow('id-u', name: 'Upd'),
            liveRow('id-h', name: 'Have'),
          ],
          repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 3)],
        ),
      );
      await _open(tester);
      await tester.tap(_chip('Installed'));
      await tester.pump();
      expect(find.text('Showing 2 plugins'), findsOneWidget);
      expect(h.container.read(storeFilterProvider).states, {
        StoreStateChip.installed,
      });
      await tester.tap(_chip('Installed'));
      await tester.tap(_chip('Update available'));
      await tester.pump();
      expect(find.text('Showing 1 plugin'), findsOneWidget);
    },
  );

  testWidgets('a group with no values is left out', (tester) async {
    await pumpPlugins(
      tester,
      StoreFixture(
        items: [
          itemOf('l', StoreItemState.notInstalled, name: 'Lyr', author: ''),
        ],
        repos: const [],
      ),
    );
    await _open(tester);
    expect(find.text('Plugin type'), findsOneWidget);
    expect(find.text('Language'), findsNothing);
    expect(find.text('Author'), findsNothing);
    expect(find.text('Repository'), findsNothing);
  });

  testWidgets('Esc closes the desktop panel like Done', (tester) async {
    await pumpPlugins(tester, _fixture(), size: const Size(1400, 900));
    await _open(tester);
    expect(find.text('Plugin type'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Plugin type'), findsNothing);
  });

  testWidgets('the desktop panel lines up with the Filter button', (
    tester,
  ) async {
    await pumpPlugins(tester, _fixture(), size: const Size(1400, 900));
    final button = tester.getRect(byIconButton('Filter'));
    await _open(tester);
    final panel = tester.getRect(find.byType(StoreFilterBody));
    expect(panel.right, closeTo(button.right, 1));
    expect(panel.width, 360);
  });

  testWidgets('Lọc › Repository omits skins-only repositories (C4)', (
    tester,
  ) async {
    final fixture = StoreFixture(
      items: [itemOf('l', StoreItemState.notInstalled, name: 'Lyr')],
      repos: const [
        RepoView(id: 1, name: 'Plugins Repo', url: 'u1', pluginCount: 1),
        RepoView(
          id: 2,
          name: 'Hilody Skins',
          url: 'u2',
          pluginCount: 0,
          skinCount: 28,
        ),
      ],
    );
    await pumpPlugins(tester, fixture);
    await _open(tester);
    expect(_chip('Plugins Repo'), findsOneWidget);
    expect(_chip('Hilody Skins'), findsNothing);
  });
}
