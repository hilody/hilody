import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/data/repos/catalog_codec.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/catalog/suggested_repo.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/state/chat_plugins_usable_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:hilody/src/plugins/state/store_items_provider.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/plugins/state/suggested_repos_provider.dart';
import 'package:hilody/src/plugins/state/web_plugins_usable_provider.dart';
import 'package:hilody/src/screens/plugins/install/package_flow.dart';
import 'package:hilody/src/screens/plugins/store/store_filter_body.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../plugins/data/store_test_support.dart';
import '../plugins/domain/chat_test_support.dart';
import '../plugins/fixtures/catalog_support.dart';
import '../plugins/state/state_test_support.dart';
import '../screens/plugins/support/install_fixtures.dart';
import '../screens/plugins/support/page_fixtures.dart';
import '../screens/plugins/support/plugin_fixtures.dart';
import '../support/icon_button_finders.dart';
import '../support/suggested_repos.dart';
import 'support/chat_core_absent.dart';

const _url = 'https://repo.example.com/plugins.json';

final _noChatPlugins = chatPluginsUsableProvider.overrideWithValue(false);

void main() {
  test('the app turns chat plugins off', () {
    final container = ProviderContainer(overrides: withoutChatEngine());
    addTearDown(container.dispose);
    expect(container.read(chatPluginsUsableProvider), isFalse);
  });

  test('the store lists a chat plugin only once it is installed', () async {
    final h = StateHarness(more: [_noChatPlugins]);
    addTearDown(h.dispose);
    final catalog = okCatalog(
      catalogJson([
        entryJson({'slug': 'mine', 'name': 'Mine', 'type': 'ai-chat'}),
        entryJson({'slug': 'other', 'name': 'Other', 'type': 'ai-chat'}),
        entryJson(),
      ]),
      url: Uri.parse(_url),
    );
    await h.container
        .read(pluginRepoRowsProvider)
        .add(
          url: _url,
          name: 'Kho',
          catalogJson: encodeCatalog(catalog),
          addressKind: AddressKind.public,
          now: 1,
        );
    await h.started();
    await h.container
        .read(pluginRowsProvider)
        .installOrRevive(
          repoInstallId(_url, 'mine'),
          draftOf(packageOf(chatManifest(), {'src/chat.js': 'x'}), 'v3-1'),
          PluginSource.repo(_url, 'mine'),
        );

    final items = (await h.settled(storeItemsProvider)).requireValue;

    expect({for (final i in items) i.entry.slug}, {'mine', 'netease'});
  });

  test('a repository of skills alone is not suggested', () async {
    final container = ProviderContainer(
      overrides: [
        _noChatPlugins,
        suggestedReposProvider.overrideWith(
          (ref) => Stream<List<SuggestedRepo>>.value(testSuggestedRepos),
        ),
        repoViewsProvider.overrideWithValue(const AsyncData([])),
        installedPluginsProvider.overrideWith((ref) => Stream.value(const [])),
      ],
    );
    addTearDown(container.dispose);
    container.listen(repoSuggestionsProvider, (_, _) {});
    await pumpEventQueue();

    expect(
      [for (final r in container.read(repoSuggestionsProvider)) r.name],
      ['Hilody skin', 'Hilody Plugins'],
    );
  });

  for (final (shell, size) in [
    ('phone', const Size(400, 2400)),
    ('desktop', const Size(1400, 2400)),
  ]) {
    testWidgets('$shell: the store filter has no chat chip', (tester) async {
      await pumpPlugins(
        tester,
        StoreFixture(
          items: [itemOf('l', StoreItemState.notInstalled)],
          repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 1)],
        ),
        size: size,
        overrides: [_noChatPlugins],
      );
      await tester.tap(byIconButton('Filter'));
      await tester.pumpAndSettle();

      Finder chip(String label) => find.descendant(
        of: find.byType(StoreFilterBody),
        matching: find.widgetWithText(KChip, label),
      );
      expect(chip('Lyrics'), findsOneWidget);
      expect(chip('AI chat'), findsNothing);
    });

    for (final usable in [false, true]) {
      testWidgets('$shell: the web search chip shows only when a tool can '
          'use it: $usable', (tester) async {
        await pumpPlugins(
          tester,
          StoreFixture(
            items: [itemOf('l', StoreItemState.notInstalled)],
            repos: const [
              RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 1),
            ],
          ),
          size: size,
          overrides: [webPluginsUsableProvider.overrideWithValue(usable)],
        );
        await tester.tap(byIconButton('Filter'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(StoreFilterBody),
            matching: find.widgetWithText(KChip, 'Web search'),
          ),
          usable ? findsOneWidget : findsNothing,
        );
      });
    }

    testWidgets('$shell: a chat plugin page has no "Ask AI" row', (
      tester,
    ) async {
      await pumpPlugins(
        tester,
        StoreFixture(),
        location: pagePath,
        size: size,
        overrides: [
          ...pageOverrides(AsyncData(pageData(row: pageRow(kind: 'aiChat')))),
          _noChatPlugins,
        ],
      );
      expect(find.text('Static facts'), findsOneWidget);
      expect(find.text('Ask AI about this plugin'), findsNothing);
    });

    testWidgets('$shell: the install screen has no "Ask AI" row', (
      tester,
    ) async {
      final ops = FakeInstallOps();
      await pumpFlowHost(
        tester,
        ops: ops,
        size: size,
        overrides: [_noChatPlugins],
        onTap: (c) =>
            installFromRepository(c, ops, installId: 'id-demo', name: 'Demo'),
      );
      expect(find.text('Static facts'), findsOneWidget);
      expect(find.text('Ask AI about this plugin'), findsNothing);
    });
  }
}
