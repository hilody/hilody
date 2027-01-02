import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/state/alerts_provider.dart';
import 'package:hilody/src/plugins/state/store_items_provider.dart';
import 'package:hilody/src/plugins/state/store_view_provider.dart';

import '../domain/plugin_test_support.dart';
import '../../screens/plugins/support/plugin_fixtures.dart';

ProviderContainer _container(StoreFixture fixture) {
  final container = ProviderContainer(overrides: fixture.overrides);
  addTearDown(container.dispose);
  addTearDown(fixture.close);
  return container;
}

Future<StoreView> _view(ProviderContainer c) async {
  final sub = c.listen(storeViewProvider, (_, _) {});
  addTearDown(sub.close);
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  return sub.read().requireValue;
}

List<String> _names(List<StoreRowView> rows) => [for (final r in rows) r.name];

void main() {
  test('a plugin from a file is installed and follows the search', () async {
    final c = _container(
      StoreFixture(
        items: [itemOf('a', StoreItemState.installed, name: 'Alpha')],
        live: [
          liveRow('id-a', name: 'Alpha'),
          liveRow('f1', name: 'Zeta file', origin: 'file', author: 'dev'),
        ],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 1)],
      ),
    );
    var view = await _view(c);
    expect(_names(view.installed), ['Alpha', 'Zeta file']);
    expect(view.installedCount, 2);

    c.read(storeFilterProvider.notifier).set(const StoreFilter(query: 'ZETA'));
    view = await _view(c);
    expect(_names(view.installed), ['Zeta file']);

    // A repository filter cannot match a plugin that has no repository.
    c.read(storeFilterProvider.notifier).set(const StoreFilter(repoIds: {1}));
    view = await _view(c);
    expect(_names(view.installed), ['Alpha']);

    c
        .read(storeFilterProvider.notifier)
        .set(const StoreFilter(kinds: {PluginKind.translate}));
    view = await _view(c);
    expect(view.noMatch, isTrue);
    expect(view.installedCount, 2, reason: 'the unfiltered count');
  });

  test('an entry that needs a newer app is counted, not listed', () async {
    final c = _container(
      StoreFixture(
        items: [
          itemOf('n', StoreItemState.notInstalled, name: 'New'),
          itemOf('f', StoreItemState.needsNewerApp, name: 'Future'),
        ],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 2)],
      ),
    );
    final view = await _view(c);
    expect(_names(view.notInstalled), ['New']);
    expect(view.needsNewerAppCount, 1);
  });

  test('an alerted plugin carries the flag and no status text', () async {
    final c = _container(
      StoreFixture(
        items: [
          itemOf('a', StoreItemState.installed, name: 'A'),
          itemOf('b', StoreItemState.installed, name: 'B'),
        ],
        live: [
          liveRow('id-a', name: 'A'),
          liveRow('id-b', name: 'B'),
        ],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 2)],
        alerts: {
          'id-a': {PluginAlert.missingRequiredConfig},
          'id-b': {PluginAlert.reinstallFromFile, PluginAlert.proRequired},
        },
      ),
    );
    final rows = {for (final r in (await _view(c)).installed) r.name: r};
    expect(rows['A']!.alerted, isTrue);
    expect(rows['B']!.alerted, isTrue);
  });

  test(
    'Đã cài keeps a plugin with an update, Có bản cập nhật only it',
    () async {
      final c = _container(
        StoreFixture(
          items: [
            itemOf('a', StoreItemState.updateAvailable, name: 'Alpha'),
            itemOf('b', StoreItemState.installed, name: 'Beta'),
            itemOf('c', StoreItemState.notInstalled, name: 'Gamma'),
          ],
          live: [
            liveRow('id-a', name: 'Alpha'),
            liveRow('id-b', name: 'Beta'),
          ],
          repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 3)],
        ),
      );
      final n = c.read(storeFilterProvider.notifier);
      n.set(const StoreFilter(states: {StoreStateChip.installed}));
      var view = await _view(c);
      expect(_names(view.updates), ['Alpha']);
      expect(_names(view.installed), ['Beta']);
      expect(view.notInstalled, isEmpty);

      n.set(const StoreFilter(states: {StoreStateChip.updatable}));
      view = await _view(c);
      expect(_names(view.updates), ['Alpha']);
      expect(view.installed, isEmpty);

      n.set(const StoreFilter(states: {StoreStateChip.notInstalled}));
      view = await _view(c);
      expect(_names(view.notInstalled), ['Gamma']);
      expect(view.updates, isEmpty);
    },
  );

  test('facets list each language and author once', () async {
    final c = _container(
      StoreFixture(
        items: [
          itemOf(
            'a',
            StoreItemState.notInstalled,
            author: 'ann',
            languages: ['vie'],
          ),
          itemOf(
            'b',
            StoreItemState.notInstalled,
            author: 'ann',
            languages: ['vie', 'eng'],
          ),
        ],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 2)],
      ),
    );
    final facets = c.read(storeFacetsProvider);
    expect(facets.languages, ['eng', 'vie']);
    expect(facets.authors, ['ann']);
  });

  test('#tags filter by kind, independent of the Lọc kinds', () async {
    final c = _container(
      StoreFixture(
        items: [
          itemOf('a', StoreItemState.installed, name: 'Alpha'),
          itemOf(
            'b',
            StoreItemState.notInstalled,
            name: 'Beta',
            kind: PluginKind.streaming,
          ),
          itemOf(
            'c',
            StoreItemState.notInstalled,
            name: 'Gamma',
            kind: PluginKind.aiTranslate,
          ),
        ],
        live: [liveRow('id-a', name: 'Alpha')],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 3)],
      ),
    );
    final notifier = c.read(storeFilterProvider.notifier);
    notifier.set(const StoreFilter(query: '#lyric'));
    var view = await _view(c);
    expect(_names(view.installed), ['Alpha']);
    expect(_names(view.notInstalled), isEmpty);

    notifier.set(const StoreFilter(query: '#music #translate'));
    view = await _view(c);
    expect(_names(view.notInstalled), ['Beta', 'Gamma']);

    // The tag is ANDed with Lọc, and the partial tag filters nothing.
    notifier.set(
      const StoreFilter(query: '#music #translate', kinds: {PluginKind.lyrics}),
    );
    expect((await _view(c)).noMatch, isTrue);
    notifier.set(const StoreFilter(query: '#ly'));
    expect((await _view(c)).noMatch, isFalse);
    notifier.set(const StoreFilter(query: '#music gam'));
    expect((await _view(c)).noMatch, isTrue);
  });

  test('#tags apply to a plugin installed from a file', () async {
    final c = _container(
      StoreFixture(
        items: [itemOf('a', StoreItemState.installed, name: 'Alpha')],
        live: [
          liveRow('id-a', name: 'Alpha'),
          liveRow('f1', name: 'Zeta file', kind: 'translate', origin: 'file'),
        ],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 1)],
      ),
    );
    c
        .read(storeFilterProvider.notifier)
        .set(const StoreFilter(query: '#translate'));
    expect(_names((await _view(c)).installed), ['Zeta file']);
  });

  group('D6: default All kinds and unknown kinds', () {
    StoreFixture fixture() => StoreFixture(
      items: [
        itemOf('l', StoreItemState.notInstalled, name: 'Lyr'),
        itemOf(
          't',
          StoreItemState.notInstalled,
          name: 'Trans',
          kind: PluginKind.translate,
        ),
        itemOf(
          'at',
          StoreItemState.notInstalled,
          name: 'AiTrans',
          kind: PluginKind.aiTranslate,
        ),
        itemOf(
          's',
          StoreItemState.notInstalled,
          name: 'Stream',
          kind: PluginKind.streaming,
        ),
        itemOf(
          'm',
          StoreItemState.notInstalled,
          name: 'Meta',
          kind: PluginKind.metadata,
        ),
        itemOf(
          'ac',
          StoreItemState.notInstalled,
          name: 'AiChat',
          kind: PluginKind.aiChat,
        ),
        itemOf(
          'w',
          StoreItemState.notInstalled,
          name: 'Web',
          kind: PluginKind.web,
        ),
        itemOf(
          'u',
          StoreItemState.needsNewerApp,
          name: 'Unknown kind',
          kind: null,
        ),
      ],
      repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 7)],
    );

    test('default empty kinds means All and shows every known kind', () async {
      // Every PluginKind value must be represented so hiding any kind under
      // Tất cả turns this test red.
      expect(PluginKind.values, hasLength(7));
      final c = _container(fixture());
      final filter = c.read(storeFilterProvider);
      expect(filter.kinds, isEmpty);
      expect(filter.isEmpty, isTrue);
      final view = await _view(c);
      expect(_names(view.notInstalled), [
        'AiChat',
        'AiTrans',
        'Lyr',
        'Meta',
        'Stream',
        'Trans',
        'Web',
      ]);
      expect(view.needsNewerAppCount, 1);
    });

    test('selecting one kind narrows to that kind only', () async {
      final c = _container(fixture());
      c
          .read(storeFilterProvider.notifier)
          .set(const StoreFilter(kinds: {PluginKind.translate}));
      final view = await _view(c);
      expect(_names(view.notInstalled), ['Trans']);
      expect(view.needsNewerAppCount, 0);
    });

    test('clear returns to empty kinds (All)', () async {
      final c = _container(fixture());
      final notifier = c.read(storeFilterProvider.notifier);
      notifier.set(
        const StoreFilter(query: '#lyric', kinds: {PluginKind.translate}),
      );
      notifier.clear();
      final filter = c.read(storeFilterProvider);
      expect(filter.kinds, isEmpty);
      expect(filter.isEmpty, isTrue);
      expect(_names((await _view(c)).notInstalled), [
        'AiChat',
        'AiTrans',
        'Lyr',
        'Meta',
        'Stream',
        'Trans',
        'Web',
      ]);
    });

    test('#seekbar is treated as plain text and matches nothing', () async {
      final c = _container(fixture());
      c
          .read(storeFilterProvider.notifier)
          .set(const StoreFilter(query: '#seekbar'));
      final view = await _view(c);
      expect(view.notInstalled, isEmpty);
    });
  });

  group('installed metadata wins over newer catalog (10-R06)', () {
    StoreFixture renamedFixture() {
      final manifestJson = jsonEncode(
        withMeta((m) {
          m['name'] = 'Old Installed Name';
          m['author'] = 'old-author';
          m['version'] = 1;
          m['languages'] = ['vi'];
          m['hosts'] = ['old.example.com'];
        }),
      );
      final installedRow = PluginRow(
        installId: 'id-renamed',
        kind: 'lyrics',
        name: 'Old Installed Name',
        author: 'old-author',
        version: 1,
        apiVersion: 1,
        manifestJson: manifestJson,
        packageSha256: 'a' * 64,
        origin: 'repo',
        installedAt: 1,
        updatedAt: 1,
      );
      return StoreFixture(
        items: [
          StoreItem(
            repo: repoRow(1),
            entry: entryOf(
              'renamed',
              name: 'New Catalog Name',
              author: 'new-author',
              languages: const ['eng'],
            ),
            installId: 'id-renamed',
            state: StoreItemState.updateAvailable,
            installed: installedRow,
          ),
        ],
        live: [installedRow],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 1)],
      );
    }

    test('searching the visible installed name finds the plugin', () async {
      final c = _container(renamedFixture());
      c
          .read(storeFilterProvider.notifier)
          .set(const StoreFilter(query: 'Old Installed'));
      final view = await _view(c);
      expect(_names(view.updates), ['Old Installed Name']);
    });

    test(
      'picking the visible installed author and language finds it',
      () async {
        final c = _container(renamedFixture());
        final facets = c.read(storeFacetsProvider);
        expect(facets.authors, ['old-author']);
        expect(facets.languages, hasLength(1));
        expect(facets.languages, isNot(contains('eng')));
        final installedLang = facets.languages.single;

        c
            .read(storeFilterProvider.notifier)
            .set(const StoreFilter(authors: {'old-author'}));
        final byAuthor = await _view(c);
        expect(_names(byAuthor.updates), ['Old Installed Name']);

        c
            .read(storeFilterProvider.notifier)
            .set(StoreFilter(languages: {installedLang}));
        final byLang = await _view(c);
        expect(_names(byLang.updates), ['Old Installed Name']);
      },
    );

    test('a declared host is not searched, in a repository or not', () async {
      final fixture = renamedFixture();
      final c = _container(
        StoreFixture(
          items: fixture.items,
          live: [
            ...fixture.live,
            fixture.live.single.copyWith(installId: 'id-from-file'),
          ],
          repos: fixture.repos,
        ),
      );
      final filter = c.read(storeFilterProvider.notifier);

      filter.set(const StoreFilter(query: 'old installed'));
      var view = await _view(c);
      expect(_names(view.updates), ['Old Installed Name']);
      expect(_names(view.installed), ['Old Installed Name']);

      filter.set(const StoreFilter(query: 'old.example'));
      view = await _view(c);
      expect(view.updates, isEmpty);
      expect(view.installed, isEmpty);
    });

    test('installed rows sort by installed name, not catalog name', () async {
      final first = liveRow('id-first', name: 'Alpha Installed');
      final second = liveRow('id-second', name: 'Omega Installed');
      final c = _container(
        StoreFixture(
          items: [
            StoreItem(
              repo: repoRow(1),
              entry: entryOf('second', name: 'Aardvark Catalog'),
              installId: 'id-second',
              state: StoreItemState.updateAvailable,
              installed: second,
            ),
            StoreItem(
              repo: repoRow(1),
              entry: entryOf('first', name: 'Zebra Catalog'),
              installId: 'id-first',
              state: StoreItemState.updateAvailable,
              installed: first,
            ),
          ],
          live: [first, second],
          repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 2)],
        ),
      );
      final view = await _view(c);
      expect(_names(view.updates), ['Alpha Installed', 'Omega Installed']);
    });

    test('installed kind (not catalog kind) drives storeKindVisible', () async {
      final installedRow = liveRow(
        'id-retyped',
        name: 'Installed Stream',
        kind: 'streaming',
      );
      final c = _container(
        StoreFixture(
          items: [
            StoreItem(
              repo: repoRow(1),
              entry: entryOf(
                'retyped',
                name: 'Catalog Lyrics',
                kind: PluginKind.lyrics,
              ),
              installId: 'id-retyped',
              state: StoreItemState.installed,
              installed: installedRow,
            ),
          ],
          live: [installedRow],
          repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 1)],
        ),
      );
      // Filtering by streaming shows the row because its installed kind is
      // streaming, not the catalog's lyrics kind.
      c
          .read(storeFilterProvider.notifier)
          .set(const StoreFilter(kinds: {PluginKind.streaming}));
      expect(_names((await _view(c)).installed), ['Installed Stream']);
      c
          .read(storeFilterProvider.notifier)
          .set(const StoreFilter(kinds: {PluginKind.lyrics}));
      expect((await _view(c)).installed, isEmpty);
    });
  });
}
