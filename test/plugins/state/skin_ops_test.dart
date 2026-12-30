import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/repos/catalog_codec.dart';
import 'package:hilody/src/plugins/domain/catalog/catalog.dart';
import 'package:hilody/src/plugins/domain/install/prepare_result.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/package/skin_warning.dart';
import 'package:hilody/src/plugins/domain/skins/seekbar_skin_part.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_result.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_rules.dart';
import 'package:hilody/src/plugins/domain/skins/skin_manifest.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/skins/skin_ops.dart';
import 'package:hilody/src/plugins/state/skins/skin_services_provider.dart';

import '../../database/support/test_db.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';
import '../data/services_test_support.dart';

HeldSkinPackage _heldFromRepo(int repoId, String repoUrl) => HeldSkinPackage(
  token: 'tok-mismatch',
  installId: 'skin-${'1'.padLeft(32, '0')}',
  package: SkinPackage(
    manifestBytes: Uint8List(0),
    manifestText: '{}',
    manifest: const SkinManifest(
      schema: 1,
      id: 'neon',
      version: 1,
      name: 'Neon',
      author: 'hilody',
      license: 'CC0-1.0',
      description: 'Desc',
      parts: {
        'seekbar': SkinManifestPart(
          SeekbarSkinPart(),
          SeekbarSpec(track: WaveTrack(kind: WaveKind.bars)),
          preview: SkinPreviewPaths(),
        ),
      },
    ),
    assets: const {},
    previews: {'seekbar': SkinPreviewImages.empty},
    warnings: SkinWarnings.empty,
    sha256: 'a' * 64,
    size: 1024,
  ),
  source: RepoSkinSource(repoId: repoId, repoUrl: repoUrl, skinId: 'neon'),
  rowGeneration: const SkinRowGeneration.absent(),
);

void main() {
  group('prepareFailureOfRepoError', () {
    test('maps every RepoError to the matching PrepareFailure kind', () {
      expect(
        prepareFailureOfRepoError(RepoError.cancelled),
        isA<PrepareCancelled>(),
      );
      expect(
        (prepareFailureOfRepoError(
          RepoError.timeout,
        ) as DownloadFailed).failure.kind,
        FetchFailureKind.timeout,
      );
      expect(
        (prepareFailureOfRepoError(
          RepoError.tooLarge,
        ) as DownloadFailed).failure.kind,
        FetchFailureKind.tooLarge,
      );
      expect(
        (prepareFailureOfRepoError(
          RepoError.badStatus,
        ) as DownloadFailed).failure.kind,
        FetchFailureKind.badStatus,
      );
      expect(
        (prepareFailureOfRepoError(
          RepoError.invalidUrl,
        ) as DownloadFailed).failure.kind,
        FetchFailureKind.invalidUrl,
      );
      final needsHttps =
          prepareFailureOfRepoError(RepoError.needsHttps) as DownloadFailed;
      expect(needsHttps.failure.kind, FetchFailureKind.blockedAddress);
      expect(needsHttps.failure.reason, AddressProblem.publicNeedsHttps);
      expect(
        (prepareFailureOfRepoError(
          RepoError.blocked,
        ) as DownloadFailed).failure.kind,
        FetchFailureKind.blockedAddress,
      );
      expect(
        (prepareFailureOfRepoError(
          RepoError.network,
        ) as DownloadFailed).failure.kind,
        FetchFailureKind.network,
      );
      expect(
        prepareFailureOfRepoError(RepoError.notACatalog),
        isA<PrepareUnexpected>(),
      );
      expect(
        prepareFailureOfRepoError(RepoError.duplicate),
        isA<PrepareUnexpected>(),
      );
      expect(
        prepareFailureOfRepoError(RepoError.storageFailed),
        isA<PrepareUnexpected>(),
      );
    });
  });

  test('any address of Hilody counts as its own skin repository', () {
    const base = 'https://raw.githubusercontent.com/';
    for (final url in [
      '${base}hilody/hilody-plugins/main/skins/skins.json',
      '${base}hilody/hilody-skins/main/skins.json',
      '${base}hilody/hilody-skins/refs/heads/main/skins.json',
      '${base}Hilody/hilody-skins/main/skins.json',
    ]) {
      expect(isHilodySkinRepo(url), isTrue, reason: url);
    }
    for (final url in [
      null,
      '${base}hilody-fan/skins/main/skins.json',
      'https://skins.example.org/skins.json',
    ]) {
      expect(isHilodySkinRepo(url), isFalse, reason: '$url');
    }
  });

  group('SkinOps.prepareAfterRefresh', () {
    late AppDatabase db;
    late Directory tmp;
    late FakeFetcher fetcher;
    late ProviderContainer container;
    var clock = 100;

    const repoUrl = 'https://skins.example.org/skins.json';

    setUp(() {
      db = openTestDb();
      tmp = Directory.systemTemp.createTempSync('hilody_skin_ops_');
      clock = 100;
      fetcher = FakeFetcher(
        (_) async => const Err(FetchFailure(FetchFailureKind.network)),
      );
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appPathsProvider.overrideWithValue(TestAppPaths.under(tmp)),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
          pluginClockProvider.overrideWithValue(() => ++clock),
          pluginFetcherProvider.overrideWithValue(fetcher),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
      tmp.deleteSync(recursive: true);
    });

    Future<int> insertRepo() async {
      final stored = encodeCatalog(
        const Catalog(
          name: 'Skins',
          author: 'hilody',
          entries: [],
          skins: [],
          dropped: 0,
        ),
      );
      final (_, id) = await container
          .read(pluginRepoRowsProvider)
          .add(
            url: repoUrl,
            name: 'Skins',
            catalogJson: stored,
            addressKind: AddressKind.public,
            now: ++clock,
          );
      return id!;
    }

    test('maps refresh errors to the matching PrepareFailure kind', () async {
      final repoId = await insertRepo();
      await container.read(skinServicesProvider).queue.startup;
      final ops = container.read(skinOpsProvider);
      final held = _heldFromRepo(repoId, repoUrl);

      for (final (fetchErr, expectedKind) in [
        (
          const FetchFailure(FetchFailureKind.timeout),
          FetchFailureKind.timeout,
        ),
        (
          const FetchFailure(FetchFailureKind.badStatus, status: 503),
          FetchFailureKind.badStatus,
        ),
        (
          const FetchFailure(FetchFailureKind.tooLarge),
          FetchFailureKind.tooLarge,
        ),
      ]) {
        fetcher.answer = (_) async => Err(fetchErr);
        final res = await ops.prepareAfterRefresh(held).result;
        expect(res, isA<Err<HeldSkinPackage, PrepareFailure>>());
        final err = (res as Err<HeldSkinPackage, PrepareFailure>).error;
        expect(err, isA<DownloadFailed>());
        expect((err as DownloadFailed).failure.kind, expectedKind);
      }

      // Non-catalog body maps to PrepareUnexpected rather than network.
      fetcher.answer = (uri) async => Ok(
        FetchResult(
          bytes: Uint8List.fromList(utf8.encode('not-json')),
          finalUrl: uri,
          kind: AddressKind.public,
        ),
      );
      final badCatalogRes = await ops.prepareAfterRefresh(held).result;
      expect(badCatalogRes, isA<Err<HeldSkinPackage, PrepareFailure>>());
      expect(
        (badCatalogRes as Err<HeldSkinPackage, PrepareFailure>).error,
        isA<PrepareUnexpected>(),
      );
    });
  });
}
