import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/data/repos/catalog_codec.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/install/free_rule.dart';
import 'package:hilody/src/plugins/domain/install/held_package.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/install/update_diff.dart';
import 'package:hilody/src/plugins/state/install_ops.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_items_provider.dart';

import '../data/store_test_support.dart';
import '../domain/plugin_test_support.dart';
import '../fixtures/catalog_support.dart';
import 'state_test_support.dart';

const _url = 'https://repo.example.com/plugins.json';

void main() {
  late StateHarness h;
  tearDown(() => h.dispose());

  Future<void> addRepo(
    List<Map<String, Object?>> entries, {
    String url = _url,
    String name = 'Kho',
  }) async {
    final catalog = okCatalog(
      catalogJson([for (final e in entries) entryJson(e)]),
      url: Uri.parse(url),
    );
    await h.container
        .read(pluginRepoRowsProvider)
        .add(
          url: url,
          name: name,
          catalogJson: encodeCatalog(catalog),
          addressKind: AddressKind.public,
          now: 1,
        );
  }

  Future<void> install(String slug, {int version = 3, String? kind}) async {
    final package = kind == 'streaming'
        ? packageOf(streamingManifest(), {'src/stream.js': 'x'})
        : packageOf(withMeta((m) => m['version'] = version));
    await h.started();
    await h.container
        .read(pluginRowsProvider)
        .installOrRevive(
          repoInstallId(_url, slug),
          draftOf(package, 'v$version-1'),
          PluginSource.repo(_url, slug),
        );
  }

  Future<StoreSections> sections() async {
    final value = await h.settled(storeSectionsProvider);
    return value.requireValue;
  }

  List<String> slugs(List<StoreItem> items) => [
    for (final i in items) i.entry.slug,
  ];

  Future<void> openWithFullTranslationSlot(LicenseStatus license) async {
    h = StateHarness(
      unlocked: license == LicenseStatus.granted,
      more: [
        proFeatureStatusProvider(multiStreamingFeature)
            .overrideWithValue(license),
        freePluginLimitsProvider.overrideWithValue(const {
          FreeSlot.lyrics: 3,
          FreeSlot.translation: 3,
          FreeSlot.metadata: 2,
          FreeSlot.aiChat: 2,
        }),
      ],
    );
    await addRepo([
      for (final (slug, type) in [
        ('lyrics', 'lyrics'),
        ('translate', 'translate'),
        ('ai', 'ai-translate'),
        ('meta', 'metadata'),
      ])
        {'slug': slug, 'type': type},
    ]);
    // Three translation plugins of both kinds, two lyrics, one metadata.
    final packages = [
      packageOf(translateManifest(), {'src/translate.js': 'x'}),
      packageOf(translateManifest(), {'src/translate.js': 'x'}),
      packageOf(aiManifest(), {'src/translate.js': 'x'}),
      packageOf(),
      packageOf(),
      packageOf(metadataManifest(), {'src/song.js': 'x'}),
    ];
    await h.started();
    for (final (i, package) in packages.indexed) {
      await h.container
          .read(pluginRowsProvider)
          .installOrRevive(
            testInstallId(i + 1),
            draftOf(package, 'v1-$i'),
            const PluginSource.file('a.zip'),
          );
    }
  }

  Future<Map<String, StoreItemState>> newStates() async => {
    for (final item in (await sections()).notInstalled)
      item.entry.slug: item.state,
  };

  Future<FreeSlot?> fullSlotOf(
    Map<String, Object?> manifest, {
    PackageReview review = const InstallReview(),
  }) => h.container
      .read(installOpsProvider)
      .freeSlotFull(
        HeldPackage(
          token: 't',
          package: packageOf(manifest, {'src/translate.js': 'x'}),
          installId: testInstallId(99),
          source: const FileHeldSource('a.zip'),
          review: review,
          snapshot: null,
        ),
      );

  test('only entries of a full slot are locked', () async {
    await openWithFullTranslationSlot(LicenseStatus.locked);
    expect(await newStates(), {
      'lyrics': StoreItemState.notInstalled,
      'translate': StoreItemState.locked,
      'ai': StoreItemState.locked,
      'meta': StoreItemState.notInstalled,
    });
    expect(await fullSlotOf(aiManifest()), FreeSlot.translation);
    expect(await fullSlotOf(validManifest()), isNull);
    // An update is not stopped up front.
    const update = UpdateReview(
      UpdateDiff(versionOrder: VersionOrder.newer, kindChange: KindChange.none),
    );
    expect(await fullSlotOf(aiManifest(), review: update), isNull);
  });

  test('with Pro no entry is locked', () async {
    await openWithFullTranslationSlot(LicenseStatus.granted);
    expect((await newStates()).values.toSet(), {StoreItemState.notInstalled});
    expect(await fullSlotOf(aiManifest()), isNull);
  });

  test('update progress does not rebuild the store list', () async {
    h = StateHarness();
    await addRepo([
      {'slug': 'new'},
    ]);
    await h.started();
    await h.settled(storeItemsProvider);
    var builds = 0;
    h.addListener(h.container.listen(storeItemsProvider, (_, _) => builds++));
    h.container
        .read(pluginActionsProvider)
        .activity
        .setUpdateAll(const UpdateAllState(running: true, total: 2));
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(builds, 0);
  });

  test('states and sections: an updatable plugin only under updates', () async {
    h = StateHarness();
    await addRepo([
      {'slug': 'new', 'name': 'Brand new'},
      {'slug': 'have'},
      {'slug': 'old', 'version': 4},
      {'slug': 'future', 'apiVersion': 99},
    ]);
    await install('have');
    await install('old');

    final s = await sections();

    expect(slugs(s.updates), ['old']);
    expect(slugs(s.installed), ['have']);
    expect(slugs(s.notInstalled)..sort(), ['future', 'new']);
    expect(
      s.notInstalled.firstWhere((i) => i.entry.slug == 'future').state,
      StoreItemState.needsNewerApp,
    );
  });

  test(
    'search folds case and diacritics over name, author, repo, not host',
    () async {
      h = StateHarness();
      await addRepo([
        {'slug': 'a', 'name': 'Nhạc của tui', 'author': 'Hiếu'},
        {
          'slug': 'b',
          'name': 'Other',
          'hosts': ['api.zing.vn'],
        },
      ], name: 'Kho Việt');
      final notifier = h.container.read(storeFilterProvider.notifier);

      notifier.set(const StoreFilter(query: 'NHAC tui'));
      expect(slugs((await sections()).notInstalled), ['a']);
      notifier.set(const StoreFilter(query: 'hieu'));
      expect(slugs((await sections()).notInstalled), ['a']);
      notifier.set(const StoreFilter(query: 'zing'));
      expect((await sections()).isEmpty, isTrue);
      notifier.set(const StoreFilter(query: 'kho viet'));
      expect((await sections()).length, 2);
      notifier.set(const StoreFilter(query: 'nope'));
      expect((await sections()).isEmpty, isTrue);
    },
  );

  test('filters: kind, state, language, author, repository', () async {
    h = StateHarness();
    await addRepo([
      {
        'slug': 'ly',
        'languages': ['vi'],
        'author': 'x',
      },
      {'slug': 'tr', 'type': 'translate', 'author': 'y'},
      {
        'slug': 'en',
        'languages': ['en'],
      },
    ]);
    await install('ly');
    final n = h.container.read(storeFilterProvider.notifier);

    n.set(const StoreFilter(kinds: {PluginKind.translate}));
    expect(slugs((await sections()).notInstalled), ['tr']);
    n.set(const StoreFilter(states: {StoreStateChip.installed}));
    expect(slugs((await sections()).installed), ['ly']);
    // A global plugin matches every language.
    final key = (await h.settled(storeItemsProvider)).requireValue
        .firstWhere((i) => i.entry.slug == 'ly')
        .entry
        .languages
        .single;
    n.set(StoreFilter(languages: {key}));
    final vi = await sections();
    expect([...slugs(vi.installed), ...slugs(vi.notInstalled)]..sort(), [
      'ly',
      'tr',
    ]);
    n.set(const StoreFilter(authors: {'y'}));
    expect(slugs((await sections()).notInstalled), ['tr']);
    final repoId =
        (await h.container.read(pluginRepoRowsProvider).all()).single.id;
    n.set(StoreFilter(repoIds: {repoId + 1}));
    expect((await sections()).isEmpty, isTrue);
  });

  test('a third streaming entry is locked without Pro, not with it', () async {
    h = StateHarness();
    Map<String, Object?> entry(String slug) => {
      'slug': slug,
      'type': 'streaming',
      'hosts': ['www.youtube.com'],
    };
    await addRepo([entry('a'), entry('b'), entry('c')]);
    await install('a', kind: 'streaming');
    await install('b', kind: 'streaming');

    final locked = (await sections()).notInstalled.single;
    expect(locked.entry.slug, 'c');
    expect(locked.state, StoreItemState.locked);
    await h.dispose();

    h = StateHarness(unlocked: true);
    await addRepo([entry('a'), entry('b'), entry('c')]);
    await install('a', kind: 'streaming');
    await install('b', kind: 'streaming');
    expect(
      (await sections()).notInstalled.single.state,
      StoreItemState.notInstalled,
    );
  });

  test(
    'a locked streaming plugin with a newer entry is not under updates',
    () async {
      h = StateHarness();
      Map<String, Object?> entry(String slug) => {
        'slug': slug,
        'type': 'streaming',
        'version': 2,
        'hosts': ['www.youtube.com'],
      };
      await addRepo([entry('a'), entry('b'), entry('c')]);
      await install('a', kind: 'streaming');
      await install('b', kind: 'streaming');
      await install('c', kind: 'streaming');

      final s = await sections();

      expect(slugs(s.updates), ['a', 'b']);
      expect(slugs(s.installed), ['c']);
    },
  );

  test('the two last-used streaming plugins are not locked', () async {
    h = StateHarness();
    Map<String, Object?> entry(String slug) => {
      'slug': slug,
      'type': 'streaming',
      'version': 2,
      'hosts': ['www.youtube.com'],
    };
    await addRepo([entry('a'), entry('b'), entry('c'), entry('d')]);
    await install('a', kind: 'streaming');
    await install('b', kind: 'streaming');
    await install('c', kind: 'streaming');
    await h.settings.write('plugins.streamingSlot', [
      repoInstallId(_url, 'c'),
      repoInstallId(_url, 'b'),
    ]);

    final s = await sections();

    // The locked one is no update; the holders are. `d` is not installed and
    // the rule locks it, since both slots are taken.
    expect(slugs(s.updates), unorderedEquals(['b', 'c']));
    expect(slugs(s.installed), ['a']);
    expect(s.notInstalled.single.state, StoreItemState.locked);
  });

  test(
    'with one streaming plugin installed a second may be installed',
    () async {
      h = StateHarness();
      Map<String, Object?> entry(String slug) => {
        'slug': slug,
        'type': 'streaming',
        'version': 2,
        'hosts': ['www.youtube.com'],
      };
      await addRepo([entry('a'), entry('b')]);
      await install('a', kind: 'streaming');

      final s = await sections();

      expect(s.notInstalled.single.state, StoreItemState.notInstalled);
    },
  );

  test('the recent list also decides which entry the store locks', () async {
    h = StateHarness();
    Map<String, Object?> entry(String slug) => {
      'slug': slug,
      'type': 'streaming',
      'version': 2,
      'hosts': ['www.youtube.com'],
    };
    await addRepo([entry('a'), entry('b'), entry('c')]);
    await install('a', kind: 'streaming');
    await install('b', kind: 'streaming');
    await h.settings.write('plugins.streamingSlot', [repoInstallId(_url, 'a')]);

    final s = await sections();

    expect(s.notInstalled.single.state, StoreItemState.locked);
  });

  test('a database error is the error state', () async {
    h = StateHarness(
      more: [
        installedPluginsProvider.overrideWith(
          (ref) => Stream<List<PluginRow>>.error(StateError('db gone')),
        ),
      ],
    );
    final value = await h.settled(storeItemsProvider);
    expect(value.hasError, isTrue);
  });
}
