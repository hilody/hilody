import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/repos/catalog_codec.dart';
import 'package:hilody/src/plugins/data/skins/skin_rows.dart';
import 'package:hilody/src/plugins/domain/catalog/catalog.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_id.dart';
import 'package:hilody/src/plugins/domain/skins/skin_store_models.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/skins/skin_services_provider.dart';
import 'package:hilody/src/plugins/state/skins/skin_store_providers.dart';
import 'package:hilody/src/plugins/state/skins/skin_views_provider.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:hilody/src/plugins/state/store_view_provider.dart';

import '../../database/support/test_db.dart';
import '../../support/async_settle.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';

CatalogEntry _pluginEntry(String slug) => CatalogEntry(
  slug: slug,
  kind: PluginKind.lyrics,
  name: 'Plugin $slug',
  version: 1,
  apiVersion: 1,
  hosts: const ['lyrics.example.com'],
  path: Uri.parse('https://cdn.example.com/$slug.zip'),
);

CatalogSkinEntry _skinEntry(
  String id, {
  int version = 1,
  int schema = 1,
  List<String> parts = const ['seekbar'],
  String name = '',
  int size = 4096,
}) => CatalogSkinEntry(
  id: id,
  name: name.isEmpty ? 'Skin $id' : name,
  version: version,
  schema: schema,
  parts: parts,
  path: Uri.parse('https://cdn.example.com/$id-v$version.zip'),
  size: size,
  sha256: 'a' * 64,
);

String _validSkinManifest(String id, {String name = 'Neon', int version = 1}) =>
    jsonEncode({
      'schema': 1,
      'id': id,
      'version': version,
      'name': name,
      'author': 'hilody',
      'license': 'CC0-1.0',
      'description': 'Desc',
      'seekbar': {
        'track': {'kind': 'flat'},
      },
    });

void main() {
  late AppDatabase db;
  late Directory tmp;
  late ProviderContainer container;
  var clock = 100;

  setUp(() {
    db = openTestDb();
    tmp = Directory.systemTemp.createTempSync('hilody_skin_providers_');
    clock = 100;
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(TestAppPaths.under(tmp)),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
        pluginClockProvider.overrideWithValue(() => ++clock),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  Future<int> addRepo({
    required String url,
    required String name,
    List<CatalogEntry> plugins = const [],
    List<CatalogSkinEntry> skins = const [],
    String? errorKind,
    int? addedAt,
  }) async {
    final stored = encodeCatalog(
      Catalog(
        name: name,
        author: 'hilody',
        entries: plugins,
        skins: skins,
        dropped: 0,
      ),
    );
    final (_, id) = await container
        .read(pluginRepoRowsProvider)
        .add(
          url: url,
          name: name,
          catalogJson: stored,
          addressKind: AddressKind.public,
          now: addedAt ?? ++clock,
        );
    if (errorKind != null) {
      await container
          .read(pluginRepoRowsProvider)
          .saveFailure(id!, errorKind: errorKind, now: ++clock);
    }
    return id!;
  }

  Future<String> insertSkinRow({
    required String id,
    int version = 1,
    String? repoUrl,
    String? manifestJson,
    bool createFolder = true,
  }) async {
    final installId = repoUrl != null
        ? repoSkinInstallId(repoUrl, id)
        : fileSkinInstallId('Skin $id', 'hilody');
    final dirName = 'v$version-1';
    final json =
        manifestJson ??
        _validSkinManifest(id, name: 'Skin $id', version: version);
    if (createFolder) {
      final folder = Directory('${tmp.path}/data/skins/$installId/$dirName')
        ..createSync(recursive: true);
      File('${folder.path}/skin.json').writeAsStringSync(json);
    }
    await container
        .read(skinRowsProvider)
        .installOrRevive(
          installId,
          SkinDraft(
            id: id,
            version: version,
            parts: const ['seekbar'],
            manifestJson: json,
            packageDir: dirName,
            packageSha256: 'a' * 64,
            size: 2048,
          ),
          repoUrl != null
              ? SkinSource.repo(repoUrl: repoUrl)
              : const SkinSource.file(),
        );
    return installId;
  }

  test('duplicate id across two repos: first-added repo wins; never two items with same id', () async {
    await addRepo(
      url: 'https://first.example.com/skins.json',
      name: 'First Repo',
      skins: [_skinEntry('neon', name: 'Neon First', version: 1)],
      addedAt: 10,
    );
    await addRepo(
      url: 'https://second.example.com/skins.json',
      name: 'Second Repo',
      skins: [
        _skinEntry('neon', name: 'Neon Second', version: 5),
        _skinEntry('vinyl', name: 'Vinyl Second', version: 1),
      ],
      addedAt: 20,
    );

    final sub = container.listen(skinStoreItemsProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(skinServicesProvider).queue.startup;
    await until(() => container.read(skinStoreItemsProvider).hasValue);

    final items = container.read(skinStoreItemsProvider).requireValue;
    expect(items.map((i) => i.id).toList(), ['neon', 'vinyl']);
    final neon = items.singleWhere((i) => i.id == 'neon');
    expect(neon.sourceRepoName, 'First Repo');
    expect(neon.name, 'Neon First');
  });

  test('installed skin hides competing catalog entry from another repo; removing repo removes uninstalled skins and keeps installed without updates', () async {
    const repoA = 'https://a.example.com/skins.json';
    const repoB = 'https://b.example.com/skins.json';
    final repoAId = await addRepo(
      url: repoA,
      name: 'Repo A',
      skins: [
        _skinEntry('neon', name: 'Neon A', version: 2, size: 5000),
        _skinEntry('ghost', name: 'Ghost A', version: 1),
      ],
      addedAt: 10,
    );
    await addRepo(
      url: repoB,
      name: 'Repo B',
      skins: [_skinEntry('neon', name: 'Neon B', version: 9)],
      addedAt: 20,
    );
    await insertSkinRow(id: 'neon', version: 1, repoUrl: repoA);

    final itemsSub = container.listen(skinStoreItemsProvider, (_, _) {});
    final updSub = container.listen(skinUpdatesProvider, (_, _) {});
    addTearDown(itemsSub.close);
    addTearDown(updSub.close);
    await container.read(skinServicesProvider).queue.startup;
    await until(() => container.read(skinStoreItemsProvider).hasValue);

    // Installed neon shows update from Repo A (v2); Repo B's neon is hidden.
    var items = container.read(skinStoreItemsProvider).requireValue;
    expect(items.where((i) => i.id == 'neon'), hasLength(1));
    final neonBefore = items.singleWhere((i) => i.id == 'neon');
    expect(neonBefore.state, SkinStoreItemState.updateAvailable);
    expect(neonBefore.sourceRepoName, 'Repo A');
    expect(neonBefore.size, 5000);
    expect(items.any((i) => i.id == 'ghost'), isTrue);
    expect(container.read(skinUpdatesProvider).requireValue, hasLength(1));

    // Remove Repo A: uninstalled `ghost` vanishes, installed `neon` stays with no updates.
    await container.read(pluginServicesProvider).repos.remove(repoAId);
    await until(
      () => !container
          .read(skinStoreItemsProvider)
          .requireValue
          .any((i) => i.id == 'ghost'),
    );

    items = container.read(skinStoreItemsProvider).requireValue;
    expect(items.where((i) => i.id == 'neon'), hasLength(1));
    final neonAfter = items.singleWhere((i) => i.id == 'neon');
    expect(neonAfter.state, SkinStoreItemState.installed);
    expect(neonAfter.sourceRepoName, isNull);
    expect(container.read(skinUpdatesProvider).requireValue, isEmpty);
  });

  test('installedSkinsProvider reports broken, packageMissing, and reinstallFromFile reasons', () async {
    const repoUrl = 'https://a.example.com/skins.json';
    await insertSkinRow(id: 'ok', repoUrl: repoUrl, createFolder: true);
    await insertSkinRow(
      id: 'missing-repo',
      repoUrl: repoUrl,
      createFolder: false,
    );
    await insertSkinRow(id: 'missing-file', repoUrl: null, createFolder: false);
    await insertSkinRow(
      id: 'corrupt',
      repoUrl: null,
      manifestJson: 'not json',
      createFolder: true,
    );

    final sub = container.listen(installedSkinsProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(skinServicesProvider).queue.startup;
    await until(() => container.read(installedSkinsProvider).hasValue);

    final byId = {
      for (final s in container.read(installedSkinsProvider).requireValue)
        s.id: s,
    };
    expect(byId['ok']!.isDrawable, isTrue);
    expect(byId['ok']!.unreadableReason, isNull);
    expect(
      byId['missing-repo']!.unreadableReason,
      SkinUnreadableReason.packageMissing,
    );
    expect(
      byId['missing-file']!.unreadableReason,
      SkinUnreadableReason.reinstallFromFile,
    );
    expect(byId['corrupt']!.unreadableReason, SkinUnreadableReason.broken);
  });

  test('per-store counts (red team C4): skins-only repo keeps Kho plugin isBare, hides filter chip and error band', () async {
    await addRepo(
      url: 'https://raw.githubusercontent.com/hilody/hilody-skins/main/skins.json',
      name: 'Hilody Skins',
      plugins: const [],
      skins: [_skinEntry('neon'), _skinEntry('vinyl')],
      errorKind: 'network',
    );

    final storeSub = container.listen(storeViewProvider, (_, _) {});
    final skinBareSub = container.listen(skinStoreIsBareProvider, (_, _) {});
    addTearDown(storeSub.close);
    addTearDown(skinBareSub.close);
    await until(
      () =>
          container.read(storeViewProvider).hasValue &&
          container.read(skinStoreIsBareProvider).hasValue,
    );

    // Kho plugin stays bare, has no repo chip, and shows no error band.
    final pluginStore = container.read(storeViewProvider).requireValue;
    expect(pluginStore.repoCount, 0);
    expect(pluginStore.isBare, isTrue);
    expect(container.read(pluginStoreFilterReposProvider), isEmpty);
    expect(container.read(pluginStoreBannerReposProvider), isEmpty);

    // Skin store sees the repo, is not bare, lists its chip and error band.
    expect(container.read(skinStoreIsBareProvider).requireValue, isFalse);
    expect(container.read(skinStoreFilterReposProvider), hasLength(1));
    expect(container.read(skinStoreBannerReposProvider), hasLength(1));

    // RepoView reports both counts.
    final view = container.read(repoViewsProvider).requireValue.single;
    expect(view.pluginCount, 0);
    expect(view.skinCount, 2);
  });

  test('per-store counts (red team C4): plugins-only repo keeps Skin store bare and hides error band', () async {
    await addRepo(
      url: 'https://plugins.example.com/plugins.json',
      name: 'Plugins Only',
      plugins: [_pluginEntry('lyr')],
      skins: const [],
      errorKind: 'network',
    );

    final skinBareSub = container.listen(skinStoreIsBareProvider, (_, _) {});
    final storeSub = container.listen(storeViewProvider, (_, _) {});
    addTearDown(skinBareSub.close);
    addTearDown(storeSub.close);
    await until(
      () =>
          container.read(storeViewProvider).hasValue &&
          container.read(skinStoreIsBareProvider).hasValue,
    );

    expect(container.read(skinStoreIsBareProvider).requireValue, isTrue);
    expect(container.read(skinStoreFilterReposProvider), isEmpty);
    expect(container.read(skinStoreBannerReposProvider), isEmpty);

    expect(container.read(storeViewProvider).requireValue.isBare, isFalse);
    expect(container.read(pluginStoreFilterReposProvider), hasLength(1));
    expect(container.read(pluginStoreBannerReposProvider), hasLength(1));
  });
}
